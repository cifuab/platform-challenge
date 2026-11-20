"""Entity Factory helper: validate entity definitions and scaffold new entities.

The JSON Schema covers the shape of a single entity.yaml. This module adds the checks a schema
can't express: Compliance-approved regions, account email limits, and fleet-wide invariants
(unique ids and emails, non-overlapping supernets, exactly one canary).

Usage:
  python implementation/scripts/entity_factory.py validate
  python implementation/scripts/entity_factory.py new --id pt --country PT \
      --legal-name "Example Payments Portugal, S.A." --home-region eu-south-2 \
      --regulator "Banco de Portugal" --management-account-id 400000000000 \
      --email-domain pt.example.com --supernet 10.24.0.0/14
"""

from __future__ import annotations

import argparse
import copy
import ipaddress
import json
import sys
from pathlib import Path

import yaml
from jsonschema import Draft202012Validator

IMPL_DIR = Path(__file__).resolve().parents[1]
ENTITIES_DIR = IMPL_DIR / "entities"
SCHEMA_PATH = ENTITIES_DIR / "entity.schema.json"
APPROVED_REGIONS_PATH = ENTITIES_DIR / "approved-regions.yaml"
BLUEPRINT_PATH = IMPL_DIR / "catalog" / "blueprint.yaml"

# AWS Organizations CreateAccount: the email must be 6-64 characters.
MAX_ACCOUNT_EMAIL_LENGTH = 64
# ADR-0008: at most two blueprint versions in the fleet at any time.
MAX_BLUEPRINT_VERSIONS = 2

STACK_FILE = """\
# The entity's only other file is entity.yaml. The blueprint lives in catalog/stacks/entity.
# Production pins the blueprint by git tag (ADR-0008):
#   source = "git::https://github.com/<org>/<platform_repo>.git//implementation/catalog/stacks/entity?ref=<blueprint_version>"
stack "entity" {
  source = find_in_parent_folders("catalog/stacks/entity")
  path   = "entity"
}
"""


def load_yaml(path: Path):
    with path.open(encoding="utf-8") as handle:
        return yaml.safe_load(handle)


def load_schema() -> dict:
    return json.loads(SCHEMA_PATH.read_text(encoding="utf-8"))


def load_approved_regions() -> set[str]:
    return set(load_yaml(APPROVED_REGIONS_PATH)["approved_regions"])


def load_blueprint() -> dict:
    return load_yaml(BLUEPRINT_PATH)


def entity_paths(entities_dir: Path = ENTITIES_DIR) -> list[Path]:
    return sorted(
        path
        for path in entities_dir.glob("*/entity.yaml")
        if not path.parent.name.startswith(("_", "."))
    )


def load_entities(entities_dir: Path = ENTITIES_DIR) -> dict[str, dict]:
    return {path.parent.name: load_yaml(path) for path in entity_paths(entities_dir)}


def account_emails(entity: dict, blueprint: dict) -> dict[str, str]:
    contacts = entity["contacts"]
    return {
        name: f'{contacts["root_email_local_part"]}+{entity["id"]}-{name}@{contacts["email_domain"]}'
        for name in blueprint["accounts"]
    }


def schema_errors(entity: dict, schema: dict) -> list[str]:
    validator = Draft202012Validator(schema)
    errors = sorted(validator.iter_errors(entity), key=lambda e: [str(p) for p in e.absolute_path])
    return [f'{"/".join(str(p) for p in e.absolute_path) or "<root>"}: {e.message}' for e in errors]


