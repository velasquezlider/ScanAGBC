#!/usr/bin/env python3
"""Static server for `apresentacion/` with simple slide sync endpoints."""

from __future__ import annotations

import argparse
import json
import mimetypes
import posixpath
import socket
import threading
import time
import urllib.parse
from dataclasses import dataclass
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path


@dataclass
class RoomState:
    index: int = 0
    version: int = 0
    source: str = ""
    updated_at: float = 0.0


@dataclass
class FrameState:
    data: bytes = b""
    content_type: str = "image/jpeg"
    version: int = 0
    source: str = ""
    updated_at: float = 0.0


ROOMS: dict[str, RoomState] = {}
ROOM_LOCK = threading.Lock()
ROOM_CONDITIONS: dict[str, threading.Condition] = {}
FRAMES: dict[str, FrameState] = {}
FRAME_CONDITIONS: dict[str, threading.Condition] = {}
RTC_QUEUES: dict[str, list[dict]] = {}
RTC_CONDITIONS: dict[str, threading.Condition] = {}


def detect_lan_ip() -> str:
    probe_targets = [("8.8.8.8", 80), ("1.1.1.1", 80), ("10.255.255.255", 1)]
    for host, port in probe_targets:
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        try:
            sock.connect((host, port))
            ip = sock.getsockname()[0]
            if ip and not ip.startswith("127."):
                return ip
        except OSError:
            pass
        finally:
            sock.close()

    try:
        hostname = socket.gethostname()
        for entry in socket.gethostbyname_ex(hostname)[2]:
            if entry and not entry.startswith("127."):
                return entry
    except OSError:
        pass
    return "127.0.0.1"


def get_room_condition(room: str) -> threading.Condition:
    with ROOM_LOCK:
        cond = ROOM_CONDITIONS.get(room)
        if cond is None:
            cond = threading.Condition()
            ROOM_CONDITIONS[room] = cond
        return cond


def get_frame_condition(room: str) -> threading.Condition:
    with ROOM_LOCK:
        cond = FRAME_CONDITIONS.get(room)
        if cond is None:
            cond = threading.Condition()
            FRAME_CONDITIONS[room] = cond
        return cond


def get_rtc_condition(peer: str) -> threading.Condition:
    with ROOM_LOCK:
        cond = RTC_CONDITIONS.get(peer)
        if cond is None:
            cond = threading.Condition()
            RTC_CONDITIONS[peer] = cond
        return cond


