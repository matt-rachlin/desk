---
doc_id: 2026-03-01-runpod-tui-plan
title: RunPod TUI Implementation Plan
zone: code
kind: plan
status: active
owner: m
created: '2026-03-01'
last_updated: '2026-03-01'
last_verified: '2026-07-09'
tags:
- code
- plan
- staging
- runpod-tui
- plans
depends_on:
- kind: doc
  target: 2026-03-01-runpod-tui-design
---
# RunPod TUI Implementation Plan

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Build a terminal UI for managing RunPod GPU pods using Python + Textual + RunPod Python SDK.

**Architecture:** Textual app with tabbed screens (Pods primary, GPUs/Templates/Volumes read-only). Async API layer wraps the sync `runpod` SDK via `asyncio.to_thread`. Auto-polling refreshes pod state every 10 seconds.

**Tech Stack:** Python 3.13, Textual >=3, runpod SDK 1.8.1, uv, ruff, pytest, textual-dev

---

### Task 1: Scaffold project

**Files:**
- Run: `scripts/new-project tui-python runpod-tui "TUI for managing RunPod GPU pods"`

**Step 1: Scaffold from template**

Run:
```bash
cd ~/dev && scripts/new-project tui-python runpod-tui "TUI for managing RunPod GPU pods"
```

The working directory for ALL subsequent tasks is `~/dev/projects/runpod-tui`.

**Step 2: Add runpod dependency**

Run:
```bash
cd ~/dev/projects/runpod-tui && uv add runpod
```

**Step 3: Create the directory structure**

Create empty files for the module structure:
```bash
mkdir -p src/runpod_tui/screens src/runpod_tui/widgets
touch src/runpod_tui/screens/__init__.py
touch src/runpod_tui/widgets/__init__.py
touch src/runpod_tui/api.py
touch src/runpod_tui/screens/pods.py
touch src/runpod_tui/screens/gpus.py
touch src/runpod_tui/screens/templates.py
touch src/runpod_tui/screens/volumes.py
touch src/runpod_tui/widgets/pod_table.py
touch src/runpod_tui/widgets/pod_detail.py
touch src/runpod_tui/widgets/status_bar.py
touch src/runpod_tui/widgets/action_bar.py
```

**Step 4: Verify it runs**

Run: `uv run runpod-tui`
Expected: Textual app opens with scaffold "Hello" screen. Press `q` to quit.

**Step 5: Commit**

```bash
git add -A
git commit -m "feat: scaffold runpod-tui project with directory structure"
```

---

### Task 2: API layer

**Files:**
- Create: `src/runpod_tui/api.py`
- Test: `tests/test_api.py`

**Step 1: Write failing tests for the API wrapper**

Create `tests/test_api.py`:
```python
from unittest.mock import patch, MagicMock
import pytest
from runpod_tui.api import RunPodAPI


@pytest.fixture
def api():
    return RunPodAPI(api_key="test-key")


def test_api_sets_key(api):
    assert api.api_key == "test-key"


def test_api_from_env():
    with patch.dict("os.environ", {"RUNPOD_API_KEY": "env-key"}):
        api = RunPodAPI()
        assert api.api_key == "env-key"


def test_api_no_key_raises():
    with patch.dict("os.environ", {}, clear=True):
        with pytest.raises(ValueError, match="API key"):
            RunPodAPI()


@patch("runpod_tui.api.runpod")
def test_get_pods(mock_runpod, api):
    mock_runpod.get_pods.return_value = [
        {"id": "pod1", "name": "test-pod", "desiredStatus": "RUNNING"}
    ]
    pods = api.get_pods()
    assert len(pods) == 1
    assert pods[0]["name"] == "test-pod"
    mock_runpod.get_pods.assert_called_once()


@patch("runpod_tui.api.runpod")
def test_get_gpus(mock_runpod, api):
    mock_runpod.get_gpus.return_value = [
        {"id": "NVIDIA A100 80GB PCIe", "displayName": "A100 80GB", "memoryInGb": 80}
    ]
    gpus = api.get_gpus()
    assert len(gpus) == 1
    assert gpus[0]["displayName"] == "A100 80GB"


@patch("runpod_tui.api.runpod")
def test_stop_pod(mock_runpod, api):
    api.stop_pod("pod1")
    mock_runpod.stop_pod.assert_called_once_with("pod1")


@patch("runpod_tui.api.runpod")
def test_start_pod(mock_runpod, api):
    api.start_pod("pod1")
    mock_runpod.resume_pod.assert_called_once_with("pod1", gpu_count=1)


@patch("runpod_tui.api.runpod")
def test_terminate_pod(mock_runpod, api):
    api.terminate_pod("pod1")
    mock_runpod.terminate_pod.assert_called_once_with("pod1")
```

**Step 2: Run tests to verify they fail**

Run: `uv run pytest tests/test_api.py -v`
Expected: FAIL — `runpod_tui.api` has no `RunPodAPI` class.

**Step 3: Implement the API layer**

