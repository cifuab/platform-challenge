"""Refuse to apply a plan that destroys something nobody explicitly allowed (ADR-0008).

The apply job writes one JSON plan per unit (terragrunt --json-out-dir). Any delete or replace fails
the job unless the merged commit (or the rollout dispatch) carries a trailer for it, which reviewers
see before they approve:

    Allow-Destroy: <unit>:<resource address>[, <unit>:<resource address>...]

This catches what review of the PR plan can't: a resource planted in state outside the pipeline that
the next apply would quietly destroy, a wiring change that replaces something it shouldn't, and the
silent removal of SEV1 paging. It fails closed: no plans found means nothing is applied.

Usage:
  python implementation/scripts/plan_guard.py --plans <dir> [--allow-file <file with trailers>]
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

TRAILER = re.compile(r"^Allow-Destroy:\s*(?P<targets>.+)$", re.IGNORECASE | re.MULTILINE)


def destroyed_addresses(plan: dict) -> list[str]:
    """Addresses that the plan deletes, including replacements (delete + create in either order)."""
    found = []
    for change in plan.get("resource_changes", []):
        actions = change.get("change", {}).get("actions", [])
        if "delete" in actions:
            found.append(change["address"])
    return found


def allowed_targets(text: str) -> set[str]:
    targets: set[str] = set()
    for match in TRAILER.finditer(text):
        targets |= {item.strip() for item in re.split(r"[,\s]+", match.group("targets")) if item.strip()}
    return targets


def violations(plans_dir: Path, allowed: set[str]) -> tuple[list[str], int]:
    """Returns (unapproved '<unit>:<address>' destroys, number of plans read)."""
    unapproved = []
    plans = sorted(plans_dir.rglob("*.json"))
    for path in plans:
        unit = path.parent.name
        plan = json.loads(path.read_text(encoding="utf-8"))
        unapproved += [f"{unit}:{address}" for address in destroyed_addresses(plan) if f"{unit}:{address}" not in allowed]
    return unapproved, len(plans)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--plans", type=Path, required=True, help="directory written by terragrunt --json-out-dir")
    parser.add_argument("--allow-file", type=Path, help="text containing Allow-Destroy trailers (commit message)")
    args = parser.parse_args(argv)

    allowed = allowed_targets(args.allow_file.read_text(encoding="utf-8")) if args.allow_file and args.allow_file.is_file() else set()
    unapproved, count = violations(args.plans, allowed) if args.plans.is_dir() else ([], 0)

    if count == 0:
        print(f"plan_guard: no JSON plans under {args.plans}; refusing to apply what wasn't checked.")
        return 1
    if unapproved:
        print("plan_guard: the plan destroys resources that nobody approved:")
        for target in unapproved:
            print(f"  - {target}")
        print("If this is intended, add to the merge commit (or the rollout input):")
        print(f"  Allow-Destroy: {', '.join(unapproved)}")
        return 1
    print(f"plan_guard: {count} unit plans checked, no unapproved destroys.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