class PresentationHandler(BaseHTTPRequestHandler):
    server_version = "ScanAGBCPresentation/1.0"

    @property
    def base_dir(self) -> Path:
        return self.server.base_dir  # type: ignore[attr-defined]

    def log_message(self, fmt: str, *args) -> None:
        super().log_message(fmt, *args)

    def do_OPTIONS(self) -> None:
        self.send_response(HTTPStatus.NO_CONTENT)
        self._send_cors_headers()
        self.end_headers()

    def do_GET(self) -> None:
        parsed = urllib.parse.urlparse(self.path)
        if parsed.path == "/server/info":
            self._handle_server_info()
            return
        if parsed.path == "/sync/state":
            self._handle_sync_state(parsed.query)
            return
        if parsed.path == "/rtc/poll":
            self._handle_rtc_poll(parsed.query)
            return
        if parsed.path == "/sync/frame/stream":
            self._handle_frame_stream(parsed.query)
            return
        if parsed.path == "/sync/frame":
            self._handle_frame_state(parsed.query)
            return
        if parsed.path == "/sync/stream":
            self._handle_sync_stream(parsed.query)
            return
        self._serve_static(parsed.path)

    def do_POST(self) -> None:
        parsed = urllib.parse.urlparse(self.path)
        if parsed.path == "/sync/update":
            self._handle_sync_update()
            return
        if parsed.path == "/rtc/send":
            self._handle_rtc_send()
            return
        if parsed.path == "/sync/frame":
            self._handle_frame_update()
            return
        self._send_json({"error": "Not found"}, status=HTTPStatus.NOT_FOUND)

    def _handle_sync_state(self, query: str) -> None:
        params = urllib.parse.parse_qs(query)
        room = (params.get("room") or ["scanagbc"])[0].strip() or "scanagbc"
        with ROOM_LOCK:
            state = ROOMS.setdefault(room, RoomState())
            payload = {
                "room": room,
                "index": state.index,
                "version": state.version,
                "source": state.source,
                "updatedAt": state.updated_at,
            }
        self._send_json(payload)

    def _handle_server_info(self) -> None:
        host_header = self.headers.get("Host", "")
        payload = {
            "lanIp": detect_lan_ip(),
            "hostHeader": host_header,
            "port": self.server.server_port,
        }
        self._send_json(payload)

    def _handle_sync_update(self) -> None:
        length = int(self.headers.get("Content-Length", "0"))
        raw = self.rfile.read(length) if length > 0 else b"{}"
        try:
            payload = json.loads(raw.decode("utf-8"))
        except json.JSONDecodeError:
            self._send_json({"error": "Invalid JSON"}, status=HTTPStatus.BAD_REQUEST)
            return

        room = str(payload.get("room", "scanagbc")).strip() or "scanagbc"
        source = str(payload.get("source", "")).strip()
        try:
            index = int(payload.get("index", 0))
        except (TypeError, ValueError):
            self._send_json({"error": "index must be int"}, status=HTTPStatus.BAD_REQUEST)
            return
        if index < 0:
            index = 0

        with ROOM_LOCK:
            state = ROOMS.setdefault(room, RoomState())
            state.index = index
            state.version += 1
            state.source = source
            state.updated_at = time.time()
            result = {
                "ok": True,
                "room": room,
                "index": state.index,
                "version": state.version,
                "source": state.source,
                "updatedAt": state.updated_at,
            }
        cond = get_room_condition(room)
        with cond:
            cond.notify_all()
        self._send_json(result)

    def _handle_frame_state(self, query: str) -> None:
        params = urllib.parse.parse_qs(query)
        room = (params.get("room") or ["scanagbc"])[0].strip() or "scanagbc"
        meta_only = (params.get("meta") or ["0"])[0] == "1"
        raw_only = (params.get("raw") or ["0"])[0] == "1"
        with ROOM_LOCK:
            frame = FRAMES.setdefault(room, FrameState())
            if raw_only:
                image_data = frame.data
                content_type = frame.content_type or "image/jpeg"
                version = frame.version
                updated_at = frame.updated_at
                source = frame.source
            else:
                payload = {
                    "room": room,
                    "version": frame.version,
                    "source": frame.source,
                    "updatedAt": frame.updated_at,
                }
                if not meta_only:
                    # Keep compatibility without sending huge payloads.
                    payload["image"] = ""
        if raw_only:
            self.send_response(HTTPStatus.OK)
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(len(image_data)))
            self.send_header("X-Frame-Version", str(version))
            self.send_header("X-Frame-Source", source)
            self.send_header("X-Frame-Updated", str(updated_at))
            self.send_header("Cache-Control", "no-store")
            self._send_cors_headers()
            self.end_headers()
            self.wfile.write(image_data)
            return
        self._send_json(payload)

    def _handle_frame_update(self) -> None:
        params = urllib.parse.parse_qs(urllib.parse.urlparse(self.path).query)
        room = (params.get("room") or ["scanagbc"])[0].strip() or "scanagbc"
        source = (params.get("source") or [""])[0].strip()
        content_type = self.headers.get("Content-Type", "image/jpeg").split(";")[0].strip() or "image/jpeg"
        length = int(self.headers.get("Content-Length", "0"))
        raw = self.rfile.read(length) if length > 0 else b""
        if len(raw) > 2_500_000:
            self._send_json({"error": "image too large"}, status=HTTPStatus.BAD_REQUEST)
            return
        if content_type not in {"image/jpeg", "image/webp", "image/png"}:
            self._send_json({"error": "unsupported content type"}, status=HTTPStatus.BAD_REQUEST)
            return

        with ROOM_LOCK:
            frame = FRAMES.setdefault(room, FrameState())
            frame.data = raw
            frame.content_type = content_type
            frame.version += 1
            frame.source = source
            frame.updated_at = time.time()
            result = {
                "ok": True,
                "room": room,
                "version": frame.version,
                "source": frame.source,
                "updatedAt": frame.updated_at,
            }
        cond = get_frame_condition(room)
        with cond:
            cond.notify_all()
        self._send_json(result)

    def _handle_rtc_send(self) -> None:
        length = int(self.headers.get("Content-Length", "0"))
        raw = self.rfile.read(length) if length > 0 else b"{}"
        try:
            payload = json.loads(raw.decode("utf-8"))
        except json.JSONDecodeError:
            self._send_json({"error": "Invalid JSON"}, status=HTTPStatus.BAD_REQUEST)
            return

        to_peer = str(payload.get("to", "")).strip()
        from_peer = str(payload.get("from", "")).strip()
        room = str(payload.get("room", "scanagbc")).strip() or "scanagbc"
        message = payload.get("message", {})
        if not to_peer or not from_peer or not isinstance(message, dict):
            self._send_json({"error": "Invalid rtc payload"}, status=HTTPStatus.BAD_REQUEST)
            return

        envelope = {
            "to": to_peer,
            "from": from_peer,
            "room": room,
            "message": message,
            "ts": time.time(),
        }
        with ROOM_LOCK:
            queue = RTC_QUEUES.setdefault(to_peer, [])
            queue.append(envelope)
        cond = get_rtc_condition(to_peer)
        with cond:
            cond.notify_all()
        self._send_json({"ok": True})

    def _handle_rtc_poll(self, query: str) -> None:
        params = urllib.parse.parse_qs(query)
        peer = (params.get("peer") or [""])[0].strip()
        if not peer:
            self._send_json({"error": "peer is required"}, status=HTTPStatus.BAD_REQUEST)
            return
        try:
            timeout = int((params.get("timeout") or ["20000"])[0])
        except ValueError:
            timeout = 20000
        timeout = max(1000, min(timeout, 30000))

        end_at = time.time() + (timeout / 1000.0)
        cond = get_rtc_condition(peer)
        messages: list[dict] = []

        while time.time() < end_at and not messages:
            with ROOM_LOCK:
                queue = RTC_QUEUES.setdefault(peer, [])
                if queue:
                    messages = queue[:]
                    queue.clear()
                    break
            remaining = max(0.0, end_at - time.time())
            wait_for = min(remaining, 1.0)
            if wait_for <= 0:
                break
            with cond:
                cond.wait(timeout=wait_for)

        self._send_json({"messages": messages})

    def _handle_frame_stream(self, query: str) -> None:
        params = urllib.parse.parse_qs(query)
        room = (params.get("room") or ["scanagbc"])[0].strip() or "scanagbc"
        cond = get_frame_condition(room)
        boundary = "frame"

        self.send_response(HTTPStatus.OK)
        self.send_header("Content-Type", f"multipart/x-mixed-replace; boundary={boundary}")
        self.send_header("Cache-Control", "no-cache, no-store, must-revalidate")
        self.send_header("Connection", "keep-alive")
        self.send_header("X-Accel-Buffering", "no")
        self._send_cors_headers()
        self.end_headers()

        last_version = -1
        try:
            while True:
                with ROOM_LOCK:
                    frame = FRAMES.setdefault(room, FrameState())
                    version = frame.version
                    data = frame.data
                    content_type = frame.content_type or "image/jpeg"

                if version > 0 and version != last_version and data:
                    header = (
                        f"--{boundary}\r\n"
                        f"Content-Type: {content_type}\r\n"
                        f"Content-Length: {len(data)}\r\n\r\n"
                    ).encode("utf-8")
                    self.wfile.write(header)
                    self.wfile.write(data)
                    self.wfile.write(b"\r\n")
                    self.wfile.flush()
                    last_version = version

                with cond:
                    cond.wait(timeout=10.0)
        except (BrokenPipeError, ConnectionResetError, socket.timeout):
            return

    def _handle_sync_stream(self, query: str) -> None:
        params = urllib.parse.parse_qs(query)
        room = (params.get("room") or ["scanagbc"])[0].strip() or "scanagbc"
        cond = get_room_condition(room)

        self.send_response(HTTPStatus.OK)
        self.send_header("Content-Type", "text/event-stream; charset=utf-8")
        self.send_header("Cache-Control", "no-cache, no-store, must-revalidate")
        self.send_header("Connection", "keep-alive")
        self.send_header("X-Accel-Buffering", "no")
        self._send_cors_headers()
        self.end_headers()

        last_version = -1
        try:
            while True:
                with ROOM_LOCK:
                    state = ROOMS.setdefault(room, RoomState())
                    payload = {
                        "room": room,
                        "index": state.index,
                        "version": state.version,
                        "source": state.source,
                        "updatedAt": state.updated_at,
                    }
                if payload["version"] != last_version:
                    message = json.dumps(payload)
                    self.wfile.write(f"data: {message}\n\n".encode("utf-8"))
                    self.wfile.flush()
                    last_version = payload["version"]

                with cond:
                    cond.wait(timeout=12.0)
                    # Heartbeat to keep the connection open behind some proxies.
                    self.wfile.write(b": ping\n\n")
                    self.wfile.flush()
        except (BrokenPipeError, ConnectionResetError, socket.timeout):
            return

    def _serve_static(self, raw_path: str) -> None:
        path = raw_path or "/"
        if path == "/":
            path = "/index.html"
        path = posixpath.normpath(path)
        if path.startswith("../"):
            self._send_json({"error": "Invalid path"}, status=HTTPStatus.BAD_REQUEST)
            return
        fs_path = (self.base_dir / path.lstrip("/")).resolve()
        try:
            fs_path.relative_to(self.base_dir.resolve())
        except ValueError:
            self._send_json({"error": "Invalid path"}, status=HTTPStatus.BAD_REQUEST)
            return
        if not fs_path.exists() or not fs_path.is_file():
            self._send_json({"error": "Not found"}, status=HTTPStatus.NOT_FOUND)
            return

        content_type, _ = mimetypes.guess_type(str(fs_path))
        if not content_type:
            content_type = "application/octet-stream"
        data = fs_path.read_bytes()
        self.send_response(HTTPStatus.OK)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self._send_cors_headers()
        self.end_headers()
        self.wfile.write(data)

    def _send_json(self, payload: dict, status: HTTPStatus = HTTPStatus.OK) -> None:
        data = json.dumps(payload).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self._send_cors_headers()
        self.end_headers()
        self.wfile.write(data)

    def _send_cors_headers(self) -> None:
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "GET,POST,OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Content-Type")


def parse_args() -> argparse.Namespace:
    root = Path(__file__).resolve().parent.parent / "apresentacion"
    parser = argparse.ArgumentParser(description="Serve presentation with sync")
    parser.add_argument("--host", default="0.0.0.0", help="Bind host")
    parser.add_argument("--port", type=int, default=8080, help="Bind port")
    parser.add_argument("--root", default=str(root), help="Presentation root directory")
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    base_dir = Path(args.root).resolve()
    if not base_dir.exists():
        raise SystemExit(f"Root directory not found: {base_dir}")
    server = ThreadingHTTPServer((args.host, args.port), PresentationHandler)
    server.base_dir = base_dir  # type: ignore[attr-defined]
    print(f"Serving {base_dir} on http://{args.host}:{args.port}")
    server.serve_forever()


if __name__ == "__main__":
    main()
