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