Write `src/runpod_tui/api.py`:
```python
import os

import runpod


class RunPodAPI:
    def __init__(self, api_key: str | None = None):
        self.api_key = api_key or os.environ.get("RUNPOD_API_KEY")
        if not self.api_key:
            raise ValueError("API key required: set RUNPOD_API_KEY or pass api_key")
        runpod.api_key = self.api_key

    def get_pods(self) -> list[dict]:
        return runpod.get_pods()

    def get_pod(self, pod_id: str) -> dict:
        return runpod.get_pod(pod_id)

    def create_pod(
        self,
        name: str,
        image_name: str,
        gpu_type_id: str,
        gpu_count: int = 1,
        volume_in_gb: int = 0,
        container_disk_in_gb: int = 20,
        ports: str | None = None,
        env: dict | None = None,
    ) -> dict:
        kwargs = {
            "name": name,
            "image_name": image_name,
            "gpu_type_id": gpu_type_id,
            "gpu_count": gpu_count,
            "container_disk_in_gb": container_disk_in_gb,
        }
        if volume_in_gb:
            kwargs["volume_in_gb"] = volume_in_gb
        if ports:
            kwargs["ports"] = ports
        if env:
            kwargs["env"] = env
        return runpod.create_pod(**kwargs)

    def stop_pod(self, pod_id: str) -> dict:
        return runpod.stop_pod(pod_id)

    def start_pod(self, pod_id: str, gpu_count: int = 1) -> dict:
        return runpod.resume_pod(pod_id, gpu_count=gpu_count)

    def terminate_pod(self, pod_id: str) -> dict:
        return runpod.terminate_pod(pod_id)

    def restart_pod(self, pod_id: str) -> dict:
        self.stop_pod(pod_id)
        return self.start_pod(pod_id)

    def get_gpus(self) -> list[dict]:
        return runpod.get_gpus()

    def get_gpu(self, gpu_id: str) -> dict:
        return runpod.get_gpu(gpu_id)

    def get_user(self) -> dict:
        return runpod.get_user()
```

**Step 4: Run tests to verify they pass**

Run: `uv run pytest tests/test_api.py -v`
Expected: All PASS.

**Step 5: Commit**

```bash
git add src/runpod_tui/api.py tests/test_api.py
git commit -m "feat: add RunPodAPI wrapper around runpod SDK"
```

---

### Task 3: Status bar widget

**Files:**
- Create: `src/runpod_tui/widgets/status_bar.py`
- Test: `tests/test_widgets.py`

**Step 1: Write failing test**

Create `tests/test_widgets.py`:
```python
import pytest
from textual.app import App, ComposeResult

from runpod_tui.widgets.status_bar import StatusBar


class StatusBarApp(App):
    def compose(self) -> ComposeResult:
        yield StatusBar()


@pytest.mark.asyncio
async def test_status_bar_renders():
    app = StatusBarApp()
    async with app.run_test() as pilot:
        bar = app.query_one(StatusBar)
        assert bar is not None


@pytest.mark.asyncio
async def test_status_bar_update_balance():
    app = StatusBarApp()
    async with app.run_test() as pilot:
        bar = app.query_one(StatusBar)
        bar.balance = 42.17
        assert "42.17" in bar.balance_label.renderable
```

**Step 2: Run tests to verify they fail**

Run: `uv run pytest tests/test_widgets.py -v`
Expected: FAIL — module not found.

**Step 3: Implement StatusBar**

Write `src/runpod_tui/widgets/status_bar.py`:
```python
from textual.app import ComposeResult
from textual.containers import Horizontal
from textual.reactive import reactive
from textual.widget import Widget
from textual.widgets import Label


class StatusBar(Widget):
    DEFAULT_CSS = """
    StatusBar {
        dock: bottom;
        height: 1;
        background: $primary-background;
        color: $text;
    }
    StatusBar Horizontal {
        width: 1fr;
    }
    StatusBar .balance {
        text-align: right;
        width: auto;
        margin-right: 1;
    }
    StatusBar .refresh-indicator {
        text-align: right;
        width: auto;
        margin-right: 1;
    }
    StatusBar .status-message {
        width: 1fr;
        margin-left: 1;
    }
    """

    balance: reactive[float | None] = reactive(None)
    message: reactive[str] = reactive("")
    refresh_seconds: reactive[int] = reactive(10)

    def compose(self) -> ComposeResult:
        with Horizontal():
            yield Label("", classes="status-message", id="status-message")
            yield Label("", classes="balance", id="balance-label")
            yield Label("↻ 10s", classes="refresh-indicator", id="refresh-indicator")

    @property
    def balance_label(self) -> Label:
        return self.query_one("#balance-label", Label)

    def watch_balance(self, value: float | None) -> None:
        label = self.query_one("#balance-label", Label)
        label.update(f"${value:.2f}" if value is not None else "")

    def watch_message(self, value: str) -> None:
        self.query_one("#status-message", Label).update(value)
```

**Step 4: Add pytest-asyncio dependency**

Run: `uv add --group dev pytest-asyncio`

