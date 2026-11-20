# Architecture

## The fleet: one organization per regulated entity

```mermaid
flowchart LR
  subgraph shared["Shared group services (metadata only, recorded in each register of information)"]
    GH["GitHub<br/>entity-factory repo + product repos"]
    IDP["Corporate IdP<br/>SAML + SCIM"]
    PD["PagerDuty (EU)<br/>one Platform rotation"]
  end
  subgraph canary["Org: canary (ring 0, synthetic)"]
    C1[accounts...]
  end
  subgraph de["Org: de (entity #1)"]
    D1[accounts...]
  end
  subgraph nl["Org: nl (entity #2)"]
    N1[accounts...]
  end
  GH -- "OIDC, per entity and environment" --> canary & de & nl
  IDP -- "SAML/SCIM, per-entity groups" --> canary & de & nl
  canary & de & nl -- "alert metadata (ids, ARNs, time)" --> PD
```

No AWS-level path connects two entities: no shared organization, no cross-entity roles or networks.
The only things they share are the tools above, and those never receive customer data.

## Inside one entity

```mermaid
flowchart TB
  subgraph mgmt["Management account (payer)"]
    ORG["Organization + OUs<br/>SCPs, RCP, declarative/backup/tag/AI policies"]
    IC["IAM Identity Center<br/>permission sets, JIT admin"]
    TRAIL["Org CloudTrail"]
    BG["break-glass users (MFA)"]
    STATE["tfstate bucket + platform-plan / platform-apply (OIDC)"]
  end
  subgraph sec["Security OU"]
    SECA["security<br/>GuardDuty / Security Hub / Config aggregator / Access Analyzer (delegated admin)<br/>entity alert bus → SNS sev1/2/3"]
    LOG["log-archive<br/>WORM bucket (Object Lock COMPLIANCE) + Athena evidence queries"]
    BAK["backup<br/>central vault (Vault Lock) + weekly restore tests + reports"]
  end
  subgraph wl["Workloads OU"]
    STG["NonProd: staging<br/>deploy roles, local vault"]
    PRD["Prod: prod<br/>deploy roles, local vault, no human writes"]
  end
  TRAIL -- "all accounts, all regions" --> LOG
  STG & PRD & SECA & LOG & BAK -- "Config snapshots" --> LOG
  STG & PRD & LOG & BAK & mgmt -- "catalog events (EventBridge forwarding)" --> SECA
  STG & PRD -- "backup copies (org backup policy)" --> BAK
  SECA -- "SEV1" --> PDX["PagerDuty"]
  SECA -- "every severity" --> MAIL["Team mailbox"]
```

## Change path

```mermaid
sequenceDiagram
  participant Dev as Engineer
  participant GH as GitHub (PR)
  participant CI as Actions
  participant Plan as platform-plan (mgmt)
  participant Apply as platform-apply (mgmt)
  participant Mem as platform-readonly / platform-org-admin (members)
  Dev->>GH: PR (entity.yaml or blueprint)
  GH->>CI: validate (offline) + plan per affected entity
  CI->>Plan: OIDC (repo:...:pull_request), state read-only, lock files only
  Plan->>Mem: assume platform-readonly (StackSet-created, no data access)
  CI-->>GH: plan summary comment
  Dev->>GH: review + merge (code owners; Allow-Destroy trailer if a destroy is intended)
  GH->>CI: apply: entities changed since their last successful apply (canary only for shared changes)
  CI->>Apply: OIDC (environment <entity>-apply, required reviewers)
  Apply->>Mem: assume platform-org-admin (only platform-apply and break-glass may, role-trust RCP)
  CI->>CI: plan to JSON, refuse unapproved destroys (plan_guard.py), then apply
  Note over CI: nightly drift plan opens an issue on any difference
```

## Where the decisions are

- **Why one org per entity:** [ADR-0001](adr/0001-one-aws-organization-per-entity.md).
- **Why this toolchain:** [ADR-0002](adr/0002-toolchain-terraform-terragrunt-github-actions.md).
- **Evidence and logging:** [ADR-0003](adr/0003-tamper-proof-audit-trail.md).
- **Access:** [ADR-0004](adr/0004-access-model.md).
- **Residency:** [ADR-0005](adr/0005-data-perimeter-and-residency.md).
- **Recovery:** [ADR-0006](adr/0006-recovery-evidence.md).
- **On-call:** [ADR-0007](adr/0007-on-call-model.md).
- **Rollout:** [ADR-0008](adr/0008-blueprint-versioning-and-canary-entity.md).
- **Networking:** [ADR-0009](adr/0009-networking-designed-not-built.md).
