locals {
  p              = var.partition
  reports_bucket = "${var.entity_id}-backup-reports-${var.backup_account_id}"
  reports_arn    = "arn:${local.p}:s3:::${local.reports_bucket}"

  vault_policy = {
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AcceptCopiesFromThisEntityOnly"
        Effect    = "Allow"
        Principal = "*"
        Action    = "backup:CopyIntoBackupVault"
        Resource  = "*"
        Condition = { StringEquals = { "aws:PrincipalOrgID" = var.organization_id } }
      },
      {
        Sid       = "NobodyDeletesRecoveryPoints"
        Effect    = "Deny"
        Principal = "*"
        Action    = ["backup:DeleteRecoveryPoint", "backup:UpdateRecoveryPointLifecycle"]
        Resource  = "*"
      },
    ]
  }
}

resource "aws_kms_key" "central" {
  description             = "${var.entity_id} central backup vault"
  enable_key_rotation     = true
  deletion_window_in_days = 30
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "BackupAccountAdministersTheKeyThroughIam"
      Effect    = "Allow"
      Principal = { AWS = "arn:${local.p}:iam::${var.backup_account_id}:root" }
      Action    = "kms:*"
      Resource  = "*"
    }]
  })

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_kms_alias" "central" {
  name          = "alias/platform-backup-central"
  target_key_id = aws_kms_key.central.key_id
}

# ---------------------------------------------------------------------------------------------------
# Central vault: segregated from the workload accounts and locked (DORA Art. 12(3))
# ---------------------------------------------------------------------------------------------------
resource "aws_backup_vault" "central" {
  name          = var.central_vault_name
  kms_key_arn   = aws_kms_key.central.arn
  force_destroy = false

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_backup_vault_lock_configuration" "central" {
  backup_vault_name = aws_backup_vault.central.name
  # Setting changeable_for_days creates a COMPLIANCE-mode lock that becomes immutable after the
  # grace period. Leaving it unset creates a GOVERNANCE-mode lock (canary only).
  changeable_for_days = var.lock_mode == "COMPLIANCE" ? 3 : null
  min_retention_days  = var.lock.min_retention_days
  max_retention_days  = var.lock.max_retention_days

  lifecycle {
    precondition {
      condition     = alltrue([for days in values(var.central_retention_days) : days >= var.lock.min_retention_days && days <= var.lock.max_retention_days])
      error_message = "Every central retention must be inside the Vault Lock bounds, otherwise copies are rejected and backups silently stop being segregated."
    }
  }
}

resource "aws_backup_vault_policy" "central" {
  backup_vault_name = aws_backup_vault.central.name
  policy            = jsonencode(local.vault_policy)
}

# ---------------------------------------------------------------------------------------------------
# Weekly restore tests from the central vault: proof that we can recover, not a plan saying so
# ---------------------------------------------------------------------------------------------------
resource "aws_iam_role" "restore_testing" {
  name = "platform-restore-testing"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "backup.amazonaws.com" }
      Action    = "sts:AssumeRole"
      Condition = { StringEquals = { "aws:SourceAccount" = var.backup_account_id } }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "restore_testing" {
  for_each = toset([
    "service-role/AWSBackupServiceRolePolicyForRestores",
    "AWSBackupServiceRolePolicyForS3Restore",
  ])

  role       = aws_iam_role.restore_testing.name
  policy_arn = "arn:${local.p}:iam::aws:policy/${each.key}"
}

resource "aws_backup_restore_testing_plan" "weekly" {
  name                = "${var.entity_id}_weekly_restore_test"
  schedule_expression = var.restore_test_schedule
  start_window_hours  = 24

  recovery_point_selection {
    algorithm             = "LATEST_WITHIN_WINDOW"
    include_vaults        = [aws_backup_vault.central.arn]
    recovery_point_types  = ["SNAPSHOT"]
    selection_window_days = 7
  }
}

resource "aws_backup_restore_testing_selection" "this" {
  for_each = toset(var.restore_test_resource_types)

  name                      = "${var.entity_id}_${lower(each.key)}"
  restore_testing_plan_name = aws_backup_restore_testing_plan.weekly.name
  protected_resource_type   = each.key
  iam_role_arn              = aws_iam_role.restore_testing.arn
  protected_resource_arns   = ["*"]
  # Keep the restored copy for an hour so a validation hook can check it, then AWS Backup deletes it.
  validation_window_hours = 1
}

