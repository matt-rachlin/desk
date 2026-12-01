import os
import tomllib
from dataclasses import dataclass, field
from pathlib import Path


def _runtime_dir() -> Path:
    xdg = os.environ.get("XDG_RUNTIME_DIR")
    if xdg:
        return Path(xdg)
    return Path(f"/run/user/{os.getuid()}")


@dataclass
class Config:
    socket_path: Path = field(default_factory=lambda: _runtime_dir() / "kgd.sock")
    image_dir: Path = field(default_factory=lambda: _runtime_dir() / "kgd" / "images")
    mermaid_theme: str = "dark"
    mermaid_background: str = "#1a1b26"
    max_width: int = 6144
    mermaid_scale: int = 3
    dot_dpi: int = 288


def load_config(path: Path | None = None) -> Config:
    if path is None:
        path = Path.home() / ".config" / "kgd" / "config.toml"
    if not path.exists():
        return Config()

    with open(path, "rb") as f:
        data = tomllib.load(f)

    mermaid = data.get("mermaid", {})
    render = data.get("render", {})

    return Config(
        mermaid_theme=mermaid.get("theme", "dark"),
        mermaid_background=mermaid.get("background", "#1a1b26"),
        max_width=render.get("max_width", 6144),
        mermaid_scale=render.get("mermaid_scale", 3),
        dot_dpi=render.get("dot_dpi", 288),
    )
