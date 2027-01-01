#!/usr/bin/env python3
"""
Zelta Server — Premium Industrial Offline Control Center.

Built-in protocols (ZERO external installs required):
  - HTTP (:8000):        GET /status, GET /frame.jpg, POST /config, POST /frame
  - WebSocket (/ws):     RFC 6455 instant push on same port
  - UDP Beacon (:47800): Zero-config LAN auto-discovery
  - MQTT Broker (:1883): Lightweight MQTT v3.1.1 broker (CONNECT/SUBSCRIBE/PUBLISH/PING)
"""

from __future__ import annotations

import base64
import hashlib
import io
import json
import os
import queue
import socket
import struct
import subprocess
import sys
import threading
import time
from datetime import datetime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from tkinter import filedialog, messagebox

import customtkinter as ctk
from PIL import Image

try:
    import winsound
except ImportError:
    winsound = None

BEACON_PORT = 47800
MQTT_PORT = 1883
TCP_PORT = 9000
MQTT_TOPIC = "zelta/status"
CAMERA_TIMEOUT_S = 2.0
HOLD_S = 2.0
CLIENT_ACTIVE_S = 6.0
WS_GUID = "258EAFA5-E914-47DA-95CA-C5AB0C5B85B1"


def resource_path(name: str) -> str:
    base = getattr(sys, "_MEIPASS", os.path.dirname(os.path.abspath(__file__)))
    return os.path.join(base, name)


CONFIG_FILE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "studio_config.json")


def detect_lan_ips() -> list[str]:
    ips: list[str] = []
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.settimeout(0.2)
        s.connect(("8.8.8.8", 80))
        primary = s.getsockname()[0]
        s.close()
        if primary and not primary.startswith("127."):
            ips.append(primary)
    except OSError:
        pass
    try:
        for info in socket.getaddrinfo(socket.gethostname(), None, socket.AF_INET):
            ip = info[4][0]
            if not ip.startswith("127.") and ip not in ips:
                ips.append(ip)
    except OSError:
        pass
    return ips or ["127.0.0.1"]


def ws_encode_text(text: str) -> bytes:
    payload = text.encode("utf-8")
    n = len(payload)
    if n < 126:
        return bytes([0x81, n]) + payload
    if n < 65536:
        return bytes([0x81, 126]) + struct.pack("!H", n) + payload
    return bytes([0x81, 127]) + struct.pack("!Q", n) + payload


def mqtt_encode_remaining(length: int) -> bytes:
    out = bytearray()
    while True:
        byte = length % 128
        length //= 128
        if length > 0:
            byte |= 0x80
        out.append(byte)
        if length == 0:
            break
    return bytes(out)


def mqtt_read_remaining(sock: socket.socket) -> int | None:
    multiplier = 1
    value = 0
    for _ in range(4):
        b = sock.recv(1)
        if not b:
            return None
        digit = b[0]
        value += (digit & 127) * multiplier
        if (digit & 128) == 0:
            return value
        multiplier *= 128
    return value


def mqtt_recv_exact(sock: socket.socket, n: int) -> bytes | None:
    buf = bytearray()
    while len(buf) < n:
        chunk = sock.recv(n - len(buf))
        if not chunk:
            return None
        buf.extend(chunk)
    return bytes(buf)


def mqtt_encode_publish(topic: str, payload: bytes) -> bytes:
    t = topic.encode("utf-8")
    body = struct.pack("!H", len(t)) + t + payload
    return b"\x30" + mqtt_encode_remaining(len(body)) + body


class MiniMqttBroker:
    """Lightweight built-in MQTT v3.1.1 broker so Zelta MQTT mode works with zero extra installs."""

    def __init__(self, log_fn, get_status_json) -> None:
        self.log = log_fn
        self.get_status_json = get_status_json
        self.lock = threading.Lock()
        self.clients: list[tuple[socket.socket, str, set[str]]] = []
        self._stop = threading.Event()
        self._srv: socket.socket | None = None

    def start(self, port: int = MQTT_PORT) -> None:
        self._stop.clear()
        srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        srv.bind(("0.0.0.0", port))
        srv.listen(16)
        srv.settimeout(1.0)
        self._srv = srv
        threading.Thread(target=self._accept_loop, daemon=True).start()
        self.log(f"Built-in MQTT broker listening on :{port} (topic: {MQTT_TOPIC})")

    def stop(self) -> None:
        self._stop.set()
        with self.lock:
            for s, _ip, _subs in self.clients:
                try:
                    s.close()
                except OSError:
                    pass
            self.clients.clear()
        if self._srv:
            try:
                self._srv.close()
            except OSError:
                pass
            self._srv = None

    def broadcast(self, topic: str, payload_text: str) -> None:
        pkt = mqtt_encode_publish(topic, payload_text.encode("utf-8"))
        dead = []
        with self.lock:
            targets = list(self.clients)
        for item in targets:
            s, _ip, subs = item
            if topic in subs or "#" in subs:
                try:
                    s.sendall(pkt)
                except OSError:
                    dead.append(item)
        if dead:
            with self.lock:
                for item in dead:
                    if item in self.clients:
                        self.clients.remove(item)
                    try:
                        item[0].close()
                    except OSError:
                        pass

    def active_ips(self) -> list[str]:
        with self.lock:
            return [ip for _s, ip, _subs in self.clients]

    def _accept_loop(self) -> None:
        while not self._stop.is_set() and self._srv is not None:
            try:
                conn, addr = self._srv.accept()
            except socket.timeout:
                continue
            except OSError:
                break
            threading.Thread(target=self._handle_client, args=(conn, addr[0]), daemon=True).start()

    def _handle_client(self, conn: socket.socket, ip: str) -> None:
        item = (conn, ip, set())
        try:
            conn.settimeout(30.0)
            first = conn.recv(1)
            if not first or (first[0] >> 4) != 1:
                conn.close()
                return
            rem = mqtt_read_remaining(conn)
            if rem is None or mqtt_recv_exact(conn, rem) is None:
                conn.close()
                return
            conn.sendall(b"\x20\x02\x00\x00")  # CONNACK accepted
            with self.lock:
                self.clients.append(item)
            self.log(f"Phone connected via MQTT ({ip})")

            while not self._stop.is_set():
                try:
                    hdr = conn.recv(1)
                except socket.timeout:
                    continue
                if not hdr:
                    break
                ptype = hdr[0] >> 4
                rlen = mqtt_read_remaining(conn)
                if rlen is None:
                    break
                data = mqtt_recv_exact(conn, rlen) if rlen > 0 else b""
                if data is None:
                    break
                if ptype == 8 and len(data) >= 2:  # SUBSCRIBE
                    pid = data[:2]
                    pos = 2
                    grants = bytearray()
                    while pos + 2 <= len(data):
                        tlen = struct.unpack("!H", data[pos:pos + 2])[0]
                        pos += 2
                        topic = data[pos:pos + tlen].decode("utf-8", errors="ignore")
                        pos += tlen + 1
                        item[2].add(topic)
                        grants.append(0)
                    conn.sendall(b"\x90" + mqtt_encode_remaining(2 + len(grants)) + pid + bytes(grants))
                    if MQTT_TOPIC in item[2] or "#" in item[2]:
                        conn.sendall(mqtt_encode_publish(MQTT_TOPIC, self.get_status_json().encode("utf-8")))
                elif ptype == 12:  # PINGREQ
                    conn.sendall(b"\xd0\x00")
                elif ptype == 14:  # DISCONNECT
                    break
        except OSError:
            pass
        finally:
            with self.lock:
                if item in self.clients:
                    self.clients.remove(item)
            try:
                conn.close()
            except OSError:
                pass
            self.log(f"MQTT phone disconnected ({ip})")


