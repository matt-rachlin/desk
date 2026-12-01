import os
from pathlib import Path

from kitty_graphics_daemon.config import Config, load_config


def test_default_socket_path():
    uid = os.getuid()
    config = Config()
    assert config.socket_path == Path(f"/run/user/{uid}/kgd.sock")


def test_default_image_dir():
    uid = os.getuid()
    config = Config()
    assert config.image_dir == Path(f"/run/user/{uid}/kgd/images")


def test_default_mermaid_theme():
    config = Config()
    assert config.mermaid_theme == "dark"
    assert config.mermaid_background == "#1a1b26"


def test_default_max_width():
    config = Config()
    assert config.max_width == 6144
    assert config.mermaid_scale == 3
    assert config.dot_dpi == 288


def test_load_config_from_file(tmp_path):
    config_file = tmp_path / "config.toml"
    config_file.write_text(
        '[mermaid]\ntheme = "forest"\nbackground = "#000000"\n\n[render]\nmax_width = 1024\n'
    )
    config = load_config(config_file)
    assert config.mermaid_theme == "forest"
    assert config.mermaid_background == "#000000"
    assert config.max_width == 1024


def test_load_config_missing_file(tmp_path):
    config = load_config(tmp_path / "nonexistent.toml")
    assert config.mermaid_theme == "dark"


def test_load_config_partial_file(tmp_path):
    config_file = tmp_path / "config.toml"
    config_file.write_text('[mermaid]\ntheme = "neutral"\n')
    config = load_config(config_file)
    assert config.mermaid_theme == "neutral"
    assert config.mermaid_background == "#1a1b26"
    assert config.max_width == 6144
