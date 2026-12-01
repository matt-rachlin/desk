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
