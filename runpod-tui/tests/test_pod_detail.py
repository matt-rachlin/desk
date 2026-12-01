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
        "ports": [
            {
                "ip": "1.2.3.4",
                "isIpPublic": True,
                "privatePort": 8888,
                "publicPort": 18888,
                "type": "http",
            }
        ],
    },
    "machine": {"gpuDisplayName": "A100 80GB"},
    "volumeInGb": 50,
    "containerDiskInGb": 20,
    "costPerHr": 1.64,
}


class PodDetailApp(App):
    def compose(self) -> ComposeResult:
        yield PodDetail()


async def test_pod_detail_show():
    app = PodDetailApp()
    async with app.run_test():
        detail = app.query_one(PodDetail)
        detail.show_pod(SAMPLE_POD)
        content = detail.render_pod(SAMPLE_POD)
        assert "training-run" in content
        assert "A100 80GB" in content
        assert "pytorch/pytorch:latest" in content


async def test_pod_detail_clear():
    app = PodDetailApp()
    async with app.run_test():
        detail = app.query_one(PodDetail)
        detail.show_pod(None)
