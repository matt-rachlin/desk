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

        if runtime and runtime.get("ports"):
            ports = ", ".join(
                f"{p.get('privatePort', '?')}/{p.get('type', '?')}" for p in runtime["ports"]
            )
            lines.insert(2, f"Ports: {ports}")

        return "\n".join(lines)
