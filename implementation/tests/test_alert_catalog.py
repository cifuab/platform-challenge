"""The alert catalog is the on-call contract (ADR-0007): every alert is routable, documented and paged
only if it deserves a page."""

from pathlib import Path

import pytest
import yaml

IMPL_DIR = Path(__file__).resolve().parents[1]
CATALOG = yaml.safe_load((IMPL_DIR / "alerts" / "alert-catalog.yaml").read_text(encoding="utf-8"))
ALERTS = CATALOG["alerts"]
RUNBOOKS = IMPL_DIR / "docs" / "runbooks"
ACCOUNTS = {"all", "management", "security", "log-archive", "backup", "staging", "prod"}
FINDING_SOURCES = {"aws.guardduty", "aws.securityhub", "aws.access-analyzer"}


@pytest.mark.parametrize("alert_id", sorted(ALERTS))
def test_alert_is_complete_and_routable(alert_id):
    alert = ALERTS[alert_id]
    assert alert["severity"] in {"SEV1", "SEV2", "SEV3"}
    assert len(f"platform-fwd-{alert_id}") <= 64, "EventBridge rule names are limited to 64 characters"
    assert set(alert["forward"]["accounts"]) <= ACCOUNTS
    assert isinstance(alert["forward"]["global"], bool)
    pattern = alert["event_pattern"]
    assert "source" in pattern or "detail-type" in pattern, "patterns must be anchored on source or detail-type"


@pytest.mark.parametrize("alert_id", sorted(ALERTS))
def test_alert_has_a_runbook(alert_id):
    runbook = RUNBOOKS / ALERTS[alert_id]["runbook"]
    assert runbook.is_file(), f"{alert_id}: missing runbook {runbook.name}"
    text = runbook.read_text(encoding="utf-8")
    for section in ("## Triage", "## Respond", "## DORA"):
        assert section in text, f"{runbook.name} needs a '{section}' section"


def test_page_budget_is_respected():
    sev1 = [alert_id for alert_id, alert in ALERTS.items() if alert["severity"] == "SEV1"]
    budget = CATALOG["page_budget"]["max_sev1_alerts"]
    assert len(sev1) <= budget, f"{len(sev1)} SEV1 alerts exceed the page budget of {budget}: {sev1}"


def test_findings_are_forwarded_only_by_the_delegated_admin():
    for alert_id, alert in ALERTS.items():
        sources = set(alert["event_pattern"].get("source", []))
        if sources & FINDING_SOURCES:
            assert alert["forward"]["accounts"] == ["security"], f"{alert_id} would be duplicated by member accounts"


def test_global_forwarding_is_for_management_events_only():
    for alert_id, alert in ALERTS.items():
        if alert["forward"]["global"]:
            accounts = set(alert["forward"]["accounts"])
            assert accounts & {"all", "management"}, f"{alert_id}: only the management account forwards from us-east-1"


def test_pipeline_exclusions_cover_both_pipeline_roles():
    for alert_id, alert in ALERTS.items():
        text = yaml.safe_dump(alert["event_pattern"])
        if "anything-but" in text:
            assert "platform-org-admin" in text and "platform-apply" in text, alert_id
            assert "$or" in alert["event_pattern"]["detail"], f"{alert_id}: anything-but alone misses root and IAM users"


def test_oncall_guide_lists_every_alert():
    guide = (IMPL_DIR / "docs" / "oncall.md").read_text(encoding="utf-8")
    missing = [alert_id for alert_id in ALERTS if f"`{alert_id}`" not in guide]
    assert missing == [], f"docs/oncall.md is out of date, missing: {missing}"
