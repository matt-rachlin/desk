import asyncio
import json
import logging
import signal

from kitty_graphics_daemon.config import Config, load_config
from kitty_graphics_daemon.render import Renderer

log = logging.getLogger("kgd")


def parse_request(raw: str) -> dict:
    try:
        req = json.loads(raw)
    except json.JSONDecodeError:
        return {"error": {"code": -32700, "message": "Parse error"}, "id": None, "jsonrpc": "2.0"}
    if "method" not in req:
        return {
            "error": {"code": -32600, "message": "Invalid request: missing method"},
            "id": req.get("id"),
            "jsonrpc": "2.0",
        }
    return req


def make_request(method: str, params: dict | None = None) -> str:
    return json.dumps({"jsonrpc": "2.0", "method": method, "params": params or {}, "id": 1})


async def dispatch(req: dict, config: Config) -> dict:
    req_id = req.get("id")
    method = req.get("method")
    params = req.get("params", {})
    renderer = Renderer(config)

    try:
        if method == "status":
            count = (
                sum(1 for f in config.image_dir.iterdir() if f.is_file())
                if config.image_dir.exists()
                else 0
            )
            result = {
                "healthy": True,
                "image_count": count,
                "image_dir": str(config.image_dir),
                "socket_path": str(config.socket_path),
            }
        elif method == "clear":
            count = renderer.clear()
            result = {"cleared": count}
        elif method == "render":
            rtype = params.get("type")
            data = params.get("data")
            file = params.get("file")
            label = params.get("label", rtype or "unnamed")

            if rtype == "mermaid":
                path = await renderer.render_mermaid(data=data, file=file, label=label)
            elif rtype == "dot":
                path = await renderer.render_dot(data=data, file=file, label=label)
            elif rtype == "image":
                path = await renderer.render_image(data=data, file=file, label=label)
            else:
                return {
                    "error": {"code": -32602, "message": f"Unknown render type: {rtype}"},
                    "id": req_id,
                    "jsonrpc": "2.0",
                }
            result = {"path": path}
        else:
            return {
                "error": {"code": -32601, "message": f"Method not found: {method}"},
                "id": req_id,
                "jsonrpc": "2.0",
            }
    except Exception as e:
        return {
            "error": {"code": -32000, "message": str(e)},
            "id": req_id,
            "jsonrpc": "2.0",
        }

    return {"result": result, "id": req_id, "jsonrpc": "2.0"}


async def handle_client(reader: asyncio.StreamReader, writer: asyncio.StreamWriter, config: Config):
    try:
        data = await reader.read(1024 * 1024)  # 1 MB max
        if not data:
            return
        raw = data.decode()
        req = parse_request(raw)
        if "error" in req:
            response = req
        else:
            response = await dispatch(req, config)
        writer.write(json.dumps(response).encode())
        await writer.drain()
    except Exception:
        log.exception("Error handling client")
    finally:
        writer.close()
        await writer.wait_closed()


async def run_server(config: Config):
    config.image_dir.mkdir(parents=True, exist_ok=True)

    # Remove stale socket
    if config.socket_path.exists():
        config.socket_path.unlink()

    server = await asyncio.start_unix_server(
        lambda r, w: handle_client(r, w, config),
        path=str(config.socket_path),
    )
    log.info("Listening on %s", config.socket_path)
    log.info("Image directory: %s", config.image_dir)

    loop = asyncio.get_running_loop()
    stop = loop.create_future()

    for sig in (signal.SIGTERM, signal.SIGINT):
        loop.add_signal_handler(sig, stop.set_result, None)

    async with server:
        await stop

    # Cleanup
    if config.socket_path.exists():
        config.socket_path.unlink()
    log.info("Shutdown complete")


def main():
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(name)s %(levelname)s %(message)s")
    config = load_config()
    asyncio.run(run_server(config))


if __name__ == "__main__":
    main()
