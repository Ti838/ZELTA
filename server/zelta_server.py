#!/usr/bin/env python3
"""
Zelta Laptop Model Server (100% offline, stdlib-only core).

- Broadcasts UDP discovery beacon on port 47800 every 1s so Orange Pi & Flutter app
  auto-discover this laptop with zero static IP setup.
- Receives latest camera JPEG from Orange Pi Zero 3 on POST /frame.
- Runs detect_water(jpeg_bytes) -> (seen: bool, distance_m: float|None, overlay_jpeg: bytes|None).
  Replace the placeholder hook below with your real ONNX / PyTorch / YOLO model.
- Serves GET /status, GET /frame.jpg, and POST /config for the Zelta Flutter app.

Usage:
    python server/zelta_server.py --port 8000
"""

from __future__ import annotations

import argparse
import json
import socket
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

BEACON_PORT = 47800
CAMERA_TIMEOUT_S = 2.0
HOLD_S = 2.0


def detect_water(jpeg_bytes: bytes, danger_distance_m: float) -> tuple[bool, float | None, bytes]:
    """
    MODEL PLUG-IN HOOK:
    Replace this function with your actual water-detection model + distance estimate.
    Return: (water_seen, nearest_distance_m, preview_jpeg_bytes)
    """
    return False, None, jpeg_bytes


class ServerState:
    def __init__(self, danger_distance_m: float = 2.0) -> None:
        self.lock = threading.Lock()
        self.danger_distance_m = danger_distance_m
        self.last_frame: bytes | None = None
        self.last_frame_ts: float = 0.0
        self.level = "FAULT"
        self.text = "Waiting for Orange Pi camera..."
        self.distance_m: float | None = None
        self.fps = 0.0
        self.seq = 0
        self._last_seen_danger = float("-inf")
        self._last_seen_warning = float("-inf")

    def ingest_frame(self, jpeg_bytes: bytes) -> None:
        now = time.monotonic()
        with self.lock:
            threshold = self.danger_distance_m
            prev_ts = self.last_frame_ts
        seen, dist_m, preview = detect_water(jpeg_bytes, threshold)
        with self.lock:
            if prev_ts > 0:
                inst = 1.0 / max(0.001, now - prev_ts)
                self.fps = 0.8 * self.fps + 0.2 * inst
            self.last_frame_ts = now
            self.last_frame = preview
            self.seq += 1
            self.distance_m = dist_m

            if not seen:
                target = "CLEAR"
                msg = "No water in view"
            elif dist_m is not None and dist_m <= threshold:
                target = "DANGER"
                msg = f"Water about {dist_m:.1f} m away"
                self._last_seen_danger = now
            else:
                target = "WARNING"
                msg = f"Water about {dist_m:.1f} m away" if dist_m is not None else "Water spotted in view"
                self._last_seen_warning = now

            if target == "DANGER" or (self.level == "DANGER" and now - self._last_seen_danger < HOLD_S):
                self.level = "DANGER"
            elif target == "WARNING" or (self.level == "WARNING" and now - self._last_seen_warning < HOLD_S):
                self.level = "WARNING"
            else:
                self.level = "CLEAR"
            self.text = msg

    def snapshot_status(self) -> dict:
        now = time.monotonic()
        with self.lock:
            age = (now - self.last_frame_ts) if self.last_frame_ts > 0 else None
            cam_ok = age is not None and age <= CAMERA_TIMEOUT_S
            if not cam_ok:
                # Fail-safe latch: keep DANGER if camera died during danger
                level = "DANGER" if self.level == "DANGER" else "FAULT"
                text = (
                    "Camera offline during DANGER — check the child!"
                    if level == "DANGER"
                    else "Waiting for Orange Pi camera..."
                )
            else:
                level = self.level
                text = self.text
            return {
                "level": level,
                "text": text,
                "distance_m": self.distance_m,
                "nearest_m": self.distance_m,
                "camera_connected": cam_ok,
                "camera_age_s": round(age, 2) if age is not None else None,
                "fps": round(self.fps, 1) if cam_ok else 0.0,
                "danger_distance_m": self.danger_distance_m,
                "seq": self.seq,
            }


def run_beacon(http_port: int, stop_event: threading.Event) -> None:
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
    payload = json.dumps({"app": "zelta", "port": http_port}).encode("utf-8")
    while not stop_event.is_set():
        try:
            sock.sendto(payload, ("255.255.255.255", BEACON_PORT))
        except OSError:
            pass
        stop_event.wait(1.0)
    sock.close()


def make_handler(state: ServerState):
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, fmt: str, *args) -> None:
            return

        def _send_json(self, code: int, data: dict) -> None:
            body = json.dumps(data).encode("utf-8")
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self) -> None:
            if self.path.startswith("/status"):
                self._send_json(200, state.snapshot_status())
            elif self.path.startswith("/frame.jpg"):
                with state.lock:
                    frame = state.last_frame
                if not frame:
                    self.send_response(204)
                    self.end_headers()
                    return
                self.send_response(200)
                self.send_header("Content-Type", "image/jpeg")
                self.send_header("Cache-Control", "no-store")
                self.send_header("Content-Length", str(len(frame)))
                self.end_headers()
                self.wfile.write(frame)
            else:
                self._send_json(404, {"error": "not found"})

        def do_POST(self) -> None:
            length = int(self.headers.get("Content-Length", "0"))
            body = self.rfile.read(length) if length > 0 else b""
            if self.path.startswith("/frame"):
                if not body:
                    self._send_json(400, {"error": "empty frame"})
                    return
                state.ingest_frame(body)
                self._send_json(200, {"ok": True})
            elif self.path.startswith("/config"):
                try:
                    cfg = json.loads(body.decode("utf-8"))
                    dist = float(cfg.get("danger_distance_m", state.danger_distance_m))
                    if not (0.5 <= dist <= 15.0):
                        raise ValueError("out of range")
                    with state.lock:
                        state.danger_distance_m = dist
                    self._send_json(200, {"ok": True, "danger_distance_m": dist})
                except Exception as exc:
                    self._send_json(400, {"error": str(exc)})
            else:
                self._send_json(404, {"error": "not found"})

    return Handler


def main() -> None:
    parser = argparse.ArgumentParser(description="Zelta Laptop Model Server")
    parser.add_argument("--host", default="0.0.0.0")
    parser.add_argument("--port", type=int, default=8000)
    parser.add_argument("--danger-m", type=float, default=2.0)
    args = parser.parse_args()

    state = ServerState(danger_distance_m=args.danger_m)
    stop_event = threading.Event()
    beacon = threading.Thread(target=run_beacon, args=(args.port, stop_event), daemon=True)
    beacon.start()

    server = ThreadingHTTPServer((args.host, args.port), make_handler(state))
    print(f"Zelta server listening on http://{args.host}:{args.port} (UDP beacon :{BEACON_PORT})")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\nStopping Zelta server...")
    finally:
        stop_event.set()
        server.server_close()


if __name__ == "__main__":
    main()
