mock_provider "aws" {
  override_during = plan
}

mock_provider "aws" {
  alias           = "management"
  override_during = plan
}

override_resource {
  target          = aws_kms_key.audit
  override_during = plan
  values = {
    arn    = "arn:aws:kms:eu-central-1:222222222222:key/11111111-2222-3333-4444-555555555555"
    key_id = "11111111-2222-3333-4444-555555555555"
  }
}

override_resource {
  target          = aws_s3_bucket.audit
  override_during = plan
  values = {
    id  = "de-audit-logs-222222222222"
    arn = "arn:aws:s3:::de-audit-logs-222222222222"
  }
}

override_resource {
  target          = aws_s3_bucket.query_results
  override_during = plan
  values = {
    id  = "de-audit-queries-222222222222"
    arn = "arn:aws:s3:::de-audit-queries-222222222222"
  }
}

variables {
  entity_id              = "de"
  organization_id        = "o-exampleorg1"
  home_region            = "eu-central-1"
  management_account_id  = "111111111111"
  log_archive_account_id = "222222222222"
  account_ids            = ["222222222222", "111111111111", "333333333333"]
  state_bucket_name      = "de-tfstate-111111111111"
  query_regions          = ["eu-central-1", "us-east-1"]
  object_lock_mode       = "COMPLIANCE"
  retention_years        = 7
}

run "archive_is_worm_for_the_configured_retention" {
  command = plan

  assert {
    condition     = aws_s3_bucket.audit.object_lock_enabled == true
    error_message = "The archive bucket must have Object Lock enabled."
  }

  assert {
    condition     = aws_s3_bucket_object_lock_configuration.audit.rule[0].default_retention[0].mode == "COMPLIANCE" && aws_s3_bucket_object_lock_configuration.audit.rule[0].default_retention[0].years == 7
    error_message = "Default retention must be COMPLIANCE mode for the entity's retention years."
  }

  assert {
    condition     = aws_s3_bucket_versioning.audit.versioning_configuration[0].status == "Enabled"
    error_message = "Object Lock requires versioning."
  }

  assert {
    condition = alltrue([
      aws_s3_bucket_public_access_block.audit.block_public_acls,
      aws_s3_bucket_public_access_block.audit.block_public_policy,
      aws_s3_bucket_public_access_block.audit.ignore_public_acls,
      aws_s3_bucket_public_access_block.audit.restrict_public_buckets,
    ])
    error_message = "The archive can never be public."
  }

  assert {
    condition     = one(one(aws_s3_bucket_server_side_encryption_configuration.audit.rule).apply_server_side_encryption_by_default).kms_master_key_id == "arn:aws:kms:eu-central-1:222222222222:key/11111111-2222-3333-4444-555555555555"
    error_message = "Logs are encrypted with the entity's customer-managed key."
  }

  assert {
    condition     = one(aws_s3_bucket_lifecycle_configuration.audit.rule).expiration[0].days > 7 * 365
    error_message = "Lifecycle expiry must come after the retention period."
  }
}

run "nobody_can_delete_or_read_over_plain_http" {
  command = plan

  assert {
    condition = one([
      for s in jsondecode(aws_s3_bucket_policy.audit.policy).Statement : s
      if s.Sid == "DenyDeletingAuditLogs" && s.Principal == "*" && !contains(keys(s), "Condition")
    ]) != null
    error_message = "Deleting audit log versions must be denied to everyone, without exceptions."
  }

  assert {
    condition = one([
      for s in jsondecode(aws_s3_bucket_policy.audit.policy).Statement :
      s.Condition.Bool["aws:SecureTransport"] if s.Sid == "DenyInsecureTransport"
    ]) == "false"
    error_message = "Plain-HTTP access must be denied."
  }

  assert {
    condition = one([
      for s in jsondecode(aws_s3_bucket_policy.audit.policy).Statement :
      s.Condition.StringEquals["aws:SourceArn"] if s.Sid == "OrgTrailWrites"
    ]) == "arn:aws:cloudtrail:eu-central-1:111111111111:trail/de-org-trail"
    error_message = "Only this entity's org trail may write CloudTrail logs."
  }

  assert {
    condition = one([
      for s in jsondecode(aws_s3_bucket_policy.audit.policy).Statement :
      s.Condition.StringEquals["aws:SourceOrgID"] if s.Sid == "ConfigWritesForThisOrgOnly"
    ]) == "o-exampleorg1"
    error_message = "Only Config of this organization may deliver snapshots."
  }

  assert {
    condition = one([
      for s in jsondecode(aws_s3_bucket_policy.audit.policy).Statement :
      s.Condition.StringEquals["aws:PrincipalOrgID"] if s.Sid == "ConfigRecorderRolesWriteOnlyTheirOwnHistory"
    ]) == "o-exampleorg1"
    error_message = "The per-account Config recorder roles may deliver only if they belong to this organization."
  }

  assert {
    condition = one([
      for s in jsondecode(aws_s3_bucket_policy.audit.policy).Statement : s.Resource
      if s.Sid == "ConfigRecorderRolesWriteOnlyTheirOwnHistory"
    ]) == "arn:aws:s3:::de-audit-logs-222222222222/config/AWSLogs/$${aws:PrincipalAccount}/Config/*"
    error_message = "A recorder role writes only under its own account id, so no account (management included) can forge another's Config history."
  }
}

