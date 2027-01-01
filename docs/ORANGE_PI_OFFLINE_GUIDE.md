# Orange Pi Zero 3 (Debian) — Complete Offline Connection Guide

```text
USB Webcam  ──(USB)──►  Orange Pi Zero 3 (Debian)  ──(Local Wi-Fi)──►  Laptop (Zelta Server Studio)  ──(Local Wi-Fi)──►  Zelta Android App
```

Everything runs **100% offline** on the same Wi-Fi router or phone hotspot. No internet, cloud, or pairing code is required.

---

## Step 1: Connect All Devices to the Same Wi-Fi / Hotspot
- Connect **Laptop**, **Orange Pi Zero 3**, and **Android Phone** to the **same Wi-Fi network** (or your phone's hotspot).
- No static IP is required for the phone or Orange Pi.

---

## Step 2: Start Zelta Server Studio on Your Laptop
1. Double-click:
   ```text
   server\START_ZELTA_SERVER.bat
   ```
   *(Or run `python server/zelta_studio.py`)*
2. (Optional) Click **Choose Model File** to pick your trained `model.onnx` or `best.pt` file from Google Colab.
3. Click **`START SERVER`**.
4. Note the **Laptop Wi-Fi IP** shown automatically (e.g. `192.168.1.50:8000`).
5. **Windows Firewall (one time only):** Open Command Prompt **as Administrator** and run the command shown in the **Firewall** box inside Zelta Server Studio:
   ```cmd
   netsh advfirewall firewall add rule name="Zelta" dir=in action=allow protocol=TCP localport=8000
   netsh advfirewall firewall add rule name="Zelta UDP" dir=in action=allow protocol=UDP localport=47800
   ```

---

## Step 3: Set Up the Orange Pi Zero 3 (Debian)

### 3.1 Plug in the USB Webcam & Verify It
```bash
ls /dev/video*
```
You should see `/dev/video0` (and possibly `/dev/video1`). If nothing appears, replug the webcam and check `lsusb`.

### 3.2 Install OpenCV (via `apt` — Fast & Offline-Friendly on Debian)
*(Run once when you have internet, before moving to offline mode.)*
```bash
sudo apt update
sudo apt install -y python3-opencv
```

### 3.3 Copy `pi_sender.py` to the Orange Pi
Copy `pi/pi_sender.py` from this project to your Orange Pi (USB drive or `scp`):
```bash
scp pi/pi_sender.py orangepi@<PI_IP>:~/
```

---

## Step 4: Run the Camera Sender on Orange Pi Zero 3

### Option A — Auto-Discover Laptop (Recommended)
```bash
python3 ~/pi_sender.py
```
The Orange Pi listens for the laptop's UDP `:47800` beacon and connects automatically.

### Option B — Direct Laptop IP (If Your Wi-Fi Blocks Broadcast)
Copy the exact command shown in **Zelta Server Studio → Orange Pi**:
```bash
python3 ~/pi_sender.py --server 192.168.1.50:8000
```

### Optional Camera Tuning Flags
```bash
python3 ~/pi_sender.py --camera 0 --width 640 --height 480 --fps 6 --quality 75
```
- `--camera 0`: USB webcam index (change to `1` or `2` if needed).
- `--fps 6`: Smooth real-time speed while keeping Wi-Fi light.
- `--quality 75`: Clear JPEG snapshot with low latency.

---

## Step 5: Auto-Start on Boot (Optional — Production Setup)
To start the camera automatically whenever the Orange Pi powers on, create a `systemd` service:

```bash
sudo tee /etc/systemd/system/zelta-camera.service > /dev/null <<'EOF'
[Unit]
Description=Zelta Orange Pi Camera Sender
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=orangepi
ExecStart=/usr/bin/python3 /home/orangepi/pi_sender.py
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF

sudo systemctl daemon-reload
sudo systemctl enable --now zelta-camera.service
```

Check live status/logs:
```bash
sudo systemctl status zelta-camera.service
journalctl -u zelta-camera.service -f
```

---

## Step 6: Connect the **Zelta** Android App
1. Install `build/app/outputs/flutter-apk/app-release.apk` on any Android phone.
2. Open **Zelta → Settings** and copy the value shown in **Zelta Server Studio**:
   - **HTTP mode:** Leave IP blank for auto-discover *(or paste `192.168.1.50:8000`)*.
   - **WS mode:** Paste `192.168.1.50:8000`, path `/ws`.
   - **MQTT mode:** Paste broker IP `192.168.1.50:1883`, topic `zelta/status`.
3. Tap **Test Connection** → **Save Settings** → **Start Watching**.
4. Confirm in **Zelta Server Studio**:
   - `Orange Pi: Live (X.X FPS)`
   - `Phones: 1` (or more if multiple parents connect!)

---

## Quick Troubleshooting
| Problem | Fix |
|---|---|
| `Orange Pi: Waiting` in Studio | Check same Wi-Fi, allow TCP `8000` in Windows Firewall, or pass `--server LAPTOP_IP:8000` explicitly. |
| `Could not open USB webcam index 0` | Run `ls /dev/video*` and try `--camera 1` or `--camera 2`. |
| Phone doesn't auto-discover laptop | Some routers isolate clients (AP isolation). Disable AP isolation or paste the IP manually in Zelta Settings. |
| No water detection yet | Click **`DANGER`** / **`WARNING`** in Studio's **Instant Test Trigger** box to verify phone alerts first, then wire your model inference in `ModelAdapter.infer()` inside `server/zelta_studio.py`. |
