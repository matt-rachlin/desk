"""Scan running Claude Code instances and their process trees."""

from __future__ import annotations

import os
import re
from dataclasses import dataclass, field
from datetime import datetime
from pathlib import Path

import psutil


@dataclass
class ShellProcess:
    pid: int
    command: str
    status: str
    cpu_percent: float
    memory_mb: float
    start_time: datetime | None


@dataclass
class McpServer:
    pid: int
    name: str
    command: str
    status: str


@dataclass
class SubAgent:
    pid: int
    model: str
    prompt_preview: str
    project: str
    status: str
    children: list[ShellProcess] = field(default_factory=list)


@dataclass
class ClaudeInstance:
    pid: int
    project: str
    cmdline: str
    interactive: bool
    start_time: datetime | None
    cpu_percent: float
    memory_mb: float
    threads: int
    status: str
    session_id: str
    mcp_servers: list[McpServer] = field(default_factory=list)
    shells: list[ShellProcess] = field(default_factory=list)
    sub_agents: list[SubAgent] = field(default_factory=list)


def _parse_project_from_cwd(pid: int) -> str:
    """Get the working directory of a process."""
    try:
        cwd = os.readlink(f"/proc/{pid}/cwd")
        return cwd
    except (OSError, PermissionError):
        return "unknown"


def _parse_cmdline(pid: int) -> str:
    try:
        with open(f"/proc/{pid}/cmdline") as f:
            return f.read().replace("\0", " ").strip()
    except (OSError, PermissionError):
        return ""


def _classify_child(proc: psutil.Process) -> tuple[str, str]:
    """Classify a child process as mcp, shell, sub-agent, or other."""
    try:
        cmdline = " ".join(proc.cmdline())
    except (psutil.NoSuchProcess, psutil.AccessDenied):
        return "unknown", ""

    # MCP servers
    if "mcp" in cmdline.lower() or "context7" in cmdline:
        name = "unknown-mcp"
        if "context7" in cmdline:
            name = "context7"
        elif "google-workspace" in cmdline:
            name = "google-workspace"
        elif (match := re.search(r"@[\w/-]+/([\w-]+)", cmdline)) or (
            match := re.search(r"([\w-]+)-mcp", cmdline)
        ):
            name = match.group(1)
        return "mcp", name

    # Sub-agents (claude processes spawned by claude)
    if "claude" in cmdline and ("--print" in cmdline or "-p" in cmdline):
        return "sub-agent", cmdline

    # Shells
    if "/bin/bash" in cmdline or "/bin/sh" in cmdline:
        return "shell", cmdline

    return "other", cmdline


def _extract_session_id(pid: int, project: str) -> str:
    """Try to find the session ID for a Claude instance."""
    uid = os.getuid()
    project_key = project.replace("/", "-").lstrip("-")
    session_dir = Path(f"/tmp/claude-{uid}/{project_key}")
    if session_dir.exists():
        # Most recent session directory
        sessions = sorted(session_dir.iterdir(), key=lambda p: p.stat().st_mtime, reverse=True)
        if sessions:
            return sessions[0].name
    return ""


def _make_shell(proc: psutil.Process, cmdline: str) -> ShellProcess:
    try:
        mem = proc.memory_info()
        start = datetime.fromtimestamp(proc.create_time())
        # Extract the actual command from the shell wrapper
        cmd = cmdline
        if "eval '" in cmd:
            match = re.search(r"eval '(.+?)'", cmd)
            if match:
                cmd = match.group(1)[:120]
        elif "eval " in cmd:
            cmd = cmd[cmd.index("eval ") + 5 :][:120]
        else:
            cmd = cmd[:120]
        return ShellProcess(
            pid=proc.pid,
            command=cmd,
            status=proc.status(),
            cpu_percent=proc.cpu_percent(interval=0),
            memory_mb=mem.rss / 1024 / 1024,
            start_time=start,
        )
    except (psutil.NoSuchProcess, psutil.AccessDenied):
        return ShellProcess(
            pid=proc.pid,
            command=cmdline[:120],
            status="unknown",
            cpu_percent=0,
            memory_mb=0,
            start_time=None,
        )


def scan() -> list[ClaudeInstance]:
    """Scan for all running Claude Code instances and their children."""
    instances = []

    for proc in psutil.process_iter(["pid", "name", "cmdline"]):
        try:
            cmdline_list = proc.info["cmdline"] or []
            cmdline = " ".join(cmdline_list)

            # Find top-level claude processes (not sub-agents spawned by --print)
            if not cmdline_list:
                continue
            if proc.info["name"] != "claude" and "claude" not in cmdline_list[0]:
                continue
            # Skip if this is a child of another claude process (sub-agent)
            try:
                parent = proc.parent()
                if parent and "claude" in (parent.name() or ""):
                    continue
            except (psutil.NoSuchProcess, psutil.AccessDenied):
                pass

            # Skip non-claude commands that just mention claude in args
            if not any(part == "claude" or part.endswith("/claude") for part in cmdline_list[:2]):
                continue

            project = _parse_project_from_cwd(proc.pid)
            mem = proc.memory_info()
            interactive = "--print" not in cmdline

            instance = ClaudeInstance(
                pid=proc.pid,
                project=project,
                cmdline=cmdline[:200],
                interactive=interactive,
                start_time=datetime.fromtimestamp(proc.create_time()),
                cpu_percent=proc.cpu_percent(interval=0),
                memory_mb=mem.rss / 1024 / 1024,
                threads=proc.num_threads(),
                status=proc.status(),
                session_id=_extract_session_id(proc.pid, project),
            )

            # Scan children
            for child in proc.children(recursive=False):
                kind, detail = _classify_child(child)

                if kind == "mcp":
                    instance.mcp_servers.append(
                        McpServer(
                            pid=child.pid,
                            name=detail,
                            command=" ".join(child.cmdline())[:150],
                            status=child.status(),
                        )
                    )
                elif kind == "shell":
                    instance.shells.append(_make_shell(child, detail))
                elif kind == "sub-agent":
                    # Get sub-agent's own children
                    sub_shells = []
                    for grandchild in child.children(recursive=True):
                        gk, gd = _classify_child(grandchild)
                        if gk == "shell":
                            sub_shells.append(_make_shell(grandchild, gd))

                    model = "unknown"
                    if "--model" in detail:
                        match = re.search(r"--model\s+(\S+)", detail)
                        if match:
                            model = match.group(1)

                    prompt_preview = ""
                    if "-p" in detail:
                        match = re.search(r'-p\s+"?(.{0,100})', detail)
                        if match:
                            prompt_preview = match.group(1)

                    instance.sub_agents.append(
                        SubAgent(
                            pid=child.pid,
                            model=model,
                            prompt_preview=prompt_preview[:100],
                            project=_parse_project_from_cwd(child.pid),
                            status=child.status(),
                            children=sub_shells,
                        )
                    )

            instances.append(instance)

        except (psutil.NoSuchProcess, psutil.AccessDenied):
            continue

    return instances