def entity_errors(entity: dict, approved_regions: set[str], blueprint: dict) -> list[str]:
    """Checks for a single entity that JSON Schema cannot express."""
    errors: list[str] = []
    regions = entity["regions"]
    allowed = regions["allowed"]

    not_approved = sorted(set(allowed) - approved_regions)
    if not_approved:
        errors.append(f"regions.allowed has regions not approved by Compliance: {not_approved}")
    if regions["home"] not in allowed:
        errors.append("regions.home must be one of regions.allowed")
    dr = regions.get("dr")
    if dr is not None and (dr not in allowed or dr == regions["home"]):
        errors.append("regions.dr must be in regions.allowed and differ from regions.home")

    for tier, retention in entity["compliance"]["backup"].items():
        if retention["central_days"] < retention["local_days"]:
            errors.append(
                f"compliance.backup.{tier}: central_days must be >= local_days "
                "(the central copy is the last line of defence)"
            )

    for account, email in account_emails(entity, blueprint).items():
        if len(email) > MAX_ACCOUNT_EMAIL_LENGTH:
            errors.append(
                f"account '{account}' email '{email}' is longer than "
                f"{MAX_ACCOUNT_EMAIL_LENGTH} characters (AWS Organizations limit)"
            )

    try:
        ipaddress.ip_network(entity["network"]["supernet"], strict=True)
    except ValueError as exc:
        errors.append(f"network.supernet is not a valid network address: {exc}")

    return errors


def fleet_errors(entities: dict[str, dict], blueprint: dict) -> list[str]:
    """Invariants across all entities."""
    errors: list[str] = []

    for dirname, entity in entities.items():
        if entity.get("id") != dirname:
            errors.append(f"entities/{dirname}: id '{entity.get('id')}' must match the directory name")

    canaries = sorted(e["id"] for e in entities.values() if e["stage"] == "canary")
    if len(canaries) != 1:
        errors.append(f"exactly one canary entity is required (ADR-0008), found {canaries}")

    payers: dict[str, str] = {}
    for entity in entities.values():
        account_id = entity["management_account_id"]
        if account_id in payers:
            errors.append(f"management_account_id {account_id} is used by {payers[account_id]} and {entity['id']}")
        payers[account_id] = entity["id"]

    owners: dict[str, str] = {}
    for entity in entities.values():
        for account, email in account_emails(entity, blueprint).items():
            if email in owners:
                errors.append(f"account email {email} is used by {owners[email]} and {entity['id']}/{account}")
            owners[email] = f"{entity['id']}/{account}"

    networks = []
    for entity in entities.values():
        try:
            networks.append((entity["id"], ipaddress.ip_network(entity["network"]["supernet"], strict=True)))
        except ValueError:
            continue  # reported by entity_errors
    for index, (id_a, net_a) in enumerate(networks):
        for id_b, net_b in networks[index + 1 :]:
            if net_a.overlaps(net_b):
                errors.append(f"network.supernet of {id_a} ({net_a}) overlaps {id_b} ({net_b})")

    versions = sorted({e["blueprint_version"] for e in entities.values()})
    if len(versions) > MAX_BLUEPRINT_VERSIONS:
        errors.append(
            f"{len(versions)} blueprint versions in the fleet {versions}; "
            f"ADR-0008 allows at most {MAX_BLUEPRINT_VERSIONS}"
        )

    return errors


def validate_fleet(entities: dict[str, dict]) -> list[str]:
    schema = load_schema()
    approved = load_approved_regions()
    blueprint = load_blueprint()
    errors: list[str] = []
    for dirname, entity in entities.items():
        problems = schema_errors(entity, schema)
        if not problems:
            problems = entity_errors(entity, approved, blueprint)
        errors.extend(f"{dirname}: {problem}" for problem in problems)
    if not errors:
        errors.extend(fleet_errors(entities, blueprint))
    return errors


