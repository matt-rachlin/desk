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