**Step 5: Run tests**

Run: `uv run pytest tests/test_widgets.py -v`
Expected: PASS.

**Step 6: Commit**

```bash
git add src/runpod_tui/widgets/status_bar.py tests/test_widgets.py
git commit -m "feat: add StatusBar widget with balance display"
```

---

### Task 4: Pod table widget

**Files:**
- Create: `src/runpod_tui/widgets/pod_table.py`
- Test: `tests/test_pod_table.py`

**Step 1: Write failing test**

Create `tests/test_pod_table.py`:
```python
import pytest
from textual.app import App, ComposeResult

from runpod_tui.widgets.pod_table import PodTable


SAMPLE_PODS = [
    {
        "id": "pod1",
        "name": "training-run",
        "desiredStatus": "RUNNING",
        "runtime": {"uptimeInSeconds": 8040, "gpus": [{"displayName": "A100 80GB"}]},
        "machine": {"gpuDisplayName": "A100 80GB"},
        "costPerHr": 1.64,
    },
    {
        "id": "pod2",
        "name": "inference-api",
        "desiredStatus": "EXITED",
        "runtime": None,
        "machine": {"gpuDisplayName": "RTX 4090"},
        "costPerHr": 0.44,
    },
]


class PodTableApp(App):
    def compose(self) -> ComposeResult:
        yield PodTable()


@pytest.mark.asyncio
async def test_pod_table_loads_data():
    app = PodTableApp()
    async with app.run_test() as pilot:
        table = app.query_one(PodTable)
        table.load_pods(SAMPLE_PODS)
        assert table.row_count == 2


@pytest.mark.asyncio
async def test_pod_table_empty():
    app = PodTableApp()
    async with app.run_test() as pilot:
        table = app.query_one(PodTable)
        table.load_pods([])
        assert table.row_count == 0
```

**Step 2: Run to verify fail**

Run: `uv run pytest tests/test_pod_table.py -v`
Expected: FAIL.

**Step 3: Implement PodTable**

Write `src/runpod_tui/widgets/pod_table.py`:
```python
from textual.message import Message
from textual.widgets import DataTable


def format_uptime(seconds: int | None) -> str:
    if seconds is None or seconds <= 0:
        return "-"
    hours, remainder = divmod(seconds, 3600)
    minutes = remainder // 60
    if hours > 0:
        return f"{hours}h {minutes}m"
    return f"{minutes}m"


def extract_gpu_name(pod: dict) -> str:
    runtime = pod.get("runtime")
    if runtime and runtime.get("gpus"):
        return runtime["gpus"][0].get("displayName", "?")
    machine = pod.get("machine")
    if machine:
        return machine.get("gpuDisplayName", "?")
    return "?"


class PodTable(DataTable):
    class PodSelected(Message):
        def __init__(self, pod_id: str) -> None:
            super().__init__()
            self.pod_id = pod_id

    DEFAULT_CSS = """
    PodTable {
        height: 1fr;
    }
    """

    COLUMNS = ("Name", "GPU", "Status", "Uptime", "$/hr")

    def __init__(self, **kwargs) -> None:
        super().__init__(cursor_type="row", zebra_stripes=True, **kwargs)
        self._pod_ids: list[str] = []

    def on_mount(self) -> None:
        for col in self.COLUMNS:
            self.add_column(col, key=col.lower())

    def load_pods(self, pods: list[dict]) -> None:
        self.clear()
        self._pod_ids = []
        for pod in pods:
            uptime = None
            if pod.get("runtime"):
                uptime = pod["runtime"].get("uptimeInSeconds")
            cost = pod.get("costPerHr", 0)
            self.add_row(
                pod.get("name", "?"),
                extract_gpu_name(pod),
                pod.get("desiredStatus", "?"),
                format_uptime(uptime),
                f"{cost:.2f}" if cost else "-",
                key=pod["id"],
            )
            self._pod_ids.append(pod["id"])

    def on_data_table_row_highlighted(self, event: DataTable.RowHighlighted) -> None:
        if event.row_key and event.row_key.value:
            self.post_message(self.PodSelected(event.row_key.value))

    @property
    def selected_pod_id(self) -> str | None:
        if self.cursor_row is not None and self.cursor_row < len(self._pod_ids):
            return self._pod_ids[self.cursor_row]
        return None
```

**Step 4: Run tests**

Run: `uv run pytest tests/test_pod_table.py -v`
Expected: PASS.

**Step 5: Commit**

```bash
git add src/runpod_tui/widgets/pod_table.py tests/test_pod_table.py
git commit -m "feat: add PodTable DataTable widget"
```

---

### Task 5: Pod detail widget

**Files:**
- Create: `src/runpod_tui/widgets/pod_detail.py`
- Test: `tests/test_pod_detail.py`

**Step 1: Write failing test**

