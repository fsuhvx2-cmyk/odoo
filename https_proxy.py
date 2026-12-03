#!/usr/bin/env python3
"""TLS reverse proxy → Odoo on 127.0.0.1:8069 (LAN HTTPS for Flutter web)."""

from __future__ import annotations

import argparse
import asyncio
import logging
import ssl
from pathlib import Path

ROOT = Path(__file__).resolve().parent
DEFAULT_CERT = ROOT / "certs" / "cert.pem"
DEFAULT_KEY = ROOT / "certs" / "key.pem"
UPSTREAM_HOST = "127.0.0.1"
UPSTREAM_PORT = 8069

_log = logging.getLogger("https_proxy")


def set_upstream(host: str, port: int) -> None:
    global UPSTREAM_HOST, UPSTREAM_PORT
    UPSTREAM_HOST = host
    UPSTREAM_PORT = port


async def _safe_close(writer: asyncio.StreamWriter) -> None:
    """Close TLS/TCP without noisy APPLICATION_DATA_AFTER_CLOSE_NOTIFY."""
    try:
        if writer.is_closing():
            return
        writer.close()
        await writer.wait_closed()
    except (ssl.SSLError, ConnectionResetError, BrokenPipeError, OSError):
        pass


async def _pipe(reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
    try:
        while True:
            data = await reader.read(65536)
            if not data:
                break
            writer.write(data)
            await writer.drain()
    except (asyncio.CancelledError, ConnectionResetError, BrokenPipeError, ssl.SSLError):
        pass
    finally:
        await _safe_close(writer)


def _inject_forwarded(headers_blob: bytes, peer: str) -> bytes:
    """Insert X-Forwarded-* after the request line for Odoo proxy_mode."""
    try:
        head, rest = headers_blob.split(b"\r\n\r\n", 1)
    except ValueError:
        return headers_blob
    lines = head.split(b"\r\n")
    if not lines:
        return headers_blob
    filtered = [
        line
        for line in lines[1:]
        if not line.lower().startswith(
            (
                b"x-forwarded-proto:",
                b"x-forwarded-for:",
                b"x-forwarded-host:",
                b"x-real-ip:",
            )
        )
    ]
    # Host from client request
    host = b""
    for line in filtered:
        if line.lower().startswith(b"host:"):
            host = line.split(b":", 1)[1].strip()
            break
    extra = [
        b"X-Forwarded-Proto: https",
        f"X-Forwarded-For: {peer}".encode(),
    ]
    if host:
        extra.append(b"X-Forwarded-Host: " + host)
    new_head = b"\r\n".join([lines[0], *filtered, *extra])
    return new_head + b"\r\n\r\n" + rest


async def _send_upstream_down(client_writer: asyncio.StreamWriter) -> None:
    """Odoo not listening → real HTTP 502 (not empty TLS close / Firefox NS_ERROR)."""
    body = (
        b"Bad Gateway: Odoo is not reachable on "
        + f"{UPSTREAM_HOST}:{UPSTREAM_PORT}".encode()
        + b". Start Odoo (./start.sh up) and retry.\n"
    )
    resp = (
        b"HTTP/1.1 502 Bad Gateway\r\n"
        b"Content-Type: text/plain; charset=utf-8\r\n"
        b"Content-Length: "
        + str(len(body)).encode()
        + b"\r\n"
        b"Connection: close\r\n"
        b"Cache-Control: no-store\r\n"
        b"\r\n"
        + body
    )
    try:
        client_writer.write(resp)
        await client_writer.drain()
    except (ConnectionResetError, BrokenPipeError, ssl.SSLError, OSError):
        pass
    await _safe_close(client_writer)


async def _handle(client_reader: asyncio.StreamReader, client_writer: asyncio.StreamWriter) -> None:
    peer = "unknown"
    try:
        addr = client_writer.get_extra_info("peername")
        if addr:
            peer = addr[0]
    except Exception:
        pass

    try:
        upstream_reader, upstream_writer = await asyncio.open_connection(
            UPSTREAM_HOST, UPSTREAM_PORT
        )
    except OSError as exc:
        _log.warning("upstream %s:%s refused (%s) peer=%s", UPSTREAM_HOST, UPSTREAM_PORT, exc, peer)
        await _send_upstream_down(client_writer)
        return

    async def client_to_upstream() -> None:
        first = await client_reader.read(65536)
        if not first:
            await _safe_close(upstream_writer)
            return
        first = _inject_forwarded(first, peer)
        upstream_writer.write(first)
        await upstream_writer.drain()
        await _pipe(client_reader, upstream_writer)

    async def upstream_to_client() -> None:
        await _pipe(upstream_reader, client_writer)

    try:
        await asyncio.gather(client_to_upstream(), upstream_to_client())
    except Exception:
        _log.exception("proxy stream failed peer=%s", peer)
        await _safe_close(client_writer)
        await _safe_close(upstream_writer)


async def main() -> None:
    logging.basicConfig(
        level=logging.INFO,
        format="%(asctime)s %(levelname)s %(message)s",
    )
    parser = argparse.ArgumentParser()
    parser.add_argument("--host", default="0.0.0.0")
    parser.add_argument("--port", type=int, default=8443)
    parser.add_argument("--cert", type=Path, default=DEFAULT_CERT)
    parser.add_argument("--key", type=Path, default=DEFAULT_KEY)
    parser.add_argument("--upstream-host", default=UPSTREAM_HOST)
    parser.add_argument("--upstream-port", type=int, default=UPSTREAM_PORT)
    args = parser.parse_args()
    set_upstream(args.upstream_host, args.upstream_port)

    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.load_cert_chain(certfile=str(args.cert), keyfile=str(args.key))

    server = await asyncio.start_server(_handle, args.host, args.port, ssl=ctx)
    sockets = ", ".join(str(s.getsockname()) for s in (server.sockets or []))
    # ASCII only: Windows cp1251 consoles crash on Unicode arrows.
    print(
        f"HTTPS proxy listening on {sockets} -> http://{UPSTREAM_HOST}:{UPSTREAM_PORT}",
        flush=True,
    )
    async with server:
        await server.serve_forever()


if __name__ == "__main__":
    asyncio.run(main())
