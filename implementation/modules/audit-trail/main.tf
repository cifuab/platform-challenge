locals {
  p                 = var.partition
  trail_name        = "${var.entity_id}-org-trail"
  trail_arn         = "arn:${local.p}:cloudtrail:${var.home_region}:${var.management_account_id}:trail/${local.trail_name}"
  bucket_name       = "${var.entity_id}-audit-logs-${var.log_archive_account_id}"
  bucket_arn        = "arn:${local.p}:s3:::${local.bucket_name}"
  results_bucket    = "${var.entity_id}-audit-queries-${var.log_archive_account_id}"
  glue_database     = "${var.entity_id}_audit"
  cloudtrail_prefix = "AWSLogs/${var.organization_id}"

  key_policy = {
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "LogArchiveAccountAdministersTheKeyThroughIam"
        Effect    = "Allow"
        Principal = { AWS = "arn:${local.p}:iam::${var.log_archive_account_id}:root" }
        Action    = "kms:*"
        Resource  = "*"
      },
      {
        Sid       = "OrgTrailEncryptsLogs"
        Effect    = "Allow"
        Principal = { Service = "cloudtrail.amazonaws.com" }
        Action    = "kms:GenerateDataKey*"
        Resource  = "*"
        Condition = {
          StringEquals = { "aws:SourceArn" = local.trail_arn }
          StringLike   = { "kms:EncryptionContext:aws:cloudtrail:arn" = "arn:${local.p}:cloudtrail:*:${var.management_account_id}:trail/*" }
        }
      },
      {
        # DescribeKey carries no encryption context, so it can't share the statement above
        # (CloudTrail user guide, "Enable CloudTrail to describe KMS key properties").
        Sid       = "OrgTrailDescribesTheKey"
        Effect    = "Allow"
        Principal = { Service = "cloudtrail.amazonaws.com" }
        Action    = "kms:DescribeKey"
        Resource  = "*"
        Condition = { StringEquals = { "aws:SourceArn" = local.trail_arn } }
      },
      {
        # The archive uses an S3 Bucket Key, so creating or updating the trail needs kms:Decrypt.
        Sid       = "OrgTrailDecryptsForTheBucketKey"
        Effect    = "Allow"
        Principal = { Service = "cloudtrail.amazonaws.com" }
        Action    = "kms:Decrypt"
        Resource  = "*"
        Condition = { StringEquals = { "aws:SourceArn" = local.trail_arn } }
      },
      {
        Sid       = "ConfigEncryptsSnapshotsForThisOrgOnly"
        Effect    = "Allow"
        Principal = { Service = "config.amazonaws.com" }
        Action    = ["kms:Decrypt", "kms:GenerateDataKey"]
        Resource  = "*"
        Condition = {
          StringEquals = { "aws:SourceOrgID" = var.organization_id }
        }
      },
      {
        Sid       = "ConfigRecorderRolesOfThisOrgEncrypt"
        Effect    = "Allow"
        Principal = { AWS = "*" }
        Action    = ["kms:Decrypt", "kms:GenerateDataKey"]
        Resource  = "*"
        Condition = {
          StringEquals = { "aws:PrincipalOrgID" = var.organization_id }
          ArnLike      = { "aws:PrincipalArn" = "arn:${local.p}:iam::*:role/platform-config-recorder" }
        }
      },
    ]
  }

  tls_only = {
    Sid       = "DenyInsecureTransport"
    Effect    = "Deny"
    Principal = "*"
    Action    = "s3:*"
    Resource  = [local.bucket_arn, "${local.bucket_arn}/*"]
    Condition = { Bool = { "aws:SecureTransport" = "false" } }
  }

  bucket_policy = {
    Version = "2012-10-17"
    Statement = [
      local.tls_only,
      {
        # Absolute: nobody, including the platform pipeline, deletes or hides audit log versions.
        Sid       = "DenyDeletingAuditLogs"
        Effect    = "Deny"
        Principal = "*"
        Action    = ["s3:DeleteObject", "s3:DeleteObjectVersion", "s3:BypassGovernanceRetention"]
        Resource  = "${local.bucket_arn}/*"
      },
      {
        Sid       = "OrgTrailAclCheck"
        Effect    = "Allow"
        Principal = { Service = "cloudtrail.amazonaws.com" }
        Action    = "s3:GetBucketAcl"
        Resource  = local.bucket_arn
        Condition = { StringEquals = { "aws:SourceArn" = local.trail_arn } }
      },
      {
        Sid       = "OrgTrailWrites"
        Effect    = "Allow"
        Principal = { Service = "cloudtrail.amazonaws.com" }
        Action    = "s3:PutObject"
        Resource = [
          "${local.bucket_arn}/AWSLogs/${var.management_account_id}/*",
          "${local.bucket_arn}/${local.cloudtrail_prefix}/*",
        ]
        Condition = {
          StringEquals = {
            "aws:SourceArn" = local.trail_arn
            "s3:x-amz-acl"  = "bucket-owner-full-control"
          }
        }
      },
      {
        Sid       = "ConfigBucketChecksForThisOrgOnly"
        Effect    = "Allow"
        Principal = { Service = "config.amazonaws.com" }
        Action    = ["s3:GetBucketAcl", "s3:ListBucket"]
        Resource  = local.bucket_arn
        Condition = { StringEquals = { "aws:SourceOrgID" = var.organization_id } }
      },
      {
        Sid       = "ConfigWritesForThisOrgOnly"
        Effect    = "Allow"
        Principal = { Service = "config.amazonaws.com" }
        Action    = "s3:PutObject"
        Resource  = "${local.bucket_arn}/config/AWSLogs/*/Config/*"
        Condition = {
          StringEquals = {
            "aws:SourceOrgID" = var.organization_id
            "s3:x-amz-acl"    = "bucket-owner-full-control"
          }
        }
      },
      {
        # Config may also deliver with the per-account recorder role (modules/account-baseline). Each
        # recorder can only write under its own account id, so no account can forge another's history.
        Sid       = "ConfigRecorderRolesCheckTheBucket"
        Effect    = "Allow"
        Principal = { AWS = "*" }
        Action    = ["s3:GetBucketAcl", "s3:ListBucket"]
        Resource  = local.bucket_arn
        Condition = {
          StringEquals = { "aws:PrincipalOrgID" = var.organization_id }
          ArnLike      = { "aws:PrincipalArn" = "arn:${local.p}:iam::*:role/platform-config-recorder" }
        }
      },
      {
        Sid       = "ConfigRecorderRolesWriteOnlyTheirOwnHistory"
        Effect    = "Allow"
        Principal = { AWS = "*" }
        Action    = "s3:PutObject"
        Resource  = "${local.bucket_arn}/config/AWSLogs/$${aws:PrincipalAccount}/Config/*"
        Condition = {
          StringEquals = { "aws:PrincipalOrgID" = var.organization_id }
          ArnLike      = { "aws:PrincipalArn" = "arn:${local.p}:iam::*:role/platform-config-recorder" }
        }
      },
    ]
  }

  # Human sessions (Identity Center roles and break-glass users) in any account of the entity. Their
  # reads and writes of S3 objects and DynamoDB items are logged as data events: the AWS-level answer
  # to "who looked at this customer's record". Application-level access logs are the product's part.
  human_principal_prefixes = concat(
    [for id in sort(var.account_ids) : "arn:${local.p}:sts::${id}:assumed-role/AWSReservedSSO_"],
    ["arn:${local.p}:iam::${var.management_account_id}:user/break-glass/"],
  )

  human_data_resource_types = ["AWS::S3::Object", "AWS::DynamoDB::Table"]

  query_vars = {
    table     = "cloudtrail_logs"
    database  = local.glue_database
    bucket    = local.bucket_name
    prefix    = local.cloudtrail_prefix
    accounts  = join(",", sort(var.account_ids))
    regions   = join(",", sort(distinct(var.query_regions)))
    start_day = var.athena_projection_start
  }

  named_queries = {
    "00-create-cloudtrail-table"  = "Run once: CloudTrail table with partition projection over the org trail"
    "10-activity-in-account"      = "Who did what, and when, in one account and time window"
    "20-activity-by-principal"    = "Everything one principal (user, role, session) did"
    "30-privileged-sessions"      = "Root, break-glass and JIT PlatformAdmin activity (privileged access review)"
    "40-guardrail-changes"        = "Changes to Organizations policies, OUs and accounts (change evidence)"
    "50-denied-by-guardrails"     = "Requests denied by SCPs, RCPs or IAM (attempts to bypass controls)"
    "60-audit-log-reads"          = "Who read the audit logs themselves"
    "70-console-sign-ins"         = "Console sign-ins, with MFA flag and source IP"
    "80-identity-center-activity" = "Identity Center assignment and permission-set changes, and SCIM group changes (JIT)"
    "90-human-data-access"        = "Which human session read or changed which S3 object or DynamoDB item"
  }
}

