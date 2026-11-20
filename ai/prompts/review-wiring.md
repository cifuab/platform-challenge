# Prompt: wiring and CI review (code-review sub-agent)

Review a Terraform + Terragrunt (1.x explicit stacks) + GitHub Actions repository for real bugs and
logic errors, not style. Nothing is deployed. All validation is offline (terraform test with mock
providers, terragrunt hcl validate --inputs --strict, pytest, checkov, actionlint) and currently
passes. So focus on bugs those checks can't catch:

- runtime ordering and dependency problems;
- values that would be wrong against real AWS;
- mismatched names between modules;
- CI workflow logic.

Check specifically:

1. **Cross-module name contracts:**
   - vault names;
   - role names: `platform-backup`, `platform-config-recorder`, `platform-readonly`,
     `platform-org-admin`, `platform-plan`, `platform-apply`, `platform-event-forwarder`;
   - the bus ARN;
   - bucket names and prefixes (the Config delivery prefix vs the bucket policy resource pattern);
   - KMS key usage across accounts.
2. **Dependency order on the first apply of a brand-new entity.** Does any unit need a resource
   created by a later unit? Does plan mode work before `platform-readonly` exists? Delegated-admin
   timing; Security Hub and GuardDuty org config ordering.
3. **Provider and region handling:** per-resource `region` usage, `us-east-1` forwarding from the
   management account, cross-region EventBridge targets, `allowed_account_ids`.
4. **GitHub workflows:**
   - matrix and expression correctness;
   - the apply job's `needs`/`if` logic for push vs workflow_dispatch;
   - drift exit-code handling;
   - paths filters and permissions;
   - anything that would silently skip applies or apply to the wrong entity.
5. **Terragrunt:** remote_state key uniqueness, mock_outputs merge strategy, `values.account` usage,
   any input that would be computed wrongly.

Do NOT edit files. Return at most 12 findings ordered by impact: `file:line`, the bug, the concrete
consequence, and a specific fix. Say explicitly when a finding depends on AWS or Terragrunt runtime
behaviour you couldn't verify.
