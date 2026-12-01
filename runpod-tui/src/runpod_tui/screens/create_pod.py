import asyncio

from textual import work
from textual.app import ComposeResult
from textual.containers import Horizontal, Vertical, VerticalScroll
from textual.screen import ModalScreen
from textual.widgets import Button, Input, Label, Select


class CreatePodScreen(ModalScreen[dict | None]):
    DEFAULT_CSS = """
    CreatePodScreen {
        align: center middle;
    }
    CreatePodScreen > Vertical {
        width: 70;
        max-height: 80%;
        border: thick $primary;
        background: $surface;
    }
    CreatePodScreen VerticalScroll {
        padding: 1 2;
    }
    CreatePodScreen Label {
        margin-top: 1;
    }
    CreatePodScreen Input {
        margin-bottom: 0;
    }
    CreatePodScreen > Vertical > Horizontal {
        height: auto;
        padding: 1 2;
        dock: bottom;
    }
    CreatePodScreen Button {
        margin-right: 1;
    }
    """

    def __init__(self, api) -> None:
        super().__init__()
        self.api = api
        self._gpu_options: list[tuple[str, str]] = []

    def compose(self) -> ComposeResult:
        with Vertical():
            with VerticalScroll():
                yield Label("Create Pod", id="title")
                yield Label("Name")
                yield Input(placeholder="my-pod", id="name")
                yield Label("GPU Type")
                yield Select([], prompt="Loading GPUs...", id="gpu-type")
                yield Label("Image")
                yield Input(
                    placeholder="runpod/pytorch:latest",
                    id="image",
                    value="runpod/pytorch:2.1.0-py3.10-cuda11.8.0-devel-ubuntu22.04",
                )
                yield Label("Container Disk (GB)")
                yield Input(placeholder="20", id="container-disk", value="20")
                yield Label("Volume (GB, 0 for none)")
                yield Input(placeholder="0", id="volume", value="0")
                yield Label("Ports (e.g. 8888/http,22/tcp)")
                yield Input(placeholder="8888/http", id="ports")
            with Horizontal():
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

            try:
                disk_gb = int(disk) if disk else 20
                vol_gb = int(volume) if volume else 0
            except ValueError:
                self.notify("Disk and Volume must be numbers", severity="error")
                return

            self.dismiss(
                {
                    "name": name,
                    "gpu_type_id": str(gpu),
                    "image_name": image,
                    "container_disk_in_gb": disk_gb,
                    "volume_in_gb": vol_gb,
                    "ports": ports or None,
                }
            )
