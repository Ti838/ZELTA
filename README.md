<p align="center">
  <img src="server/zelta_logo.png" alt="Zelta Logo" width="120" height="120" />
</p>

<h1 align="center">Zelta</h1>

<p align="center">
  <strong>100% Offline Water-Safety Monitoring System</strong><br />
  USB Webcam &rarr; Orange Pi Zero 3 (Debian) &rarr; <strong>Zelta Server</strong> (Windows PC) &rarr; <strong>Zelta</strong> (Android Phone)
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Mode-100%25%20Offline-0EA5E9?style=flat-square" alt="100% Offline" />
  <img src="https://img.shields.io/badge/Protocols-HTTP%20%7C%20WS%20%7C%20MQTT%20%7C%20SSE%20%7C%20TCP-16A34A?style=flat-square" alt="5 Protocols" />
  <img src="https://img.shields.io/badge/AI-ONNX%20%2F%20YOLOv8-9333EA?style=flat-square" alt="ONNX YOLOv8" />
  <img src="https://img.shields.io/badge/Mobile-Flutter%20Material%203-02569B?style=flat-square" alt="Flutter Material 3" />
  <img src="https://img.shields.io/badge/Tests-16%2F16%20Passed-22C55E?style=flat-square" alt="Tests Passing" />
</p>

---

## Architecture

```mermaid
flowchart LR
    CAM["USB Webcam\n(640x480 MJPEG)"] -->|USB| PI["Orange Pi Zero 3\nDebian · pi_sender.py"]
    PI -->|"Local Wi-Fi\nPOST /frame"| PC["Zelta Server (PC)\nZeltaServer.exe\nONNX / YOLOv8 Inference"]
    PC -.->|"UDP Beacon :47800\nAuto-Discovery"| PI
    PC -.->|"UDP Beacon :47800\nAuto-Discovery"| APP["Zelta (Android)\nZelta.apk"]
    PC -->|"HTTP :8000 · WS /ws\nMQTT :1883 · SSE /events\nTCP :9000"| APP
```

Zero cloud. Zero internet. Zero login. Zero pairing code. No `.onnx` model required on the phone.

---

## Ready-to-Use Downloads ([GitHub Release `v1.0.0`](https://github.com/Ti838/ZELTA/releases/tag/v1.0.0))

