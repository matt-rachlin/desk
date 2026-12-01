import asyncio
import contextlib
import json
from pathlib import Path

import pytest

from kitty_graphics_daemon.config import Config
from kitty_graphics_daemon.daemon import handle_client


@pytest.fixture()
def config(tmp_path):
    return Config(
        socket_path=tmp_path / "test.sock",
        image_dir=tmp_path / "images",
    )


@pytest.mark.asyncio
async def test_end_to_end_socket(config):
    """Start a real server, send a request, verify response."""
    server_task = asyncio.create_task(_run_server_briefly(config))
    await asyncio.sleep(0.1)  # Let server start

    reader, writer = await asyncio.open_unix_connection(str(config.socket_path))
    req = json.dumps({"jsonrpc": "2.0", "method": "status", "id": 1}).encode()
    writer.write(req)
    writer.write_eof()
    await writer.drain()
    data = await reader.read(1024 * 1024)
    writer.close()
    await writer.wait_closed()

    response = json.loads(data.decode())
    assert response["result"]["healthy"] is True

    server_task.cancel()
    with contextlib.suppress(asyncio.CancelledError):
        await server_task


@pytest.mark.asyncio
async def test_render_image_via_socket(config):
    """Send an image render request over the socket."""
    server_task = asyncio.create_task(_run_server_briefly(config))
    await asyncio.sleep(0.1)

    # Create a source image
    src = config.image_dir.parent / "test.png"
    src.write_bytes(b"\x89PNG fake")

    reader, writer = await asyncio.open_unix_connection(str(config.socket_path))
    req = json.dumps(
        {
            "jsonrpc": "2.0",
            "method": "render",
            "id": 2,
            "params": {"type": "image", "file": str(src), "label": "test"},
        }
    ).encode()
    writer.write(req)
    writer.write_eof()
    await writer.drain()
    data = await reader.read(1024 * 1024)
    writer.close()
    await writer.wait_closed()

    response = json.loads(data.decode())
    assert "path" in response["result"]
    assert Path(response["result"]["path"]).exists()

    server_task.cancel()
    with contextlib.suppress(asyncio.CancelledError):
        await server_task


async def _run_server_briefly(config: Config):
    config.image_dir.mkdir(parents=True, exist_ok=True)
    if config.socket_path.exists():
        config.socket_path.unlink()
    server = await asyncio.start_unix_server(
        lambda r, w: handle_client(r, w, config),
        path=str(config.socket_path),
    )
    async with server:
        await asyncio.sleep(10)  # Will be cancelled