class MiniTcpServer:
    """Raw newline-delimited JSON TCP push server (lowest latency offline protocol)."""

    def __init__(self, log_fn, get_status_json) -> None:
        self.log = log_fn
        self.get_status_json = get_status_json
        self.lock = threading.Lock()
        self.clients: list[tuple[socket.socket, str]] = []
        self._stop = threading.Event()
        self._srv: socket.socket | None = None

    def start(self, port: int = TCP_PORT) -> None:
        self._stop.clear()
        srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        srv.bind(("0.0.0.0", port))
        srv.listen(16)
        srv.settimeout(1.0)
        self._srv = srv
        threading.Thread(target=self._accept_loop, daemon=True).start()
        self.log(f"Raw TCP stream listening on :{port}")

    def stop(self) -> None:
        self._stop.set()
        with self.lock:
            for s, _ip in self.clients:
                try:
                    s.close()
                except OSError:
                    pass
            self.clients.clear()
        if self._srv:
            try:
                self._srv.close()
            except OSError:
                pass
            self._srv = None

    def broadcast(self, payload_text: str) -> None:
        line = (payload_text + "\n").encode("utf-8")
        dead = []
        with self.lock:
            targets = list(self.clients)
        for item in targets:
            try:
                item[0].sendall(line)
            except OSError:
                dead.append(item)
        if dead:
            with self.lock:
                for item in dead:
                    if item in self.clients:
                        self.clients.remove(item)
                    try:
                        item[0].close()
                    except OSError:
                        pass

    def active_ips(self) -> list[str]:
        with self.lock:
            return [ip for _s, ip in self.clients]

    def _accept_loop(self) -> None:
        while not self._stop.is_set() and self._srv is not None:
            try:
                conn, addr = self._srv.accept()
            except socket.timeout:
                continue
            except OSError:
                break
            item = (conn, addr[0])
            with self.lock:
                self.clients.append(item)
            self.log(f"Phone connected via TCP ({addr[0]})")
            try:
                conn.sendall((self.get_status_json() + "\n").encode("utf-8"))
            except OSError:
                with self.lock:
                    if item in self.clients:
                        self.clients.remove(item)
                conn.close()


class ModelAdapter:
    """REAL ONNX Runtime inference engine supporting BOTH Zelta Segmentation & YOLOv8 .onnx models."""

    def __init__(self) -> None:
        self.path = ""
        self.kind = "demo"
        self.session = None
        self.input_name = "images"
        self.input_h = 640
        self.input_w = 640
        self.seg_threshold = 0.5
        self.conf_threshold = 0.35
        self.class_names: dict[int, str] = {}
        self.note = "Demo / manual mode"

    def load(self, path: str) -> tuple[bool, str]:
        if not path or not os.path.isfile(path):
            return False, "Model file not found."
        ext = os.path.splitext(path)[1].lower()
        name = os.path.basename(path)
        if ext == ".onnx":
            try:
                import onnxruntime as ort  # type: ignore

                opts = ort.SessionOptions()
                opts.intra_op_num_threads = 4
                session = ort.InferenceSession(path, sess_options=opts, providers=["CPUExecutionProvider"])
                inp = session.get_inputs()[0]
                self.input_name = inp.name
                shape = inp.shape
                if len(shape) == 4:
                    h = shape[2] if isinstance(shape[2], int) and shape[2] > 0 else 640
                    w = shape[3] if isinstance(shape[3], int) and shape[3] > 0 else 640
                    self.input_h, self.input_w = int(h), int(w)

                meta = session.get_modelmeta().custom_metadata_map or {}
                self.session = session
                self.path = path
                if "zelta" in meta:
                    cfg = json.loads(meta["zelta"])
                    sz = int(cfg.get("image_size", self.input_h))
                    self.input_h = self.input_w = sz
                    self.seg_threshold = float(cfg.get("threshold", 0.5))
                    self.kind = "zelta-seg"
                    self.note = f"ONNX Zelta Seg READY: {name} ({sz}x{sz})"
                else:
                    self.kind = "yolov8-onnx"
                    self.class_names = {}
                    if "names" in meta:
                        try:
                            import ast

                            parsed = ast.literal_eval(meta["names"])
                            if isinstance(parsed, dict):
                                self.class_names = {int(k): str(v) for k, v in parsed.items()}
                        except Exception:
                            pass
                    self.note = f"ONNX YOLOv8 READY: {name} ({self.input_w}x{self.input_h})"
                return True, self.note
            except ImportError:
                return False, "onnxruntime not installed. Run: pip install onnxruntime"
            except Exception as exc:
                return False, f"Failed to load ONNX: {exc}"
        if ext == ".pt":
            try:
                from ultralytics import YOLO  # type: ignore

                self.session = YOLO(path)
                self.path, self.kind = path, "yolo-pt"
                self.note = f"YOLO .pt READY: {name}"
                return True, self.note
            except ImportError:
                return False, "For .pt models install ultralytics, OR export to .onnx from Colab."
            except Exception as exc:
                return False, f"Failed to load .pt: {exc}"
        return False, "Choose a .onnx or .pt file."

    @staticmethod
    def _estimate_distance_from_y(bottom_norm_y: float) -> float:
        """Simple monotonic ground estimate: bottom edge ~0.5m, middle ~3.5m, top ~6.0m."""
        y = max(0.05, min(0.99, bottom_norm_y))
        return round(max(0.5, min(6.5, 0.5 + (1.0 - y) * 5.8)), 1)

    def infer(self, jpeg_bytes: bytes, danger_m: float) -> tuple[bool, float | None, bytes]:
        if self.session is None or self.kind == "demo":
            return False, None, jpeg_bytes
        try:
            import cv2  # type: ignore
            import numpy as np  # type: ignore

            arr = np.frombuffer(jpeg_bytes, dtype=np.uint8)
            bgr = cv2.imdecode(arr, cv2.IMREAD_COLOR)
            if bgr is None:
                return False, None, jpeg_bytes
            orig_h, orig_w = bgr.shape[:2]

            if self.kind == "zelta-seg":
                rgb = cv2.cvtColor(bgr, cv2.COLOR_BGR2RGB)
                resized = cv2.resize(rgb, (self.input_w, self.input_h), interpolation=cv2.INTER_AREA)
                blob = (resized.astype(np.float32) / 255.0).transpose(2, 0, 1)[None, ...]
                logits = self.session.run(None, {self.input_name: blob})[0]
                if logits.ndim == 4:
                    logits = logits[0, 0]
                elif logits.ndim == 3:
                    logits = logits[0]
                probs = 1.0 / (1.0 + np.exp(-np.clip(logits, -30, 30)))
                mask_small = (probs >= self.seg_threshold).astype(np.uint8)
                mask = cv2.resize(mask_small, (orig_w, orig_h), interpolation=cv2.INTER_NEAREST)
                ys = np.where(mask > 0)[0]
                if ys.size < max(30, int(orig_w * orig_h * 0.002)):
                    return False, None, jpeg_bytes
                bottom_y = float(np.percentile(ys, 98)) / float(orig_h)
                dist_m = self._estimate_distance_from_y(bottom_y)
                overlay = bgr.copy()
                overlay[mask > 0] = (255, 140, 0)  # BGR cyan-blue water highlight
                annotated = cv2.addWeighted(overlay, 0.45, bgr, 0.55, 0)
                ok, buf = cv2.imencode(".jpg", annotated, [int(cv2.IMWRITE_JPEG_QUALITY), 72])
                return True, dist_m, (buf.tobytes() if ok else jpeg_bytes)

            if self.kind == "yolov8-onnx":
                rgb = cv2.cvtColor(bgr, cv2.COLOR_BGR2RGB)
                resized = cv2.resize(rgb, (self.input_w, self.input_h), interpolation=cv2.INTER_LINEAR)
                blob = (resized.astype(np.float32) / 255.0).transpose(2, 0, 1)[None, ...]
                out = self.session.run(None, {self.input_name: blob})[0]
                preds = np.squeeze(out)
                if preds.ndim != 2:
                    return False, None, jpeg_bytes
                if preds.shape[0] < preds.shape[1] and preds.shape[0] <= 128:
                    preds = preds.T  # [N, 4+C]
                if preds.shape[1] < 5:
                    return False, None, jpeg_bytes
                boxes_raw = preds[:, :4]
                scores_all = preds[:, 4:]
                cls_ids = np.argmax(scores_all, axis=1)
                confs = scores_all[np.arange(scores_all.shape[0]), cls_ids]
                keep = confs >= self.conf_threshold
                if not np.any(keep):
                    return False, None, jpeg_bytes
                sx, sy = orig_w / float(self.input_w), orig_h / float(self.input_h)
                xywh, kept_cls, kept_conf = [], [], []
                for box, c, cid in zip(boxes_raw[keep], confs[keep], cls_ids[keep]):
                    cx, cy, w, h = box
                    x1 = int((cx - w / 2) * sx)
                    y1 = int((cy - h / 2) * sy)
                    xywh.append([x1, y1, int(w * sx), int(h * sy)])
                    kept_conf.append(float(c))
                    kept_cls.append(int(cid))
                idxs = cv2.dnn.NMSBoxes(xywh, kept_conf, self.conf_threshold, 0.45)
                if len(idxs) == 0:
                    return False, None, jpeg_bytes
                annotated = bgr.copy()
                max_bottom = 0.0
                for idx in np.array(idxs).flatten():
                    x, y, w, h = xywh[idx]
                    x1, y1 = max(0, x), max(0, y)
                    x2, y2 = min(orig_w - 1, x + w), min(orig_h - 1, y + h)
                    max_bottom = max(max_bottom, y2 / float(orig_h))
                    label = self.class_names.get(kept_cls[idx], f"obj{kept_cls[idx]}")
                    cv2.rectangle(annotated, (x1, y1), (x2, y2), (0, 80, 255), 2)
                    cv2.putText(
                        annotated, f"{label} {kept_conf[idx]:.2f}",
                        (x1, max(18, y1 - 6)), cv2.FONT_HERSHEY_SIMPLEX, 0.55, (0, 80, 255), 2,
                    )
                dist_m = self._estimate_distance_from_y(max_bottom)
                ok, buf = cv2.imencode(".jpg", annotated, [int(cv2.IMWRITE_JPEG_QUALITY), 72])
                return True, dist_m, (buf.tobytes() if ok else jpeg_bytes)

            if self.kind == "yolo-pt":
                results = self.session.predict(bgr, conf=self.conf_threshold, verbose=False)
                if not results or results[0].boxes is None or len(results[0].boxes) == 0:
                    return False, None, jpeg_bytes
                max_bottom = float(results[0].boxes.xyxy[:, 3].max().item()) / float(orig_h)
                dist_m = self._estimate_distance_from_y(max_bottom)
                annotated = results[0].plot()
                ok, buf = cv2.imencode(".jpg", annotated, [int(cv2.IMWRITE_JPEG_QUALITY), 72])
                return True, dist_m, (buf.tobytes() if ok else jpeg_bytes)
        except Exception:
            pass
        return False, None, jpeg_bytes