Create `tests/test_pod_detail.py`:
```python
import pytest
from textual.app import App, ComposeResult

from runpod_tui.widgets.pod_detail import PodDetail


SAMPLE_POD = {
    "id": "pod1",
    "name": "training-run",
    "desiredStatus": "RUNNING",
    "imageName": "pytorch/pytorch:latest",
    "runtime": {
        "uptimeInSeconds": 8040,
        "gpus": [{"displayName": "A100 80GB"}],
        "ports": [{"ip": "1.2.3.4", "isIpPublic": True, "privatePort": 8888, "publicPort": 18888, "type": "http"}],
    },
    "machine": {"gpuDisplayName": "A100 80GB"},
    "volumeInGb": 50,
    "containerDiskInGb": 20,
    "costPerHr": 1.64,
}


class PodDetailApp(App):
    def compose(self) -> ComposeResult:
        yield PodDetail()


@pytest.mark.asyncio
async def test_pod_detail_show():
    app = PodDetailApp()
    async with app.run_test() as pilot:
        detail = app.query_one(PodDetail)
        detail.show_pod(SAMPLE_POD)
        # Check that content was rendered
        content = detail.render_pod(SAMPLE_POD)
        assert "training-run" in content
        assert "A100 80GB" in content
        assert "pytorch/pytorch:latest" in content


@pytest.mark.asyncio
async def test_pod_detail_clear():
    app = PodDetailApp()
    async with app.run_test() as pilot:
        detail = app.query_one(PodDetail)
        detail.show_pod(None)
```

**Step 2: Run to verify fail**

Run: `uv run pytest tests/test_pod_detail.py -v`
Expected: FAIL.

**Step 3: Implement PodDetail**

Write `src/runpod_tui/widgets/pod_detail.py`:
```python
from textual.widgets import Static


class PodDetail(Static):
    DEFAULT_CSS = """
    PodDetail {
        height: auto;
        max-height: 10;
        padding: 0 1;
        border-top: solid $primary;
    }
    """

    def __init__(self, **kwargs) -> None:
        super().__init__("No pod selected", **kwargs)

    def show_pod(self, pod: dict | None) -> None:
        if pod is None:
            self.update("No pod selected")
            return
        self.update(self.render_pod(pod))

    @staticmethod
    def render_pod(pod: dict) -> str:
        name = pod.get("name", "?")
        pod_id = pod.get("id", "?")
        status = pod.get("desiredStatus", "?")
        image = pod.get("imageName", "?")
        cost = pod.get("costPerHr", 0)

        gpu = "?"
        runtime = pod.get("runtime")
        if runtime and runtime.get("gpus"):
            gpu = runtime["gpus"][0].get("displayName", "?")
        elif pod.get("machine"):
            gpu = pod["machine"].get("gpuDisplayName", "?")

        vol = pod.get("volumeInGb", 0)
        disk = pod.get("containerDiskInGb", 0)

        uptime_s = runtime.get("uptimeInSeconds", 0) if runtime else 0
        session_cost = (uptime_s / 3600) * cost if cost and uptime_s else 0

        lines = [
            f"Pod: {name}  │  GPU: {gpu}  │  Status: {status}  │  ID: {pod_id}",
            f"Image: {image}",
            f"Volume: {vol} GB  │  Container Disk: {disk} GB",
            f"Cost: ${cost:.2f}/hr  │  Session: ${session_cost:.2f}",
        ]

        # Ports
        if runtime and runtime.get("ports"):
            ports = ", ".join(
                f"{p.get('privatePort', '?')}/{p.get('type', '?')}"
                for p in runtime["ports"]
            )
            lines.insert(2, f"Ports: {ports}")

        return "\n".join(lines)
```

**Step 4: Run tests**

Run: `uv run pytest tests/test_pod_detail.py -v`
Expected: PASS.

**Step 5: Commit**

```bash
git add src/runpod_tui/widgets/pod_detail.py tests/test_pod_detail.py
git commit -m "feat: add PodDetail widget"
```

---

### Task 6: Pods screen (main screen)

**Files:**
- Create: `src/runpod_tui/screens/pods.py`
- Modify: `src/runpod_tui/app.py`

**Step 1: Implement PodsScreen**

