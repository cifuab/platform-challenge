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

## Phase 1: verification before writing guardrails

- **[wrong] Policy limits written from memory into the agent instructions.** The first `AGENTS.md`
  said SCPs and RCPs are both limited to "5,120 characters and 5 per target". Before writing the
  guardrails module, the AI scraped the
  [Organizations quotas page](https://docs.aws.amazon.com/organizations/latest/userguide/orgs_reference_limits.html).
  Today **SCPs allow 10,240 characters and 10 per target**. RCPs are still 5,120 characters and 5 per
  target, with `RCPFullAWSAccess` counting. Declarative, backup and tag policies allow 10,000; AI
  opt-out allows 2,500.
  - *How it was noticed:* rule 4 ("verify, don't remember") applied to the AI's own instructions
    file.
  - *Change:* fixed `AGENTS.md` and `.github/copilot-instructions.md`. The guardrails tests assert the
    per-type limits, so a wrong number fails CI instead of living in a markdown file.
  - *Lesson:* agent instruction files rot like code, and the facts in them need tests too.
- **[verify] DORA article numbers.** EUR-Lex returns an empty 202 (bot protection) to scripted
  requests. Article titles and text were checked on a mirror of the final text of Regulation (EU)
  2022/2554. Art. 9(4)(c)–(e) covers access, authentication and keys, and change management.
  Art. 12(2)–(3) covers periodic restore testing and segregated restore systems. Art. 17–19 cover
  incidents.
  - The RTS (EU) 2024/1774 article numbers *could not* be verified offline. The controls matrix
    therefore maps controls at DORA-article level and marks the RTS mapping "to confirm with
    Compliance" instead of guessing numbers.
- **[verify] SCP building blocks.** The region-deny `NotAction` list and the "deny root except" pattern
  come from the official
  [aws-samples/service-control-policy-examples](https://github.com/aws-samples/service-control-policy-examples)
  repo. The `aws:AssumedRoot` condition key exists (IAM global condition keys page), so centralized
  root sessions can be told apart from root credentials. The EC2 declarative policy and backup
  policy syntax come from the current Organizations docs.
- **[decision] Checkov gets its own venv.** `pip` could not resolve `checkov==3.4.6` (which pins
  `packaging<24`) together with `pytest==9.2.0`. The AI proposed isolating Checkov in
  `.venv-checkov` instead of downgrading pytest; I agreed.
- **[wrong] Checksum parsing in the bootstrap script.** The first version of
  `bootstrap-tools.ps1` treated GitHub's `SHA256SUMS` response as text, but it's served as
  `application/octet-stream` (`byte[]`). The script found no expected hash and refused the binary.
  It failed closed, which is correct. The AI inspected the response type and fixed the decoding.

## Phase 2: entity contract

- **[wrong] Two negative tests that tested the wrong thing.** The AI re-read its first draft of
  `test_entities.py` before running it and found two tests that couldn't fail for the reason in
  their name:
  - The "account email longer than 64 characters" case lengthened the mailbox local part. The
    schema's pattern rejects that first, so the length rule was never reached.
  - The "duplicate account emails" case changed the id but kept a different email domain, so no
    email could collide.

  *Change:* lengthen the domain instead, and give both entities the same domain. Each negative test
  now asserts the specific error message, so a test can't pass because a *different* guard fired.

## Phase 3: Terraform modules

- **[wrong] Mock overrides at plan time.** The first `organization` tests assumed that
  `override_resource` values are visible during `command = plan`. Terraform refused: *"Condition
  expression could not be evaluated… set `override_during = plan`"*. The error message named the
  fix. All overrides and mock defaults now set `override_during = plan`. Plan-only is required here
  because `prevent_destroy` on the org and accounts would block the teardown of an apply-based test.
- **[verify] Mock providers still validate arguments.** With realistic-looking but wrong OU ids in
  the overrides (`ou-ab12-prod`), the AWS provider rejected `parent_id` against the real format
  (`ou-xxxx-xxxxxxxx`). It's a pleasant surprise: the mocked tests also check argument shapes, so
  test data has to be realistic.
- **[decision] One provider install for all modules.** On Windows the plugin cache copies the
  787 MB AWS provider into every module's `.terraform`, because there are no symlinks. That's about
  7 GB for this repo. The validate script shares one `TF_DATA_DIR` across modules: one install, same
  results (verified by deleting the module `.terraform` and re-running the tests).
- **[wrong → caught in design] SNS in the RCP identity perimeter.** The first perimeter design put
  `sns:*` next to S3/SQS/KMS. Before writing the code, the AI walked through how alerts get delivered.
  Confirming a PagerDuty or email subscription is an *anonymous* `ConfirmSubscription` call, which an
  identity perimeter denies. Subscriptions would never confirm, and paging would fail silently.
  - *Change:* SNS gets TLS enforcement in the RCP plus org-scoped topic policies. A test asserts that
    `sns:*`, `sts:AssumeRoleWithWebIdentity` and `sts:AssumeRoleWithSAML` stay out of the identity
    perimeter.
- **[wrong] HCL typing.** The first `guardrails` draft used `for_each` over a map of
  differently-shaped policy documents, and a conditional between two object types with different
  attributes. Both are classic Terraform type errors. They were fixed before the first `validate`
  (`for_each` over keys, and a filtered `for` expression instead of the conditional).
- **[review] Mutation testing of the guardrail tests.** Green tests prove little if they can't fail.
  The AI injected three realistic regressions into `guardrails/main.tf`:
  1. exempting the pipeline from residency;
  2. putting `sts:AssumeRoleWithWebIdentity` in the RCP;
  3. exempting `s3:*` from residency.

  It ran the suite after each one: `Failure! 11 passed, 1 failed` every time, each caught by the test
  written for it. The file was reverted with `git checkout`.
- **[wrong] "One manual step per entity" overclaimed automation.** `INITIATIVES.md` and ADR-0001
  promised that signing up the management account would be the only manual step. Before writing the
  identity module, the AI checked the
  [IAM Identity Center `CreateInstance` API](https://docs.aws.amazon.com/singlesignon/latest/APIReference/API_CreateInstance.html).
  The API *rejects* requests made in an organization management account. The organization instance
  must be enabled in the console, and connecting the IdP (SAML + SCIM) is console work too.
  - *Change:* the claim is now "one documented setup ceremony of about 2 hours (sign-up, root MFA,
    Identity Center, IdP), then only PRs". The runbook lists each step.
  - *Lesson:* a headline metric was the most dangerous place for an unchecked AWS assumption. It's
    what the panel would have challenged first.
- **[wrong → caught in design] Alert patterns that would never fire, or fire on every deploy.**
  While writing the alert catalog, the AI found three problems in its own first patterns:
  1. **`anything-but` on `sessionIssuer.userName` doesn't match events where the field is absent**
     (root, IAM users), so tampering by root would have slipped through. *Fix:* `$or` with an
     explicit `userIdentity.type: [Root, IAMUser]` branch.
  2. **The management account forwards the "all accounts" alerts too**, and there the pipeline runs
     as `platform-apply`, not `platform-org-admin`. Every pipeline change to the org trail would have
     paged SEV1. *Fix:* both pipeline roles are excluded.
  3. **A real-time alert on JIT sessions** relied on STS role-assumption events, which may arrive as
     read-only CloudTrail events, and EventBridge doesn't deliver read-only management events.
     *Fix:* alert on the SCIM group-membership *write* that grants JIT. Session-level review uses the
     `30-privileged-sessions` query.

  The catalog header also says that each pattern is exercised in the canary before relying on it.
- **[wrong] HCL typing, again.** `map(object({ event_pattern = any }))` can't hold patterns of
  different shapes, because Terraform unifies map element types. *Fix:* Terragrunt passes each
  pattern JSON-encoded, the module validates it with `jsondecode`, and the tests encode the real
  catalog the same way.

## Phase 4: composition, CI and operations

- **[verify] Terragrunt explicit stacks, by experiment rather than by reading.**
  - A nested stack (`entities/<id>` → `catalog/stacks/entity` → 13 units) resolves the catalog
    through `find_in_parent_folders`.
  - A module with `configuration_aliases` works as a root module once Terragrunt generates the
    aliased provider. This was tried on a scratch copy first.
- **[review] Proving the wiring check can fail.** `terragrunt hcl validate --inputs --strict` exited
  0 silently, and "silent" could have meant "checked nothing". The AI added a bogus input to one
  unit: the check failed (*"inputs that are not defined in the module"*). The revert passed again.
- **[decision] Checkov findings were triaged one by one**, not skipped wholesale:
  - **2 fixed:** break-glass password expiry aligned with the quarterly test; a lifecycle with
    multipart abort on the evidence bucket.
  - **28 suppressions**, each inline, next to the resource, with its reason. For example: a
    permissions boundary must `Allow *`; cross-region replication conflicts with residency.
- **[wrong] My own process: parallel tool calls raced each other.** Three times a command ran before
  the file it needed existed: two module READMEs missed their commit, and actionlint once reported
  "no YAML file". *Fix:* dependent steps now go in separate calls, and `git status` is checked after
  every commit.
- **[wrong] A convention test scanned generated code.** `test_iac_conventions.py` globbed `**/*.tf`
  and picked up the module copies that `hcl validate --inputs` downloads into `.terragrunt-cache`
  (about 600 extra tests, 3 false failures). *Fix:* skip every hidden directory. The full
  validation run caught it on its first run.

## Phase 5: independent review, and the fixes

- **[review] Three reviewers with fresh context**, each with a persona that had something at stake and
  a bounded output (prompts in [prompts/](prompts/)):
  - security, as an attacker: 9 findings, 4 high;
  - wiring, on first-apply order, CI and AWS runtime behaviour: 11 findings, 1 critical;
  - critique, as a supervisor, a product lead and the platform lead: 15 findings.

  The security and wiring reviews overlapped on 2 findings, leaving 18 unique code findings. Every
  finding the code depends on was checked against AWS or GitHub docs before it was fixed. The
  critique's points went into the documents and the production-readiness gates.
- **[wrong] What the earlier work got wrong, found only by the reviews.** All offline checks were
  green, so none of these showed up:
  - **The deploy pipeline could never have run.** `bootstrap-tools.sh` always ran `tflint --init`,
    but only the validate workflow installs tflint, so plan, apply and drift all failed at "Install
    tools".
  - **PRs could poison state.** `platform-plan` runs unreviewed PR code and could write every
    `.tfstate`. A planted resource would have been destroyed by the next auto-approved apply.
  - **"Read-only" read data.** `ReadOnlyAccess` (v192) grants `dynamodb:PartiQLSelect`, stream,
    Kinesis, CloudWatch Logs and Cognito reads that the deny lists didn't cover.
  - **The role name was treated as the control.** `platform-org-admin` trusts the whole management
    account, so a JIT session could become "the pipeline". The key protection was keyed on an alias
    that nobody protected.
  - **Four first-apply blockers:**
    - the organization already exists (Identity Center creates it);
    - GuardDuty detectors already exist (the delegated admin creates them);
    - the CloudTrail key policy lacked a context-free DescribeKey and Decrypt for the Bucket Key;
    - the Backup reports bucket policy named a service-linked role that didn't exist yet.
  - **Silent operations:**
    - SEV2/SEV3 topics had no subscribers;
    - drift planned to destroy PagerDuty paging every night, because only the apply job knew the flag;
    - a pending apply was cancelled by the next push and never retried;
    - the JIT alert matched API names that SCIM doesn't use.
- **[verify] Checked before fixing, because a reviewer can be wrong too:**
  - GitHub's concurrency docs: `queue: max` is real (single is the default and cancels pending
    runs). actionlint 1.7.12, the newest on PyPI, rejects the key, so it gets one scoped ignore,
    documented.
  - CloudTrail user guide: DescribeKey only with `aws:SourceArn`; `kms:Decrypt` needed with an S3
    Bucket Key.
  - AWS provider v6 guide: imports in another region use `<id>@<region>`.
  - CloudTrail API: trails accept `userIdentity.arn` on data-event selectors. That enabled logging
    human access to S3 objects and DynamoDB items cheaply.
  - The provider schema: there is no resource for StackSets trusted access, so it is a ceremony
    step.
- **[wrong] My own wording, caught while fixing the docs.** I had written that "CODEOWNERS requires
  approval from Platform and Compliance". GitHub accepts an approval from *any one* owner on a line.
  *Fix:* Compliance is now the only owner of the material settings files, and INITIATIVES.md says
  exactly what the tooling enforces and what is process.
- **[wrong] Bugs the AI introduced during the fixes, caught by tests or by re-reading:**
  - `needs_apply("nl", [shared change])` returned True, because the helper adds the canary to any
    shared change. A new test caught it before commit.
  - The first JIT deny statement had `NotResource = ["*"]`, which matches nothing. Caught on
    re-reading.
  - The new `stacksets-exec-*` exception would have let a JIT admin create a role with that name and
    inherit it. *Fix:* the namespace is protected too; AWS creates it through a service-linked role,
    which SCPs don't affect.
  - The mutation harness reported "not caught" for a mutation that Terraform rejected as invalid
    configuration (`condition = true`). *Lesson:* a mutation run with no test results is an error,
    not a pass. The realistic mutation (deleting the precondition) was caught.
  - A runbook said "rotate with a local Terragrunt run using the apply role", which that role's
    trust makes impossible. *Fix:* rotation is a reviewed PR (`alerting.pagerduty_rotation`, through
    `replace_triggered_by`) with an `Allow-Destroy` trailer.
- **[verify] Not verifiable, so marked "to confirm".** The DORA major-incident reporting timetable
  (Delegated Regulation (EU) 2025/301). EUR-Lex returned empty pages to every tool, and the ESA page
  returned 429. It is written down as "my understanding, to be confirmed with Compliance", not as a
  fact.
- **[decision] Code where offline tests can prove intent; gates where only a live account or another
  team can.**
  - Fixed in code: all 18 unique findings, in six commits, each new assertion mutation-checked.
  - Turned into production-readiness gates:
    - the outbound resource perimeter (needs exceptions for AWS-owned resources, provable only
      live);
    - application access logs;
    - immutable findings, approvals and incident records;
    - the alert heartbeat;
    - restoring RDS and a business workflow;
    - backup coverage.
- **[decision] Lessons became standing checks, not just fixes.**
  - A new `pipeline-runtime-reviewer` sub-agent (CI jobs step by step, a new entity's first apply,
    AWS-side behaviour) now runs in every `/red-team`.
  - The security reviewer carries this review's lessons as a checklist: role names aren't controls;
    alias-based protection needs the alias protected; `ReadOnlyAccess` reads data; the management
    account is outside SCPs; blinding is tampering; PR jobs run unreviewed code.
  - AI_WORKFLOW.md claimed this reviewer existed before it did. It was caught while checking the note
    against the repo, and fixed by adding the agent rather than softening the claim.
