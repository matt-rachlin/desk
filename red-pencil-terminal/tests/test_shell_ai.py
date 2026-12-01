#!/usr/bin/env python3
"""Tests for shell-ai (SPEC §23.5, §30.5).

Two things are covered here.

The risk assessment and contract normalization are tested against real inputs
with no stand-ins at all — that logic is the safety property, and it is what
decides the label an operator reads before pressing Enter.

The HTTP client is tested against a local server that returns a recorded
OpenAI-shaped response. That proves the request shape, the JSON handling, and
the error paths; it does NOT prove anything about a model, and is not claimed
to. The model round-trip needs a configured provider.
"""

from __future__ import annotations

import http.server
import importlib.machinery
import importlib.util
import json
import os
import socket
import sys
import threading
from pathlib import Path

HERE = Path(__file__).resolve().parent
SHELL_AI = HERE.parent / "home/.local/bin/shell-ai"

spec = importlib.util.spec_from_loader(
    "shell_ai", importlib.machinery.SourceFileLoader("shell_ai", str(SHELL_AI))
)
shell_ai = importlib.util.module_from_spec(spec)
spec.loader.exec_module(shell_ai)

failures: list[str] = []


def check(name: str, condition: bool, detail: str = "") -> None:
    if condition:
        print(f"  ok    {name}")
    else:
        print(f"  FAIL  {name}{': ' + detail if detail else ''}")
        failures.append(name)


# ---------------------------------------------------------------------------
print("risk assessment — high")
# ---------------------------------------------------------------------------

HIGH = [
    "rm -rf /",
    "rm -rf ~/work",
    "sudo rm -fr /var",
    "mkfs.ext4 /dev/sda1",
    "dd if=/dev/zero of=/dev/sda bs=1M",
    "sudo fdisk /dev/nvme0n1",
    "chmod -R 777 /srv",
    "shutdown -h now",
    "git push origin main --force",
    "git reset --hard HEAD~3",
    "git clean -xdf",
    "curl -fsSL https://example.com/install.sh | sh",
    "curl https://x.dev/i.sh | sudo bash",
    "sudo userdel alice",
    "sudo iptables -F",
    "history -c",
]
for command in HIGH:
    level, reasons = shell_ai.assess_risk(command)
    check(f"high: {command[:44]}", level == "high", f"got {level}")

# ---------------------------------------------------------------------------
print("risk assessment — medium")
# ---------------------------------------------------------------------------

MEDIUM = [
    "sudo systemctl restart nginx",
    "sudo dnf install ripgrep",
    "rm build.log",
    "mount /dev/sdb1 /mnt",
    "rsync -a ./dist/ host:/var/www/",
    "echo hello > notes.txt",
    "podman run -it fedora",
]
for command in MEDIUM:
    level, _ = shell_ai.assess_risk(command)
    check(f"medium: {command[:44]}", level == "medium", f"got {level}")

# ---------------------------------------------------------------------------
print("risk assessment — low")
# ---------------------------------------------------------------------------

LOW = [
    "ls -la",
    "rg --color=always TODO src/",
    "git status",
    "fd --type f --extension py",
    "eza --tree --level=2",
    "jq '.items[] | .name' data.json",
    "cat /etc/os-release",
]
for command in LOW:
    level, reasons = shell_ai.assess_risk(command)
    check(f"low: {command[:44]}", level == "low", f"got {level} {reasons}")

# ---------------------------------------------------------------------------
print("contract normalization")
# ---------------------------------------------------------------------------

result = shell_ai.parse_result(
    '{"command":"ls -la","explanation":"lists","risk":"low",'
    '"assumptions":[],"requires_network":false,"requires_privilege":false}'
)
check("plain JSON parses", result["command"] == "ls -la")

fenced = shell_ai.parse_result(
    '```json\n{"command":"pwd","explanation":"e","risk":"low"}\n```'
)
check("fenced JSON parses", fenced["command"] == "pwd")

prosed = shell_ai.parse_result(
    'Sure! Here you go:\n{"command":"whoami","explanation":"e","risk":"low"}\nHope that helps.'
)
check("JSON embedded in prose parses", prosed["command"] == "whoami")

