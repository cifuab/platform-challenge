# AI session log

An append-only log of how the work was done with AI: what I asked for, what the AI produced, how I
checked it, and **every time the AI was wrong** and how that was caught. It holds real events only.
[AI_WORKFLOW.md](../AI_WORKFLOW.md) is written from this log.

Tooling: GitHub Copilot agent (Claude model) in VS Code, with web fetch for AWS, Terraform and
Terragrunt docs, sub-agents for independent review, and a structured question form for decisions.

Legend: **[decision]** a human choice · **[verify]** an AI claim checked against a primary source ·
**[wrong]** the AI was wrong or went in a bad direction · **[review]** independent review findings

---

## Phase 0: framing and plan

- **[decision] Scope framing.** I gave the AI the job ad and the challenge page and asked for a plan
  "as rock star and AWS specialist". The AI noted that the job ad says *"collaborators over rock
  stars"*. We kept the deep AWS content and made the framing collaborative: ADRs, explicit
  trade-offs, people signals.
- **[decision] One structured form for the one-way-door choices.** The AI asked instead of
  assuming. It recommended an option and explained it; I chose. The choices:
  - initiative: Entity Factory
  - isolation: **one AWS Organization per regulated entity**
  - toolchain: Terraform + Terragrunt + GitHub Actions OIDC
  - depth: focused; networking designed but not built
- **[wrong] Outdated AWS knowledge: RCP service coverage.** The model's prior was that Resource
  Control Policies only cover S3, STS, KMS, SQS and Secrets Manager, which was true at launch
  (Nov 2024). Checking the
  [AWS Organizations RCP docs](https://docs.aws.amazon.com/organizations/latest/userguide/orgs_manage_policies_rcps.html)
  showed the list now covers dozens of services (CloudWatch Logs, DynamoDB, ECR, SNS, Cognito…).
  - *Change:* the data perimeter design starts from the current list. "Verify AWS facts, don't
    remember them" became ground rule 4 in `AGENTS.md`.
- **[verify] Tool versions checked, not recalled.**
  - Terraform latest is 1.17.2 (local machine: 1.14.8). Constraint: `>= 1.11`, the first version with
    GA S3-native state locking.
  - `hashicorp/aws` latest is 6.73.0. Constraint: `~> 6.0`, for per-resource `region`.
  - Terragrunt latest is 1.2.2. Its CLI and stacks have changed a lot: `run --all`, `hcl validate`,
    explicit stacks with `autoinclude`. All Terragrunt syntax here comes from the current docs at
    docs.terragrunt.com, not from memory.
- **[decision] Commit identity.** The AI noticed that the global git identity on this machine is a
  work identity and asked which one to use for an external job-application repo. I picked a personal
  one, set repo-locally. My first answer was ambiguous ("yes"); the AI asked again instead of guessing.