Write `src/runpod_tui/screens/pods.py`:
```python
import asyncio

from textual import work
from textual.app import ComposeResult
from textual.containers import Vertical
from textual.screen import Screen
from textual.widgets import Footer, Header

from runpod_tui.api import RunPodAPI
from runpod_tui.widgets.pod_detail import PodDetail
from runpod_tui.widgets.pod_table import PodTable
from runpod_tui.widgets.status_bar import StatusBar


class PodsScreen(Screen):
    BINDINGS = [
        ("s", "start_pod", "Start"),
        ("x", "stop_pod", "Stop"),
        ("r", "restart_pod", "Restart"),
        ("d", "delete_pod", "Delete"),
        ("c", "create_pod", "Create"),
        ("shift+r", "refresh", "Refresh"),
    ]

    DEFAULT_CSS = """
    PodsScreen {
        layout: vertical;
    }
    """

    def __init__(self, api: RunPodAPI) -> None:
        super().__init__()
        self.api = api
        self._pods: list[dict] = []
        self._selected_pod: dict | None = None

    def compose(self) -> ComposeResult:
        yield Header()
        with Vertical():
            yield PodTable(id="pod-table")
            yield PodDetail(id="pod-detail")
        yield StatusBar(id="status-bar")
        yield Footer()

    def on_mount(self) -> None:
        self.refresh_pods()
        self.set_interval(10, self.refresh_pods)
        self.load_balance()

    @work(exclusive=True, group="refresh")
    async def refresh_pods(self) -> None:
        pods = await asyncio.to_thread(self.api.get_pods)
        self._pods = pods
        table = self.query_one(PodTable)
        table.load_pods(pods)
        status = self.query_one(StatusBar)
        status.message = f"{len(pods)} pod{'s' if len(pods) != 1 else ''}"

    @work(group="balance")
    async def load_balance(self) -> None:
        try:
            user = await asyncio.to_thread(self.api.get_user)
            balance = user.get("currentBalance", user.get("creditBalance"))
            if balance is not None:
                self.query_one(StatusBar).balance = float(balance)
        except Exception:
            pass

    def on_pod_table_pod_selected(self, event: PodTable.PodSelected) -> None:
        pod = next((p for p in self._pods if p["id"] == event.pod_id), None)
        self._selected_pod = pod
        self.query_one(PodDetail).show_pod(pod)

    def _get_selected_id(self) -> str | None:
        table = self.query_one(PodTable)
        return table.selected_pod_id

    @work
    async def action_start_pod(self) -> None:
        pod_id = self._get_selected_id()
        if not pod_id:
            return
        self.query_one(StatusBar).message = "Starting pod..."
        await asyncio.to_thread(self.api.start_pod, pod_id)
        self.refresh_pods()

    @work
    async def action_stop_pod(self) -> None:
        pod_id = self._get_selected_id()
        if not pod_id:
            return
        self.query_one(StatusBar).message = "Stopping pod..."
        await asyncio.to_thread(self.api.stop_pod, pod_id)
        self.refresh_pods()

    @work
    async def action_restart_pod(self) -> None:
        pod_id = self._get_selected_id()
        if not pod_id:
            return
        self.query_one(StatusBar).message = "Restarting pod..."
        await asyncio.to_thread(self.api.restart_pod, pod_id)
        self.refresh_pods()

    @work
    async def action_delete_pod(self) -> None:
        pod_id = self._get_selected_id()
        if not pod_id:
            return
        self.query_one(StatusBar).message = "Deleting pod..."
        await asyncio.to_thread(self.api.terminate_pod, pod_id)
        self.refresh_pods()

    def action_create_pod(self) -> None:
        self.app.push_screen("create_pod")

    def action_refresh(self) -> None:
        self.refresh_pods()
```

**Step 2: Implement the main app**

Rewrite `src/runpod_tui/app.py`:
```python
import os

from textual.app import App

from runpod_tui.api import RunPodAPI
from runpod_tui.screens.pods import PodsScreen


class RunPodApp(App):
    TITLE = "RunPod"
    BINDINGS = [
        ("1", "switch_tab('pods')", "Pods"),
        ("2", "switch_tab('gpus')", "GPUs"),
        ("3", "switch_tab('templates')", "Templates"),
        ("4", "switch_tab('volumes')", "Volumes"),
        ("q", "quit", "Quit"),
    ]

    def __init__(self) -> None:
        super().__init__()
        api_key = os.environ.get("RUNPOD_API_KEY")
        if not api_key:
            raise SystemExit("Set RUNPOD_API_KEY environment variable")
        self.api = RunPodAPI(api_key=api_key)

    def on_mount(self) -> None:
        self.push_screen(PodsScreen(self.api))

    def action_switch_tab(self, tab: str) -> None:
        if tab == "pods":
            self.switch_screen(PodsScreen(self.api))
        # gpus, templates, volumes added in later tasks


def main():
    app = RunPodApp()
    app.run()


if __name__ == "__main__":
    main()
```

**Step 3: Smoke test**

Run: `RUNPOD_API_KEY=<key> uv run runpod-tui`
Expected: App renders with pod list, detail panel, status bar. Pods populate from API.

**Step 4: Commit**

```bash
git add src/runpod_tui/screens/pods.py src/runpod_tui/app.py
git commit -m "feat: add PodsScreen and wire up main app"
```

---

### Task 7: Confirmation dialogs for destructive actions

**Files:**
- Create: `src/runpod_tui/screens/confirm.py`
- Modify: `src/runpod_tui/screens/pods.py`

**Step 1: Implement ConfirmScreen**