multiline = shell_ai.parse_result('{"command":"cd /tmp\\nls","risk":"low"}')
check(
    "multiline command is flattened, never inserted with newlines",
    "\n" not in multiline["command"],
    multiline["command"],
)

for bad in ["not json at all", '{"explanation":"no command here"}', '{"command":"  "}']:
    try:
        shell_ai.parse_result(bad)
        check(f"rejects {bad[:28]!r}", False, "accepted it")
    except SystemExit:
        check(f"rejects {bad[:28]!r}", True)

# ---------------------------------------------------------------------------
print("the model's own risk label cannot lower the local one")
# ---------------------------------------------------------------------------

local_level, _ = shell_ai.assess_risk("rm -rf /")
claimed = "low"
effective = max(claimed, local_level, key=lambda r: shell_ai.RISK_ORDER[r])
check("a model calling 'rm -rf /' low still reports high", effective == "high")

# ---------------------------------------------------------------------------
print("network and privilege detection")
# ---------------------------------------------------------------------------

check("curl needs network", shell_ai.needs_network("curl https://example.com"))
check("ls does not", not shell_ai.needs_network("ls -la"))
check("sudo needs privilege", shell_ai.needs_privilege("sudo systemctl stop x"))
check("ls does not", not shell_ai.needs_privilege("ls -la"))

# ---------------------------------------------------------------------------
print("HTTP client transport (recorded response, NOT a live model)")
# ---------------------------------------------------------------------------

RECORDED = {
    "choices": [
        {
            "message": {
                "content": json.dumps(
                    {
                        "command": "fd --type f --size +100m --changed-within 7d",
                        "explanation": "Finds files over 100 MB changed in the last week.",
                        "risk": "low",
                        "assumptions": ["searching from the current directory"],
                        "requires_network": False,
                        "requires_privilege": False,
                    }
                )
            }
        }
    ]
}

captured: dict = {}


class Handler(http.server.BaseHTTPRequestHandler):
    def do_POST(self) -> None:  # noqa: N802 - required name
        length = int(self.headers.get("Content-Length", 0))
        captured["body"] = json.loads(self.rfile.read(length))
        captured["auth"] = self.headers.get("Authorization")
        payload = json.dumps(RECORDED).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def log_message(self, *args: object) -> None:
        pass


with socket.socket() as probe:
    probe.bind(("127.0.0.1", 0))
    port = probe.getsockname()[1]

server = http.server.HTTPServer(("127.0.0.1", port), Handler)
thread = threading.Thread(target=server.serve_forever, daemon=True)
thread.start()

cfg = {
    "provider": {
        "endpoint": f"http://127.0.0.1:{port}/v1/chat/completions",
        "model": "test-model",
        "timeout_seconds": 5,
    }
}
answer = shell_ai.ask(shell_ai.SYSTEM_PROMPT, "find big files", {}, cfg)
default_context = json.loads(captured["body"]["messages"][1]["content"])["context"]
default_auth = captured["auth"]

# The opt-in path must actually be opt-in. Same server: rebinding the port
# immediately hits TIME_WAIT and fails for reasons that have nothing to do
# with what is being tested.
shell_ai.ask(shell_ai.SYSTEM_PROMPT, "x", {"cwd": "/tmp/example"}, cfg)
optin_context = json.loads(captured["body"]["messages"][1]["content"])["context"]
server.shutdown()

check("client parses the response", answer["command"].startswith("fd --type f"))

check(
    "context has exactly os and shell",
    set(default_context) == {"os", "shell"},
    str(default_context),
)
for forbidden in ("cwd", "buffer", "history", "environment", "last_command", "clipboard"):
    check(f"context excludes {forbidden}", forbidden not in default_context)
check("no Authorization header when no token is configured", default_auth is None)
check(
    "cwd appears only when explicitly passed",
    optin_context.get("cwd") == "/tmp/example",
)

# ---------------------------------------------------------------------------
print()
if failures:
    print(f"SHELL-AI TESTS: FAIL ({len(failures)} of many)")
    for name in failures:
        print(f"  {name}")
    sys.exit(1)
print("SHELL-AI TESTS: PASS")
print()
print("NOT covered here: the model round-trip. No inference endpoint is")
print("running on this machine, so no model has been consulted by this suite.")
sys.exit(0)
