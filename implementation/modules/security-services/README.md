# Module: security-services

Runs in the **security account**, which is the delegated administrator set up by
`modules/organization`. Detection is on for every account from day 0 (DORA Art. 10).

| Service | Configuration |
|---|---|
| GuardDuty | Detector in **every approved region**. Designating the delegated admin (`modules/organization`) makes AWS create these detectors, so the module **imports** them (`<detector-id>@<region>`) instead of calling CreateDetector, which would fail. `auto_enable_organization_members = ALL`. Protection plans: S3 data events, EKS audit logs, EBS malware protection, RDS login events, Lambda network logs, Runtime Monitoring (agent management for EKS, ECS Fargate, EC2). |
| Security Hub (CSPM) | **Central configuration** from the home region: one policy (AWS FSBP + CIS 3.0) associated with the root, so every account, current and future, gets it. Findings from other approved regions are aggregated in the home region (`NO_REGIONS` for single-region entities). |
| AWS Config | Organization aggregator over the approved regions. The recorders are per account, in `modules/account-baseline`. |
| IAM Access Analyzer | Organization analyzer (**zone of trust = the entity**) in each approved region. Any sharing outside the entity is a finding, alerted as SEV2. Also an unused-access analyzer (90 days) as input to the quarterly access review. |

Regions denied by the residency SCP get no detectors: no workload can run there. The org trail
(multi-region) still records any attempt.

Disabling a Security Hub control goes through `securityhub_disabled_controls`, with a justification
in the PR.

Tests (5 runs):

- detectors and auto-enable per region;
- protection plans;
- central configuration with both standards, associated with the root;
- aggregator linking for multi- and single-region entities;
- Config aggregator regions;
- org zone of trust and unused access;
- home region inside the allowed regions.

Next (later increments):

- Amazon Inspector once there are workloads;
- Macie for PII discovery in S3;
- evaluate the newer Organizations `GUARDDUTY_POLICY` / `SECURITYHUB_POLICY` policy types (the
  provider exposes them as of v6.73), which could replace parts of this module.
