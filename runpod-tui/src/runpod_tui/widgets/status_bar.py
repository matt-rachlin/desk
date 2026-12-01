from textual.app import ComposeResult
from textual.containers import Horizontal
from textual.reactive import reactive
from textual.widget import Widget
from textual.widgets import Label


class StatusBar(Widget):
    DEFAULT_CSS = """
    StatusBar {
        dock: bottom;
        height: 1;
        background: $primary-background;
        color: $text;
    }
    StatusBar Horizontal {
        width: 1fr;
    }
    StatusBar .balance {
        text-align: right;
        width: auto;
        margin-right: 1;
    }
    StatusBar .refresh-indicator {
        text-align: right;
        width: auto;
        margin-right: 1;
    }
    StatusBar .status-message {
        width: 1fr;
        margin-left: 1;
    }
    """

    balance: reactive[float | None] = reactive(None)
    message: reactive[str] = reactive("")
    refresh_seconds: reactive[int] = reactive(10)

    def compose(self) -> ComposeResult:
        with Horizontal():
            yield Label("", classes="status-message", id="status-message")
            yield Label("", classes="balance", id="balance-label")
            yield Label("\u21bb 10s", classes="refresh-indicator", id="refresh-indicator")

    @property
    def balance_label(self) -> Label:
        return self.query_one("#balance-label", Label)

    def watch_balance(self, value: float | None) -> None:
        label = self.query_one("#balance-label", Label)
        label.update(f"${value:.2f}" if value is not None else "")

    def watch_message(self, value: str) -> None:
        self.query_one("#status-message", Label).update(value)
