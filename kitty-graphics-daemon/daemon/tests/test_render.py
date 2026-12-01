import base64
import shutil
from pathlib import Path

import pytest

from kitty_graphics_daemon.config import Config
from kitty_graphics_daemon.render import Renderer, slugify


def test_slugify_basic():
    assert slugify("Auth Flow") == "auth-flow"


def test_slugify_special_chars():
    assert slugify("API routes (v2)") == "api-routes-v2"


def test_slugify_empty():
    assert slugify("") == "unnamed"


def test_slugify_unicode():
    assert slugify("café résumé") == "caf-r-sum"


class TestRenderer:
    @pytest.fixture()
    def renderer(self, tmp_path):
        config = Config(image_dir=tmp_path / "images")
        r = Renderer(config)
        return r

    def test_image_dir_created(self, renderer):
        assert renderer.config.image_dir.exists()

    def test_output_filename(self, renderer):
        path = renderer._output_path("test-label")
        assert path.parent == renderer.config.image_dir
        assert path.name.endswith("-test-label.png")
        # Filename starts with unix ms timestamp
        stem = path.stem
        ts_part = stem.split("-")[0]
        assert ts_part.isdigit()
        assert len(ts_part) == 13  # unix ms

    @pytest.mark.asyncio
    async def test_render_image_copy(self, renderer, tmp_path):
        src = tmp_path / "input.png"
        src.write_bytes(b"\x89PNG fake image data")
        result = await renderer.render_image(file=str(src), label="test-copy")
        assert Path(result).exists()
        assert Path(result).read_bytes() == b"\x89PNG fake image data"

    @pytest.mark.asyncio
    async def test_render_image_base64(self, renderer):
        data = base64.b64encode(b"\x89PNG fake image data").decode()
        result = await renderer.render_image(data=data, label="test-b64")
        assert Path(result).exists()
        assert Path(result).read_bytes() == b"\x89PNG fake image data"

    @pytest.mark.asyncio
    async def test_render_image_no_input(self, renderer):
        with pytest.raises(ValueError, match="file or data"):
            await renderer.render_image(label="bad")

    @pytest.mark.asyncio
    async def test_render_dot(self, renderer):
        if not shutil.which("dot"):
            pytest.skip("graphviz not installed")
        result = await renderer.render_dot(data="digraph { A -> B }", label="test-dot")
        path = Path(result)
        assert path.exists()
        assert path.stat().st_size > 0
        assert path.read_bytes()[:4] == b"\x89PNG"

    @pytest.mark.asyncio
    async def test_render_mermaid(self, renderer):
        if not shutil.which("mmdc"):
            pytest.skip("mermaid-cli not installed")
        result = await renderer.render_mermaid(data="graph LR; A-->B", label="test-mermaid")
        path = Path(result)
        assert path.exists()
        assert path.read_bytes()[:4] == b"\x89PNG"

    @pytest.mark.asyncio
    async def test_clear(self, renderer, tmp_path):
        img = renderer.config.image_dir / "test.png"
        img.write_bytes(b"fake")
        assert img.exists()
        count = renderer.clear()
        assert count == 1
        assert not img.exists()
