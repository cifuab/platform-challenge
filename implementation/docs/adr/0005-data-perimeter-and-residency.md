# ADR-0005: Data perimeter and residency

- **Status:** Proposed
- **Date:** 2026-11-20

## Context

Customer data from a country must stay in that country's entity and in an approved region. One
entity must never be able to read another entity's data. Both need *preventive* controls that a
misconfigured bucket policy can't undo, and *detective* controls that show auditors it holds.

## Decision

| Layer | Control | Where |
|---|---|---|
| Structural | One AWS Organization per entity: nothing shared at the AWS level | ADR-0001 |
| Residency (preventive) | Root SCP denies every action outside `regions.allowed` from `entity.yaml`, for **every principal including the platform pipeline**. Only global services are exempt (`NotAction` list from the AWS sample). | `modules/guardrails` |
| Perimeter (preventive) | Root RCP: resources accept requests only from principals in this org (`aws:PrincipalOrgID`), or from AWS services acting for this org (`aws:SourceOrgID`), and only over TLS. It doesn't apply to `AssumeRoleWithWebIdentity` / `AssumeRoleWithSAML`, so GitHub OIDC and Identity Center keep working. | `modules/guardrails` |
| Perimeter (detective) | IAM Access Analyzer with the **organization as zone of trust**. Any resource shared outside the entity is a finding, and alerts SEV2. | `modules/security-services` |
| Exfiltration paths | EC2 declarative policy blocks public AMI and snapshot sharing and enforces IMDSv2. Account-level S3 Block Public Access is on, and the SCP protects it. | `modules/guardrails`, `modules/account-baseline` |
| AI services | Organizations AI-services opt-out policy, so AWS AI services don't keep content to improve the service | `modules/guardrails` |
| Encryption | Customer-managed KMS keys for logs and backups; key policies scoped to the org | `modules/audit-trail`, `modules/backup` |

Changing the approved regions is a PR to `entity.yaml`. CODEOWNERS requires approval from Platform
and Compliance.

## Consequences

- **Global services** (IAM, Organizations, Route 53, CloudFront…) handle *metadata* outside the
  region. That's acceptable for configuration, but customer data must not flow through them. The
  public API uses regional endpoints. If CloudFront is used, it serves only static assets and must
  not cache personal data. The DPO should confirm this (open question).
- Events from global services (Organizations, IAM), and some sign-in events, are delivered to
  EventBridge in `us-east-1`. The management account therefore forwards those event types from
  `us-east-1` to the entity's alert bus. The events contain metadata, never customer data. The region
  SCP doesn't apply to the management account, so this doesn't weaken residency for workloads.
- **Cross-entity flows are impossible by default**, including group reporting. Anything legitimate
  (aggregated or anonymised exports) needs its own ADR and an explicit, reviewed perimeter
  exception.
- **The bank partner** connects to an endpoint inside the entity (SFTP, later increment), so its
  principals never need direct access to our buckets.
- RCPs cover many services, but not all. The coverage was verified against current AWS docs
  (2026-11-20), and Access Analyzer covers the rest as a detective control.
