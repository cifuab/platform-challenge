"""CI rollout rules: shared blueprint changes reach production entities only through the canary."""

import pytest

from affected_entities import affected_entities

ENTITIES = ["canary", "de", "nl"]


@pytest.mark.parametrize(
    ("changed", "mode", "expected"),
    [
        (["implementation/entities/de/entity.yaml"], "apply", ["de"]),
        (["implementation/entities/de/entity.yaml", "implementation/entities/nl/entity.yaml"], "plan", ["de", "nl"]),
        (["implementation/modules/guardrails/main.tf"], "plan", ["canary", "de", "nl"]),
        (["implementation/modules/guardrails/main.tf"], "apply", ["canary"]),
        (["implementation/root.hcl", "implementation/entities/nl/entity.yaml"], "apply", ["canary", "nl"]),
        (["implementation/alerts/alert-catalog.yaml"], "apply", ["canary"]),
        (["README.md", "implementation/docs/oncall.md"], "apply", []),
    ],
    ids=[
        "entity-change-applies-to-that-entity",
        "entity-changes-plan-per-entity",
        "shared-change-plans-everywhere",
        "shared-change-applies-to-canary-only",
        "shared-plus-entity-change",
        "alert-catalog-is-shared-code",
        "docs-only-change-touches-nothing",
    ],
)
def test_rollout_rules(changed, mode, expected):
    assert affected_entities(changed, ENTITIES, mode) == expected


def test_windows_paths_are_normalised():
    assert affected_entities(["implementation\\entities\\de\\entity.yaml"], ENTITIES, "apply") == ["de"]
