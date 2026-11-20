mock_provider "aws" {
  override_during = plan

  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "200000000000"
    }
  }
}

override_resource {
  target          = aws_iam_openid_connect_provider.github
  override_during = plan
  values          = { arn = "arn:aws:iam::200000000000:oidc-provider/token.actions.githubusercontent.com" }
}

override_resource {
  target          = aws_kms_key.state
  override_during = plan
  values = {
    arn    = "arn:aws:kms:eu-central-1:200000000000:key/11111111-2222-3333-4444-555555555555"
    key_id = "11111111-2222-3333-4444-555555555555"
  }
}

variables {
  entity_id             = "de"
  management_account_id = "200000000000"
  github = {
    org           = "example-org"
    platform_repo = "entity-factory"
  }
}

run "state_bucket_is_private_encrypted_and_versioned" {
  command = plan

  assert {
    condition     = aws_s3_bucket.state.bucket == "de-tfstate-200000000000"
    error_message = "The bucket name must match what root.hcl derives."
  }

  assert {
    condition     = aws_s3_bucket_versioning.state.versioning_configuration[0].status == "Enabled"
    error_message = "State must be versioned (recover from a bad apply)."
  }

  assert {
    condition = one([
      for s in jsondecode(aws_s3_bucket_policy.state.policy).Statement :
      s.Condition.StringNotEquals["aws:PrincipalAccount"] if s.Sid == "DenyOtherAccounts"
    ]) == "200000000000"
    error_message = "No principal outside the management account can touch the state (RCPs don't cover the management account)."
  }
}

run "plan_role_is_read_only_and_bound_to_prs_and_main" {
  command = plan

  assert {
    condition     = toset(jsondecode(aws_iam_role.plan.assume_role_policy).Statement[0].Condition.StringLike["token.actions.githubusercontent.com:sub"]) == toset(["repo:example-org/entity-factory:pull_request", "repo:example-org/entity-factory:ref:refs/heads/main"])
    error_message = "Plans can only be requested by PRs and main of the Entity Factory repository."
  }

  assert {
    condition = one([
      for s in jsondecode(aws_iam_role_policy.plan.policy).Statement : s.Resource if s.Sid == "ReadMemberAccountsThroughTheirReadOnlyRole"
    ]) == "arn:aws:iam::*:role/platform-readonly"
    error_message = "The plan role can only reach member accounts through platform-readonly, never platform-org-admin."
  }

  assert {
    condition = contains(one([
      for s in jsondecode(aws_iam_role_policy.plan.policy).Statement : s.Action if s.Sid == "NoCustomerDataOutsideState"
    ]), "s3:GetObject")
    error_message = "The plan role can't read objects outside the state bucket."
  }

  assert {
    condition = one([
      for s in jsondecode(aws_iam_role_policy.plan.policy).Statement : s.Resource if s.Sid == "HoldTheLockOnly"
    ]) == "arn:aws:s3:::de-tfstate-200000000000/*.tflock"
    error_message = "Plans (including unreviewed PR code) can write only lock files, never state."
  }

  assert {
    condition = one([
      for s in jsondecode(aws_iam_role_policy.plan.policy).Statement : s.NotResource if s.Sid == "NoWritesExceptLockFiles"
    ]) == "arn:aws:s3:::de-tfstate-200000000000/*.tflock"
    error_message = "An explicit deny backs it up: no object write anywhere except lock files."
  }

  assert {
    condition = alltrue([
      for s in jsondecode(aws_iam_role_policy.plan.policy).Statement :
      !(s.Effect == "Allow" && contains(flatten([s.Action]), "s3:PutObject") && contains(flatten([s.Resource]), "arn:aws:s3:::de-tfstate-200000000000/*"))
    ])
    error_message = "No statement may allow writing state objects."
  }
}

run "apply_role_requires_the_protected_environment" {
  command = plan

  assert {
    condition     = jsondecode(aws_iam_role.apply.assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:sub"] == ["repo:example-org/entity-factory:environment:de-apply"]
    error_message = "Applies only come from the de-apply GitHub Environment (required reviewers)."
  }

  assert {
    condition     = !contains(keys(jsondecode(aws_iam_role.apply.assume_role_policy).Statement[0].Condition), "StringLike")
    error_message = "The apply trust must be an exact match, never a wildcard."
  }
}

run "refuses_to_run_in_the_wrong_account" {
  command = plan

  variables {
    management_account_id = "300000000000"
  }

  expect_failures = [terraform_data.right_account]
}
