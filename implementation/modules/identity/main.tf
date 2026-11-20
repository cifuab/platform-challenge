data "aws_ssoadmin_instances" "this" {}

locals {
  p                 = var.partition
  instance_arn      = tolist(data.aws_ssoadmin_instances.this.arns)[0]
  identity_store_id = tolist(data.aws_ssoadmin_instances.this.identity_store_ids)[0]

  all_ous = ["Management", "Security", "NonProd", "Prod"]

  # "Read-only" must never mean "can read customer data" (ADR-0004).
  deny_data_plane_reads = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid    = "ReadOnlyIsNotDataAccess"
      Effect = "Deny"
      Action = [
        "dynamodb:BatchGetItem", "dynamodb:GetItem", "dynamodb:GetRecords", "dynamodb:Query", "dynamodb:Scan",
        "kinesis:GetRecords",
        "kms:Decrypt",
        "rds-data:BatchExecuteStatement", "rds-data:ExecuteStatement",
        "s3:GetObject", "s3:GetObjectVersion",
        "secretsmanager:GetSecretValue",
        "sqs:ReceiveMessage",
        "ssm:GetParameter", "ssm:GetParameterHistory", "ssm:GetParameters", "ssm:GetParametersByPath",
      ]
      Resource = "*"
    }]
  })

  audit_bucket_arn  = "arn:${local.p}:s3:::${var.audit.bucket_name}"
  results_arn       = "arn:${local.p}:s3:::${var.audit.results_bucket_name}"
  workgroup_arn     = "arn:${local.p}:athena:${var.audit.region}:${var.audit.account_id}:workgroup/${var.audit.athena_workgroup}"
  glue_resource_arn = "arn:${local.p}:glue:${var.audit.region}:${var.audit.account_id}"

  auditor_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "RunSavedEvidenceQueries"
        Effect   = "Allow"
        Action   = ["athena:BatchGetNamedQuery", "athena:GetNamedQuery", "athena:GetQueryExecution", "athena:GetQueryResults", "athena:GetWorkGroup", "athena:ListNamedQueries", "athena:ListQueryExecutions", "athena:StartQueryExecution", "athena:StopQueryExecution"]
        Resource = local.workgroup_arn
      },
      {
        Sid      = "ReadTheAuditCatalog"
        Effect   = "Allow"
        Action   = ["glue:GetDatabase", "glue:GetPartitions", "glue:GetTable", "glue:GetTables"]
        Resource = ["${local.glue_resource_arn}:catalog", "${local.glue_resource_arn}:database/${var.audit.glue_database}", "${local.glue_resource_arn}:table/${var.audit.glue_database}/*"]
      },
      {
        Sid      = "ReadTheArchive"
        Effect   = "Allow"
        Action   = ["s3:GetBucketLocation", "s3:GetObject", "s3:ListBucket"]
        Resource = [local.audit_bucket_arn, "${local.audit_bucket_arn}/*"]
      },
      {
        Sid      = "WriteOwnQueryResults"
        Effect   = "Allow"
        Action   = ["s3:AbortMultipartUpload", "s3:GetBucketLocation", "s3:GetObject", "s3:ListBucket", "s3:PutObject"]
        Resource = [local.results_arn, "${local.results_arn}/*"]
      },
      {
        Sid      = "DecryptAuditLogs"
        Effect   = "Allow"
        Action   = ["kms:Decrypt", "kms:GenerateDataKey"]
        Resource = var.audit.kms_key_arn
      },
    ]
  })

  permission_sets = {
    ReadOnly = {
      description      = "Read configuration everywhere; never customer data"
      session_duration = "PT8H"
      managed_policies = ["ReadOnlyAccess"]
      inline_policy    = local.deny_data_plane_reads
    }
    Developer = {
      description      = "Build and debug in non-prod accounts only (an SCP denies this role in Prod)"
      session_duration = "PT8H"
      managed_policies = ["PowerUserAccess"]
      inline_policy    = null
    }
    PlatformAdmin = {
      description      = "Just-in-time administrator; the IdP group is empty unless an approved request is active"
      session_duration = "PT1H"
      managed_policies = ["AdministratorAccess"]
      inline_policy    = null
    }
    SecurityAudit = {
      description      = "Security team and SOC: security configuration and findings, no customer data"
      session_duration = "PT8H"
      managed_policies = ["SecurityAudit", "job-function/ViewOnlyAccess"]
      inline_policy    = local.deny_data_plane_reads
    }
    Auditor = {
      description      = "Internal and external auditors: saved evidence queries over the WORM audit trail"
      session_duration = "PT4H"
      managed_policies = ["job-function/ViewOnlyAccess"]
      inline_policy    = local.auditor_policy
    }
  }

  # Who gets what, where. Developers have write access only in NonProd; Prod is read-only for
  # everyone except the just-in-time PlatformAdmin.
  assignment_rules = [
    { group = "readonly", permission_set = "ReadOnly", ous = local.all_ous, accounts = [] },
    { group = "developers", permission_set = "Developer", ous = ["NonProd"], accounts = [] },
    { group = "developers", permission_set = "ReadOnly", ous = ["Prod"], accounts = [] },
    { group = "platform_admins", permission_set = "PlatformAdmin", ous = local.all_ous, accounts = [] },
    { group = "security", permission_set = "SecurityAudit", ous = local.all_ous, accounts = [] },
    { group = "auditors", permission_set = "Auditor", ous = [], accounts = ["log-archive"] },
  ]

  assignments = merge([
    for rule in local.assignment_rules : {
      for name, account in var.accounts :
      "${rule.group}/${rule.permission_set}/${name}" => {
        group          = rule.group
        permission_set = rule.permission_set
        account        = name
        account_id     = account.id
      }
      if contains(rule.ous, account.ou) || contains(rule.accounts, name)
    }
  ]...)

  managed_policy_attachments = merge([
    for name in keys(local.permission_sets) : {
      for policy in local.permission_sets[name].managed_policies : "${name}/${policy}" => { permission_set = name, policy = policy }
    }
  ]...)

  inline_policies = { for name in keys(local.permission_sets) : name => local.permission_sets[name].inline_policy if local.permission_sets[name].inline_policy != null }
}