Write `src/runpod_tui/screens/confirm.py`:
```python
from textual.app import ComposeResult
from textual.containers import Horizontal, Vertical
from textual.screen import ModalScreen
from textual.widgets import Button, Label


class ConfirmScreen(ModalScreen[bool]):
    DEFAULT_CSS = """
    ConfirmScreen {
        align: center middle;
    }
    ConfirmScreen > Vertical {
        width: 50;
        height: auto;
        border: thick $primary;
        background: $surface;
        padding: 1 2;
    }
    ConfirmScreen Horizontal {
        width: 100%;
        height: auto;
        align: center middle;
        margin-top: 1;
    }
    ConfirmScreen Button {
        margin: 0 1;
    }
    """

    def __init__(self, message: str) -> None:
        super().__init__()
        self._message = message

    def compose(self) -> ComposeResult:
        with Vertical():
            yield Label(self._message)
            with Horizontal():
                yield Button("Confirm", variant="error", id="confirm")
                yield Button("Cancel", variant="primary", id="cancel")

    def on_button_pressed(self, event: Button.Pressed) -> None:
        self.dismiss(event.button.id == "confirm")
```

**Step 2: Update PodsScreen to use confirmation for stop and delete**

In `src/runpod_tui/screens/pods.py`, update `action_stop_pod` and `action_delete_pod` to push a ConfirmScreen first, and execute the action in the callback. Replace the `@work` decorated methods:

```python
def action_stop_pod(self) -> None:
    pod_id = self._get_selected_id()
    if not pod_id:
        return
    name = self._selected_pod.get("name", pod_id) if self._selected_pod else pod_id
    self.app.push_screen(
        ConfirmScreen(f"Stop pod '{name}'?"),
        callback=lambda confirmed: self._do_stop(pod_id) if confirmed else None,
    )

@work
async def _do_stop(self, pod_id: str) -> None:
    self.query_one(StatusBar).message = "Stopping pod..."
    await asyncio.to_thread(self.api.stop_pod, pod_id)
    self.refresh_pods()

def action_delete_pod(self) -> None:
    pod_id = self._get_selected_id()
    if not pod_id:
        return
    name = self._selected_pod.get("name", pod_id) if self._selected_pod else pod_id
    self.app.push_screen(
        ConfirmScreen(f"Permanently delete pod '{name}'? This cannot be undone."),
        callback=lambda confirmed: self._do_delete(pod_id) if confirmed else None,
    )

@work
async def _do_delete(self, pod_id: str) -> None:
    self.query_one(StatusBar).message = "Deleting pod..."
    await asyncio.to_thread(self.api.terminate_pod, pod_id)
    self.refresh_pods()
```

**Step 3: Smoke test**

Run the app, press `x` or `d` on a pod. Confirm dialog should appear.

**Step 4: Commit**

```bash
git add src/runpod_tui/screens/confirm.py src/runpod_tui/screens/pods.py
git commit -m "feat: add confirmation dialogs for stop and delete"
```

---

### Task 8: Create pod dialog

**Files:**
- Create: `src/runpod_tui/screens/create_pod.py`
- Modify: `src/runpod_tui/app.py` (register screen)

**Step 1: Implement CreatePodScreen**

Write `src/runpod_tui/screens/create_pod.py`:
```python
import asyncio

from textual import work
from textual.app import ComposeResult
from textual.containers import Vertical
from textual.screen import ModalScreen
from textual.widgets import Button, Input, Label, Select


class CreatePodScreen(ModalScreen[dict | None]):
    DEFAULT_CSS = """
    CreatePodScreen {
        align: center middle;
    }
    CreatePodScreen > Vertical {
        width: 70;
        height: auto;
        max-height: 80%;
        border: thick $primary;
        background: $surface;
        padding: 1 2;
    }
    CreatePodScreen Label {
        margin-top: 1;
    }
    CreatePodScreen Input {
        margin-bottom: 0;
    }
    CreatePodScreen Button {
        margin-top: 1;
        margin-right: 1;
    }
    """

    def __init__(self, api) -> None:
        super().__init__()
        self.api = api
        self._gpu_options: list[tuple[str, str]] = []

    def compose(self) -> ComposeResult:
        with Vertical():
            yield Label("Create Pod", id="title")
            yield Label("Name")
            yield Input(placeholder="my-pod", id="name")
            yield Label("GPU Type")
            yield Select([], prompt="Loading GPUs...", id="gpu-type")
            yield Label("Image")
            yield Input(placeholder="runpod/pytorch:latest", id="image", value="runpod/pytorch:2.1.0-py3.10-cuda11.8.0-devel-ubuntu22.04")
            yield Label("Container Disk (GB)")
            yield Input(placeholder="20", id="container-disk", value="20")
            yield Label("Volume (GB, 0 for none)")
            yield Input(placeholder="0", id="volume", value="0")
            yield Label("Ports (e.g. 8888/http,22/tcp)")
            yield Input(placeholder="8888/http", id="ports")
            yield Button("Create", variant="primary", id="create")
            yield Button("Cancel", id="cancel")

    def on_mount(self) -> None:
        self.load_gpus()

    @work
    async def load_gpus(self) -> None:
        gpus = await asyncio.to_thread(self.api.get_gpus)
        options = [(f"{g['displayName']} ({g['memoryInGb']}GB)", g["id"]) for g in gpus]
        self._gpu_options = options
        select = self.query_one("#gpu-type", Select)
        select.set_options(options)

    def on_button_pressed(self, event: Button.Pressed) -> None:
        if event.button.id == "cancel":
            self.dismiss(None)
        elif event.button.id == "create":
            name = self.query_one("#name", Input).value.strip()
            gpu = self.query_one("#gpu-type", Select).value
            image = self.query_one("#image", Input).value.strip()
            disk = self.query_one("#container-disk", Input).value.strip()
            volume = self.query_one("#volume", Input).value.strip()
            ports = self.query_one("#ports", Input).value.strip()

            if not name or gpu is Select.BLANK or not image:
                self.notify("Name, GPU, and Image are required", severity="error")
                return

            self.dismiss({
                "name": name,
                "gpu_type_id": str(gpu),
                "image_name": image,
                "container_disk_in_gb": int(disk) if disk else 20,
                "volume_in_gb": int(volume) if volume else 0,
                "ports": ports or None,
            })
```

