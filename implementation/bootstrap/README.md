# Bootstrap (once per entity, during the setup ceremony)

This runs in the new entity's **management account**, from a laptop, with the temporary
administrator credentials of the setup ceremony. It is the only Terraform that ever runs from a
laptop, and it creates what the pipeline needs to take over:

- the state bucket `<entity>-tfstate-<management-account-id>`: KMS, versioning, Block Public Access,
  TLS only, no principals from other accounts. Locking is S3-native (`use_lockfile`);
- the GitHub OIDC provider;
- `platform-plan`:
  - assumable only from PRs and `main` of the Entity Factory repo;
  - `ReadOnlyAccess`, with no object reads outside the state bucket and no data reads;
  - **may write only lock files** (`*.tflock`), never state. PR plans run unreviewed code with this
    role, so state writes would let a PR plant a resource that the next apply destroys;
  - reaches member accounts only through `platform-readonly`;
- `platform-apply`: assumable only from the GitHub Environment `<entity>-apply` (required
  reviewers, `main` only). It is the organization administrator.

A precondition compares the caller's account with `management_account_id` and refuses to run
anywhere else.

```bash
cd implementation/bootstrap
terraform init                                   # local state, for this one run
terraform apply -var entity_id=de -var management_account_id=200000000000 \
  -var 'github={org="example-org",platform_repo="entity-factory"}'
# Then move this state into the bucket it just created (backend "s3", key "bootstrap/terraform.tfstate")
terraform init -migrate-state
```

Record the two role ARNs as GitHub Environment variables (`AWS_PLAN_ROLE_ARN`, `AWS_APPLY_ROLE_ARN`)
and close the ceremony. The full checklist is in
[docs/runbooks/new-entity.md](../docs/runbooks/new-entity.md).

Tests (4 runs, mock provider):

- bucket naming matches `root.hcl`;
- versioning;
- the account-only bucket perimeter;
- plan trust limited to PRs and `main`;
- the plan role can't reach `platform-org-admin`, read data or write anything but lock files;
- apply trust is an exact match on the protected environment;
- the wrong-account guard.