# ---------------------------------------------------------------------------------------------------
# Evidence: restore and backup job reports (Backup Audit Manager), kept WORM like the audit trail
# ---------------------------------------------------------------------------------------------------
resource "aws_s3_bucket" "reports" {
  # checkov:skip=CKV_AWS_144:Data residency (ADR-0005); cross-region copies are decided per entity (regions.dr)
  # checkov:skip=CKV_AWS_18:Report reads are logged by CloudTrail; bucket is written only by the Backup reports service role
  # checkov:skip=CKV2_AWS_62:No event-driven consumers
  bucket              = local.reports_bucket
  object_lock_enabled = true
  force_destroy       = false

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_object_lock_configuration" "reports" {
  bucket = aws_s3_bucket.reports.id

  rule {
    default_retention {
      mode  = var.lock_mode
      years = var.evidence_retention_years
    }
  }

  depends_on = [aws_s3_bucket_versioning.reports]
}

resource "aws_s3_bucket_ownership_controls" "reports" {
  bucket = aws_s3_bucket.reports.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_public_access_block" "reports" {
  bucket                  = aws_s3_bucket.reports.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "reports" {
  bucket = aws_s3_bucket.reports.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "reports" {
  bucket = aws_s3_bucket.reports.id

  # Restore and backup reports are recovery evidence (DORA Art. 12): kept as long as the audit trail.
  rule {
    id     = "archive-then-expire-after-retention"
    status = "Enabled"

    filter {}

    transition {
      days          = 90
      storage_class = "GLACIER_IR"
    }

    expiration {
      days = var.evidence_retention_years * 365 + 30
    }

    noncurrent_version_expiration {
      noncurrent_days = var.evidence_retention_years * 365 + 30
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  depends_on = [aws_s3_bucket_versioning.reports]
}

resource "aws_s3_bucket_server_side_encryption_configuration" "reports" {
  bucket = aws_s3_bucket.reports.id

  rule {
    bucket_key_enabled = true

    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.central.arn
    }
  }
}

# The bucket policy names this service-linked role, which AWS only creates with the first report plan.
# Creating it explicitly first avoids "Invalid principal" on a new backup account (AWS Backup docs).
resource "aws_iam_service_linked_role" "backup_reports" {
  aws_service_name = "reports.backup.amazonaws.com"
}

resource "aws_s3_bucket_policy" "reports" {
  bucket = aws_s3_bucket.reports.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "DenyInsecureTransport"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource  = [local.reports_arn, "${local.reports_arn}/*"]
        Condition = { Bool = { "aws:SecureTransport" = "false" } }
      },
      {
        Sid       = "DenyDeletingEvidence"
        Effect    = "Deny"
        Principal = "*"
        Action    = ["s3:BypassGovernanceRetention", "s3:DeleteObject", "s3:DeleteObjectVersion"]
        Resource  = "${local.reports_arn}/*"
      },
      {
        Sid       = "BackupAuditManagerDeliversReports"
        Effect    = "Allow"
        Principal = { AWS = aws_iam_service_linked_role.backup_reports.arn }
        Action    = "s3:PutObject"
        Resource  = "${local.reports_arn}/*"
        Condition = { StringEquals = { "s3:x-amz-acl" = "bucket-owner-full-control" } }
      },
    ]
  })

  depends_on = [aws_s3_bucket_public_access_block.reports]
}

resource "aws_backup_report_plan" "restore_jobs" {
  name        = "${var.entity_id}_restore_jobs"
  description = "Weekly restore test results (DORA Art. 12 recovery evidence)"

  report_delivery_channel {
    s3_bucket_name = aws_s3_bucket.reports.id
    s3_key_prefix  = "restore-jobs"
    formats        = ["CSV", "JSON"]
  }

  report_setting {
    report_template = "RESTORE_JOB_REPORT"
  }

  depends_on = [aws_s3_bucket_policy.reports]
}

resource "aws_backup_report_plan" "backup_jobs" {
  name        = "${var.entity_id}_backup_jobs"
  description = "Backup and copy jobs of every workload account"

  report_delivery_channel {
    s3_bucket_name = aws_s3_bucket.reports.id
    s3_key_prefix  = "backup-jobs"
    formats        = ["CSV", "JSON"]
  }

  report_setting {
    report_template    = "BACKUP_JOB_REPORT"
    organization_units = [var.workloads_ou_id]
    regions            = sort(var.allowed_regions)
  }

  depends_on = [aws_s3_bucket_policy.reports]
}
