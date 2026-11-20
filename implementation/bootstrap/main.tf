data "aws_caller_identity" "current" {}

locals {
  p            = var.partition
  state_bucket = "${var.entity_id}-tfstate-${var.management_account_id}"
  state_arn    = "arn:${local.p}:s3:::${local.state_bucket}"
  repo         = "${var.github.org}/${var.github.platform_repo}"
  oidc_host    = "token.actions.githubusercontent.com"

  # Plans run on pull requests and on main (nightly drift check); applies only from the GitHub
  # Environment "<entity>-apply", which has required reviewers (change-management evidence).
  plan_subjects  = ["repo:${local.repo}:pull_request", "repo:${local.repo}:ref:refs/heads/main"]
  apply_subjects = ["repo:${local.repo}:environment:${var.entity_id}-apply"]
}

resource "terraform_data" "right_account" {
  input = data.aws_caller_identity.current.account_id

  lifecycle {
    precondition {
      condition     = data.aws_caller_identity.current.account_id == var.management_account_id
      error_message = "These credentials are not for the management account of this entity. Stop: the bootstrap must never run in another entity's account."
    }
  }
}

# ---------------------------------------------------------------------------------------------------
# Terraform state (S3-native locking; the management account is outside SCP/RCP scope, so the bucket
# carries its own perimeter)
# ---------------------------------------------------------------------------------------------------
resource "aws_kms_key" "state" {
  description             = "${var.entity_id} Terraform state"
  enable_key_rotation     = true
  deletion_window_in_days = 30
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "ManagementAccountAdministersTheKeyThroughIam"
      Effect    = "Allow"
      Principal = { AWS = "arn:${local.p}:iam::${var.management_account_id}:root" }
      Action    = "kms:*"
      Resource  = "*"
    }]
  })

  depends_on = [terraform_data.right_account]
}

resource "aws_kms_alias" "state" {
  name          = "alias/platform-tfstate"
  target_key_id = aws_kms_key.state.key_id
}

resource "aws_s3_bucket" "state" {
  bucket        = local.state_bucket
  force_destroy = false

  depends_on = [terraform_data.right_account]

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_ownership_controls" "state" {
  bucket = aws_s3_bucket.state.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_public_access_block" "state" {
  bucket                  = aws_s3_bucket.state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id

  rule {
    bucket_key_enabled = true

    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.state.arn
    }
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "state" {
  bucket = aws_s3_bucket.state.id

  rule {
    id     = "keep-old-state-versions-90-days"
    status = "Enabled"

    filter {}

    noncurrent_version_expiration {
      noncurrent_days = 90
    }
  }

  depends_on = [aws_s3_bucket_versioning.state]
}

resource "aws_s3_bucket_policy" "state" {
  bucket = aws_s3_bucket.state.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "DenyInsecureTransport"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource  = [local.state_arn, "${local.state_arn}/*"]
        Condition = { Bool = { "aws:SecureTransport" = "false" } }
      },
      {
        Sid       = "DenyOtherAccounts"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource  = [local.state_arn, "${local.state_arn}/*"]
        Condition = { StringNotEquals = { "aws:PrincipalAccount" = var.management_account_id } }
      },
    ]
  })

  depends_on = [aws_s3_bucket_public_access_block.state]
}

# ---------------------------------------------------------------------------------------------------
# GitHub Actions OIDC: the only way the pipeline gets credentials (no long-lived keys)
# ---------------------------------------------------------------------------------------------------
resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://${local.oidc_host}"
  client_id_list = ["sts.amazonaws.com"]

  depends_on = [terraform_data.right_account]
}

resource "aws_iam_role" "plan" {
  name                 = "platform-plan"
  description          = "Read-only plans and drift checks for ${var.entity_id} (pull requests and main)"
  max_session_duration = 3600
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = aws_iam_openid_connect_provider.github.arn }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = { "${local.oidc_host}:aud" = "sts.amazonaws.com" }
        StringLike   = { "${local.oidc_host}:sub" = local.plan_subjects }
      }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "plan_readonly" {
  role       = aws_iam_role.plan.name
  policy_arn = "arn:${local.p}:iam::aws:policy/ReadOnlyAccess"
}

resource "aws_iam_role_policy" "plan" {
  name = "plan-with-state-lock-no-customer-data"
  role = aws_iam_role.plan.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ReadState"
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:ListBucket"]
        Resource = [local.state_arn, "${local.state_arn}/*"]
      },
      {
        # Plans never write state; they only hold the S3-native lock (<key>.tflock). Pull requests run
        # unreviewed code with this role, so state writes would let a PR plant resources that the next
        # apply destroys.
        Sid      = "HoldTheLockOnly"
        Effect   = "Allow"
        Action   = ["s3:DeleteObject", "s3:PutObject"]
        Resource = "${local.state_arn}/*.tflock"
      },
      {
        Sid      = "UseTheStateKey"
        Effect   = "Allow"
        Action   = ["kms:Decrypt", "kms:Encrypt", "kms:GenerateDataKey"]
        Resource = aws_kms_key.state.arn
      },
      {
        Sid      = "ReadMemberAccountsThroughTheirReadOnlyRole"
        Effect   = "Allow"
        Action   = "sts:AssumeRole"
        Resource = "arn:${local.p}:iam::*:role/platform-readonly"
      },
      {
        Sid         = "NoWritesExceptLockFiles"
        Effect      = "Deny"
        Action      = ["s3:DeleteObject", "s3:DeleteObjectVersion", "s3:PutObject"]
        NotResource = "${local.state_arn}/*.tflock"
      },
      {
        Sid    = "NoCustomerDataOutsideState"
        Effect = "Deny"
        Action = [
          "dynamodb:BatchGetItem", "dynamodb:GetItem", "dynamodb:GetRecords", "dynamodb:PartiQLSelect", "dynamodb:Query",
          "dynamodb:Scan", "kinesis:GetRecords", "kms:Decrypt", "logs:FilterLogEvents", "logs:GetLogEvents",
          "logs:StartQuery", "s3:GetObject", "secretsmanager:GetSecretValue", "sqs:ReceiveMessage", "ssm:GetParameter",
          "ssm:GetParameters",
        ]
        NotResource = [local.state_arn, "${local.state_arn}/*", aws_kms_key.state.arn]
      },
    ]
  })
}

resource "aws_iam_role" "apply" {
  name                 = "platform-apply"
  description          = "Applies for ${var.entity_id}, only from the ${var.entity_id}-apply GitHub Environment (required reviewers)"
  max_session_duration = var.apply_session_hours * 3600
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = aws_iam_openid_connect_provider.github.arn }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = {
          "${local.oidc_host}:aud" = "sts.amazonaws.com"
          "${local.oidc_host}:sub" = local.apply_subjects
        }
      }
    }]
  })
}

# The management account administers the organization, so the apply role is an administrator. The
# control is who can assume it: one GitHub Environment with required reviewers, from main only.
resource "aws_iam_role_policy_attachment" "apply_admin" {
  role       = aws_iam_role.apply.name
  policy_arn = "arn:${local.p}:iam::aws:policy/AdministratorAccess"
}
