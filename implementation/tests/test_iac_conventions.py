"""Repository-wide IaC conventions from AGENTS.md, enforced instead of remembered."""

import re
from pathlib import Path

import pytest

IMPL_DIR = Path(__file__).resolve().parents[1]
# Skip generated or downloaded copies (.terraform, .terragrunt-cache, .terragrunt-stack, ...).
TF_FILES = sorted(
    p for p in IMPL_DIR.glob("**/*.tf") if not any(part.startswith(".") for part in p.relative_to(IMPL_DIR).parts)
)


def test_there_is_terraform_to_check():
    assert len(TF_FILES) > 20


@pytest.mark.parametrize("path", TF_FILES, ids=lambda p: str(p.relative_to(IMPL_DIR)))
def test_no_long_lived_credentials_or_policy_document_data_sources(path):
    text = path.read_text(encoding="utf-8")
    assert 'resource "aws_iam_access_key"' not in text, "no IAM access keys (ADR-0004)"
    assert 'resource "aws_iam_user_login_profile"' not in text, "break-glass passwords are set in a ceremony, never by Terraform"
    assert 'data "aws_iam_policy_document"' not in text, "build policies with jsonencode() so tests can assert on them"


@pytest.mark.parametrize("path", TF_FILES, ids=lambda p: str(p.relative_to(IMPL_DIR)))
def test_no_hard_coded_account_ids(path):
    text = path.read_text(encoding="utf-8")
    # AWS-managed policy ARNs use the literal account "aws"; anything with 12 digits is a smell.
    assert not re.search(r"arn:aws[a-z-]*:[a-z0-9-]+:[a-z0-9-]*:\d{12}:", text), "account ids come from entity.yaml"


def test_iam_users_exist_only_for_break_glass():
    offenders = [
        str(path.relative_to(IMPL_DIR))
        for path in TF_FILES
        if 'resource "aws_iam_user"' in path.read_text(encoding="utf-8") and path.parent.name != "identity"
    ]
    assert offenders == []