| App | Direct Download | Size | Description |
| --- | --- | --- | --- |
| **Zelta Server** (Windows PC) | [**Download `ZeltaServer.exe`**](https://github.com/Ti838/ZELTA/releases/download/v1.0.0/ZeltaServer.exe) | `80.3 MB` | Standalone control center with bundled `onnxruntime` + `OpenCV`, Obsidian command-center UI, live camera preview, 4-tile telemetry KPIs, Next-Step banner, `Auto-Allow Firewall`, `PC beep`, and all 5 built-in servers |
| **Zelta** (Android Phone) | [**Download `Zelta.apk`**](https://github.com/Ti838/ZELTA/releases/download/v1.0.0/Zelta.apk) | `51.8 MB` | Flutter Material 3 alert app (Obsidian theme) with silent-mode `USAGE_ALARM` siren, lock-screen `DANGER` wake, Setup Checklist Gate, live Next-Step strip, `4x` snapshot zoom, and Alert History |
| **Orange Pi Guide** | [**`ORANGE_PI_OFFLINE_GUIDE.md`**](docs/ORANGE_PI_OFFLINE_GUIDE.md) | — | Step-by-step Debian offline setup, low-latency camera flags, and `systemd` boot auto-start |

---

## 5 Built-In Offline Connection Methods

Every protocol runs **directly inside `ZeltaServer.exe`** (no external Mosquitto broker required) and is supported inside **`Zelta.apk`**:

| # | Protocol | Port / Path | Best For |
| --- | --- | --- | --- |
| 1 | **`HTTP`** | `:8000` + `UDP :47800` | Default — zero-config auto-discovery + **live annotated camera snapshot** |
| 2 | **`WS` (WebSocket)** | `:8000/ws` | Instant bi-directional push |
| 3 | **`MQTT`** | `:1883` (`zelta/status`) | Built-in MQTT v3.1.1 broker for multiple phones & IoT tools |
| 4 | **`SSE`** | `:8000/events` | Lightweight one-way instant HTTP stream (`text/event-stream`) |
| 5 | **`TCP`** | `:9000` | Lowest-latency raw newline-delimited JSON socket |

Smart payload parser accepts standard JSON (`{"level":"DANGER","text":"...","distance_m":1.2}`) or plain text (`CLEAR`, `WARNING`, `DANGER`, `FAULT`).

---

## Full Project Structure

```text
ZeltaAndroid/
├── releases/                           # Local binaries (gitignored; download from GitHub Releases)
├── lib/                                # Zelta Android app source (Dart / Flutter)
│   ├── main.dart                       #   App root, NavigationBar (Monitor / History / Settings)
│   ├── core/
│   │   ├── models/
│   │   │   ├── alert_level.dart        #   idle, clear, warning, danger, fault
│   │   │   ├── alert_event.dart        #   Persisted history event model
│   │   │   ├── app_settings.dart       #   ConnectionMode (HTTP/WS/MQTT/SSE/TCP) & settings
│   │   │   └── monitor_status.dart     #   JSON + plain-text + base64 snapshot parser
│   │   ├── platform/
│   │   │   └── alarm_bridge.dart       #   MethodChannel bridge to native Android service
│   │   └── theme/
│   │       ├── app_theme.dart          #   Material 3 dark/light themes
│   │       └── safety_colors.dart      #   Typed ThemeExtension<SafetyColors>
│   ├── services/
│   │   ├── discovery_service.dart      #   UDP :47800 auto-discovery listener
│   │   ├── server_client.dart          #   HTTP client (GET /status, /frame.jpg, POST /config)
│   │   ├── ws_client.dart              #   WebSocket instant-push client
│   │   ├── mqtt_service.dart           #   MQTT v3.1.1 client (mqtt_client)
│   │   ├── sse_client.dart             #   Server-Sent Events (/events) client
│   │   ├── tcp_client.dart             #   Raw TCP (:9000) JSON line client
│   │   ├── settings_store.dart         #   SharedPreferences persistence
│   │   └── monitor_controller.dart     #   Orchestration, DANGER latch, local distance rule
│   └── features/
│       ├── monitor/
│       │   ├── monitor_screen.dart     #   Live banner, Next-Step strip, snapshot, controls
│       │   └── widgets/
│       │       ├── safety_banner.dart
│       │       ├── snapshot_viewer.dart
│       │       ├── health_strip.dart
│       │       └── setup_checklist_sheet.dart
│       ├── history/
│       │   └── history_screen.dart     #   FilterChip counts, Copy log, Clear dialog
│       └── settings/
│           └── settings_screen.dart    #   5 protocols, distance slider, alarms, permissions, Demo
├── android/                            # Native Android safety engine
│   └── app/src/main/
│       ├── AndroidManifest.xml         #   Permissions, FGS connectedDevice, stopWithTask=false
│       ├── kotlin/org/zelta/zelta_app/
│       │   ├── MainActivity.kt         #   MethodChannel + lock-screen wake flags
│       │   ├── GuardForegroundService.kt # WakeLock/WifiLock/MulticastLock + urgent FSI alerts
│       │   └── AlarmPlayer.kt          #   USAGE_ALARM synthesized siren & vibration
│       └── res/                        #   Adaptive Rescue Beacon Drop icon & dark splash screen
├── test/
│   └── widget_test.dart                # 16 unit & multi-viewport overflow tests
├── server/                             # Zelta Server PC app source & branding
│   ├── zelta_studio.py                 #   3-tab GUI + ONNX/YOLOv8 + HTTP/WS/MQTT/SSE/TCP
│   ├── zelta_server.py                 #   Lightweight headless CLI server
│   ├── zelta_logo.png                  #   512x512 master logo
│   ├── zelta_logo.ico                  #   Multi-size Windows icon (16..256px)
│   ├── START_ZELTA_SERVER.bat          #   Launch directly from Python
│   ├── INSTALL_ZELTA_SERVER.bat        #   One-click Windows installer + shortcuts
│   ├── build_exe.bat                   #   Rebuild standalone ZeltaServer.exe
│   └── requirements-desktop.txt        #   Optional desktop packaging / ONNX deps
├── pi/
│   └── pi_sender.py                    # Orange Pi Zero 3 (Debian) USB webcam sender
├── docs/
│   └── ORANGE_PI_OFFLINE_GUIDE.md      # Full offline Orange Pi setup & systemd guide
├── pubspec.yaml                        # Flutter project config & dependencies
└── README.md                           # This document
```

---

## Quick Start (3 Steps)

### 1. Laptop — Start `Zelta Server`
- Download [**`ZeltaServer.exe`**](https://github.com/Ti838/ZELTA/releases/download/v1.0.0/ZeltaServer.exe) (or run `server\INSTALL_ZELTA_SERVER.bat` for Desktop & Start Menu shortcuts), then open **`Zelta Server`**.
- Follow the live **Next-Step banner** at the top:
  1. Click **Choose Model File** to load your `.onnx` model *(Zelta Segmentation or YOLOv8 `.onnx`)*.
  2. Click **Auto-Allow Firewall** *(first time only)*.
  3. Click **START SERVER**.
  4. Click **Copy IP** in the **Connect Your Phone** card.

### 2. Android Phone — Install & Watch `Zelta`
- Download and install [**`Zelta.apk`**](https://github.com/Ti838/ZELTA/releases/download/v1.0.0/Zelta.apk).
- Connect to the **same Wi-Fi / hotspot** as the laptop.
- Open **Zelta** → allow the auto-prompted permissions (`Notifications`, `Lock-screen danger wake`, `Background running`) → **Settings** → pick any mode (`HTTP`, `WS`, `MQTT`, `SSE`, or `TCP`) → paste IP → **Save Settings** → **Start Watching**.

### 3. Orange Pi Zero 3 (Debian) — Stream Webcam
```bash
sudo apt update && sudo apt install -y python3-opencv
python3 pi/pi_sender.py --server <LAPTOP_IP>:8000 --width 640 --height 480 --fps 8 --quality 70
```
For full boot auto-start (`systemd`) instructions, see [`docs/ORANGE_PI_OFFLINE_GUIDE.md`](docs/ORANGE_PI_OFFLINE_GUIDE.md).

---

## Build & Verify From Source

### Android (`Zelta.apk`)
```powershell
flutter pub get
flutter analyze          # 0 issues
flutter test             # 16/16 passed (includes 360x640, 1.6x font, landscape overflow checks)
flutter build apk --release
```

### Windows PC (`ZeltaServer.exe`)
```powershell
cd server
.\build_exe.bat
```

---

## Safety Notice
Zelta is an extra layer of protection. It never replaces an adult watching, and a camera cannot see water behind or beside a child.

---

## Protocol & Payload Specification

### `GET /status` · `WS /ws` · `MQTT zelta/status` · `SSE /events` · `TCP :9000`
All 5 transports emit the same JSON object:

```json
{
  "level": "DANGER",
  "text": "Water about 1.2 m away",
  "distance_m": 1.2,
  "nearest_m": 1.2,
  "camera_connected": true,
  "camera_age_s": 0.18,
  "fps": 7.4,
  "danger_distance_m": 2.0,
  "seq": 1042
}
```

- **Plain-text fallback (WS / MQTT / SSE / TCP):** `"CLEAR"`, `"SAFE"`, `"WARNING"`, `"DANGER"`, `"ALERT"`, or `"FAULT"`.
- **Optional embedded snapshot:** `image_b64` or `frame_b64` (base64 JPEG).

### Other Endpoints
| Transport | Target | Purpose |
| --- | --- | --- |
| `UDP` | `255.255.255.255:47800` | Broadcast beacon `{"app":"zelta","port":8000}` every `1 s` |
| `POST` | `http://<LAPTOP_IP>:8000/frame` | Raw JPEG upload from Orange Pi Zero 3 |
| `GET` | `http://<LAPTOP_IP>:8000/frame.jpg` | Latest annotated JPEG (water overlay / bounding boxes) |
| `POST` | `http://<LAPTOP_IP>:8000/config` | Sync threshold: `{"danger_distance_m": 2.0}` |

---

## Fail-Safe Alert Rules & Alarm Patterns

| Level | Banner Color | Sound (`USAGE_ALARM` — overrides silent mode) | Vibration | Behavior |
| --- | --- | --- | --- | --- |
| `CLEAR` | Green | Quiet | Off | No water seen in view |
| `WARNING` | Amber | 2 soft beeps (`660 Hz`) once | Double pulse | Water detected farther than Danger distance |
| `DANGER` | Red | Continuous siren (`950 / 1400 Hz`) | Continuous pulse | Water `<= Danger distance`; wakes locked screen (`USE_FULL_SCREEN_INTENT`) |
| `FAULT` | Purple | Double beep (`520 Hz`) every `3 s` | Periodic pulse | Laptop or Orange Pi camera offline; never reports `CLEAR` when blind |

- **`DANGER` Latch:** If the camera or Wi-Fi drops during an active `DANGER`, the alarm **stays latched in `DANGER`** until a user taps **Silence** or healthy frames confirm clear.
- **Escalation Break-Silence:** Silencing `WARNING` automatically re-arms the siren if the state escalates to `DANGER`.
- **Auto Re-Alert:** Optional timer (`Off` / `30s` / `60s` / `2m`) in Android Settings re-arms a silenced alert.

---

## Supported AI Model Formats (PC Server)

| Format | Auto-Detection | Preview Overlay |
| --- | --- | --- |
| **Zelta Segmentation `.onnx`** | Reads `"zelta"` custom metadata (`image_size`, `threshold`) | Translucent blue water mask |
| **YOLOv8 Detection `.onnx`** | Reads input shape & optional `"names"` metadata, runs NMS | Bounding boxes + class label + confidence |
| **Ultralytics `.pt`** | Optional (requires `pip install ultralytics`) | Annotated YOLO plot |

---

## Troubleshooting

| Symptom | Cause | Fix |
| --- | --- | --- |
| Orange Pi stays `Waiting` | Firewall blocking TCP `8000` or wrong Wi-Fi | Click **Auto-Allow Firewall** in `Zelta Server` and confirm same Wi-Fi/hotspot |
| `Could not open USB webcam index 0` | Webcam assigned to another `/dev/video*` | Run `ls /dev/video*` on Orange Pi and pass `--camera 1` or `--camera 2` |
| Phone does not auto-discover laptop | Router AP / client isolation enabled | Disable AP isolation or paste the IP shown on `Zelta Server` manually |
| Alerts stop when phone screen locks | OEM battery killer (Xiaomi/Oppo/Vivo/Samsung) | Allow **Background protection**, **Notifications**, and **Lock-screen danger wake** on the auto-guided prompt |
| Port `8000` / `1883` / `9000` busy | Another local app/broker using that port | Change HTTP/WS port in `Connection & Test` or stop the conflicting service |
