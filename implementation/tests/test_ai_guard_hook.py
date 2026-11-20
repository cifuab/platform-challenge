"""The AI guard hook enforces AGENTS.md ground rule 1 (nothing is applied from an agent session)."""

import importlib.util
import json
import subprocess
import sys
from pathlib import Path

import pytest

HOOK = Path(__file__).resolve().parents[2] / "ai" / "plugin" / "hooks" / "guard_no_apply.py"
spec = importlib.util.spec_from_file_location("guard_no_apply", HOOK)
guard = importlib.util.module_from_spec(spec)
spec.loader.exec_module(guard)


@pytest.mark.parametrize(
    "command",
    [
        "terraform apply",
        "terraform -chdir=implementation/modules/backup apply -auto-approve",
        "cd implementation/entities/de && ../../../.tools/terragrunt run --all -- apply",
        "terragrunt stack run destroy",
        "C:\\repo\\.tools\\terragrunt.exe run --all --tf-path terraform -- apply",
        "terraform import aws_s3_bucket.x my-bucket",
        "terraform state rm aws_kms_key.audit",
        "aws organizations detach-policy --policy-id p-123 --target-id r-ab12",
        "aws --profile de s3api put-bucket-policy --bucket x --policy file://p.json",
        "aws s3 rm s3://de-audit-logs-1/ --recursive",
        "aws sts assume-root --target-principal 123456789012 --task-policy-arn arn",
        "AWS_PROFILE=de aws iam create-role --role-name x --assume-role-policy-document file://t.json",
        "& $tg run --all --tf-path terraform -- apply",
        "terraform -chdir=x apply -auto-approve",
    ],
)
def test_denies_applies_and_mutations(command):
    assert guard.decide(command) is not None, command


@pytest.mark.parametrize(
    "command",
    [
        "terraform plan",
        "terraform -chdir=implementation/modules/guardrails test -no-color",
        "terraform validate",
        "terragrunt run --all --tf-path terraform -- plan",
        "terragrunt stack generate",
        "terragrunt hcl validate --inputs --strict",
        "aws sts get-caller-identity",
        "aws organizations describe-organization",
        "aws s3 ls s3://de-audit-logs-1/",
        "aws --region eu-west-1 --output json ec2 describe-instances",
        "aws --debug sts get-caller-identity",
        'git commit -m "docs: explain why terraform apply only runs in CI"',
        "grep -rn 'aws s3 rm' implementation/docs",
    ],
)
def test_allows_read_only_and_offline_work(command):
    assert guard.decide(command) is None, command


def test_hook_protocol_end_to_end():
    payload = json.dumps({"tool_name": "Bash", "tool_input": {"command": "terraform apply"}})
    result = subprocess.run([sys.executable, str(HOOK)], input=payload, capture_output=True, text=True, check=True)
    decision = json.loads(result.stdout)["hookSpecificOutput"]
    assert decision["hookEventName"] == "PreToolUse"
    assert decision["permissionDecision"] == "deny"

    allowed = json.dumps({"tool_name": "Bash", "tool_input": {"command": "terraform plan"}})
    result = subprocess.run([sys.executable, str(HOOK)], input=allowed, capture_output=True, text=True, check=True)
    assert result.stdout == ""
