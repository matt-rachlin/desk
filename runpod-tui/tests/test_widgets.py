import pytest
from textual.app import App, ComposeResult

from runpod_tui.widgets.status_bar import StatusBar


class StatusBarApp(App):
    def compose(self) -> ComposeResult:
        yield StatusBar()


@pytest.mark.asyncio
async def test_status_bar_renders():
    app = StatusBarApp()
    async with app.run_test():
        bar = app.query_one(StatusBar)
        assert bar is not None


@pytest.mark.asyncio
async def test_status_bar_update_balance():
    app = StatusBarApp()
    async with app.run_test() as pilot:
        bar = app.query_one(StatusBar)
        bar.balance = 42.17
        await pilot.pause()
        label = bar.balance_label
        assert "42.17" in label.content
