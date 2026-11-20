# Runbook: just-in-time (JIT) elevation

Alert: `jit-or-group-membership-change` · Severity: SEV3 (visibility) · Routed to `#platform-audit`.

## How JIT works

1. Nobody is permanently in `aws-<entity>-platform-admins-jit`. That group holds the `PlatformAdmin`
   permission set (AdministratorAccess, 1-hour sessions) in every account.
2. An engineer requests membership in the IdP's access-request tool, with a reason and a ticket
   link, for at most 4 hours.
3. A second Platform engineer approves. Self-approval isn't possible.
4. The IdP adds the member, and SCIM syncs it to Identity Center. CloudTrail records this as
   `PatchGroup` from `identitystore-scim.amazonaws.com`; direct Identity Store calls would be
   `CreateGroupMembership`. This alert posts either to `#platform-audit`.
5. When the window ends, the IdP removes the member (another `PatchGroup`), which also posts.

Pseudo-code of the IdP side. It's the IdP's own workflow (Entra ID PIM / Okta Access Requests), so
we configure it rather than write it:

```text
on request(user, group="aws-<entity>-platform-admins-jit", reason, ticket, duration<=4h):
    require approver != user and approver in group("platform-engineers")
    add_member(group, user, expires_at=now()+duration)   # SCIM pushes to Identity Center
    log(request, approval, expiry)                       # IdP audit log = approval evidence
```

## Triage

The alert is informational. Check that the change has a matching approved request in the IdP. A
membership change **without** a request means someone changed the group directly: escalate as
`access-model-change-outside-pipeline`.

## Respond

- **Membership without a request:** remove it, and find out who changed the group in the IdP audit
  log.
- **A JIT window longer than 4 hours, or one that wasn't removed:** remove it and fix the IdP policy.

## DORA

- This is privileged-access evidence (Art. 9(4)(c)), not an incident. The quarterly access review
  uses:
  - the IdP approval log;
  - this alert history;
  - Athena query `30-privileged-sessions`, for what was done with the elevation.
