"""CI rollout rules: shared blueprint changes reach production entities only through the canary, and
no merged change is lost when an apply run is cancelled or rejected."""

import pytest

import affected_entities as affected_module
from affected_entities import affected_entities, needs_apply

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


@pytest.mark.parametrize(
    ("entity", "changed_since_last_apply", "expected"),
    [
        ("nl", None, True),
        ("nl", [], False),
        ("nl", ["implementation/entities/nl/entity.yaml"], True),
        ("nl", ["implementation/modules/guardrails/main.tf"], False),
        ("canary", ["implementation/modules/guardrails/main.tf"], True),
    ],
    ids=[
        "never-applied-entity-is-applied",
        "nothing-new-since-last-apply",
        "missed-entity-change-is-picked-up",
        "shared-change-waits-for-the-rollout",
        "shared-change-reaches-the-canary",
    ],
)
def test_applies_are_measured_from_the_last_successful_apply(entity, changed_since_last_apply, expected):
    assert needs_apply(entity, changed_since_last_apply) is expected


def test_a_cancelled_run_is_not_lost(monkeypatch, capsys):
    # Push B changed nl but its apply was cancelled; push C only touched the canary. nl's last
    # successful apply is still before B, so the run for C applies nl too.
    last_applied = {"canary": "c0", "de": "d0", "nl": "n0"}
    diffs = {"c0": ["implementation/entities/canary/entity.yaml"], "d0": [], "n0": ["implementation/entities/nl/entity.yaml"]}
    monkeypatch.setattr(affected_module, "last_applied_sha", lambda entity: last_applied[entity])
    monkeypatch.setattr(affected_module, "git_changed_files", lambda base: diffs[base])
    assert affected_module.main(["--mode", "apply", "--since-last-apply"]) == 0
    assert 'entities=["canary", "nl"]' in capsys.readouterr().out
