# ADR-0009: Networking baseline (designed, deliberately not built in v1)

- **Status:** Proposed
- **Date:** 2026-11-20

## Context

The product needs a public API, an internal back-office, workers, a database, a queue and a bank
file exchange, so networking is definitely needed. It is *not* on the critical path for the
regulatory baseline, though, and it is the part that most depends on product decisions (runtime,
ingress, egress destinations).

## Design

- **IP space.** Every entity reserves a non-overlapping supernet in `entity.yaml`
  (`network.supernet`), which tests check. Overlaps are a one-way door if shared private
  connectivity is ever needed. Amazon VPC IPAM in each entity allocates from that supernet.
- **One VPC per workload account.** No VPC is shared across entities, and there's no Transit Gateway
  between entities.
- **Ingress.**
  - Public API: a regional ALB or API Gateway with WAF.
  - Back-office: internal only, reached through identity-aware access (IdP SSO), never public.
- **Egress.** Centralized per entity, through Network Firewall with a domain allow-list (bank
  partner, payment providers, AWS APIs).
- **VPC endpoints** for AWS services, so traffic stays on the AWS network and endpoint policies
  add a network perimeter (`aws:SourceVpce`).
- **The EC2 declarative policy adds VPC Block Public Access** (`block_ingress` with exclusions
  allowed), so only intended subnets are reachable from the internet.
- **Bank file exchange.** An SFTP endpoint (AWS Transfer Family) per entity, files PGP-encrypted,
  malware-scanned, and stored in an entity bucket with Object Lock.

## Why it isn't built yet

The time box goes to the controls that are hard to retrofit (audit trail, guardrails, identity,
backups). Networking is easy to add in the next increment, once the pilot team has chosen its
runtime and ingress.