# ---------------------------------------------------------------------------------------------------
# Encryption key (log-archive account)
# ---------------------------------------------------------------------------------------------------
resource "aws_kms_key" "audit" {
  description             = "${var.entity_id} audit logs (org CloudTrail, Config, Athena results)"
  enable_key_rotation     = true
  deletion_window_in_days = 30
  policy                  = jsonencode(local.key_policy)

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_kms_alias" "audit" {
  name          = "alias/platform-audit-logs"
  target_key_id = aws_kms_key.audit.key_id
}

# ---------------------------------------------------------------------------------------------------
# WORM archive bucket (log-archive account)
# ---------------------------------------------------------------------------------------------------
resource "aws_s3_bucket" "audit" {
  # checkov:skip=CKV_AWS_144:Data residency: copies to another region are decided per entity (regions.dr, ADR-0005)
  # checkov:skip=CKV_AWS_18:Reads of the archive are logged as CloudTrail data events (stronger than S3 server access logs)
  # checkov:skip=CKV2_AWS_62:Delivery is monitored through request metrics; no event-driven consumers
  bucket              = local.bucket_name
  object_lock_enabled = true
  force_destroy       = false

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_ownership_controls" "audit" {
  bucket = aws_s3_bucket.audit.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_public_access_block" "audit" {
  bucket                  = aws_s3_bucket.audit.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "audit" {
  bucket = aws_s3_bucket.audit.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_object_lock_configuration" "audit" {
  bucket = aws_s3_bucket.audit.id

  rule {
    default_retention {
      mode  = var.object_lock_mode
      years = var.retention_years
    }
  }

  depends_on = [aws_s3_bucket_versioning.audit]
}

resource "aws_s3_bucket_server_side_encryption_configuration" "audit" {
  bucket = aws_s3_bucket.audit.id

  rule {
    bucket_key_enabled = true

    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.audit.arn
    }
  }
}