class ZeltaEngine:
    def __init__(self, log_fn, model: ModelAdapter) -> None:
        self.lock = threading.Lock()
        self.log = log_fn
        self.model = model
        self.danger_distance_m = 2.0
        self.port = 8000
        self.mqtt_enabled = True
        self.started_at = 0.0
        self.last_frame: bytes | None = None
        self.last_frame_ts = 0.0
        self.level = "FAULT"
        self.text = "Waiting for Orange Pi camera..."
        self.distance_m: float | None = None
        self.fps = 0.0
        self.seq = 0
        self.manual_override: str | None = None
        self._last_danger_ts = float("-inf")
        self._last_warn_ts = float("-inf")
        self.http_clients: dict[str, float] = {}
        self.ws_clients: list[tuple[socket.socket, str]] = []
        self._stop = threading.Event()
        self._httpd: ThreadingHTTPServer | None = None
        self.sse_clients: list[tuple[socket.socket, str]] = []
        self.mqtt = MiniMqttBroker(log_fn, lambda: json.dumps(self.status_dict()))
        self.tcp = MiniTcpServer(log_fn, lambda: json.dumps(self.status_dict()))

    def start(self, port: int, danger_m: float, enable_beacon: bool = True, enable_mqtt: bool = True) -> None:
        self.port = port
        self.danger_distance_m = danger_m
        self.mqtt_enabled = enable_mqtt
        self.started_at = time.monotonic()
        self._stop.clear()
        self._httpd = ThreadingHTTPServer(("0.0.0.0", port), self._make_handler())
        threading.Thread(target=self._httpd.serve_forever, daemon=True).start()
        if enable_beacon:
            threading.Thread(target=self._run_beacon, daemon=True).start()
        if enable_mqtt:
            try:
                self.mqtt.start(MQTT_PORT)
            except OSError as exc:
                self.log(f"MQTT port {MQTT_PORT} busy ({exc}) — HTTP & WS still active.")
        try:
            self.tcp.start(TCP_PORT)
        except OSError as exc:
            self.log(f"TCP port {TCP_PORT} busy ({exc})")
        threading.Thread(target=self._push_ticker, daemon=True).start()
        self.log(f"Zelta Server started on :{port} (HTTP + WS /ws + UDP :{BEACON_PORT})")

    def stop(self) -> None:
        self._stop.set()
        self.mqtt.stop()
        self.tcp.stop()
        with self.lock:
            for sock, _ip in self.sse_clients:
                try:
                    sock.close()
                except OSError:
                    pass
            self.sse_clients.clear()
        with self.lock:
            for sock, _ip in self.ws_clients:
                try:
                    sock.close()
                except OSError:
                    pass
            self.ws_clients.clear()
            self.http_clients.clear()
        if self._httpd:
            self._httpd.shutdown()
            self._httpd.server_close()
            self._httpd = None
        self.log("Server stopped.")

    def set_manual(self, level: str | None) -> None:
        with self.lock:
            self.manual_override = level
            if level is None:
                self.text = "Waiting for Orange Pi camera..."
                self.distance_m = None
                self.log("Switched back to live camera mode.")
            else:
                self.level = level
                self.seq += 1
                if level == "DANGER":
                    self.distance_m = max(0.5, round(self.danger_distance_m * 0.6, 1))
                    self.text = f"[Server Test] Water about {self.distance_m:.1f} m away"
                elif level == "WARNING":
                    self.distance_m = round(self.danger_distance_m + 1.4, 1)
                    self.text = f"[Server Test] Water about {self.distance_m:.1f} m away"
                elif level == "CLEAR":
                    self.distance_m = None
                    self.text = "[Server Test] No water in view"
                else:
                    self.distance_m = None
                    self.text = "[Server Test] Camera offline"
                self.log(f"Test trigger -> {level}")
        self._broadcast_all()

    def set_danger_distance(self, value: float) -> None:
        with self.lock:
            self.danger_distance_m = max(0.5, min(15.0, value))
        self.log(f"Danger distance synced from phone: {self.danger_distance_m:.1f} m")
        self._broadcast_all()

    def ingest_frame(self, jpeg_bytes: bytes) -> None:
        now = time.monotonic()
        with self.lock:
            threshold, prev_ts, manual = self.danger_distance_m, self.last_frame_ts, self.manual_override
        seen, dist_m, preview = self.model.infer(jpeg_bytes, threshold)
        with self.lock:
            if prev_ts > 0:
                self.fps = 0.8 * self.fps + 0.2 / max(0.001, now - prev_ts)
            self.last_frame_ts, self.last_frame = now, preview
            self.seq += 1
            if manual is None:
                self.distance_m = dist_m
                if not seen:
                    target, msg = "CLEAR", "No water in view"
                elif dist_m is not None and dist_m <= threshold:
                    target, msg = "DANGER", f"Water about {dist_m:.1f} m away"
                    self._last_danger_ts = now
                else:
                    target = "WARNING"
                    msg = f"Water about {dist_m:.1f} m away" if dist_m is not None else "Water spotted in view"
                    self._last_warn_ts = now
                if target == "DANGER" or (self.level == "DANGER" and now - self._last_danger_ts < HOLD_S):
                    self.level = "DANGER"
                elif target == "WARNING" or (self.level == "WARNING" and now - self._last_warn_ts < HOLD_S):
                    self.level = "WARNING"
                else:
                    self.level = "CLEAR"
                self.text = msg
        self._broadcast_all()

    def status_dict(self) -> dict:
        now = time.monotonic()
        with self.lock:
            age = (now - self.last_frame_ts) if self.last_frame_ts > 0 else None
            cam_live = age is not None and age <= CAMERA_TIMEOUT_S
            if self.manual_override is not None:
                level, text, cam_ok = self.manual_override, self.text, self.manual_override != "FAULT"
            elif not cam_live:
                level = "DANGER" if self.level == "DANGER" else "FAULT"
                text = "Camera offline during DANGER!" if level == "DANGER" else "Waiting for Orange Pi camera..."
                cam_ok = False
            else:
                level, text, cam_ok = self.level, self.text, True
            return {
                "level": level,
                "text": text,
                "distance_m": self.distance_m,
                "nearest_m": self.distance_m,
                "camera_connected": cam_ok,
                "camera_age_s": round(age, 2) if age is not None else None,
                "fps": round(self.fps, 1) if cam_live else 0.0,
                "danger_distance_m": self.danger_distance_m,
                "seq": self.seq,
            }

    def connected_devices(self) -> list[str]:
        now = time.monotonic()
        out: list[str] = []
        with self.lock:
            self.http_clients = {ip: ts for ip, ts in self.http_clients.items() if now - ts <= CLIENT_ACTIVE_S}
            for ip, ts in self.http_clients.items():
                out.append(f"HTTP   {ip:<15}  ({now - ts:.1f}s ago)")
            for _s, ip in self.ws_clients:
                out.append(f"WS     {ip:<15}  (live)")
            for _s, ip in self.sse_clients:
                out.append(f"SSE    {ip:<15}  (live)")
        for ip in self.mqtt.active_ips():
            out.append(f"MQTT   {ip:<15}  (live)")
        for ip in self.tcp.active_ips():
            out.append(f"TCP    {ip:<15}  (live)")
        return out

    def uptime_str(self) -> str:
        if self.started_at <= 0:
            return "00:00:00"
        h, rem = divmod(int(time.monotonic() - self.started_at), 3600)
        m, s = divmod(rem, 60)
        return f"{h:02d}:{m:02d}:{s:02d}"

    def _run_beacon(self) -> None:
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
        payload = json.dumps({"app": "zelta", "port": self.port}).encode("utf-8")
        while not self._stop.is_set():
            try:
                sock.sendto(payload, ("255.255.255.255", BEACON_PORT))
            except OSError:
                pass
            self._stop.wait(1.0)
        sock.close()

    def _broadcast_all(self) -> None:
        payload = json.dumps(self.status_dict())
        frame = ws_encode_text(payload)
        dead: list[tuple[socket.socket, str]] = []
        with self.lock:
            targets = list(self.ws_clients)
        for item in targets:
            try:
                item[0].sendall(frame)
            except OSError:
                dead.append(item)
        if dead:
            with self.lock:
                for item in dead:
                    if item in self.ws_clients:
                        self.ws_clients.remove(item)
                    try:
                        item[0].close()
                    except OSError:
                        pass
        self.mqtt.broadcast(MQTT_TOPIC, payload)
        self.tcp.broadcast(payload)
        sse_pkt = f"data: {payload}\n\n".encode("utf-8")
        dead_sse = []
        with self.lock:
            sse_targets = list(self.sse_clients)
        for item in sse_targets:
            try:
                item[0].sendall(sse_pkt)
            except OSError:
                dead_sse.append(item)
        if dead_sse:
            with self.lock:
                for item in dead_sse:
                    if item in self.sse_clients:
                        self.sse_clients.remove(item)
                    try:
                        item[0].close()
                    except OSError:
                        pass

    def _push_ticker(self) -> None:
        while not self._stop.is_set():
            self._broadcast_all()
            self._stop.wait(1.0)

    def _make_handler(self):
        engine = self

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
                if self.path.startswith("/ws") and self.headers.get("Upgrade", "").lower() == "websocket":
                    key = self.headers.get("Sec-WebSocket-Key", "")
                    if not key:
                        self.send_response(400)
                        self.end_headers()
                        return
                    accept = base64.b64encode(hashlib.sha1((key + WS_GUID).encode()).digest()).decode()
                    self.send_response(101, "Switching Protocols")
                    self.send_header("Upgrade", "websocket")
                    self.send_header("Connection", "Upgrade")
                    self.send_header("Sec-WebSocket-Accept", accept)
                    self.end_headers()
                    item = (self.connection, self.client_address[0])
                    with engine.lock:
                        engine.ws_clients.append(item)
                    engine.log(f"Phone connected via WS ({item[1]})")
                    try:
                        item[0].sendall(ws_encode_text(json.dumps(engine.status_dict())))
                        item[0].settimeout(2.0)
                        while not engine._stop.is_set():
                            try:
                                if not item[0].recv(256):
                                    break
                            except socket.timeout:
                                continue
                    except OSError:
                        pass
                    finally:
                        with engine.lock:
                            if item in engine.ws_clients:
                                engine.ws_clients.remove(item)
                        engine.log(f"WS phone disconnected ({item[1]})")
                    return
                if self.path.startswith("/events"):
                    self.send_response(200)
                    self.send_header("Content-Type", "text/event-stream")
                    self.send_header("Cache-Control", "no-cache")
                    self.send_header("Connection", "keep-alive")
                    self.end_headers()
                    item = (self.connection, self.client_address[0])
                    with engine.lock:
                        engine.sse_clients.append(item)
                    engine.log(f"Phone connected via SSE ({item[1]})")
                    try:
                        item[0].sendall(f"data: {json.dumps(engine.status_dict())}\n\n".encode("utf-8"))
                        while not engine._stop.is_set():
                            time.sleep(1.0)
                    except OSError:
                        pass
                    finally:
                        with engine.lock:
                            if item in engine.sse_clients:
                                engine.sse_clients.remove(item)
                        engine.log(f"SSE phone disconnected ({item[1]})")
                    return
                if self.path.startswith("/status"):
                    with engine.lock:
                        engine.http_clients[self.client_address[0]] = time.monotonic()
                    self._send_json(200, engine.status_dict())
                elif self.path.startswith("/frame.jpg"):
                    with engine.lock:
                        frame = engine.last_frame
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
                    engine.ingest_frame(body)
                    self._send_json(200, {"ok": True})
                elif self.path.startswith("/config"):
                    try:
                        cfg = json.loads(body.decode("utf-8"))
                        engine.set_danger_distance(float(cfg.get("danger_distance_m", engine.danger_distance_m)))
                        self._send_json(200, {"ok": True, "danger_distance_m": engine.danger_distance_m})
                    except Exception as exc:
                        self._send_json(400, {"error": str(exc)})
                else:
                    self._send_json(404, {"error": "not found"})

        return Handler


