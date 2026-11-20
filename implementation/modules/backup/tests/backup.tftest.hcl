mock_provider "aws" {
  override_during = plan
}

override_resource {
  target          = aws_backup_vault.central
  override_during = plan
  values = {
    arn  = "arn:aws:backup:eu-central-1:444444444444:backup-vault:de-central"
    name = "de-central"
  }
}

override_resource {
  target          = aws_iam_role.restore_testing
  override_during = plan
  values          = { arn = "arn:aws:iam::444444444444:role/platform-restore-testing" }
}

override_resource {
  target          = aws_s3_bucket.reports
  override_during = plan
  values          = { id = "de-backup-reports-444444444444" }
}

variables {
  entity_id              = "de"
  organization_id        = "o-exampleorg1"
  allowed_regions        = ["eu-central-1"]
  backup_account_id      = "444444444444"
  workloads_ou_id        = "ou-ab12-work0001"
  central_vault_name     = "de-central"
  lock_mode              = "COMPLIANCE"
  central_retention_days = { critical = 90, standard = 35 }
}

run "central_vault_is_locked_and_accepts_only_this_entity" {
  command = plan

  assert {
    condition     = aws_backup_vault_lock_configuration.central.changeable_for_days == 3
    error_message = "Real entities get a COMPLIANCE-mode Vault Lock (immutable after a 3-day grace period)."
  }

  assert {
    condition     = aws_backup_vault_lock_configuration.central.min_retention_days == 7 && aws_backup_vault_lock_configuration.central.max_retention_days == 3650
    error_message = "Vault Lock bounds come from the module defaults."
  }

  assert {
    condition = one([
      for s in jsondecode(aws_backup_vault_policy.central.policy).Statement :
      s.Condition.StringEquals["aws:PrincipalOrgID"] if s.Sid == "AcceptCopiesFromThisEntityOnly"
    ]) == "o-exampleorg1"
    error_message = "Only accounts of this entity may copy into the central vault."
  }

  assert {
    condition = one([
      for s in jsondecode(aws_backup_vault_policy.central.policy).Statement : s
      if s.Sid == "NobodyDeletesRecoveryPoints" && s.Effect == "Deny" && s.Principal == "*"
    ]) != null
    error_message = "Recovery points can't be deleted by anyone; they expire through their lifecycle."
  }
}

run "restore_tests_prove_recovery_weekly" {
  command = plan

  assert {
    condition     = one(aws_backup_restore_testing_plan.weekly.recovery_point_selection).include_vaults == toset(["arn:aws:backup:eu-central-1:444444444444:backup-vault:de-central"])
    error_message = "Restore tests use the segregated central copies, not the workload accounts' own vaults."
  }

  assert {
    condition     = one(aws_backup_restore_testing_plan.weekly.recovery_point_selection).algorithm == "LATEST_WITHIN_WINDOW"
    error_message = "Test the latest recovery point (what we'd restore in an incident)."
  }

  assert {
    condition     = can(regex("^[A-Za-z0-9_]{1,50}$", aws_backup_restore_testing_plan.weekly.name))
    error_message = "Restore testing plan names allow only alphanumerics and underscores (max 50)."
  }

  assert {
    condition     = aws_backup_restore_testing_selection.this["S3"].protected_resource_type == "S3" && startswith(aws_iam_role.restore_testing.name, "platform-")
    error_message = "S3 restore tests run with the SCP-protected platform role."
  }

  assert {
    condition     = aws_backup_report_plan.restore_jobs.report_setting[0].report_template == "RESTORE_JOB_REPORT"
    error_message = "Restore results are written to the evidence bucket."
  }

  assert {
    condition     = toset(aws_backup_report_plan.backup_jobs.report_setting[0].organization_units) == toset(["ou-ab12-work0001"])
    error_message = "Backup job reports cover every workload account."
  }
}

run "canary_uses_a_governance_lock" {
  command = plan

  variables {
    lock_mode = "GOVERNANCE"
  }

  assert {
    condition     = aws_backup_vault_lock_configuration.central.changeable_for_days == null
    error_message = "Without changeable_for_days the lock is in GOVERNANCE mode (canary only)."
  }
}

run "rejects_retention_outside_the_lock_bounds" {
  command = plan

  variables {
    central_retention_days = { critical = 90, standard = 3 }
  }

  expect_failures = [aws_backup_vault_lock_configuration.central]
}

run "rejects_unsupported_restore_test_types" {
  command = plan

  variables {
    restore_test_resource_types = ["Mainframe"]
  }

  expect_failures = [var.restore_test_resource_types]
}