**Step 2: Wire up in PodsScreen**

Update `action_create_pod` in `src/runpod_tui/screens/pods.py`:
```python
def action_create_pod(self) -> None:
    self.app.push_screen(
        CreatePodScreen(self.api),
        callback=self._on_create_pod_result,
    )

@work
async def _on_create_pod_result(self, result: dict | None) -> None:
    if result is None:
        return
    self.query_one(StatusBar).message = "Creating pod..."
    try:
        await asyncio.to_thread(self.api.create_pod, **result)
        self.notify("Pod created", severity="information")
    except Exception as e:
        self.notify(f"Failed: {e}", severity="error")
    self.refresh_pods()
```

Add import for `CreatePodScreen` at top of pods.py:
```python
from runpod_tui.screens.create_pod import CreatePodScreen
```

**Step 3: Smoke test**

Run the app, press `c`. Create pod dialog should appear with GPU dropdown populated.

**Step 4: Commit**

```bash
git add src/runpod_tui/screens/create_pod.py src/runpod_tui/screens/pods.py
git commit -m "feat: add create pod dialog"
```

---

### Task 9: GPU list screen (read-only)

**Files:**
- Create: `src/runpod_tui/screens/gpus.py`
- Modify: `src/runpod_tui/app.py`

**Step 1: Implement GPUsScreen**

Write `src/runpod_tui/screens/gpus.py`:
```python
import asyncio

from textual import work
from textual.app import ComposeResult
from textual.screen import Screen
from textual.widgets import DataTable, Footer, Header

from runpod_tui.api import RunPodAPI


class GPUsScreen(Screen):
    DEFAULT_CSS = """
    GPUsScreen DataTable {
        height: 1fr;
    }
    """

    def __init__(self, api: RunPodAPI) -> None:
        super().__init__()
        self.api = api

    def compose(self) -> ComposeResult:
        yield Header()
        yield DataTable(id="gpu-table", cursor_type="row", zebra_stripes=True)
        yield Footer()

    def on_mount(self) -> None:
        table = self.query_one(DataTable)
        table.add_columns("GPU", "VRAM (GB)", "ID")
        self.load_gpus()

    @work
    async def load_gpus(self) -> None:
        gpus = await asyncio.to_thread(self.api.get_gpus)
        table = self.query_one(DataTable)
        table.clear()
        for gpu in sorted(gpus, key=lambda g: g.get("memoryInGb", 0), reverse=True):
            table.add_row(
                gpu.get("displayName", "?"),
                str(gpu.get("memoryInGb", "?")),
                gpu.get("id", "?"),
            )
```

**Step 2: Wire up tab switching in app.py**

Update `action_switch_tab` in `src/runpod_tui/app.py`:
```python
from runpod_tui.screens.gpus import GPUsScreen

def action_switch_tab(self, tab: str) -> None:
    if tab == "pods":
        self.switch_screen(PodsScreen(self.api))
    elif tab == "gpus":
        self.switch_screen(GPUsScreen(self.api))
```

**Step 3: Smoke test**

Run app, press `2`. GPU list should appear sorted by VRAM.

**Step 4: Commit**

```bash
git add src/runpod_tui/screens/gpus.py src/runpod_tui/app.py
git commit -m "feat: add GPU list screen"
```

---

### Task 10: Templates and Volumes screens (read-only)

**Files:**
- Create: `src/runpod_tui/screens/templates.py`
- Create: `src/runpod_tui/screens/volumes.py`
- Modify: `src/runpod_tui/app.py`

**Step 1: Implement TemplatesScreen**

Write `src/runpod_tui/screens/templates.py`:
```python
import asyncio

from textual import work
from textual.app import ComposeResult
from textual.screen import Screen
from textual.widgets import DataTable, Footer, Header

from runpod_tui.api import RunPodAPI


class TemplatesScreen(Screen):
    def __init__(self, api: RunPodAPI) -> None:
        super().__init__()
        self.api = api

    def compose(self) -> ComposeResult:
        yield Header()
        yield DataTable(id="tpl-table", cursor_type="row", zebra_stripes=True)
        yield Footer()

    def on_mount(self) -> None:
        table = self.query_one(DataTable)
        table.add_columns("Name", "Image", "ID")
        self.load_templates()

    @work
    async def load_templates(self) -> None:
        try:
            tpls = await asyncio.to_thread(self.api.get_templates)
        except Exception:
            tpls = []
        table = self.query_one(DataTable)
        table.clear()
        for tpl in tpls:
            table.add_row(
                tpl.get("name", "?"),
                tpl.get("imageName", "?"),
                tpl.get("id", "?"),
            )
```

