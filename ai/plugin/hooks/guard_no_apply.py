"""Claude Code PreToolUse hook: block applies and mutating AWS calls (AGENTS.md, ground rule 1).

Reads the hook input JSON on stdin ({"tool_name": ..., "tool_input": {"command": ...}}). Prints a deny
decision, or exits 0 without output so the normal permission flow continues.

This is a seatbelt against accidents, not the security boundary. The boundary is that agents get no
AWS credentials that can write, and applies only run in CI behind protected environments. Quoted
strings are ignored, so a commit message that mentions "terraform apply" is not blocked.
"""

from __future__ import annotations

import json
import re
import sys

COMMAND_START = r"(?:^|[;&|(]\s*|\n\s*)(?:\S*[/\\])?"
IAC_VERBS = r"(?:apply|destroy|import|state\s+(?:rm|mv|push))"

IAC_RULES = [
    re.compile(COMMAND_START + r"(?:terraform|terragrunt|tofu)(?:\.exe)?\b[^;&|\n]*?\b" + IAC_VERBS + r"\b", re.I),
    # Terragrunt's explicit form, whatever the binary is called (e.g. `& $tg run --all -- apply`).
    re.compile(r"\brun\b[^;&|\n]*?\s--\s+(?:apply|destroy|import)\b", re.I),
    re.compile(r"\b(?:apply|destroy)\s+[^;&|\n]*?-auto-approve\b", re.I),
]

# Global AWS CLI options that take a value (so the value isn't mistaken for the service name).
AWS_VALUE_OPTIONS = {
    "--profile", "--region", "--output", "--endpoint-url", "--query", "--color", "--ca-bundle",
    "--cli-read-timeout", "--cli-connect-timeout", "--cli-binary-format",
}
AWS_MUTATING_OPERATION = re.compile(
    r"^(?:create|delete|put|update|attach|detach|modify|start|stop|terminate|tag|untag|enable|disable|"
    r"associate|disassociate|register|deregister|reboot|restore|run|send|set|remove|add|invoke|cancel|"
    r"accept|reject|replace|reset|revoke|authorize|import|copy|move|leave|close|assume-root)",
    re.I,
)
AWS_S3_MUTATING = {"cp", "mv", "rm", "sync", "mb", "rb"}
ENV_ASSIGNMENT = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=")
AWS_BINARY = re.compile(r"^(?:\S*[/\\])?aws(?:\.exe)?$", re.I)


def strip_quoted(command: str) -> str:
    return re.sub(r"'[^']*'|\"(?:\\.|[^\"\\])*\"", "''", command)


def aws_mutation(visible: str) -> bool:
    for segment in re.split(r"[;&|\n()]+", visible):
        tokens = segment.split()
        while tokens and (ENV_ASSIGNMENT.match(tokens[0]) or tokens[0] in {"sudo", "env", "exec"}):
            tokens = tokens[1:]
        if not tokens or not AWS_BINARY.match(tokens[0]):
            continue
        rest = tokens[1:]
        index = 0
        while index < len(rest) and rest[index].startswith("--"):
            option = rest[index]
            index += 1
            if "=" not in option and option in AWS_VALUE_OPTIONS:
                index += 1
        if index + 1 >= len(rest):
            continue
        service, operation = rest[index].lower(), rest[index + 1].lower()
        if service == "s3" and operation in AWS_S3_MUTATING:
            return True
        if AWS_MUTATING_OPERATION.match(operation):
            return True
    return False


def decide(command: str) -> str | None:
    """Return the deny reason for a command, or None to let it through."""
    visible = strip_quoted(command)
    if any(rule.search(visible) for rule in IAC_RULES):
        return "applies, destroys, imports and state surgery only run in CI behind the <entity>-apply environment"
    if aws_mutation(visible):
        return "mutating AWS API calls are not allowed from an agent session"
    return None


def main() -> int:
    try:
        payload = json.load(sys.stdin)
    except json.JSONDecodeError:
        return 0
    command = (payload.get("tool_input") or {}).get("command") or ""
    reason = decide(command)
    if reason:
        json.dump(
            {
                "hookSpecificOutput": {
                    "hookEventName": "PreToolUse",
                    "permissionDecision": "deny",
                    "permissionDecisionReason": f"Blocked by the entity-factory plugin: {reason}. See AGENTS.md (ground rules).",
                }
            },
            sys.stdout,
        )
    return 0


if __name__ == "__main__":
    sys.exit(main())
