locals {
  p = var.partition

  # Principals allowed to touch security tooling, the audit trail and platform roles: the platform
  # pipeline (platform-org-admin / platform-readonly) and break-glass, which assumes platform-org-admin.
  # Who may assume those roles is restricted by the role-trust RCP below, not by the role name.
  platform_principals = ["arn:${local.p}:iam::*:role/${var.platform_role_name_pattern}"]
  not_platform        = { ArnNotLike = { "aws:PrincipalArn" = local.platform_principals } }

  # Service-managed StackSets create platform-readonly in every new account (modules/organization),
  # through CloudFormation's own execution role. Only platform roles can start StackSet operations
  # (the PlatformAdmin permission set denies them, modules/identity).
  stackset_exec_principals = ["arn:${local.p}:iam::*:role/stacksets-exec-*"]

  mgmt = "arn:${local.p}:iam::${var.management_account_id}"

  # Global services exempt from the residency SCP, from the AWS sample
  # "Deny-access-to-AWS-based-on-the-requested-AWS-region" (aws-samples/service-control-policy-examples).
  # Deviations from the sample (ADR-0005):
  #   - config:* is not exempt: AWS Config only runs in approved regions here, and its items are about
  #     our resources.
  #   - kms:* stays exempt only for calls made by AWS services on our behalf. Direct calls are denied
  #     by DenyDirectKmsOutsideApprovedRegions, because kms:Encrypt sends up to 4 KB of plaintext to
  #     the region of the key.
  global_service_actions = [
    "a4b:*", "acm:*", "aws-marketplace-management:*", "aws-marketplace:*", "aws-portal:*",
    "budgets:*", "ce:*", "chime:*", "cloudfront:*", "cur:*", "directconnect:*",
    "ec2:DescribeRegions", "ec2:DescribeTransitGateways", "ec2:DescribeVpnGateways", "fms:*",
    "globalaccelerator:*", "health:*", "iam:*", "importexport:*", "kms:*", "mobileanalytics:*",
    "networkmanager:*", "organizations:*", "pricing:*", "route53:*", "route53domains:*",
    "route53-recovery-cluster:*", "route53-recovery-control-config:*", "route53-recovery-readiness:*",
    "s3:GetAccountPublic*", "s3:ListAllMyBuckets", "s3:ListMultiRegionAccessPoints", "s3:PutAccountPublic*",
    "shield:*", "sts:*", "support:*", "trustedadvisor:*", "waf-regional:*", "waf:*", "wafv2:*",
    "wellarchitected:*",
  ]

  # Keys whose loss would destroy evidence: nobody, including the pipeline, disables or deletes them.
  evidence_key_aliases = ["alias/platform-audit-logs", "alias/platform-backup-central"]

  # Data-plane reads that ReadOnlyAccess grants (verified against its v192 action list). Read-only
  # principals must never read customer data (ADR-0004). The nightly drift job diffs ReadOnlyAccess
  # versions so that new data actions are added here (README, "What only the canary can prove").
  data_read_actions = [
    "aoss:APIAccessAll",
    "athena:GetQueryResults", "athena:GetQueryResultsStream", "athena:StartQueryExecution",
    "cassandra:Select",
    "cognito-idp:AdminGetUser", "cognito-idp:ListUsers", "cognito-idp:ListUsersInGroup",
    "dax:BatchGetItem", "dax:GetItem", "dax:Query", "dax:Scan",
    "dynamodb:BatchGetItem", "dynamodb:GetItem", "dynamodb:GetRecords", "dynamodb:GetShardIterator",
    "dynamodb:PartiQLSelect", "dynamodb:Query", "dynamodb:Scan",
    "ec2:GetConsoleOutput", "ec2:GetConsoleScreenshot", "ec2:GetPasswordData",
    "elasticache:Connect",
    "es:ESHttpGet", "es:ESHttpHead", "es:ESHttpPost",
    "kafka-cluster:ReadData",
    "kinesis:GetRecords", "kinesis:GetShardIterator", "kinesis:SubscribeToShard",
    "kms:Decrypt",
    "logs:FilterLogEvents", "logs:GetLogEvents", "logs:GetLogRecord", "logs:GetQueryResults",
    "logs:StartLiveTail", "logs:StartQuery", "logs:Unmask",
    "memorydb:Connect",
    "neptune-db:ReadDataViaQuery",
    "rds-data:BatchExecuteStatement", "rds-data:ExecuteStatement", "rds-db:connect",
    "redshift:GetClusterCredentials", "redshift:GetClusterCredentialsWithIAM",
    "redshift-data:ExecuteStatement", "redshift-data:GetStatementResult",
    "redshift-serverless:GetCredentials",
    "s3:GetObject", "s3:GetObjectVersion",
    "secretsmanager:BatchGetSecretValue", "secretsmanager:GetSecretValue",
    "sqs:ReceiveMessage",
    "ssm:GetParameter", "ssm:GetParameterHistory", "ssm:GetParameters", "ssm:GetParametersByPath",
    "timestream:Select",
  ]

  # Read-only principals: the plan pipeline in member accounts and the ReadOnly and SecurityAudit
  # permission sets. Auditors are excluded on purpose: their permission set only reads the audit
  # archive in the log-archive account (modules/identity).
  reader_principals = [
    "arn:${local.p}:iam::*:role/platform-readonly",
    "arn:${local.p}:iam::*:role/aws-reserved/sso.amazonaws.com/*AWSReservedSSO_ReadOnly_*",
    "arn:${local.p}:iam::*:role/aws-reserved/sso.amazonaws.com/*AWSReservedSSO_SecurityAudit_*",
  ]

  sso_role_prefix = "arn:${local.p}:iam::*:role/aws-reserved/sso.amazonaws.com/*AWSReservedSSO_"

  # ---------------------------------------------------------------------------------------------
  # Service control policies
  # ---------------------------------------------------------------------------------------------
  scps = {
    "root-baseline" = {
      description = "Org membership, root user, IAM users and protection of security tooling and platform roles"
      targets     = ["root"]
      document = {
        Version = "2012-10-17"
        Statement = [
          {
            Sid      = "DenyLeavingTheOrganization"
            Effect   = "Deny"
            Action   = ["organizations:LeaveOrganization"]
            Resource = "*"
          },
          {
            # Member accounts have no root credentials (centralized root access). Short, task-scoped
            # sts:AssumeRoot sessions from the management account remain possible for recovery.
            Sid      = "DenyRootUserExceptCentralizedRootSessions"
            Effect   = "Deny"
            Action   = "*"
            Resource = "*"
            Condition = {
              ArnLike      = { "aws:PrincipalArn" = "arn:${local.p}:iam::*:root" }
              BoolIfExists = { "aws:AssumedRoot" = "false" }
            }
          },
          {
            Sid      = "DenyIamUsersAndLongLivedKeys"
            Effect   = "Deny"
            Action   = ["iam:CreateUser", "iam:CreateAccessKey", "iam:CreateLoginProfile"]
            Resource = "*"
          },
          {
            # Disabling a detector is the obvious attack; making it blind (suppression and archive
            # rules, trusted IP lists, redirected Config delivery) is the quiet one. Both are denied.
            Sid    = "ProtectSecurityTooling"
            Effect = "Deny"
            Action = [
              "access-analyzer:ApplyArchiveRule", "access-analyzer:CreateArchiveRule", "access-analyzer:DeleteAnalyzer",
              "access-analyzer:UpdateArchiveRule",
              "cloudtrail:DeleteTrail", "cloudtrail:PutEventSelectors", "cloudtrail:StopLogging", "cloudtrail:UpdateTrail",
              "config:DeleteConfigRule", "config:DeleteConfigurationAggregator", "config:DeleteConfigurationRecorder",
              "config:DeleteConformancePack", "config:DeleteDeliveryChannel", "config:DeleteOrganizationConfigRule",
              "config:DeleteOrganizationConformancePack", "config:DeleteRetentionConfiguration",
              "config:PutConfigurationRecorder", "config:PutDeliveryChannel", "config:StopConfigurationRecorder",
              "ec2:DisableEbsEncryptionByDefault",
              "guardduty:CreateFilter", "guardduty:CreateIPSet", "guardduty:DeleteDetector", "guardduty:DeleteMembers",
              "guardduty:DeletePublishingDestination", "guardduty:DisassociateFromAdministratorAccount",
              "guardduty:DisassociateFromMasterAccount", "guardduty:DisassociateMembers", "guardduty:StopMonitoringMembers",
              "guardduty:UpdateDetector", "guardduty:UpdateFilter", "guardduty:UpdateIPSet", "guardduty:UpdateMemberDetectors",
              "guardduty:UpdateOrganizationConfiguration", "guardduty:UpdatePublishingDestination",
              "s3:PutAccountPublicAccessBlock",
              "securityhub:BatchDisableStandards", "securityhub:BatchUpdateAutomationRules",
              "securityhub:BatchUpdateStandardsControlAssociations", "securityhub:CreateAutomationRule",
              "securityhub:DeleteConfigurationPolicy", "securityhub:DeleteFindingAggregator", "securityhub:DeleteMembers",
              "securityhub:DisableImportFindingsForProduct", "securityhub:DisableSecurityHub",
              "securityhub:DisassociateFromAdministratorAccount", "securityhub:DisassociateFromMasterAccount",
              "securityhub:DisassociateMembers", "securityhub:StartConfigurationPolicyDisassociation",
              "securityhub:UpdateConfigurationPolicy", "securityhub:UpdateFindingAggregator",
              "securityhub:UpdateOrganizationConfiguration", "securityhub:UpdateStandardsControl",
            ]
            Resource  = "*"
            Condition = local.not_platform
          },
          {
            Sid    = "ProtectPlatformRoles"
            Effect = "Deny"
            Action = [
              "iam:AttachRolePolicy", "iam:CreateRole", "iam:DeleteRole", "iam:DeleteRolePermissionsBoundary",
              "iam:DeleteRolePolicy", "iam:DetachRolePolicy", "iam:PutRolePermissionsBoundary", "iam:PutRolePolicy",
              "iam:TagRole", "iam:UntagRole", "iam:UpdateAssumeRolePolicy", "iam:UpdateRole", "iam:UpdateRoleDescription",
            ]
            Resource  = ["arn:${local.p}:iam::*:role/${var.platform_role_name_pattern}", "arn:${local.p}:iam::*:role/stacksets-exec-*"]
            Condition = { ArnNotLike = { "aws:PrincipalArn" = concat(local.platform_principals, local.stackset_exec_principals) } }
          },
          {
            Sid    = "ProtectPlatformAlertingAndKeys"
            Effect = "Deny"
            Action = [
              "cloudwatch:DeleteAlarms", "cloudwatch:DisableAlarmActions", "cloudwatch:PutMetricAlarm",
              "events:DeleteRule", "events:DisableRule", "events:PutRule", "events:PutTargets", "events:RemoveTargets",
            ]
            Resource = [
              "arn:${local.p}:cloudwatch:*:*:alarm:${var.platform_role_name_pattern}",
              "arn:${local.p}:events:*:*:rule/${var.platform_role_name_pattern}",
              "arn:${local.p}:events:*:*:rule/*/${var.platform_role_name_pattern}",
            ]
            Condition = local.not_platform
          },
          {
            Sid       = "ProtectPlatformKmsKeys"
            Effect    = "Deny"
            Action    = ["kms:DisableKey", "kms:PutKeyPolicy", "kms:ScheduleKeyDeletion"]
            Resource  = "*"
            Condition = merge(local.not_platform, { "ForAnyValue:StringLike" = { "kms:ResourceAliases" = ["alias/${var.platform_role_name_pattern}"] } })
          },
          {
            # The statement above identifies platform keys by alias, so the aliases need the same
            # protection. Otherwise "delete the alias, then disable the key" walks around it.
            Sid       = "ProtectPlatformKmsAliases"
            Effect    = "Deny"
            Action    = ["kms:CreateAlias", "kms:DeleteAlias", "kms:UpdateAlias"]
            Resource  = ["arn:${local.p}:kms:*:*:alias/${var.platform_role_name_pattern}"]
            Condition = local.not_platform
          },
          {
            # Object Lock and Vault Lock keep ciphertext, not plaintext: losing the key destroys the
            # evidence. No principal, not even the pipeline or break-glass, may do that.
            Sid       = "DenyDestroyingEvidenceKeys"
            Effect    = "Deny"
            Action    = ["kms:DisableKey", "kms:ScheduleKeyDeletion"]
            Resource  = "*"
            Condition = { "ForAnyValue:StringLike" = { "kms:ResourceAliases" = local.evidence_key_aliases } }
          },
          {
            Sid      = "DenyRetargetingEvidenceKeyAliases"
            Effect   = "Deny"
            Action   = ["kms:DeleteAlias", "kms:UpdateAlias"]
            Resource = [for alias in local.evidence_key_aliases : "arn:${local.p}:kms:*:*:${alias}"]
          },
          {
            Sid       = "DenyKmsLockoutSafetyBypass"
            Effect    = "Deny"
            Action    = ["kms:CreateKey", "kms:PutKeyPolicy"]
            Resource  = "*"
            Condition = { Bool = { "kms:BypassPolicyLockoutSafetyCheck" = "true" } }
          },
        ]
      }
    }

    "readers-no-data" = {
      description = "Read-only principals (plan pipeline, ReadOnly, SecurityAudit) never read customer data (ADR-0004)"
      targets     = ["root"]
      document = {
        Version = "2012-10-17"
        Statement = [
          {
            Sid       = "ReadOnlyIsNotDataAccess"
            Effect    = "Deny"
            Action    = local.data_read_actions
            Resource  = "*"
            Condition = { ArnLike = { "aws:PrincipalArn" = local.reader_principals } }
          },
        ]
      }
    }

    "region-residency" = {
      description = "Deny every action outside the Compliance-approved regions, for every principal (ADR-0005)"
      targets     = ["root"]
      document = {
        Version = "2012-10-17"
        Statement = [
          {
            Sid       = "DenyOutsideApprovedRegions"
            Effect    = "Deny"
            NotAction = local.global_service_actions
            Resource  = "*"
            Condition = {
              StringNotEquals = { "aws:RequestedRegion" = sort(var.allowed_regions) }
            }
          },
          {
            Sid      = "DenyDirectKmsOutsideApprovedRegions"
            Effect   = "Deny"
            Action   = ["kms:*"]
            Resource = "*"
            Condition = {
              StringNotEquals = { "aws:RequestedRegion" = sort(var.allowed_regions) }
              BoolIfExists    = { "aws:ViaAWSService" = "false" }
            }
          },
        ]
      }
    }

    "prod-change-control" = {
      description = "No human writes in Prod; customer-data destruction only through the platform pipeline (ADR-0004)"
      targets     = ["Prod"]
      document = {
        Version = "2012-10-17"
        Statement = [
          {
            # Backstop for a mis-assigned permission set: the Developer role can't do anything in Prod.
            Sid      = "DenyDeveloperPermissionSetInProd"
            Effect   = "Deny"
            Action   = "*"
            Resource = "*"
            Condition = {
              ArnLike = { "aws:PrincipalArn" = "arn:${local.p}:iam::*:role/aws-reserved/sso.amazonaws.com/*AWSReservedSSO_Developer_*" }
            }
          },
          {
            # Humans in Prod can't chain into roles (for example an app-* role a deploy created), so a
            # read-only session can't become a write session. JIT PlatformAdmin is the exception.
            Sid      = "DenyHumanRoleChainingInProd"
            Effect   = "Deny"
            Action   = ["sts:AssumeRole"]
            Resource = "*"
            Condition = {
              ArnLike    = { "aws:PrincipalArn" = "${local.sso_role_prefix}*" }
              ArnNotLike = { "aws:PrincipalArn" = "${local.sso_role_prefix}PlatformAdmin_*" }
            }
          },
          {
            Sid    = "DenyCustomerDataDestructionOutsidePipeline"
            Effect = "Deny"
            Action = [
              "backup:DeleteBackupVault", "backup:DeleteRecoveryPoint", "backup:UpdateRecoveryPointLifecycle",
              "dynamodb:DeleteBackup", "dynamodb:DeleteTable",
              "elasticfilesystem:DeleteFileSystem",
              "kms:DisableKey", "kms:ScheduleKeyDeletion",
              "rds:DeleteDBCluster", "rds:DeleteDBClusterSnapshot", "rds:DeleteDBInstance", "rds:DeleteDBSnapshot",
              "rds:DeleteGlobalCluster",
              "s3:DeleteBucket",
            ]
            Resource  = "*"
            Condition = local.not_platform
          },
        ]
      }
    }

    "security-ou" = {
      description = "Audit logs, backups and the alert pipeline can only be reconfigured by the platform pipeline"
      targets     = ["Security"]
      document = {
        Version = "2012-10-17"
        Statement = [
          {
            Sid    = "ProtectAuditAndBackupStores"
            Effect = "Deny"
            Action = [
              "backup:DeleteBackupVault", "backup:DeleteBackupVaultAccessPolicy", "backup:DeleteBackupVaultLockConfiguration",
              "backup:DeleteRecoveryPoint", "backup:PutBackupVaultAccessPolicy", "backup:PutBackupVaultLockConfiguration",
              "backup:UpdateRecoveryPointLifecycle",
              "events:DeleteEventBus", "events:PutPermission", "events:RemovePermission",
              "s3:BypassGovernanceRetention", "s3:DeleteBucket", "s3:DeleteBucketPolicy", "s3:DeleteObject",
              "s3:DeleteObjectVersion", "s3:PutBucketObjectLockConfiguration", "s3:PutBucketPolicy",
              "s3:PutBucketVersioning", "s3:PutLifecycleConfiguration", "s3:PutReplicationConfiguration",
              "sns:DeleteTopic", "sns:SetTopicAttributes", "sns:Unsubscribe",
            ]
            Resource  = "*"
            Condition = local.not_platform
          },
        ]
      }
    }

    "suspended" = {
      description = "Accounts waiting for closure can't do anything"
      targets     = ["Suspended"]
      document = {
        Version = "2012-10-17"
        Statement = [
          {
            Sid      = "DenyAll"
            Effect   = "Deny"
            Action   = "*"
            Resource = "*"
          },
        ]
      }
    }
  }

  # ---------------------------------------------------------------------------------------------
  # Resource control policy: data perimeter (ADR-0005)
  # ---------------------------------------------------------------------------------------------

  # Only the STS actions that make sense for in-org principals. AssumeRoleWithWebIdentity (GitHub OIDC)
  # and AssumeRoleWithSAML (Identity Center) are deliberately absent.
  perimeter_sts_actions = [
    "sts:AssumeRole", "sts:DecodeAuthorizationMessage", "sts:GetAccessKeyInfo", "sts:GetFederationToken",
    "sts:GetServiceBearerToken", "sts:GetSessionToken", "sts:SetContext",
  ]
  # SNS is not in the identity perimeter: subscription confirmation (PagerDuty, email) is an
  # anonymous ConfirmSubscription call that an identity perimeter would deny. Topics get TLS here and
  # org-scoped topic policies in modules/alerting.
  perimeter_service_actions = ["dynamodb:*", "ecr:*", "kms:*", "logs:*", "s3:*", "secretsmanager:*", "sqs:*"]
  perimeter_actions         = concat(local.perimeter_service_actions, local.perimeter_sts_actions)

  rcp_document = {
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "EnforceEntityIdentities"
        Effect    = "Deny"
        Principal = "*"
        Action    = local.perimeter_actions
        Resource  = "*"
        Condition = {
          StringNotEqualsIfExists = { "aws:PrincipalOrgID" = var.organization_id }
          BoolIfExists            = { "aws:PrincipalIsAWSService" = "false" }
        }
      },
      {
        Sid       = "EnforceConfusedDeputyProtection"
        Effect    = "Deny"
        Principal = "*"
        Action    = local.perimeter_actions
        Resource  = "*"
        Condition = {
          StringNotEqualsIfExists = { "aws:SourceOrgID" = var.organization_id }
          Null                    = { "aws:SourceAccount" = "false" }
          Bool                    = { "aws:PrincipalIsAWSService" = "true" }
        }
      },
      {
        Sid       = "EnforceSecureTransport"
        Effect    = "Deny"
        Principal = "*"
        Action    = concat(local.perimeter_service_actions, ["sns:*", "sts:*"])
        Resource  = "*"
        Condition = {
          BoolIfExists = { "aws:SecureTransport" = "false" }
        }
      },
    ]
  }

  # Role trust policies are written by whoever creates the role (Organizations for platform-org-admin,
  # deploy roles for app-*). This RCP decides who may actually assume them, whatever the trust says.
  rcp_role_trust_document = {
    Version = "2012-10-17"
    Statement = [
      {
        # Organizations creates platform-org-admin trusting the whole management account. Only the
        # apply pipeline and break-glass may use it, so a JIT session can't pose as the pipeline.
        Sid       = "OnlyTheApplyPipelineAssumesTheOrgAdminRole"
        Effect    = "Deny"
        Principal = "*"
        Action    = ["sts:AssumeRole", "sts:SetSourceIdentity", "sts:TagSession"]
        Resource  = "arn:${local.p}:iam::*:role/${var.platform_admin_role_name}"
        Condition = { ArnNotLike = { "aws:PrincipalArn" = ["${local.mgmt}:role/platform-apply", "${local.mgmt}:user/break-glass/*"] } }
      },
      {
        Sid       = "OnlyThePlanPipelineAssumesTheReadOnlyRole"
        Effect    = "Deny"
        Principal = "*"
        Action    = ["sts:AssumeRole", "sts:SetSourceIdentity", "sts:TagSession"]
        Resource  = "arn:${local.p}:iam::*:role/platform-readonly"
        Condition = { ArnNotLike = { "aws:PrincipalArn" = ["${local.mgmt}:role/platform-plan"] } }
      },
      {
        # App roles serve workloads: AWS services (Lambda, ECS, EKS Pod Identity) or callers in the same
        # account. A Prod app role can't be made assumable from staging or from outside.
        Sid       = "AppRolesTrustOnlyTheirAccountAndAwsServices"
        Effect    = "Deny"
        Principal = "*"
        Action    = ["sts:AssumeRole"]
        Resource  = "arn:${local.p}:iam::*:role/app-*"
        Condition = {
          StringNotEqualsIfExists = { "aws:PrincipalAccount" = "$${aws:ResourceAccount}" }
          BoolIfExists            = { "aws:PrincipalIsAWSService" = "false" }
        }
      },
      {
        # No GitHub OIDC or SAML trust on app roles: CI deploys through the Platform-managed deploy
        # roles, and EKS workloads use Pod Identity rather than IRSA (initiative B).
        Sid       = "AppRolesAreNotFederated"
        Effect    = "Deny"
        Principal = "*"
        Action    = ["sts:AssumeRoleWithSAML", "sts:AssumeRoleWithWebIdentity"]
        Resource  = "arn:${local.p}:iam::*:role/app-*"
      },
    ]
  }

  # ---------------------------------------------------------------------------------------------
  # Declarative, AI opt-out, tag and backup policies
  # ---------------------------------------------------------------------------------------------
  ec2_declarative_document = {
    ec2_attributes = {
      image_block_public_access    = { state = { "@@assign" = "block_new_sharing" } }
      snapshot_block_public_access = { state = { "@@assign" = "block_all_sharing" } }
      serial_console_access        = { status = { "@@assign" = "disabled" } }
      instance_metadata_defaults = {
        http_tokens                 = { "@@assign" = "required" }
        http_tokens_enforced        = { "@@assign" = "enabled" }
        http_put_response_hop_limit = { "@@assign" = "2" }
        http_endpoint               = { "@@assign" = "enabled" }
        instance_metadata_tags      = { "@@assign" = "disabled" }
      }
      exception_message = { "@@assign" = "Blocked by the ${var.entity_id} entity guardrails (EC2 policy). See ${var.guardrail_help_url}" }
    }
  }

  ai_opt_out_document = {
    services = {
      default = {
        "@@operators_allowed_for_child_policies" = ["@@none"]
        opt_out_policy = {
          "@@operators_allowed_for_child_policies" = ["@@none"]
          "@@assign"                               = "optOut"
        }
      }
    }
  }

  # Report-only for now: enforcement per resource type comes after a canary period (README).
  tag_document = {
    tags = {
      "data-classification" = {
        tag_key   = { "@@assign" = "data-classification" }
        tag_value = { "@@assign" = ["public", "internal", "confidential", "restricted"] }
      }
      "backup-tier" = {
        tag_key   = { "@@assign" = "backup-tier" }
        tag_value = { "@@assign" = ["critical", "standard", "none"] }
      }
    }
  }

  central_vault_arn = "arn:${local.p}:backup:${var.home_region}:${var.backup.backup_account_id}:backup-vault:${var.backup.central_vault_name}"
  backup_role_arn   = "arn:${local.p}:iam::$account:role/${var.backup.role_name}"

  backup_tiers = {
    critical = { retention = var.backup.critical, continuous = true, schedule = "cron(0 2 ? * * *)" }
    standard = { retention = var.backup.standard, continuous = false, schedule = "cron(0 3 ? * * *)" }
  }

  backup_document = {
    plans = {
      for tier, cfg in local.backup_tiers : "${var.entity_id}-${tier}" => {
        regions = { "@@assign" = [var.home_region] }
        rules = {
          daily = merge(
            {
              schedule_expression            = { "@@assign" = cfg.schedule }
              start_backup_window_minutes    = { "@@assign" = "60" }
              complete_backup_window_minutes = { "@@assign" = "720" }
              target_backup_vault_name       = { "@@assign" = var.backup.local_vault_name }
              lifecycle                      = { delete_after_days = { "@@assign" = tostring(cfg.retention.local_days) } }
              copy_actions = {
                (local.central_vault_arn) = {
                  target_backup_vault_arn = { "@@assign" = local.central_vault_arn }
                  lifecycle               = { delete_after_days = { "@@assign" = tostring(cfg.retention.central_days) } }
                }
              }
            },
            { for key, value in { enable_continuous_backup = { "@@assign" = true } } : key => value if cfg.continuous }
          )
        }
        selections = {
          tags = {
            "backup-tier-${tier}" = {
              iam_role_arn = { "@@assign" = local.backup_role_arn }
              tag_key      = { "@@assign" = "backup-tier" }
              tag_value    = { "@@assign" = [tier] }
            }
          }
        }
      }
    }
  }

  other_policies = {
    "rcp-data-perimeter" = { type = "RESOURCE_CONTROL_POLICY", targets = ["root"], document = local.rcp_document, description = "Data perimeter: only this entity's principals and services, TLS only" }
    "rcp-role-trust"     = { type = "RESOURCE_CONTROL_POLICY", targets = ["root"], document = local.rcp_role_trust_document, description = "Who may assume platform and app roles, whatever their trust policies say" }
    "ec2-baseline"       = { type = "DECLARATIVE_POLICY_EC2", targets = ["root"], document = local.ec2_declarative_document, description = "IMDSv2, no public AMI or snapshot sharing, no serial console" }
    "ai-opt-out"         = { type = "AISERVICES_OPT_OUT_POLICY", targets = ["root"], document = local.ai_opt_out_document, description = "AWS AI services must not keep content for service improvement" }
    "tags"               = { type = "TAG_POLICY", targets = ["root"], document = local.tag_document, description = "Allowed values for data-classification and backup-tier" }
    "backup"             = { type = "BACKUP_POLICY", targets = ["Workloads"], document = local.backup_document, description = "Tag-based backups with a copy to the central vault (ADR-0006)" }
  }

  target_ids = merge({ root = var.root_id }, var.ou_ids)

  scp_attachments = merge([
    for name, policy in local.scps : { for target in policy.targets : "${name}/${target}" => { policy = name, target = target } }
  ]...)

  other_attachments = merge([
    for name, policy in local.other_policies : { for target in policy.targets : "${name}/${target}" => { policy = name, target = target } }
  ]...)
}

resource "aws_organizations_policy" "scp" {
  for_each = toset(keys(local.scps))

  name        = "${var.entity_id}-scp-${each.key}"
  description = local.scps[each.key].description
  type        = "SERVICE_CONTROL_POLICY"
  content     = jsonencode(local.scps[each.key].document)
}

resource "aws_organizations_policy" "other" {
  for_each = toset(keys(local.other_policies))

  name        = "${var.entity_id}-${each.key}"
  description = local.other_policies[each.key].description
  type        = local.other_policies[each.key].type
  content     = jsonencode(local.other_policies[each.key].document)
}

resource "aws_organizations_policy_attachment" "scp" {
  for_each = local.scp_attachments

  policy_id = aws_organizations_policy.scp[each.value.policy].id
  target_id = local.target_ids[each.value.target]
}

resource "aws_organizations_policy_attachment" "other" {
  for_each = local.other_attachments

  policy_id = aws_organizations_policy.other[each.value.policy].id
  target_id = local.target_ids[each.value.target]
}