# Objects below 128 KB are not transitioned by S3 by default, so many small CloudTrail files stay
# in STANDARD. Expiry happens only after the Object Lock retention has passed.
resource "aws_s3_bucket_lifecycle_configuration" "audit" {
  bucket = aws_s3_bucket.audit.id

  rule {
    id     = "archive-then-expire-after-retention"
    status = "Enabled"

    filter {}

    transition {
      days          = 90
      storage_class = "GLACIER_IR"
    }

    expiration {
      days = var.retention_years * 365 + 30
    }

    noncurrent_version_expiration {
      noncurrent_days = var.retention_years * 365 + 30
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  depends_on = [aws_s3_bucket_versioning.audit]
}

resource "aws_s3_bucket_policy" "audit" {
  # checkov:skip=CKV_AWS_70:Principal * only in Deny statements and in the Config-recorder allow, which is constrained by aws:PrincipalOrgID and aws:PrincipalArn
  bucket = aws_s3_bucket.audit.id
  policy = jsonencode(local.bucket_policy)

  depends_on = [aws_s3_bucket_public_access_block.audit]
}

# ---------------------------------------------------------------------------------------------------
# Organization trail (management account)
# ---------------------------------------------------------------------------------------------------
resource "aws_cloudtrail" "org" {
  # checkov:skip=CKV_AWS_252:Delivery is monitored with an S3 request-metric alarm; per-file SNS notifications would only add noise
  # checkov:skip=CKV2_AWS_10:EventBridge receives CloudTrail events natively for alerting; CloudWatch Logs would duplicate cost without adding evidence
  provider = aws.management

  name                          = local.trail_name
  s3_bucket_name                = aws_s3_bucket.audit.id
  kms_key_id                    = aws_kms_key.audit.arn
  is_organization_trail         = true
  is_multi_region_trail         = true
  include_global_service_events = true
  enable_log_file_validation    = true

  advanced_event_selector {
    name = "All management events"

    field_selector {
      field  = "eventCategory"
      equals = ["Management"]
    }
  }

  # Read-only on purpose: logging writes to the trail's own bucket would create a feedback loop.
  advanced_event_selector {
    name = "Reads of the audit log archive"

    field_selector {
      field  = "eventCategory"
      equals = ["Data"]
    }

    field_selector {
      field  = "resources.type"
      equals = ["AWS::S3::Object"]
    }

    field_selector {
      field  = "readOnly"
      equals = ["true"]
    }

    field_selector {
      field       = "resources.ARN"
      starts_with = ["${local.bucket_arn}/"]
    }
  }

  # Writes to the Terraform state: a planted resource would be destroyed by the next apply, so every
  # write is evidence and alerts SEV1 unless the pipeline made it (alert catalog: guardrail-tampering).
  advanced_event_selector {
    name = "Writes to the Terraform state"

    field_selector {
      field  = "eventCategory"
      equals = ["Data"]
    }

    field_selector {
      field  = "resources.type"
      equals = ["AWS::S3::Object"]
    }

    field_selector {
      field  = "readOnly"
      equals = ["false"]
    }

    field_selector {
      field       = "resources.ARN"
      starts_with = ["arn:${local.p}:s3:::${var.state_bucket_name}/"]
    }
  }

  dynamic "advanced_event_selector" {
    for_each = toset(local.human_data_resource_types)

    content {
      name = "Human access to ${advanced_event_selector.value} data"

      field_selector {
        field  = "eventCategory"
        equals = ["Data"]
      }

      field_selector {
        field  = "resources.type"
        equals = [advanced_event_selector.value]
      }

      field_selector {
        field       = "userIdentity.arn"
        starts_with = local.human_principal_prefixes
      }
    }
  }

  depends_on = [aws_s3_bucket_policy.audit, aws_s3_bucket_object_lock_configuration.audit]

  lifecycle {
    prevent_destroy = true
  }
}

# ---------------------------------------------------------------------------------------------------
# Delivery-gap detection (log-archive account): forwarded to the alert bus by account-baseline
# because its name starts with "platform-" (alert catalog: audit-log-delivery-gap).
# ---------------------------------------------------------------------------------------------------
resource "aws_s3_bucket_metric" "trail_delivery" {
  bucket = aws_s3_bucket.audit.id
  name   = "org-trail-delivery"

  filter {
    prefix = "${local.cloudtrail_prefix}/"
  }
}

resource "aws_cloudwatch_metric_alarm" "delivery_gap" {
  alarm_name          = "platform-audit-log-delivery-gap"
  alarm_description   = "No CloudTrail log delivered to ${local.bucket_name} for ${var.delivery_gap_minutes} minutes. Runbook: docs/runbooks/audit-log-delivery-gap.md"
  namespace           = "AWS/S3"
  metric_name         = "PutRequests"
  statistic           = "Sum"
  period              = var.delivery_gap_minutes * 60
  evaluation_periods  = 1
  threshold           = 1
  comparison_operator = "LessThanThreshold"
  treat_missing_data  = "breaching"

  dimensions = {
    BucketName = aws_s3_bucket.audit.id
    FilterId   = aws_s3_bucket_metric.trail_delivery.name
  }
}

# ---------------------------------------------------------------------------------------------------
# Auditor self-service: Athena over the archive (log-archive account)
# ---------------------------------------------------------------------------------------------------
resource "aws_s3_bucket" "query_results" {
  # checkov:skip=CKV_AWS_144:Data residency (ADR-0005); results are disposable and expire after 30 days
  # checkov:skip=CKV_AWS_18:Queries are logged by Athena/CloudTrail; results are disposable
  # checkov:skip=CKV_AWS_21:Query results are disposable and expire after 30 days
  # checkov:skip=CKV2_AWS_62:No event-driven consumers
  bucket        = local.results_bucket
  force_destroy = false
}

resource "aws_s3_bucket_ownership_controls" "query_results" {
  bucket = aws_s3_bucket.query_results.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_public_access_block" "query_results" {
  bucket                  = aws_s3_bucket.query_results.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "query_results" {
  bucket = aws_s3_bucket.query_results.id

  rule {
    bucket_key_enabled = true

    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.audit.arn
    }
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "query_results" {
  bucket = aws_s3_bucket.query_results.id

  rule {
    id     = "expire-query-results"
    status = "Enabled"

    filter {}

    expiration {
      days = 30
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 1
    }
  }
}

resource "aws_s3_bucket_policy" "query_results" {
  bucket = aws_s3_bucket.query_results.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "DenyInsecureTransport"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource  = [aws_s3_bucket.query_results.arn, "${aws_s3_bucket.query_results.arn}/*"]
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
    }]
  })

  depends_on = [aws_s3_bucket_public_access_block.query_results]
}

resource "aws_glue_catalog_database" "audit" {
  name        = local.glue_database
  description = "Audit trail of entity ${var.entity_id} (read-only views over the WORM archive)"
}

resource "aws_athena_workgroup" "audit" {
  name          = "${var.entity_id}-audit"
  description   = "Auditor self-service queries over the org trail"
  force_destroy = false

  configuration {
    enforce_workgroup_configuration    = true
    publish_cloudwatch_metrics_enabled = true

    result_configuration {
      output_location = "s3://${aws_s3_bucket.query_results.id}/results/"

      encryption_configuration {
        encryption_option = "SSE_KMS"
        kms_key_arn       = aws_kms_key.audit.arn
      }
    }
  }
}

resource "aws_athena_named_query" "audit" {
  for_each = local.named_queries

  name        = "${var.entity_id}-${each.key}"
  description = each.value
  workgroup   = aws_athena_workgroup.audit.id
  database    = aws_glue_catalog_database.audit.name
  query       = templatefile("${path.module}/queries/${each.key}.sql.tftpl", local.query_vars)
}
