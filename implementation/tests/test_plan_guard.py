"""The apply job refuses destroys nobody approved (plan_guard.py), and fails closed."""

import json
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))

import plan_guard  # noqa: E402


def write_plan(root: Path, unit: str, changes: list[tuple[str, list[str]]]) -> None:
    folder = root / ".terragrunt-stack" / "entity" / ".terragrunt-stack" / unit
    folder.mkdir(parents=True, exist_ok=True)
    plan = {"resource_changes": [{"address": address, "change": {"actions": actions}} for address, actions in changes]}
    (folder / "tfplan.json").write_text(json.dumps(plan), encoding="utf-8")


def run(tmp_path: Path, message: str = "") -> int:
    allow = tmp_path / "message.txt"
    allow.write_text(message, encoding="utf-8")
    return plan_guard.main(["--plans", str(tmp_path / "plans"), "--allow-file", str(allow)])


def test_creates_and_updates_pass(tmp_path):
    write_plan(tmp_path / "plans", "guardrails", [("aws_organizations_policy.scp[\"root-baseline\"]", ["update"]), ("aws_organizations_policy.other[\"rcp-role-trust\"]", ["create"])])
    assert run(tmp_path) == 0


@pytest.mark.parametrize("actions", [["delete"], ["delete", "create"], ["create", "delete"]], ids=["delete", "replace", "create-before-destroy"])
def test_destroys_and_replacements_fail(tmp_path, actions, capsys):
    write_plan(tmp_path / "plans", "audit-trail", [("aws_cloudtrail.org", actions)])
    assert run(tmp_path) == 1
    assert "audit-trail:aws_cloudtrail.org" in capsys.readouterr().out


def test_a_planted_orphan_in_state_is_caught(tmp_path):
    # State poisoning: an orphan instance carrying the RCP attachment would be deleted by the next apply.
    write_plan(tmp_path / "plans", "guardrails", [("aws_organizations_policy_attachment.scp[\"x\"]", ["delete"])])
    assert run(tmp_path) == 1


def test_an_approved_destroy_passes(tmp_path):
    write_plan(tmp_path / "plans", "alerting", [("aws_sns_topic_subscription.email[\"SEV3\"]", ["delete"])])
    message = "chore(alerting): drop the SEV3 mailbox\n\nAllow-Destroy: alerting:aws_sns_topic_subscription.email[\"SEV3\"]\n"
    assert run(tmp_path, message) == 0


def test_approval_is_per_unit(tmp_path):
    write_plan(tmp_path / "plans", "backup", [("aws_s3_bucket.reports", ["delete"])])
    assert run(tmp_path, "Allow-Destroy: audit-trail:aws_s3_bucket.reports") == 1


def test_no_plans_means_no_apply(tmp_path):
    (tmp_path / "plans").mkdir()
    assert run(tmp_path) == 1


def test_forget_is_not_a_destroy(tmp_path):
    # removed { lifecycle { destroy = false } } drops a resource from state without deleting it.
    write_plan(tmp_path / "plans", "identity", [("aws_iam_user.break_glass[\"old\"]", ["forget"])])
    assert run(tmp_path) == 0
