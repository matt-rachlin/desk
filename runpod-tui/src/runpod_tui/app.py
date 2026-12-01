import os

from textual.app import App

from runpod_tui.api import RunPodAPI
from runpod_tui.screens.gpus import GPUsScreen
from runpod_tui.screens.pods import PodsScreen
from runpod_tui.screens.templates import TemplatesScreen
from runpod_tui.screens.volumes import VolumesScreen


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
        elif tab == "gpus":
            self.switch_screen(GPUsScreen(self.api))
        elif tab == "templates":
            self.switch_screen(TemplatesScreen(self.api))
        elif tab == "volumes":
            self.switch_screen(VolumesScreen(self.api))


def main():
    app = RunPodApp()
    app.run()


if __name__ == "__main__":
    main()
