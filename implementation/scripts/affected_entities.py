"""Which entities does a change affect? Drives the plan/apply matrices in CI.

Rules (ADR-0008):
  - A change under entities/<id>/ affects that entity.
  - A change to shared blueprint code (modules, catalog, root.hcl, alert catalog, bootstrap) affects
    every entity for *plan*, but only the canary for *apply*: other entities receive it through an
    explicit rollout once the canary has soaked.

Plans compare the pull request with its base. Applies compare main with each entity's *last successful
apply* (the latest successful GitHub deployment to the <id>-apply environment), not with the previous
push. A run that was cancelled, rejected or failed is therefore picked up by the next one instead of
being lost, and an entity that was never applied is always affected.

Usage:
  python implementation/scripts/affected_entities.py --mode plan --base <sha>     # prints entities=[...]
  python implementation/scripts/affected_entities.py --mode apply --since-last-apply
"""

from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import urllib.request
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


def is_shared(path: str) -> bool:
    return path.replace("\\", "/").startswith(SHARED_PREFIXES)


def touches_entity(path: str, entity: str) -> bool:
    return path.replace("\\", "/").startswith(f"implementation/entities/{entity}/")


def affected_entities(changed_files: list[str], all_entities: list[str], mode: str) -> list[str]:
    entities = {entity for entity in all_entities for path in changed_files if touches_entity(path, entity)}
    if any(is_shared(path) for path in changed_files):
        entities |= set(all_entities) if mode == "plan" else {CANARY}
    return sorted(entities)


def needs_apply(entity: str, changed_since_last_apply: list[str] | None) -> bool:
    """None means the entity was never applied (or its last applied commit is unknown): apply it."""
    if changed_since_last_apply is None:
        return True
    return entity in affected_entities(changed_since_last_apply, [entity], "apply")


def git_changed_files(base: str) -> list[str] | None:
    result = subprocess.run(["git", "diff", "--name-only", f"{base}...HEAD"], capture_output=True, text=True)
    if result.returncode != 0:
        return None
    return [line for line in result.stdout.splitlines() if line.strip()]


def github_get(path: str) -> list[dict]:
    request = urllib.request.Request(
        f"{os.environ.get('GITHUB_API_URL', 'https://api.github.com')}{path}",
        headers={"Authorization": f"Bearer {os.environ['GITHUB_TOKEN']}", "Accept": "application/vnd.github+json"},
    )
    with urllib.request.urlopen(request, timeout=30) as response:
        return json.load(response)


def last_applied_sha(entity: str) -> str | None:
    repo = os.environ["GITHUB_REPOSITORY"]
    for deployment in github_get(f"/repos/{repo}/deployments?environment={entity}-apply&per_page=50"):
        statuses = github_get(f"/repos/{repo}/deployments/{deployment['id']}/statuses?per_page=1")
        if statuses and statuses[0]["state"] == "success":
            return deployment["sha"]
    return None


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--mode", choices=["plan", "apply"], required=True)
    parser.add_argument("--base", help="git ref to diff against (plan mode)")
    parser.add_argument("--since-last-apply", action="store_true", help="apply mode: diff each entity against its last successful apply")
    args = parser.parse_args(argv)

    all_entities = sorted(p.parent.name for p in (IMPL_DIR / "entities").glob("*/entity.yaml"))
    if args.mode == "apply" and args.since_last_apply:
        result = []
        for entity in all_entities:
            sha = last_applied_sha(entity)
            if needs_apply(entity, git_changed_files(sha) if sha else None):
                result.append(entity)
    elif args.base:
        result = affected_entities(git_changed_files(args.base) or [], all_entities, args.mode)
    else:
        parser.error("plan mode needs --base; apply mode needs --since-last-apply or --base")
    print(f"entities={json.dumps(result)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
