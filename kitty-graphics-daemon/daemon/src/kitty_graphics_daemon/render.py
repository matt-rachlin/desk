import asyncio
import base64
import re
import shutil
import tempfile
import time
from pathlib import Path

from kitty_graphics_daemon.config import Config


def slugify(text: str) -> str:
    if not text:
        return "unnamed"
    slug = text.lower()
    slug = re.sub(r"[^a-z0-9]+", "-", slug)
    slug = slug.strip("-")
    return slug or "unnamed"


class Renderer:
    def __init__(self, config: Config) -> None:
        self.config = config
        self.config.image_dir.mkdir(parents=True, exist_ok=True)

    def _output_path(self, label: str) -> Path:
        ts = int(time.time() * 1000)
        slug = slugify(label)
        return self.config.image_dir / f"{ts:013d}-{slug}.png"

    async def render_mermaid(
        self, *, data: str | None = None, file: str | None = None, label: str = "mermaid"
    ) -> str:
        with tempfile.TemporaryDirectory() as tmpdir:
            if file:
                input_path = file
            elif data:
                input_path = str(Path(tmpdir) / "input.mmd")
                Path(input_path).write_text(data)
            else:
                raise ValueError("render_mermaid requires data or file")

            output = self._output_path(label)
            cmd = [
                "mmdc",
                "-i",
                input_path,
                "-o",
                str(output),
                "-t",
                self.config.mermaid_theme,
                "-b",
                self.config.mermaid_background,
            ]
            if self.config.max_width:
                cmd.extend(["-w", str(self.config.max_width)])
            if self.config.mermaid_scale:
                cmd.extend(["-s", str(self.config.mermaid_scale)])

            proc = await asyncio.create_subprocess_exec(
                *cmd, stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.PIPE
            )
            _, stderr = await proc.communicate()
            if proc.returncode != 0:
                raise RuntimeError(f"mmdc failed: {stderr.decode()}")
            return str(output)

    async def render_dot(
        self, *, data: str | None = None, file: str | None = None, label: str = "dot"
    ) -> str:
        with tempfile.TemporaryDirectory() as tmpdir:
            if file:
                input_path = file
            elif data:
                input_path = str(Path(tmpdir) / "input.dot")
                Path(input_path).write_text(data)
            else:
                raise ValueError("render_dot requires data or file")

            output = self._output_path(label)
            dpi_arg = f"-Gdpi={self.config.dot_dpi}" if self.config.dot_dpi else "-Gdpi=96"
            proc = await asyncio.create_subprocess_exec(
                "dot",
                "-Tpng",
                dpi_arg,
                "-o",
                str(output),
                input_path,
                stdout=asyncio.subprocess.PIPE,
                stderr=asyncio.subprocess.PIPE,
            )
            _, stderr = await proc.communicate()
            if proc.returncode != 0:
                raise RuntimeError(f"dot failed: {stderr.decode()}")
            return str(output)

    async def render_image(
        self, *, file: str | None = None, data: str | None = None, label: str = "image"
    ) -> str:
        output = self._output_path(label)
        if file:
            shutil.copy2(file, output)
        elif data:
            output.write_bytes(base64.b64decode(data))
        else:
            raise ValueError("render_image requires file or data")
        return str(output)

    def clear(self) -> int:
        count = 0
        for f in self.config.image_dir.iterdir():
            if f.is_file():
                f.unlink()
                count += 1
        return count
