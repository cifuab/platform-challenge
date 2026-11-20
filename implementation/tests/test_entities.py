"""Entity definitions: every real entity is valid, and the guards reject what they must."""

import copy

import pytest

import entity_factory as ef


def all_errors(entity, schema, approved_regions, blueprint):
    errors = ef.schema_errors(entity, schema)
    return errors or ef.entity_errors(entity, approved_regions, blueprint)


def test_fleet_is_valid(entities):
    assert ef.validate_fleet(entities) == []


def test_fleet_has_the_expected_entities(entities):
    assert {"canary", "de", "nl"} <= set(entities)


@pytest.mark.parametrize(
    ("change", "expected"),
    [
        pytest.param(
            lambda e: e["compliance"].update(object_lock_mode="GOVERNANCE"),
            "'COMPLIANCE' was expected",
            id="production-must-use-compliance-mode-locks",
        ),
        pytest.param(
            lambda e: e["compliance"].update(log_retention_years=3),
            "less than the minimum of 5",
            id="production-keeps-logs-at-least-5-years",
        ),
        pytest.param(
            lambda e: e["compliance"].update(log_retention_years=70),
            "greater than the maximum of 10",
            id="retention-is-capped-because-compliance-mode-is-irreversible",
        ),
        pytest.param(
            lambda e: e["compliance"]["backup"]["critical"].update(local_days=60),
            "greater than the maximum of 35",
            id="continuous-backups-are-limited-to-35-days",
        ),
        pytest.param(
            lambda e: e["regions"].update(home="us-east-1", allowed=["us-east-1"]),
            "not approved by Compliance",
            id="regions-must-be-approved",
        ),
        pytest.param(
            lambda e: e["regions"].update(home="eu-west-1"),
            "regions.home must be one of regions.allowed",
            id="home-region-must-be-allowed",
        ),
        pytest.param(
            lambda e: e["regions"].update(dr="eu-central-1"),
            "regions.dr must be in regions.allowed and differ from regions.home",
            id="dr-region-must-differ-from-home",
        ),
        pytest.param(
            lambda e: e["compliance"]["backup"]["standard"].update(local_days=30, central_days=14),
            "central_days must be >= local_days",
            id="central-copy-outlives-local-copy",
        ),
        pytest.param(
            lambda e: e["contacts"].update(email_domain="a-very-long-subdomain-name.regulated-entity.example.com"),
            "longer than 64 characters",
            id="account-emails-fit-organizations-limit",
        ),
        pytest.param(
            lambda e: e["network"].update(supernet="10.17.0.0/14"),
            "not a valid network address",
            id="supernet-must-be-a-network-address",
        ),
        pytest.param(
            lambda e: e.update(partition="aws-cn"),
            "is not one of ['aws']",
            id="only-commercial-partition-in-v1",
        ),
        pytest.param(
            lambda e: e.update(unexpected_knob=True),
            "Additional properties are not allowed",
            id="no-unknown-settings",
        ),
        pytest.param(
            lambda e: e["alerting"].update(pagerduty=False),
            "True was expected",
            id="production-always-pages-sev1",
        ),
    ],
)
def test_guards_reject_bad_entities(production_entity, schema, approved_regions, blueprint, change, expected):
    change(production_entity)
    errors = all_errors(production_entity, schema, approved_regions, blueprint)
    assert any(expected in error for error in errors), errors


def test_canary_may_use_governance_locks(entities, schema, approved_regions, blueprint):
    canary = entities["canary"]
    assert canary["compliance"]["object_lock_mode"] == "GOVERNANCE"
    assert all_errors(canary, schema, approved_regions, blueprint) == []


def test_overlapping_supernets_are_rejected(entities, blueprint):
    fleet = copy.deepcopy(entities)
    fleet["nl"]["network"]["supernet"] = "10.16.0.0/16"
    assert any("overlaps" in error for error in ef.fleet_errors(fleet, blueprint))


def test_duplicate_account_emails_are_rejected(entities, blueprint):
    fleet = copy.deepcopy(entities)
    fleet["nl"]["id"] = "de"
    fleet["nl"]["contacts"]["email_domain"] = entities["de"]["contacts"]["email_domain"]
    errors = ef.fleet_errors(fleet, blueprint)
    assert any("is used by de/" in error for error in errors)
    assert any("must match the directory name" in error for error in errors)


def test_management_accounts_are_unique(entities, blueprint):
    fleet = copy.deepcopy(entities)
    fleet["nl"]["management_account_id"] = entities["de"]["management_account_id"]
    assert any("management_account_id" in error for error in ef.fleet_errors(fleet, blueprint))


def test_exactly_one_canary(entities, blueprint):
    fleet = copy.deepcopy(entities)
    fleet["de"]["stage"] = "canary"
    assert any("exactly one canary" in error for error in ef.fleet_errors(fleet, blueprint))


def test_scaffold_creates_a_valid_entity(tmp_path, entities):
    entities_dir = tmp_path / "entities"
    for name, entity in entities.items():
        (entities_dir / name).mkdir(parents=True)
        (entities_dir / name / "entity.yaml").write_text(ef.yaml.safe_dump(entity), encoding="utf-8")

    exit_code = ef.main(
        [
            "--entities-dir", str(entities_dir),
            "new", "--id", "pt", "--country", "PT", "--legal-name", "Example Payments Portugal, S.A.",
            "--home-region", "eu-south-2", "--regulator", "Banco de Portugal (illustrative)", "--management-account-id", "400000000000",
            "--email-domain", "pt.example.com", "--supernet", "10.24.0.0/14",
        ]
    )

    assert exit_code == 0
    assert (entities_dir / "pt" / "terragrunt.stack.hcl").read_text().count('stack "entity"') == 1
    assert ef.validate_fleet(ef.load_entities(entities_dir)) == []


def test_scaffold_refuses_an_overlapping_supernet(tmp_path, entities, capsys):
    entities_dir = tmp_path / "entities"
    for name, entity in entities.items():
        (entities_dir / name).mkdir(parents=True)
        (entities_dir / name / "entity.yaml").write_text(ef.yaml.safe_dump(entity), encoding="utf-8")

    exit_code = ef.main(
        [
            "--entities-dir", str(entities_dir),
            "new", "--id", "pt", "--country", "PT", "--legal-name", "Example Payments Portugal, S.A.",
            "--home-region", "eu-south-2", "--regulator", "Banco de Portugal (illustrative)", "--management-account-id", "400000000000",
            "--email-domain", "pt.example.com", "--supernet", "10.16.0.0/14",
        ]
    )

    assert exit_code == 1
    assert "overlaps" in capsys.readouterr().err
    assert not (entities_dir / "pt").exists()
