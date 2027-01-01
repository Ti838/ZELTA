#!/usr/bin/env python3
"""
Zelta Orange Pi Zero 3 Camera Sender.

Captures frames from a USB webcam and pushes the latest JPEG to the Laptop Server
(POST /frame). Auto-discovers the laptop on Wi-Fi via UDP beacon port 47800.

Dependencies on Orange Pi:
    pip install opencv-python-headless

Usage:
    python3 pi/pi_sender.py
    python3 pi/pi_sender.py --server 192.168.1.50:8000
"""

from __future__ import annotations

import argparse
import json
import socket
import time
import urllib.request

import cv2

BEACON_PORT = 47800


def discover_server(timeout_s: float = 3.0) -> str | None:
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    sock.settimeout(timeout_s)
    try:
        sock.bind(("", BEACON_PORT))
        data, addr = sock.recvfrom(1024)
        payload = json.loads(data.decode("utf-8"))
        if payload.get("app") == "zelta":
            port = int(payload.get("port", 8000))
            return f"{addr[0]}:{port}"
    except OSError:
        return None
    except json.JSONDecodeError:
        return None
    finally:
        sock.close()
    return None


def main() -> None:
    parser = argparse.ArgumentParser(description="Zelta Orange Pi Zero 3 USB Webcam Sender")
    parser.add_argument("--server", default="", help="Optional laptop host:port (auto-discovers if empty)")
    parser.add_argument("--camera", type=int, default=0, help="USB camera index")
    parser.add_argument("--width", type=int, default=640)
    parser.add_argument("--height", type=int, default=480)
    parser.add_argument("--fps", type=float, default=6.0)
    parser.add_argument("--quality", type=int, default=75)
    args = parser.parse_args()

    cap = cv2.VideoCapture(args.camera)
    cap.set(cv2.CAP_PROP_FRAME_WIDTH, args.width)
    cap.set(cv2.CAP_PROP_FRAME_HEIGHT, args.height)
    if not cap.isOpened():
        raise SystemExit(f"Could not open USB webcam index {args.camera}")

    interval = 1.0 / max(1.0, args.fps)
    server = args.server.strip() or None
    print("Zelta Orange Pi sender started.")

    try:
        while True:
            t0 = time.monotonic()
            if not server:
                server = discover_server()
                if not server:
                    print("Searching for Zelta laptop server on Wi-Fi...")
                    continue
                print(f"Found laptop server at {server}")

            ok, frame = cap.read()
            if not ok:
                time.sleep(0.2)
                continue

            encoded, buf = cv2.imencode(".jpg", frame, [int(cv2.IMWRITE_JPEG_QUALITY), args.quality])
            if not encoded:
                continue

            req = urllib.request.Request(
                f"http://{server}/frame",
                data=buf.tobytes(),
                headers={"Content-Type": "image/jpeg"},
                method="POST",
            )
            try:
                with urllib.request.urlopen(req, timeout=1.5):
                    pass
            except Exception:
                print(f"Lost connection to {server}")
                if not args.server.strip():
                    server = None
                time.sleep(0.5)

            sleep_s = interval - (time.monotonic() - t0)
            if sleep_s > 0:
                time.sleep(sleep_s)
    except KeyboardInterrupt:
        print("\nStopping sender...")
    finally:
        cap.release()


if __name__ == "__main__":
    main()
