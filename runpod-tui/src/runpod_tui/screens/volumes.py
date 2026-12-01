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