data "aws_identitystore_group" "this" {
  for_each = tomap(var.group_names)

  identity_store_id = local.identity_store_id

  alternate_identifier {
    unique_attribute {
      attribute_path  = "DisplayName"
      attribute_value = each.value
    }
  }
}

resource "aws_ssoadmin_permission_set" "this" {
  for_each = toset(keys(local.permission_sets))

  name             = each.key
  description      = local.permission_sets[each.key].description
  instance_arn     = local.instance_arn
  session_duration = local.permission_sets[each.key].session_duration
}

resource "aws_ssoadmin_managed_policy_attachment" "this" {
  for_each = local.managed_policy_attachments

  instance_arn       = local.instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.this[each.value.permission_set].arn
  managed_policy_arn = "arn:${local.p}:iam::aws:policy/${each.value.policy}"
}

resource "aws_ssoadmin_permission_set_inline_policy" "this" {
  for_each = local.inline_policies

  instance_arn       = local.instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.this[each.key].arn
  inline_policy      = each.value
}

resource "aws_ssoadmin_account_assignment" "this" {
  for_each = local.assignments

  instance_arn       = local.instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.this[each.value.permission_set].arn
  principal_type     = "GROUP"
  principal_id       = data.aws_identitystore_group.this[each.value.group].group_id
  target_type        = "AWS_ACCOUNT"
  target_id          = each.value.account_id

  depends_on = [aws_ssoadmin_managed_policy_attachment.this, aws_ssoadmin_permission_set_inline_policy.this]
}

# ---------------------------------------------------------------------------------------------------
# Break-glass (management account). Used when Identity Center or the IdP is unavailable. Every
# sign-in pages SEV1 (alert catalog: break-glass-sign-in). No passwords or keys in Terraform.
# ---------------------------------------------------------------------------------------------------
resource "aws_iam_group" "break_glass" {
  name = "break-glass"
  path = "/break-glass/"
}

resource "aws_iam_group_policy" "break_glass" {
  # checkov:skip=CKV_AWS_62:Break-glass is administrator by definition (ADR-0004); usable only with MFA and every sign-in pages SEV1
  # checkov:skip=CKV_AWS_63:Break-glass administrator (see CKV_AWS_62)
  # checkov:skip=CKV2_AWS_40:Break-glass administrator (see CKV_AWS_62)
  name  = "administer-only-with-mfa"
  group = aws_iam_group.break_glass.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "AdministerOnlyWithMfa"
      Effect    = "Allow"
      Action    = "*"
      Resource  = "*"
      Condition = { Bool = { "aws:MultiFactorAuthPresent" = "true" } }
    }]
  })
}

resource "aws_iam_user" "break_glass" {
  # checkov:skip=CKV_AWS_273:Documented exception to SSO-only access: break-glass must work when Identity Center or the IdP is down (ADR-0004)
  for_each = toset(var.break_glass_users)

  name          = each.key
  path          = "/break-glass/"
  force_destroy = false
}

resource "aws_iam_user_group_membership" "break_glass" {
  for_each = aws_iam_user.break_glass

  user   = each.value.name
  groups = [aws_iam_group.break_glass.name]
}

resource "aws_iam_account_password_policy" "this" {
  minimum_password_length        = 32
  require_lowercase_characters   = true
  require_uppercase_characters   = true
  require_numbers                = true
  require_symbols                = true
  allow_users_to_change_password = true
  password_reuse_prevention      = 24
  # Matches the quarterly break-glass test, which rotates the sealed passwords.
  max_password_age = 90
}