class ZeltaStudioApp(ctk.CTk):
    BG = "#0A0B0E"
    CARD = "#13161C"
    INPUT = "#0E1015"
    BORDER = "#232732"
    ELEVATED = "#1D212B"
    INK = "#F3F4F6"
    MUTED = "#8B93A4"
    ACCENT = "#F3F4F6"
    ACCENT_HOVER = "#E5E7EB"
    LIVE = "#38BDF8"
    GREEN = "#10B981"
    AMBER = "#F59E0B"
    RED = "#EF4444"
    PURPLE = "#A855F7"

    def __init__(self) -> None:
        super().__init__()
        ctk.set_appearance_mode("dark")
        self.title("Zelta Server")
        self.geometry("1040x600")
        self.minsize(860, 520)
        self.configure(fg_color=self.BG)
        self._set_icons()

        self.log_queue: queue.Queue[str] = queue.Queue()
        self.model = ModelAdapter()
        self.engine = ZeltaEngine(self._enqueue_log, self.model)
        self.running = False
        self.ips = detect_lan_ips()
        self._preview_ctk = None
        self._last_preview_seq = -1
        self._last_alert_level = "IDLE"
        self._last_beep_ts = 0.0
        self._last_banner_key = None
        self._last_devs_text = None
        self._last_health_text = None

        self.ip_var = ctk.StringVar(value=self.ips[0])
        self.port_var = ctk.StringVar(value="8000")
        self.danger_var = ctk.StringVar(value="2.0 m")
        self.beacon_var = ctk.BooleanVar(value=True)
        self.mqtt_var = ctk.BooleanVar(value=True)
        self.pc_sound_var = ctk.BooleanVar(value=True)
        self.model_var = ctk.StringVar(value="Demo / manual mode (no model loaded)")
        self.health_var = ctk.StringVar(value="Orange Pi: Waiting   ·   Phones: 0   ·   Uptime: 00:00:00")

        self._load_config()
        self._build_ui()
        self._refresh_details()
        self._run_precheck()
        self._tick()
        self.protocol("WM_DELETE_WINDOW", self._on_close)

    def _set_icons(self) -> None:
        ico = resource_path("zelta_logo.ico")
        if os.path.isfile(ico):
            try:
                self.iconbitmap(ico)
            except Exception:
                pass
        self._logo_img = None
        png = resource_path("zelta_logo.png")
        if os.path.isfile(png):
            try:
                self._logo_img = ctk.CTkImage(Image.open(png), size=(28, 28))
            except Exception:
                pass

    def _build_ui(self) -> None:
        # Slim header (~46px)
        hdr = ctk.CTkFrame(self, fg_color="transparent")
        hdr.pack(fill="x", padx=16, pady=(8, 4))
        if self._logo_img is not None:
            ctk.CTkLabel(hdr, image=self._logo_img, text="").pack(side="left", padx=(0, 8))
        ctk.CTkLabel(hdr, text="Zelta Server", font=ctk.CTkFont("Segoe UI", 17, "bold"), text_color=self.INK).pack(side="left")
        ctk.CTkLabel(hdr, text="·  Offline · HTTP · WS · MQTT · SSE · TCP", font=ctk.CTkFont("Segoe UI", 11), text_color=self.MUTED).pack(side="left", padx=(8, 0), pady=(2, 0))
        self.status_pill = ctk.CTkLabel(hdr, text="STOPPED", font=ctk.CTkFont("Segoe UI", 10, "bold"), fg_color=self.CARD, text_color=self.MUTED, corner_radius=999, padx=14, pady=4)
        self.status_pill.pack(side="right")

        # Slim live status banner (~52px)
        self.banner = ctk.CTkFrame(self, fg_color=self.CARD, border_color=self.BORDER, border_width=1, corner_radius=12)
        self.banner.pack(fill="x", padx=16, pady=(0, 4))
        bi = ctk.CTkFrame(self.banner, fg_color="transparent")
        bi.pack(fill="x", padx=14, pady=6)
        self.banner_title = ctk.CTkLabel(bi, text="Server Stopped", font=ctk.CTkFont("Segoe UI", 14, "bold"), text_color=self.INK)
        self.banner_title.pack(side="left")
        self.banner_sub = ctk.CTkLabel(bi, text="Check health pills below and click START SERVER", font=ctk.CTkFont("Segoe UI", 11), text_color=self.MUTED)
        self.banner_sub.pack(side="left", padx=(14, 0))

        # 4-Tile Industrial Live Telemetry KPI Row
        kpi = ctk.CTkFrame(self, fg_color="transparent")
        kpi.pack(fill="x", padx=16, pady=(0, 4))
        for i in range(4):
            kpi.grid_columnconfigure(i, weight=1, uniform="kpi")
        self.kpi_cam = self._kpi_tile(kpi, 0, "CAMERA", "WAITING", self.MUTED)
        self.kpi_fps = self._kpi_tile(kpi, 1, "STREAM FPS", "0.0", self.INK)
        self.kpi_phones = self._kpi_tile(kpi, 2, "PHONES", "0", self.INK)
        self.kpi_uptime = self._kpi_tile(kpi, 3, "UPTIME", "00:00:00", self.INK)

        # 3 Clean Tabs -> Every tab fits cleanly in < 460px height! ZERO clipping, ZERO scroll lag!
        tabs = ctk.CTkTabview(
            self,
            fg_color="transparent",
            segmented_button_fg_color=self.CARD,
            segmented_button_selected_color=self.BORDER,
            segmented_button_selected_hover_color=self.ELEVATED,
            segmented_button_unselected_color=self.INPUT,
            segmented_button_unselected_hover_color=self.CARD,
            text_color=self.INK,
            corner_radius=12,
        )
        tabs.pack(fill="both", expand=True, padx=16, pady=(0, 10))
        t_dash = tabs.add("  Dashboard  ")
        t_conn = tabs.add("  Connection & Test  ")
        t_logs = tabs.add("  Event Log  ")

        # ==================== TAB 1: DASHBOARD (2 cards each side = ALWAYS fits!) ====================
        t_dash.grid_columnconfigure(0, weight=5)
        t_dash.grid_columnconfigure(1, weight=7)
        t_dash.grid_rowconfigure(0, weight=1)
        d_left = ctk.CTkFrame(t_dash, fg_color="transparent")
        d_left.grid(row=0, column=0, sticky="nsew", padx=(0, 8), pady=4)
        d_right = ctk.CTkFrame(t_dash, fg_color="transparent")
        d_right.grid(row=0, column=1, sticky="nsew", padx=(8, 0), pady=4)

        # Left 1: Model
        c_model = self._card(d_left, "1. TRAINED MODEL (.ONNX / .PT)")
        ctk.CTkLabel(c_model, textvariable=self.model_var, font=ctk.CTkFont("Segoe UI", 12), text_color=self.INK, wraplength=400, justify="left").pack(anchor="w", pady=(0, 8))
        ctk.CTkButton(c_model, text="Choose Model File", command=self._choose_model, fg_color=self.BORDER, hover_color=self.ELEVATED, corner_radius=10, height=34).pack(anchor="w")

        # Left 2: Control + Health Pills
        c_ctrl = self._card(d_left, "2. SERVER CONTROL & HEALTH CHECK", expand=True)
        pills = ctk.CTkFrame(c_ctrl, fg_color="transparent")
        pills.pack(fill="x", pady=(0, 10))
        self.pill_ip = self._pill(pills, "IP")
        self.pill_port = self._pill(pills, "HTTP/WS")
        self.pill_mqtt = self._pill(pills, "MQTT")
        self.pill_fw = self._pill(pills, "Firewall")

        self.start_btn = ctk.CTkButton(c_ctrl, text="START SERVER", command=self._toggle_server, fg_color=self.ACCENT, hover_color=self.ACCENT_HOVER, text_color="#0A0B0E", font=ctk.CTkFont("Segoe UI", 13, "bold"), corner_radius=10, height=44)
        self.start_btn.pack(fill="x")

        arow = ctk.CTkFrame(c_ctrl, fg_color="transparent")
        arow.pack(fill="x", pady=(8, 10))
        ctk.CTkButton(arow, text="Auto-Allow Firewall", command=self._allow_firewall, fg_color=self.BORDER, hover_color=self.ELEVATED, corner_radius=10, height=32).pack(side="left", fill="x", expand=True, padx=(0, 6))
        ctk.CTkButton(arow, text="Re-check", command=self._run_precheck, fg_color=self.BORDER, hover_color=self.ELEVATED, corner_radius=10, height=32, width=100).pack(side="right")

        ctk.CTkLabel(c_ctrl, textvariable=self.health_var, font=ctk.CTkFont("Segoe UI", 11, "bold"), text_color=self.LIVE, anchor="w").pack(fill="x", pady=(4, 0))

        # Right 1: Quick Connect Phone Card
        c_quick = self._card(d_right, "CONNECT YOUR PHONE (COPY TO ZELTA APP)")
        qrow = ctk.CTkFrame(c_quick, fg_color="transparent")
        qrow.pack(fill="x")
        self.q_ip_var = ctk.StringVar(value="")
        ctk.CTkLabel(qrow, text="IP:", text_color=self.MUTED, font=ctk.CTkFont("Segoe UI", 11, "bold")).pack(side="left", padx=(0, 6))
        ctk.CTkEntry(qrow, textvariable=self.q_ip_var, state="readonly", fg_color=self.INPUT, border_color=self.BORDER, corner_radius=8, font=ctk.CTkFont("Consolas", 12, "bold"), height=32).pack(side="left", fill="x", expand=True, padx=(0, 6))
        ctk.CTkButton(qrow, text="Copy IP", width=76, height=32, corner_radius=8, fg_color=self.ACCENT, hover_color=self.ACCENT_HOVER, text_color="#0A0B0E", font=ctk.CTkFont("Segoe UI", 11, "bold"), command=lambda: self._copy(self.q_ip_var.get())).pack(side="right")
        ctk.CTkLabel(c_quick, text="1. Same Wi-Fi   2. Zelta app → Settings → paste IP   3. Start Watching  (MQTT :1883)", text_color=self.MUTED, font=ctk.CTkFont("Segoe UI", 10), anchor="w").pack(fill="x", pady=(6, 0))

        # Right 2: Live Camera Preview
        c_cam = self._card(d_right, "LIVE CAMERA PREVIEW (ORANGE PI)", expand=True)
        self.preview_frame = ctk.CTkFrame(c_cam, fg_color=self.INPUT, border_color=self.BORDER, border_width=1, corner_radius=12, height=190)
        self.preview_frame.pack(fill="both", expand=True)
        self.preview_frame.pack_propagate(False)
        self.preview_lbl = ctk.CTkLabel(self.preview_frame, text="Waiting for Orange Pi camera frames...\nStart pi_sender.py to view live feed", text_color=self.MUTED, font=ctk.CTkFont("Segoe UI", 12))
        self.preview_lbl.pack(expand=True, fill="both")

        # ==================== TAB 2: CONNECTION & TEST ====================
        t_conn.grid_columnconfigure(0, weight=1, uniform="c")
        t_conn.grid_columnconfigure(1, weight=1, uniform="c")
        t_conn.grid_rowconfigure(0, weight=1)
        c_left = ctk.CTkFrame(t_conn, fg_color="transparent")
        c_left.grid(row=0, column=0, sticky="nsew", padx=(0, 8), pady=4)
        c_right = ctk.CTkFrame(t_conn, fg_color="transparent")
        c_right.grid(row=0, column=1, sticky="nsew", padx=(8, 0), pady=4)

        # Settings
        c_set = self._card(c_left, "SERVER SETTINGS")
        g = ctk.CTkFrame(c_set, fg_color="transparent")
        g.pack(fill="x", pady=(0, 6))
        g.grid_columnconfigure(1, weight=1)
        ctk.CTkLabel(g, text="Laptop Wi-Fi IP", text_color=self.MUTED, font=ctk.CTkFont("Segoe UI", 11)).grid(row=0, column=0, sticky="w", pady=3, padx=(0, 10))
        ctk.CTkOptionMenu(g, variable=self.ip_var, values=self.ips, fg_color=self.INPUT, button_color=self.BORDER, button_hover_color=self.ELEVATED, corner_radius=8, height=28, command=lambda _v: self._refresh_details()).grid(row=0, column=1, sticky="ew", pady=3)
        ctk.CTkLabel(g, text="HTTP / WS Port", text_color=self.MUTED, font=ctk.CTkFont("Segoe UI", 11)).grid(row=1, column=0, sticky="w", pady=3, padx=(0, 10))
        pe = ctk.CTkEntry(g, textvariable=self.port_var, fg_color=self.INPUT, border_color=self.BORDER, corner_radius=8, height=28)
        pe.grid(row=1, column=1, sticky="ew", pady=3)
        pe.bind("<KeyRelease>", lambda _e: (self._refresh_details(), self._run_precheck()))
        ctk.CTkLabel(g, text="Danger dist (from phone)", text_color=self.MUTED, font=ctk.CTkFont("Segoe UI", 11)).grid(row=2, column=0, sticky="w", pady=3, padx=(0, 10))
        ctk.CTkLabel(g, textvariable=self.danger_var, fg_color=self.INPUT, text_color=self.LIVE, corner_radius=8, height=28, anchor="w", padx=10, font=ctk.CTkFont("Consolas", 11, "bold")).grid(row=2, column=1, sticky="ew", pady=3)

        opts = ctk.CTkFrame(c_set, fg_color="transparent")
        opts.pack(fill="x", pady=(4, 0))
        ctk.CTkCheckBox(opts, text="UDP auto-find", variable=self.beacon_var, checkbox_width=16, checkbox_height=16).pack(side="left", padx=(0, 10))
        ctk.CTkCheckBox(opts, text="MQTT :1883", variable=self.mqtt_var, checkbox_width=16, checkbox_height=16).pack(side="left", padx=(0, 10))
        ctk.CTkCheckBox(opts, text="PC beep", variable=self.pc_sound_var, checkbox_width=16, checkbox_height=16).pack(side="left")

        # All 3 Copy Rows
        c_phone = self._card(c_left, "ENTER IN ZELTA PHONE APP (ALL 5 LIVE)")
        self.http_var = self._copy_row(c_phone, "HTTP:")
        self.ws_var = self._copy_row(c_phone, "WS:")
        self.mqtt_ip_var = self._copy_row(c_phone, "MQTT:")
        self.sse_var = self._copy_row(c_phone, "SSE:")
        self.tcp_var = self._copy_row(c_phone, "TCP:")
        self.pi_var = self._copy_row(c_phone, "Orange Pi:")
        self.fw_var = self._copy_row(c_phone, "Firewall:")

        # Right: Instant Test Triggers + Connected Phones
        c_test = self._card(c_right, "INSTANT TEST TRIGGERS (PHONE + PC)")
        trow = ctk.CTkFrame(c_test, fg_color="transparent")
        trow.pack(fill="x")
        for i, (label, color, txt, val) in enumerate([
            ("CLEAR", self.GREEN, "#FFFFFF", "CLEAR"),
            ("WARN", self.AMBER, "#0F172A", "WARNING"),
            ("DANGER", self.RED, "#FFFFFF", "DANGER"),
            ("FAULT", self.PURPLE, "#FFFFFF", "FAULT"),
        ]):
            trow.grid_columnconfigure(i, weight=1, uniform="trg")
            ctk.CTkButton(trow, text=label, command=lambda v=val: self.engine.set_manual(v), fg_color=color, hover_color=color, text_color=txt, font=ctk.CTkFont("Segoe UI", 11, "bold"), corner_radius=10, height=36).grid(row=0, column=i, sticky="ew", padx=3)
        brow = ctk.CTkFrame(c_test, fg_color="transparent")
        brow.pack(fill="x", pady=(8, 0))
        ctk.CTkButton(brow, text="Back to Live Camera Mode", command=lambda: self.engine.set_manual(None), fg_color=self.BORDER, hover_color=self.ELEVATED, corner_radius=10, height=32).pack(side="left", fill="x", expand=True, padx=(0, 6))
        ctk.CTkButton(brow, text="Test PC Beep", command=self._test_pc_beep, fg_color=self.BORDER, hover_color=self.ELEVATED, corner_radius=10, height=32, width=116).pack(side="right")

        c_dev = self._card(c_right, "CONNECTED PHONES", expand=True)
        self.devices_box = ctk.CTkTextbox(c_dev, fg_color=self.INPUT, border_color=self.BORDER, border_width=1, corner_radius=10, font=ctk.CTkFont("Consolas", 11))
        self.devices_box.pack(fill="both", expand=True)
        self.devices_box.insert("end", "No phones connected yet\n")
        self.devices_box.configure(state="disabled")

        # ==================== TAB 3: EVENT LOG ====================
        c_log = self._card(t_logs, "LIVE EVENT LOG", expand=True)
        self.log_box = ctk.CTkTextbox(c_log, fg_color=self.INPUT, border_color=self.BORDER, border_width=1, corner_radius=10, font=ctk.CTkFont("Consolas", 11))
        self.log_box.pack(fill="both", expand=True)
        self.log_box.configure(state="disabled")
        ctk.CTkButton(c_log, text="Clear Log", command=self._clear_log, fg_color=self.BORDER, hover_color=self.ELEVATED, corner_radius=10, height=30, width=100).pack(anchor="e", pady=(8, 0))

    def _card(self, parent, title: str, expand: bool = False) -> ctk.CTkFrame:
        outer = ctk.CTkFrame(parent, fg_color=self.CARD, border_color=self.BORDER, border_width=1, corner_radius=12)
        outer.pack(fill="both" if expand else "x", expand=expand, pady=(0, 8))
        inner = ctk.CTkFrame(outer, fg_color="transparent")
        inner.pack(fill="both" if expand else "x", expand=expand, padx=12, pady=10)
        ctk.CTkLabel(inner, text=title, font=ctk.CTkFont("Segoe UI", 9, "bold"), text_color=self.MUTED).pack(anchor="w", pady=(0, 6))
        return inner

    def _kpi_tile(self, parent, col: int, label: str, val: str, val_color: str) -> ctk.CTkLabel:
        tile = ctk.CTkFrame(parent, fg_color=self.CARD, border_color=self.BORDER, border_width=1, corner_radius=10)
        tile.grid(row=0, column=col, sticky="ew", padx=(0 if col == 0 else 4, 0 if col == 3 else 4))
        ctk.CTkLabel(tile, text=label, font=ctk.CTkFont("Segoe UI", 9, "bold"), text_color=self.MUTED).pack(anchor="w", padx=10, pady=(4, 0))
        lbl = ctk.CTkLabel(tile, text=val, font=ctk.CTkFont("Consolas", 14, "bold"), text_color=val_color)
        lbl.pack(anchor="w", padx=10, pady=(0, 4))
        return lbl

    def _pill(self, parent, text: str) -> ctk.CTkLabel:
        lbl = ctk.CTkLabel(parent, text=text, font=ctk.CTkFont("Segoe UI", 10, "bold"), fg_color=self.INPUT, text_color=self.MUTED, corner_radius=999, padx=10, pady=3)
        lbl.pack(side="left", padx=(0, 6))
        return lbl

    def _copy_row(self, parent, label: str) -> ctk.StringVar:
        var = ctk.StringVar(value="")
        row = ctk.CTkFrame(parent, fg_color="transparent")
        row.pack(fill="x", pady=2)
        ctk.CTkLabel(row, text=label, width=68, anchor="w", text_color=self.MUTED, font=ctk.CTkFont("Segoe UI", 10)).pack(side="left")
        ctk.CTkEntry(row, textvariable=var, state="readonly", fg_color=self.INPUT, border_color=self.BORDER, corner_radius=8, height=26, font=ctk.CTkFont("Consolas", 10)).pack(side="left", fill="x", expand=True, padx=(0, 6))
        ctk.CTkButton(row, text="Copy", width=56, height=26, corner_radius=8, fg_color=self.BORDER, hover_color=self.ELEVATED, command=lambda: self._copy(var.get())).pack(side="right")
        return var

    def _copy(self, value: str) -> None:
        self.clipboard_clear()
        self.clipboard_append(value)
        self._enqueue_log(f"Copied: {value}")

    def _clear_log(self) -> None:
        self.log_box.configure(state="normal")
        self.log_box.delete("1.0", "end")
        self.log_box.configure(state="disabled")

    def _check_port_free(self, port: int) -> bool:
        s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        try:
            s.bind(("0.0.0.0", port))
            return True
        except OSError:
            return False
        finally:
            s.close()

    def _check_firewall(self, port: int) -> bool:
        try:
            res = subprocess.run(
                ["netsh", "advfirewall", "firewall", "show", "rule", "name=Zelta"],
                capture_output=True, text=True, timeout=3,
                creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
            )
            return res.returncode == 0 and str(port) in (res.stdout or "")
        except Exception:
            return False

    def _set_pill(self, pill: ctk.CTkLabel, text: str, ok: bool) -> None:
        pill.configure(text=f"● {text}", fg_color="#052E16" if ok else "#451A03", text_color="#86EFAC" if ok else "#FCD34D")

    def _run_precheck(self) -> None:
        try:
            port = int(self.port_var.get().strip())
        except ValueError:
            self._set_pill(self.pill_port, "Port?", False)
            return
        ip_ok = bool(self.ip_var.get().strip()) and self.ip_var.get().strip() != "127.0.0.1"
        port_ok = True if self.running else self._check_port_free(port)
        mqtt_ok = True if self.running else self._check_port_free(MQTT_PORT)
        fw_ok = self._check_firewall(port)
        self._set_pill(self.pill_ip, f"IP {self.ip_var.get()}", ip_ok)
        self._set_pill(self.pill_port, f"HTTP/WS {port}", port_ok)
        self._set_pill(self.pill_mqtt, f"MQTT {MQTT_PORT}", mqtt_ok)
        self._set_pill(self.pill_fw, "Firewall OK" if fw_ok else "Firewall!", fw_ok)

    def _allow_firewall(self) -> None:
        try:
            port = int(self.port_var.get().strip())
        except ValueError:
            return
        cmd = (
            f'netsh advfirewall firewall add rule name="Zelta" dir=in action=allow protocol=TCP localport={port} & '
            f'netsh advfirewall firewall add rule name="Zelta MQTT" dir=in action=allow protocol=TCP localport={MQTT_PORT} & '
            f'netsh advfirewall firewall add rule name="Zelta TCP" dir=in action=allow protocol=TCP localport={TCP_PORT} & netsh advfirewall firewall add rule name="Zelta UDP" dir=in action=allow protocol=UDP localport={BEACON_PORT}'
        )
        try:
            subprocess.Popen(
                ["powershell", "-NoProfile", "-Command", f'Start-Process cmd -ArgumentList \'/c {cmd}\' -Verb RunAs'],
                creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
            )
            self._enqueue_log(f"Requested Firewall access (TCP {port}, MQTT {MQTT_PORT}, UDP {BEACON_PORT}).")
            self.after(2500, self._run_precheck)
        except Exception as exc:
            self._enqueue_log(f"Firewall prompt failed: {exc}")

    def _test_pc_beep(self) -> None:
        if winsound:
            threading.Thread(target=lambda: (winsound.Beep(950, 180), winsound.Beep(1400, 220)), daemon=True).start()
            self._enqueue_log("PC alarm beep test played.")
        else:
            self.bell()

    def _maybe_beep(self, level: str) -> None:
        if not self.pc_sound_var.get() or not winsound:
            return
        now = time.monotonic()
        if level == "DANGER" and now - self._last_beep_ts >= 1.2:
            self._last_beep_ts = now
            threading.Thread(target=lambda: (winsound.Beep(950, 180), winsound.Beep(1400, 220)), daemon=True).start()
        elif level == "WARNING" and level != self._last_alert_level:
            self._last_beep_ts = now
            threading.Thread(target=lambda: winsound.Beep(660, 180), daemon=True).start()
        elif level == "FAULT" and self._last_alert_level not in ("FAULT", "IDLE") and now - self._last_beep_ts >= 3.0:
            self._last_beep_ts = now
            threading.Thread(target=lambda: winsound.Beep(520, 180), daemon=True).start()
        self._last_alert_level = level

    def _refresh_details(self) -> None:
        ip = self.ip_var.get().strip() or "127.0.0.1"
        port = self.port_var.get().strip() or "8000"
        self.q_ip_var.set(f"{ip}:{port}")
        self.http_var.set(f"{ip}:{port}")
        self.ws_var.set(f"{ip}:{port}  (path: /ws)")
        self.mqtt_ip_var.set(f"{ip}:{MQTT_PORT}  (topic: {MQTT_TOPIC})")
        self.sse_var.set(f"{ip}:{port}  (path: /events)")
        self.tcp_var.set(f"{ip}:{TCP_PORT}")
        self.pi_var.set(f"python3 pi/pi_sender.py --server {ip}:{port}")
        self.fw_var.set(f'netsh advfirewall firewall add rule name="Zelta" dir=in action=allow protocol=TCP localport={port}')


    def _choose_model(self) -> None:
        path = filedialog.askopenfilename(title="Select Trained Model", filetypes=[("AI Models", "*.onnx *.pt"), ("All files", "*.*")])
        if not path:
            return
        ok, msg = self.model.load(path)
        if ok:
            self.model_var.set(msg)
            self._enqueue_log(msg)
            self._save_config()
        else:
            messagebox.showerror("Model Error", msg)

    def _toggle_server(self) -> None:
        if not self.running:
            try:
                port = int(self.port_var.get().strip())
                danger = float(self.danger_var.get().replace("m", "").strip())
                assert 1 <= port <= 65535 and 0.5 <= danger <= 15.0
            except Exception:
                messagebox.showerror("Invalid Settings", "Port must be 1–65535 and danger distance 0.5–15.0 m.")
                return
            try:
                self.engine.start(port=port, danger_m=danger, enable_beacon=self.beacon_var.get(), enable_mqtt=self.mqtt_var.get())
            except OSError as exc:
                messagebox.showerror("Port Error", f"Could not start server on port {port}:\n{exc}")
                return
            self.running = True
            self.start_btn.configure(text="STOP SERVER", fg_color=self.RED, hover_color="#B91C1C", text_color="#FFFFFF")
            self.status_pill.configure(text="● RUNNING", fg_color="#052E16", text_color="#86EFAC")
            self._save_config()
            self._run_precheck()
        else:
            self.engine.stop()
            self.running = False
            self._last_alert_level = "IDLE"
            self._last_banner_key = None
            self._last_devs_text = None
            self._last_health_text = None
            self.start_btn.configure(text="START SERVER", fg_color=self.ACCENT, hover_color=self.ACCENT_HOVER, text_color="#0A0B0E")
            self.status_pill.configure(text="STOPPED", fg_color=self.CARD, text_color=self.MUTED)
            self.banner.configure(fg_color=self.CARD, border_color=self.BORDER)
            self.banner_title.configure(text="Server Stopped", text_color=self.INK)
            self.banner_sub.configure(text="Check health pills below and click START SERVER", text_color=self.MUTED)
            self.kpi_cam.configure(text="WAITING", text_color=self.MUTED)
            self.kpi_fps.configure(text="0.0")
            self.kpi_phones.configure(text="0")
            self.kpi_uptime.configure(text="00:00:00")
            self._run_precheck()

    def _enqueue_log(self, msg: str) -> None:
        self.log_queue.put(f"[{datetime.now().strftime('%H:%M:%S')}] {msg}")

    def _update_preview(self) -> None:
        with self.engine.lock:
            seq, frame = self.engine.seq, self.engine.last_frame
        if not frame or seq == self._last_preview_seq:
            return
        try:
            im = Image.open(io.BytesIO(frame))
            im.thumbnail((460, 220), Image.LANCZOS)
            self._preview_ctk = ctk.CTkImage(im, size=im.size)
            self.preview_lbl.configure(image=self._preview_ctk, text="")
            self._last_preview_seq = seq
        except Exception:
            pass

    def _tick(self) -> None:
        while not self.log_queue.empty():
            line = self.log_queue.get()
            self.log_box.configure(state="normal")
            self.log_box.insert("end", line + "\n")
            self.log_box.see("end")
            self.log_box.configure(state="disabled")
        ip = self.ip_var.get().strip() or "127.0.0.1"
        port = self.port_var.get().strip() or "8000"
        if not self.running:
            # Auto-guide the user on what they haven't done yet
            fw_ok = self.pill_fw.cget("text").endswith("OK")
            if self.model.kind == "demo":
                bkey = ("GUIDE_MODEL", ip)
                bg, fg = "#1E3A5F", "#E0F2FE"
                btitle, bsub = "Next step: Load your .onnx model", "Click 'Choose Model File' (or click START SERVER to test without a model)"
            elif not fw_ok:
                bkey = ("GUIDE_FW", ip)
                bg, fg = "#451A03", "#FCD34D"
                btitle, bsub = "Next step: Allow Windows Firewall", "Click 'Auto-Allow Firewall' so your Phone & Orange Pi can connect"
            else:
                bkey = ("GUIDE_READY", f"{ip}:{port}")
                bg, fg = "#052E16", "#86EFAC"
                btitle, bsub = "Ready! Click START SERVER", f"All checks passed · Server will run on {ip}:{port}"
            if bkey != self._last_banner_key:
                self._last_banner_key = bkey
                self.banner.configure(fg_color=bg, border_color=bg)
                self.banner_title.configure(text=btitle, text_color=fg)
                self.banner_sub.configure(text=bsub, text_color=fg)
        else:
            st = self.engine.status_dict()
            lvl = st["level"]
            devs = self.engine.connected_devices()
            if self.engine.manual_override is None and not st["camera_connected"]:
                bg, fg = self.PURPLE, "#FFFFFF"
                btitle = "Waiting for Orange Pi camera"
                bsub = f"Run on Orange Pi: python3 pi_sender.py --server {ip}:{port} --fps 8 --quality 70"
            elif self.engine.manual_override is None and len(devs) == 0 and lvl == "CLEAR":
                bg, fg = "#0C4A6E", "#E0F2FE"
                btitle = "Camera live — Connect Zelta phone app"
                bsub = f"Open Zelta on phone → Settings → paste {ip}:{port} → Start Watching"
            else:
                bg, fg = {
                    "CLEAR": (self.GREEN, "#FFFFFF"),
                    "WARNING": (self.AMBER, "#0F172A"),
                    "DANGER": (self.RED, "#FFFFFF"),
                    "FAULT": (self.PURPLE, "#FFFFFF"),
                }.get(lvl, (self.CARD, self.INK))
                btitle, bsub = f"Status: {lvl}", st["text"]

            bkey = (btitle, bsub)
            if bkey != self._last_banner_key:
                self._last_banner_key = bkey
                self.banner.configure(fg_color=bg, border_color=bg)
                self.banner_title.configure(text=btitle, text_color=fg)
                self.banner_sub.configure(text=bsub, text_color=fg)
            self._maybe_beep(lvl)

            devs_text = "\n".join(devs) if devs else "No phones connected yet"
            if devs_text != self._last_devs_text:
                self._last_devs_text = devs_text
                self.devices_box.configure(state="normal")
                self.devices_box.delete("1.0", "end")
                self.devices_box.insert("end", devs_text)
                self.devices_box.configure(state="disabled")

            dlabel = f"{st['danger_distance_m']:.1f} m"
            if self.danger_var.get() != dlabel:
                self.danger_var.set(dlabel)
            cam = f"Live ({st['fps']:.1f} FPS)" if st["camera_connected"] else "Waiting"
            htext = f"Orange Pi: {cam}   ·   Phones: {len(devs)}   ·   Uptime: {self.engine.uptime_str()}"
            if htext != self._last_health_text:
                self.kpi_cam.configure(text="LIVE" if st["camera_connected"] else "WAITING", text_color=self.GREEN if st["camera_connected"] else self.AMBER)
                self.kpi_fps.configure(text=f"{st['fps']:.1f}")
                self.kpi_phones.configure(text=str(len(devs)))
                self.kpi_uptime.configure(text=self.engine.uptime_str())
                self._last_health_text = htext
                self.health_var.set(htext)
            self._update_preview()
        self.after(350, self._tick)

    def _save_config(self) -> None:
        try:
            with open(CONFIG_FILE, "w", encoding="utf-8") as f:
                json.dump({"port": self.port_var.get(), "danger_m": self.danger_var.get(), "model_path": self.model.path}, f)
        except OSError:
            pass

    def _load_config(self) -> None:
        try:
            with open(CONFIG_FILE, "r", encoding="utf-8") as f:
                cfg = json.load(f)
            self.port_var.set(str(cfg.get("port", "8000")))
            raw_d = str(cfg.get("danger_m", "2.0")).replace("m", "").strip()
            self.danger_var.set(f"{float(raw_d):.1f} m")
            mpath = cfg.get("model_path", "")
            if mpath and os.path.isfile(mpath):
                ok, msg = self.model.load(mpath)
                if ok:
                    self.model_var.set(msg)
        except Exception:
            pass

    def _on_close(self) -> None:
        if self.running:
            self.engine.stop()
        self.destroy()


if __name__ == "__main__":
    ZeltaStudioApp().mainloop()






