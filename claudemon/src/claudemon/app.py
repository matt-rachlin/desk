"""Claudemon — TUI monitor for Claude Code instances."""

from __future__ import annotations

from pathlib import Path

from textual.app import App, ComposeResult
from textual.binding import Binding
from textual.containers import Vertical
from textual.reactive import reactive
from textual.timer import Timer
from textual.widgets import DataTable, Footer, Header, Static

from claudemon.scanner import ClaudeInstance, scan

_HOME = str(Path.home()) + "/"


class InstancePanel(Static):
    """Shows all running Claude instances."""

    instances: reactive[list[ClaudeInstance]] = reactive(list, always_update=True)

    def compose(self) -> ComposeResult:
        yield DataTable(id="instances-table")

    def on_mount(self) -> None:
        table = self.query_one("#instances-table", DataTable)
        table.cursor_type = "row"
        table.add_columns(
            "PID",
            "Project",
            "Mode",
            "Status",
            "CPU%",
            "Mem MB",
            "Threads",
            "MCP",
            "Shells",
            "Agents",
        )

    def watch_instances(self, instances: list[ClaudeInstance]) -> None:
        table = self.query_one("#instances-table", DataTable)
        table.clear()
        for inst in instances:
            project = inst.project.replace(_HOME, "~/")
            if len(project) > 40:
                project = "..." + project[-37:]
            mode = "interactive" if inst.interactive else "headless"
            table.add_row(
                str(inst.pid),
                project,
                mode,
                inst.status,
                f"{inst.cpu_percent:.1f}",
                f"{inst.memory_mb:.0f}",
                str(inst.threads),
                str(len(inst.mcp_servers)),
                str(len(inst.shells)),
                str(len(inst.sub_agents)),
                key=str(inst.pid),
            )


class DetailPanel(Static):
    """Shows details for the selected instance."""

    detail_text: reactive[str] = reactive("Select an instance to view details", always_update=True)

    def compose(self) -> ComposeResult:
        yield Static(id="detail-content")

    def watch_detail_text(self, text: str) -> None:
        self.query_one("#detail-content", Static).update(text)


def format_instance_detail(inst: ClaudeInstance) -> str:
    """Format detailed info about a Claude instance."""
    lines = []
    project = inst.project.replace(_HOME, "~/")
    started = inst.start_time.strftime("%H:%M:%S") if inst.start_time else "?"

    lines.append(f"[bold cyan]Claude Instance[/] PID {inst.pid}")
    lines.append(f"  Project:  {project}")
    lines.append(f"  Command:  {inst.cmdline[:100]}")
    lines.append(f"  Mode:     {'Interactive' if inst.interactive else 'Headless (--print)'}")
    lines.append(f"  Status:   {inst.status}")
    lines.append(f"  Started:  {started}")
    lines.append(f"  CPU:      {inst.cpu_percent:.1f}%")
    lines.append(f"  Memory:   {inst.memory_mb:.0f} MB")
    lines.append(f"  Threads:  {inst.threads}")
    if inst.session_id:
        lines.append(f"  Session:  {inst.session_id[:16]}...")

    if inst.mcp_servers:
        lines.append("")
        lines.append(f"[bold green]MCP Servers[/] ({len(inst.mcp_servers)})")
        for mcp in inst.mcp_servers:
            lines.append(f"  [{mcp.status}] {mcp.name} (PID {mcp.pid})")

    if inst.sub_agents:
        lines.append("")
        lines.append(f"[bold yellow]Sub-Agents[/] ({len(inst.sub_agents)})")
        for agent in inst.sub_agents:
            lines.append(f"  [{agent.status}] PID {agent.pid} | model: {agent.model}")
            if agent.prompt_preview:
                lines.append(f"    prompt: {agent.prompt_preview[:80]}...")
            if agent.children:
                for sh in agent.children:
                    lines.append(f"    └─ shell PID {sh.pid}: {sh.command[:70]}")

    if inst.shells:
        lines.append("")
        lines.append(f"[bold magenta]Shells[/] ({len(inst.shells)})")
        for sh in inst.shells:
            started = sh.start_time.strftime("%H:%M:%S") if sh.start_time else "?"
            lines.append(
                f"  [{sh.status}] PID {sh.pid} | "
                f"{sh.cpu_percent:.1f}% CPU | {sh.memory_mb:.0f} MB | {started}"
            )
            lines.append(f"    {sh.command[:90]}")

    return "\n".join(lines)


class ClaudemonApp(App):
    """TUI monitor for running Claude Code instances."""

    TITLE = "claudemon"
    CSS = """
    #main-layout {
        layout: grid;
        grid-size: 1 2;
        grid-rows: 1fr 2fr;
    }
    InstancePanel {
        border: solid $primary;
        height: 100%;
    }
    DetailPanel {
        border: solid $secondary;
        height: 100%;
        overflow-y: auto;
    }
    #instances-table {
        height: 100%;
    }
    #detail-content {
        padding: 1;
    }
    """
    BINDINGS = [
        Binding("q", "quit", "Quit"),
        Binding("r", "refresh", "Refresh"),
        Binding("k", "kill", "Kill Process"),
    ]

    instances: reactive[list[ClaudeInstance]] = reactive(list)
    _refresh_timer: Timer | None = None

    def compose(self) -> ComposeResult:
        yield Header()
        with Vertical(id="main-layout"):
            yield InstancePanel()
            yield DetailPanel()
        yield Footer()

    def on_mount(self) -> None:
        self.action_refresh()
        self._refresh_timer = self.set_interval(3, self.action_refresh)

    def action_refresh(self) -> None:
        self.instances = scan()
        panel = self.query_one(InstancePanel)
        panel.instances = self.instances

    def on_data_table_row_highlighted(self, event: DataTable.RowHighlighted) -> None:
        if event.row_key and event.row_key.value:
            pid = int(event.row_key.value)
            for inst in self.instances:
                if inst.pid == pid:
                    detail = self.query_one(DetailPanel)
                    detail.detail_text = format_instance_detail(inst)
                    break

    def action_kill(self) -> None:
        table = self.query_one("#instances-table", DataTable)
        if table.cursor_row is not None:
            row_key = table.get_row_at(table.cursor_row)
            if row_key:
                pid = int(row_key[0])
                import os
                import signal

                try:
                    os.kill(pid, signal.SIGTERM)
                    self.notify(f"Sent SIGTERM to PID {pid}")
                except ProcessLookupError:
                    self.notify(f"PID {pid} not found")
                except PermissionError:
                    self.notify(f"Permission denied for PID {pid}")
                self.action_refresh()


def main():
    app = ClaudemonApp()
    app.run()


if __name__ == "__main__":
    main()
