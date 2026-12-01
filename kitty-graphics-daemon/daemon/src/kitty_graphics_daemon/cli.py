import asyncio
import json
import sys
from pathlib import Path
from typing import Annotated

import typer
from rich.console import Console

from kitty_graphics_daemon.config import load_config
from kitty_graphics_daemon.daemon import make_request

app = typer.Typer(name="kgctl", no_args_is_help=True)
console = Console(stderr=True)


async def _send_request(method: str, params: dict | None = None) -> dict:
    config = load_config()
    reader, writer = await asyncio.open_unix_connection(str(config.socket_path))
    try:
        payload = make_request(method, params)
        writer.write(payload.encode())
        await writer.drain()
        writer.write_eof()
        data = await reader.read(1024 * 1024)
        return json.loads(data.decode())
    finally:
        writer.close()
        await writer.wait_closed()


def send_request(method: str, params: dict | None = None) -> dict:
    try:
        return asyncio.run(_send_request(method, params))
    except (ConnectionRefusedError, FileNotFoundError, OSError) as e:
        console.print(f"[red]Error:[/red] Could not connect to daemon: {e}")
        raise typer.Exit(1) from None


@app.command()
def send(
    mermaid: Annotated[str | None, typer.Option(help="Inline Mermaid diagram text")] = None,
    mermaid_file: Annotated[Path | None, typer.Option(help="Path to .mmd file")] = None,
    dot: Annotated[str | None, typer.Option(help="Inline Graphviz dot text")] = None,
    dot_file: Annotated[Path | None, typer.Option(help="Path to .dot file")] = None,
    file: Annotated[Path | None, typer.Option(help="Path to image file")] = None,
    label: Annotated[str | None, typer.Option(help="Label for sidebar entry")] = None,
    stdin: Annotated[bool, typer.Option(help="Read from stdin")] = False,
    type: Annotated[str | None, typer.Option(help="Input type when using --stdin")] = None,
):
    """Send content to the daemon for rendering."""
    params: dict = {}
    if label:
        params["label"] = label

    if mermaid:
        params["type"] = "mermaid"
        params["data"] = mermaid
    elif mermaid_file:
        params["type"] = "mermaid"
        params["file"] = str(mermaid_file.resolve())
    elif dot:
        params["type"] = "dot"
        params["data"] = dot
    elif dot_file:
        params["type"] = "dot"
        params["file"] = str(dot_file.resolve())
    elif file:
        params["type"] = "image"
        params["file"] = str(file.resolve())
    elif stdin:
        if not type:
            console.print("[red]Error:[/red] --type is required with --stdin")
            raise typer.Exit(1)
        params["type"] = type
        params["data"] = sys.stdin.read()
    else:
        console.print(
            "[red]Error:[/red] Provide one of: --mermaid, --mermaid-file, --dot, --dot-file,"
            " --file, --stdin"
        )
        raise typer.Exit(1)

    response = send_request("render", params)
    if "error" in response:
        console.print(f"[red]Error:[/red] {response['error']['message']}")
        raise typer.Exit(1)
    typer.echo(json.dumps(response["result"]))


@app.command()
def clear():
    """Clear all images from the display."""
    response = send_request("clear")
    if "error" in response:
        console.print(f"[red]Error:[/red] {response['error']['message']}")
        raise typer.Exit(1)
    typer.echo(json.dumps(response["result"]))


@app.command()
def status():
    """Check daemon status."""
    response = send_request("status")
    if "error" in response:
        console.print(f"[red]Error:[/red] {response['error']['message']}")
        raise typer.Exit(1)
    typer.echo(json.dumps(response["result"], indent=2))


if __name__ == "__main__":
    app()
