import asyncio

from textual import work
from textual.app import ComposeResult
from textual.containers import Vertical
from textual.screen import Screen
from textual.widgets import Footer, Header

from runpod_tui.api import RunPodAPI
from runpod_tui.screens.confirm import ConfirmScreen
from runpod_tui.screens.create_pod import CreatePodScreen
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
        try:
            pods = await asyncio.to_thread(self.api.get_pods)
            self._pods = pods
            table = self.query_one(PodTable)
            table.load_pods(pods)
            status = self.query_one(StatusBar)
            status.message = f"{len(pods)} pod{'s' if len(pods) != 1 else ''}"
        except Exception as e:
            self.notify(f"Refresh failed: {e}", severity="error")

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
        try:
            self.query_one(StatusBar).message = "Starting pod..."
            await asyncio.to_thread(self.api.start_pod, pod_id)
        except Exception as e:
            self.notify(f"Start failed: {e}", severity="error")
        finally:
            self.refresh_pods()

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
        try:
            self.query_one(StatusBar).message = "Stopping pod..."
            await asyncio.to_thread(self.api.stop_pod, pod_id)
        except Exception as e:
            self.notify(f"Stop failed: {e}", severity="error")
        finally:
            self.refresh_pods()

    @work
    async def action_restart_pod(self) -> None:
        pod_id = self._get_selected_id()
        if not pod_id:
            return
        try:
            self.query_one(StatusBar).message = "Restarting pod..."
            await asyncio.to_thread(self.api.restart_pod, pod_id)
        except Exception as e:
            self.notify(f"Restart failed: {e}", severity="error")
        finally:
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
        try:
            self.query_one(StatusBar).message = "Deleting pod..."
            await asyncio.to_thread(self.api.terminate_pod, pod_id)
        except Exception as e:
            self.notify(f"Delete failed: {e}", severity="error")
        finally:
            self.refresh_pods()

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

    def action_refresh(self) -> None:
        self.refresh_pods()