run "key_and_trail_are_bound_to_each_other" {
  command = plan

  assert {
    condition     = aws_kms_key.audit.enable_key_rotation == true
    error_message = "Key rotation must be enabled."
  }

  assert {
    condition = one([
      for s in jsondecode(aws_kms_key.audit.policy).Statement :
      s.Condition.StringEquals["aws:SourceArn"] if s.Sid == "OrgTrailEncryptsLogs"
    ]) == "arn:aws:cloudtrail:eu-central-1:111111111111:trail/de-org-trail"
    error_message = "CloudTrail may only use the key for this entity's org trail."
  }

  assert {
    condition = one([
      for s in jsondecode(aws_kms_key.audit.policy).Statement : s.Condition
      if s.Sid == "OrgTrailDescribesTheKey"
    ]) == { StringEquals = { "aws:SourceArn" = "arn:aws:cloudtrail:eu-central-1:111111111111:trail/de-org-trail" } }
    error_message = "DescribeKey carries no encryption context: it must be conditioned on the trail ARN only, or trail creation fails."
  }

  assert {
    condition = one([
      for s in jsondecode(aws_kms_key.audit.policy).Statement : s.Action
      if s.Sid == "OrgTrailDecryptsForTheBucketKey"
    ]) == "kms:Decrypt"
    error_message = "With an S3 Bucket Key, CloudTrail needs kms:Decrypt to create or update the trail."
  }

  assert {
    condition     = startswith(aws_kms_alias.audit.name, "alias/platform-")
    error_message = "The alias must be in the SCP-protected platform namespace."
  }

  assert {
    condition = alltrue([
      aws_cloudtrail.org.is_organization_trail,
      aws_cloudtrail.org.is_multi_region_trail,
      aws_cloudtrail.org.enable_log_file_validation,
      aws_cloudtrail.org.include_global_service_events,
    ])
    error_message = "The trail must be an org-wide, multi-region trail with integrity validation."
  }

  assert {
    condition     = aws_cloudtrail.org.kms_key_id == "arn:aws:kms:eu-central-1:222222222222:key/11111111-2222-3333-4444-555555555555"
    error_message = "The trail encrypts with the archive key."
  }

  assert {
    condition = one([
      for selector in aws_cloudtrail.org.advanced_event_selector : one([
        for field in selector.field_selector : field.equals if field.field == "readOnly"
      ]) if selector.name == "Reads of the audit log archive"
    ]) == tolist(["true"])
    error_message = "Data events on the archive must be read-only (writes would loop)."
  }

  assert {
    condition = one([
      for selector in aws_cloudtrail.org.advanced_event_selector : one([
        for field in selector.field_selector : field.starts_with if field.field == "resources.ARN"
      ]) if selector.name == "Writes to the Terraform state"
    ]) == tolist(["arn:aws:s3:::de-tfstate-111111111111/"])
    error_message = "Every write to the Terraform state is logged (state tampering alerts SEV1)."
  }

  assert {
    condition = alltrue([
      for type in ["AWS::S3::Object", "AWS::DynamoDB::Table"] : contains(flatten([
        for selector in aws_cloudtrail.org.advanced_event_selector : [
          for field in selector.field_selector : field.starts_with if field.field == "userIdentity.arn"
        ] if selector.name == "Human access to ${type} data"
      ]), "arn:aws:sts::333333333333:assumed-role/AWSReservedSSO_")
    ])
    error_message = "Human (Identity Center) access to S3 objects and DynamoDB items is logged in every account."
  }

  assert {
    condition     = strcontains(aws_athena_named_query.audit["80-identity-center-activity"].query, "identitystore-scim.amazonaws.com") && strcontains(aws_athena_named_query.audit["80-identity-center-activity"].query, "'PatchGroup'")
    error_message = "SCIM membership changes (JIT) are PatchGroup events from identitystore-scim."
  }
}

run "delivery_gap_pages_and_auditors_can_query" {
  command = plan

  assert {
    condition     = startswith(aws_cloudwatch_metric_alarm.delivery_gap.alarm_name, "platform-") && aws_cloudwatch_metric_alarm.delivery_gap.treat_missing_data == "breaching"
    error_message = "Missing deliveries must alarm, and the alarm must be in the forwarded platform-* namespace."
  }

  assert {
    condition     = aws_athena_workgroup.audit.configuration[0].enforce_workgroup_configuration && aws_athena_workgroup.audit.configuration[0].result_configuration[0].encryption_configuration[0].encryption_option == "SSE_KMS"
    error_message = "Query results are encrypted and the workgroup settings can't be overridden."
  }

  assert {
    condition     = strcontains(aws_athena_named_query.audit["00-create-cloudtrail-table"].query, "'projection.account.values' = '111111111111,222222222222,333333333333'")
    error_message = "Partition projection must list every account of the entity."
  }

  assert {
    condition     = strcontains(aws_athena_named_query.audit["00-create-cloudtrail-table"].query, "s3://de-audit-logs-222222222222/AWSLogs/o-exampleorg1/$${account}/CloudTrail/$${region}/$${day}")
    error_message = "The storage template must point at the org trail layout, with Athena placeholders left intact."
  }

  assert {
    condition     = length(aws_athena_named_query.audit) >= 10
    error_message = "Auditors get the saved evidence queries, including human data access."
  }
}

run "canary_may_use_governance_mode" {
  command = plan

  variables {
    object_lock_mode = "GOVERNANCE"
    retention_years  = 1
  }

  assert {
    condition     = aws_s3_bucket_object_lock_configuration.audit.rule[0].default_retention[0].mode == "GOVERNANCE"
    error_message = "The canary uses GOVERNANCE mode."
  }
}

run "rejects_retention_beyond_ten_years" {
  command = plan

  variables {
    retention_years = 70
  }

  expect_failures = [var.retention_years]
}

run "rejects_unknown_lock_mode" {
  command = plan

  variables {
    object_lock_mode = "NONE"
  }

  expect_failures = [var.object_lock_mode]
}

run "rejects_malformed_account_ids" {
  command = plan

  variables {
    account_ids = ["not-an-account"]
  }

  expect_failures = [var.account_ids]
}
