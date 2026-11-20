"""Which entities does a change affect? Drives the plan/apply matrices in CI.

Rules (ADR-0008):
  - A change under entities/<id>/ affects that entity.
  - A change to shared blueprint code (modules, catalog, root.hcl, alert catalog, bootstrap) affects
    every entity for *plan*, but only the canary for *apply*: other entities receive it through an
    explicit rollout once the canary has soaked.

Usage:
  python implementation/scripts/affected_entities.py --mode plan  --base <sha>   # prints entities=[...]
  python implementation/scripts/affected_entities.py --mode apply --base <sha>
"""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
from pathlib import Path

IMPL_DIR = Path(__file__).resolve().parents[1]
SHARED_PREFIXES = (
    "implementation/modules/",
    "implementation/catalog/",
    "implementation/alerts/",
    "implementation/bootstrap/",
    "implementation/root.hcl",
    "implementation/entities/entity.schema.json",
    "implementation/entities/approved-regions.yaml",
)
CANARY = "canary"


def affected_entities(changed_files: list[str], all_entities: list[str], mode: str) -> list[str]:
    entities: set[str] = set()
    shared = False
    for path in changed_files:
        path = path.replace("\\", "/")
        if path.startswith(SHARED_PREFIXES):
            shared = True
            continue
        parts = path.split("/")
        if len(parts) >= 3 and parts[0] == "implementation" and parts[1] == "entities" and parts[2] in all_entities:
            entities.add(parts[2])
    if shared:
        entities |= set(all_entities) if mode == "plan" else {CANARY}
    return sorted(entities)


def git_changed_files(base: str) -> list[str]:
    output = subprocess.run(
        ["git", "diff", "--name-only", f"{base}...HEAD"], check=True, capture_output=True, text=True
    ).stdout
    return [line for line in output.splitlines() if line.strip()]


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--mode", choices=["plan", "apply"], required=True)
    parser.add_argument("--base", required=True, help="git ref to diff against")
    args = parser.parse_args(argv)

    all_entities = sorted(p.parent.name for p in (IMPL_DIR / "entities").glob("*/entity.yaml"))
    result = affected_entities(git_changed_files(args.base), all_entities, args.mode)
    print(f"entities={json.dumps(result)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