def build_entity(args: argparse.Namespace) -> dict:
    allowed = [r.strip() for r in (args.allowed or args.home_region).split(",") if r.strip()]
    return {
        "schema_version": 1,
        "id": args.id,
        "legal_name": args.legal_name,
        "country": args.country,
        "stage": "production",
        "blueprint_version": args.blueprint_version,
        "partition": "aws",
        "management_account_id": args.management_account_id,
        "regions": {"home": args.home_region, "allowed": allowed, "dr": args.dr},
        "compliance": {
            "regulator": args.regulator,
            "log_retention_years": args.log_retention_years,
            "object_lock_mode": "COMPLIANCE",
            "backup": {
                "critical": {"local_days": 35, "central_days": 90},
                "standard": {"local_days": 14, "central_days": 35},
            },
        },
        "contacts": {
            "root_email_local_part": "aws-root",
            "email_domain": args.email_domain,
            "security_email": f"security@{args.email_domain}",
        },
        "github": {
            "org": args.github_org,
            "platform_repo": "entity-factory",
            "product_repos": [r.strip() for r in args.product_repos.split(",") if r.strip()],
        },
        "network": {"supernet": args.supernet},
        "alerting": {"pagerduty": True, "email": f"platform-alerts@{args.email_domain}"},
    }


def cmd_validate(args: argparse.Namespace) -> int:
    entities = load_entities(args.entities_dir)
    errors = validate_fleet(entities)
    for error in errors:
        print(f"ERROR {error}", file=sys.stderr)
    if errors:
        return 1
    print(f"OK {len(entities)} entities valid: {', '.join(sorted(entities))}")
    return 0


def cmd_new(args: argparse.Namespace) -> int:
    target = args.entities_dir / args.id
    if target.exists():
        print(f"ERROR entities/{args.id} already exists", file=sys.stderr)
        return 1

    entity = build_entity(args)
    fleet = copy.deepcopy(load_entities(args.entities_dir))
    fleet[args.id] = entity
    errors = validate_fleet(fleet)
    if errors:
        for error in errors:
            print(f"ERROR {error}", file=sys.stderr)
        return 1

    header = (
        f"# Entity '{args.id}', scaffolded by scripts/entity_factory.py. Review every value with\n"
        "# Compliance before merging: regions and log retention are one-way doors (ADR-0003, ADR-0005).\n"
    )
    body = yaml.safe_dump(entity, sort_keys=False, default_flow_style=False)
    if args.dry_run:
        print(header + body)
        return 0

    target.mkdir(parents=True)
    (target / "entity.yaml").write_text(header + body, encoding="utf-8", newline="\n")
    (target / "terragrunt.stack.hcl").write_text(STACK_FILE, encoding="utf-8", newline="\n")
    print(f"Created entities/{args.id}/entity.yaml and terragrunt.stack.hcl")
    print("Next: open a PR. CI validates and plans; apply needs the management-account bootstrap first")
    print("(docs/runbooks/new-entity.md).")
    return 0


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--entities-dir", type=Path, default=ENTITIES_DIR, help=argparse.SUPPRESS)
    sub = parser.add_subparsers(dest="command", required=True)

    sub.add_parser("validate", help="validate every entities/*/entity.yaml and fleet invariants")

    new = sub.add_parser("new", help="scaffold a new production entity")
    new.add_argument("--id", required=True)
    new.add_argument("--country", required=True)
    new.add_argument("--legal-name", required=True)
    new.add_argument("--home-region", required=True)
    new.add_argument("--allowed", help="comma-separated approved regions (default: home region)")
    new.add_argument("--dr", default=None, help="optional DR region (must be in --allowed)")
    new.add_argument("--regulator", required=True)
    new.add_argument("--management-account-id", required=True, help="from the setup ceremony (runbooks/new-entity.md)")
    new.add_argument("--email-domain", required=True)
    new.add_argument("--supernet", required=True)
    new.add_argument("--log-retention-years", type=int, default=7)
    new.add_argument("--blueprint-version", default="v1.0.0")
    new.add_argument("--github-org", default="example-org")
    new.add_argument("--product-repos", default="payments-api,backoffice,event-workers")
    new.add_argument("--dry-run", action="store_true", help="print the entity instead of writing files")
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    return {"validate": cmd_validate, "new": cmd_new}[args.command](args)


if __name__ == "__main__":
    sys.exit(main())
