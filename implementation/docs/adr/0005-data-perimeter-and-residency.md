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
| Residency (preventive) | Root SCP denies every action outside `regions.allowed` from `entity.yaml`, for **every principal including the platform pipeline**. Only global services are exempt (`NotAction` list from the AWS sample, minus `config:*`). `kms:*` stays exempt only for calls AWS services make on our behalf: direct KMS calls outside the approved regions are denied, because `kms:Encrypt` sends plaintext to the key's region. | `modules/guardrails` |
| Perimeter, inbound (preventive) | Root RCP: our resources accept requests only from principals in this org (`aws:PrincipalOrgID`), or from AWS services acting for this org (`aws:SourceOrgID`), and only over TLS. It doesn't apply to `AssumeRoleWithWebIdentity` / `AssumeRoleWithSAML`, so GitHub OIDC and Identity Center keep working; a second RCP denies federation into `app-*` roles. | `modules/guardrails` |
| Perimeter, outbound | **Not enforced in v1.** Nothing yet stops an in-org principal from writing to a bucket *outside* the org (an `aws:ResourceOrgID` SCP plus VPC endpoint policies). It needs exceptions for AWS-owned resources (package repositories, service buckets), which can only be proven in a live account, so it is a production-readiness gate. It comes together with the networking baseline (ADR-0009). | — |
| Perimeter (detective) | IAM Access Analyzer with the **organization as zone of trust**. Any resource shared outside the entity is a finding, and alerts SEV2. | `modules/security-services` |
| Exfiltration paths | EC2 declarative policy blocks public AMI and snapshot sharing and enforces IMDSv2. Account-level S3 Block Public Access is on, and the SCP protects it. Read-only principals can't read data at all (`readers-no-data` SCP). | `modules/guardrails`, `modules/account-baseline` |
| AI services | Organizations AI-services opt-out policy, so AWS AI services don't keep content to improve the service | `modules/guardrails` |
| Encryption | Customer-managed KMS keys for logs and backups; key policies scoped to the org | `modules/audit-trail`, `modules/backup` |

Changing the approved regions is a PR to `entity.yaml`. Compliance is the only code owner of entity
files and of `approved-regions.yaml`, so its approval is required. A CODEOWNERS line with several
teams would accept an approval from any one of them, so material paths list Compliance alone.

## Consequences

- **What the residency SCP does and doesn't guarantee.** `aws:RequestedRegion` is the region of the
  *endpoint* a principal calls. That stops our principals from running anything in, or sending
  anything to, an unapproved region's endpoints. By itself it doesn't stop every feature that moves
  data across regions from an approved endpoint, for example replication to a bucket owned outside
  the org. Those paths are covered by:
  - the outbound perimeter (gate above);
  - Config rules on replication settings (with the data-store modules);
  - the data-store modules shipping with replication off.

  Until then, the honest statement to a supervisor is "residency is enforced at the API endpoint for
  every principal, and cross-region features are restricted by configuration", not "impossible".
- **Global services** (IAM, Organizations, Route 53, CloudFront…) handle *metadata* outside the
  region. That's acceptable for configuration, but customer data must not flow through them. The
  public API uses regional endpoints. If CloudFront is used, it serves only static assets and must
  not cache personal data. The DPO should confirm this (open question).
- Events from global services (Organizations, IAM) are delivered to EventBridge in `us-east-1`, and
  sign-ins in the region where they happen. The management account therefore forwards those event
  types to the entity's alert bus, from `us-east-1` and, for sign-ins, from every default region.
  The events contain metadata, never customer data. The region SCP doesn't apply to the management
  account, so this doesn't weaken residency for workloads.
- **Cross-entity flows are blocked by default at the AWS layer**, including group reporting: separate
  organizations, the inbound perimeter, and Access Analyzer. Outbound writes to another entity's
  resources are blocked by *their* inbound RCP. Anything legitimate (aggregated or anonymised exports)
  needs its own ADR and an explicit, reviewed perimeter exception.
- **The bank partner** connects to an endpoint inside the entity (SFTP, later increment), so its
  principals never need direct access to our buckets.
- RCPs cover many services, but not all. The coverage was verified against current AWS docs
  (2026-11-20), and Access Analyzer covers the rest as a detective control.
