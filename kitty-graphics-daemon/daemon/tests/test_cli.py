from typer.testing import CliRunner

from kitty_graphics_daemon.cli import app

runner = CliRunner()


def test_status_no_daemon():
    """kgctl status should fail gracefully when daemon is not running."""
    result = runner.invoke(app, ["status"])
    assert result.exit_code != 0
    assert "connect" in result.output.lower() or "error" in result.output.lower()


def test_send_requires_input():
    """kgctl send with no input flags should error."""
    result = runner.invoke(app, ["send"])
    assert result.exit_code != 0


def test_clear_no_daemon():
    result = runner.invoke(app, ["clear"])
    assert result.exit_code != 0
