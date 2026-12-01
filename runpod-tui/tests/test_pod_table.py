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


async def test_pod_table_loads_data():
    app = PodTableApp()
    async with app.run_test() as _pilot:
        table = app.query_one(PodTable)
        table.load_pods(SAMPLE_PODS)
        assert table.row_count == 2


async def test_pod_table_empty():
    app = PodTableApp()
    async with app.run_test() as _pilot:
        table = app.query_one(PodTable)
        table.load_pods([])
        assert table.row_count == 0