Note: Add `get_templates` to api.py:
```python
def get_templates(self) -> list[dict]:
    return runpod.get_templates() if hasattr(runpod, "get_templates") else []
```

**Step 2: Implement VolumesScreen**

Write `src/runpod_tui/screens/volumes.py`:
```python
import asyncio

from textual import work
from textual.app import ComposeResult
from textual.screen import Screen
from textual.widgets import DataTable, Footer, Header

from runpod_tui.api import RunPodAPI


class VolumesScreen(Screen):
    def __init__(self, api: RunPodAPI) -> None:
        super().__init__()
        self.api = api

    def compose(self) -> ComposeResult:
        yield Header()
        yield DataTable(id="vol-table", cursor_type="row", zebra_stripes=True)
        yield Footer()

    def on_mount(self) -> None:
        table = self.query_one(DataTable)
        table.add_columns("Name", "Size (GB)", "Datacenter", "ID")
        self.load_volumes()

    @work
    async def load_volumes(self) -> None:
        try:
            vols = await asyncio.to_thread(self.api.get_volumes)
        except Exception:
            vols = []
        table = self.query_one(DataTable)
        table.clear()
        for vol in vols:
            table.add_row(
                vol.get("name", "?"),
                str(vol.get("size", "?")),
                vol.get("dataCenterId", "?"),
                vol.get("id", "?"),
            )
```

Note: Add `get_volumes` to api.py:
```python
def get_volumes(self) -> list[dict]:
    return runpod.get_network_volumes() if hasattr(runpod, "get_network_volumes") else []
```

**Step 3: Wire up in app.py**

```python
from runpod_tui.screens.templates import TemplatesScreen
from runpod_tui.screens.volumes import VolumesScreen

def action_switch_tab(self, tab: str) -> None:
    if tab == "pods":
        self.switch_screen(PodsScreen(self.api))
    elif tab == "gpus":
        self.switch_screen(GPUsScreen(self.api))
    elif tab == "templates":
        self.switch_screen(TemplatesScreen(self.api))
    elif tab == "volumes":
        self.switch_screen(VolumesScreen(self.api))
```

**Step 4: Smoke test all tabs**

Run app, press `1` through `4`. Each tab should render its table.

**Step 5: Commit**

```bash
git add src/runpod_tui/screens/templates.py src/runpod_tui/screens/volumes.py src/runpod_tui/api.py src/runpod_tui/app.py
git commit -m "feat: add templates and volumes read-only screens"
```

---

### Task 11: Error handling and polish

**Files:**
- Modify: `src/runpod_tui/screens/pods.py`
- Modify: `src/runpod_tui/api.py`

**Step 1: Add error handling to API calls in PodsScreen**

Wrap all `@work` methods in try/except, show toast notifications on failure:

In `refresh_pods`:
```python
@work(exclusive=True, group="refresh")
async def refresh_pods(self) -> None:
    try:
        pods = await asyncio.to_thread(self.api.get_pods)
        self._pods = pods
        table = self.query_one(PodTable)
        table.load_pods(pods)
        status = self.query_one(StatusBar)
        status.message = f"{len(pods)} pod{'s' if len(pods) != 1 else ''}"
    except Exception as e:
        self.notify(f"Refresh failed: {e}", severity="error")
```

Apply the same pattern to `_do_stop`, `_do_delete`, `action_start_pod`, `action_restart_pod`.

**Step 2: Run lint**

Run: `uv run ruff check . && uv run ruff format --check .`
Fix any issues.

**Step 3: Run all tests**

Run: `uv run pytest -v`
Expected: All PASS.

**Step 4: Commit**

```bash
git add -u
git commit -m "feat: add error handling with toast notifications"
```

---

### Task 12: Final integration test

**Step 1: Manual smoke test checklist**

Run: `RUNPOD_API_KEY=<key> uv run runpod-tui`

Verify:
- [ ] Pod list loads and auto-refreshes
- [ ] Selecting a pod shows detail panel
- [ ] `s` starts a stopped pod
- [ ] `x` shows confirm, then stops a pod
- [ ] `d` shows confirm, then deletes a pod
- [ ] `c` opens create dialog with GPU dropdown
- [ ] `Shift+R` manually refreshes
- [ ] `2` shows GPU list
- [ ] `3` shows templates
- [ ] `4` shows volumes
- [ ] `1` returns to pods
- [ ] `q` quits
- [ ] Balance shows in status bar

**Step 2: Commit any final fixes**

```bash
git add -u
git commit -m "chore: final polish and fixes"
```
