import json
from pathlib import Path

import pytest

from kitty_graphics_daemon.config import Config
from kitty_graphics_daemon.daemon import dispatch, make_request, parse_request


def test_parse_request_valid():
    raw = json.dumps({"jsonrpc": "2.0", "method": "status", "id": 1})
    req = parse_request(raw)
    assert req["method"] == "status"
    assert req["id"] == 1


def test_parse_request_invalid_json():
    result = parse_request("not json")
    assert result["error"]["code"] == -32700


def test_parse_request_missing_method():
    raw = json.dumps({"jsonrpc": "2.0", "id": 1})
    result = parse_request(raw)
    assert result["error"]["code"] == -32600


def test_make_request_render():
    req = make_request("render", {"type": "dot", "data": "digraph{A->B}", "label": "test"})
    parsed = json.loads(req)
    assert parsed["method"] == "render"
    assert parsed["params"]["type"] == "dot"


@pytest.mark.asyncio
async def test_dispatch_status(tmp_path):
    config = Config(image_dir=tmp_path / "images")
    (tmp_path / "images").mkdir()
    (tmp_path / "images" / "test.png").write_bytes(b"fake")
    result = await dispatch({"method": "status", "id": 1, "params": {}}, config)
    assert result["result"]["image_count"] == 1
    assert result["result"]["healthy"] is True


@pytest.mark.asyncio
async def test_dispatch_clear(tmp_path):
    config = Config(image_dir=tmp_path / "images")
    (tmp_path / "images").mkdir()
    (tmp_path / "images" / "test.png").write_bytes(b"fake")
    result = await dispatch({"method": "clear", "id": 2, "params": {}}, config)
    assert result["result"]["cleared"] == 1


@pytest.mark.asyncio
async def test_dispatch_render_image(tmp_path):
    config = Config(image_dir=tmp_path / "images")
    src = tmp_path / "input.png"
    src.write_bytes(b"\x89PNG fake")
    result = await dispatch(
        {"method": "render", "id": 3, "params": {"type": "image", "file": str(src), "label": "x"}},
        config,
    )
    assert "path" in result["result"]
    assert Path(result["result"]["path"]).exists()


@pytest.mark.asyncio
async def test_dispatch_unknown_method(tmp_path):
    config = Config(image_dir=tmp_path / "images")
    result = await dispatch({"method": "bogus", "id": 4, "params": {}}, config)
    assert result["error"]["code"] == -32601
