#!/usr/bin/env python3
"""Kleine lokale app om de stuurhoek van een Logitech G29 in te stellen.

Start:  ./g29/bin/python server.py   ->  http://127.0.0.1:8029
Alleen bereikbaar vanaf deze Mac (127.0.0.1).
"""
import json
import os
import threading
import time
import hid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

VID, PID = 0x046D, 0xC24F
MIN_RANGE, MAX_RANGE = 40, 900
HERE = Path(__file__).parent
DATA = Path(os.environ.get("G29_DATA", HERE))
DATA.mkdir(parents=True, exist_ok=True)
SETTINGS_FILE = DATA / "settings.json"
HW_LOCK = threading.RLock()          # één gesprek tegelijk met het stuur
settings = {}                        # laatst gekozen waarden, worden bij verbinden opnieuw toegepast


def gamepad_path():
    """Het HID-interface (0) waarop macOS het schrijven toestaat."""
    for i in hid.enumerate(VID, PID):
        if i["interface_number"] == 0:
            return i["path"]
    return None


def load_settings():
    global settings
    try:
        settings = json.loads(SETTINGS_FILE.read_text())
    except Exception:  # noqa: BLE001
        settings = {}


def save_setting(key, value):
    settings[key] = value
    SETTINGS_FILE.write_text(json.dumps(settings, indent=2))


def apply_saved():
    """Zet alle opgeslagen waarden terug op het stuur."""
    with HW_LOCK:
        if "range" in settings:
            set_range(int(settings["range"]))
        if "friction" in settings:
            set_friction(float(settings["friction"]))
        if "autocenter" in settings:
            a = settings["autocenter"]
            set_autocenter(bool(a["enabled"]), float(a["value"]))


def watcher():
    """Merkt dat het stuur (opnieuw) verschijnt en past dan de opgeslagen waarden toe."""
    was = False
    while True:
        now = gamepad_path() is not None
        if now and not was:
            time.sleep(3)                      # het stuur even laten opstarten
            for _ in range(4):
                try:
                    apply_saved()
                    print("Opgeslagen instellingen toegepast:", settings, flush=True)
                    break
                except Exception as exc:  # noqa: BLE001
                    print("Toepassen mislukt, opnieuw:", exc, flush=True)
                    time.sleep(2)
        was = now
        time.sleep(2)


def send(*messages: bytes):
    with HW_LOCK:
        _send(*messages)


def _send(*messages: bytes):
    path = gamepad_path()
    if path is None:
        raise RuntimeError("G29 niet gevonden. Is het stuur aangesloten?")
    d = hid.device()
    d.open_path(path)
    try:
        for msg in messages:
            # report-ID 0 vooraan: hidapi stuurt dan precies de commandobytes
            if d.write(b"\x00" + bytes(msg)) < 0:
                raise RuntimeError(f"Schrijven geweigerd: {d.error()}")
    finally:
        d.close()


def set_range(degrees: int):
    send([0xF8, 0x81, degrees & 0xFF, (degrees >> 8) & 0xFF, 0, 0, 0])


def calibrate():
    """Reset/kalibratie zoals g29py: het stuur draait zelf naar de aanslagen."""
    send([0xF8, 0x0A, 0, 0, 0, 0, 0], [0xF8, 0x09, 0x05, 0x01, 0x01, 0, 0])
    time.sleep(5)


def pct(value, name):
    v = float(value)
    if not 0 <= v <= 100:
        raise ValueError(f"{name} moet tussen 0 en 100 liggen")
    return v / 100


def set_friction(percent):
    v = round(pct(percent, "Wrijving") * 7)
    send([0x21, 0x02, v, 0x00, v, 0x00, 0x00])


def set_autocenter(enabled, percent):
    if not enabled:
        send([0xF5, 0, 0, 0, 0, 0, 0])
        return
    force = round(pct(percent, "Centreerveer") * 255)
    # Zelfde reeks als g29py: eerst 0x14, dan de veer (beide kanten volle sterkte)
    send([0x14, 0, 0, 0, 0, 0, 0], [0xFE, 0x0D, 7, 7, force, 0, 0, 0])


class Handler(BaseHTTPRequestHandler):
    def _json(self, code, obj):
        body = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path == "/api/status":
            self._json(200, {"connected": gamepad_path() is not None,
                             "min": MIN_RANGE, "max": MAX_RANGE})
        elif self.path == "/api/settings":
            self._json(200, settings)
        elif self.path in ("/", "/index.html"):
            body = (HERE / "index.html").read_bytes()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        elif self.path in ("/wheel.png", "/wheel.webp", "/wheel.jpg"):
            f = HERE / self.path.lstrip("/")
            if not f.exists():
                return self.send_error(404)
            body = f.read_bytes()
            self.send_response(200)
            self.send_header("Content-Type", {"png": "image/png", "webp": "image/webp", "jpg": "image/jpeg"}[f.suffix[1:]])
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        else:
            self.send_error(404)

    def do_POST(self):
        if self.path not in ("/api/range", "/api/friction", "/api/autocenter", "/api/calibrate"):
            return self.send_error(404)
        # Alleen verzoeken vanaf onze eigen pagina
        if self.headers.get("Host", "").split(":")[0] not in ("127.0.0.1", "localhost"):
            return self._json(403, {"ok": False, "error": "Niet toegestaan"})
        try:
            length = int(self.headers.get("Content-Length", 0))
            body = json.loads(self.rfile.read(length))
            if self.path == "/api/range":
                value = int(body["value"])
                if not MIN_RANGE <= value <= MAX_RANGE:
                    raise ValueError(f"Waarde moet tussen {MIN_RANGE} en {MAX_RANGE} liggen")
                set_range(value)
                save_setting("range", value)
            elif self.path == "/api/calibrate":
                value = 0
                calibrate()
                time.sleep(2)
                apply_saved()          # kalibratie kan de hoek terugzetten: meteen herstellen
            elif self.path == "/api/friction":
                value = float(body["value"])
                set_friction(value)
                save_setting("friction", value)
            else:
                value = float(body.get("value", 0))
                set_autocenter(bool(body["enabled"]), value)
                save_setting("autocenter", {"enabled": bool(body["enabled"]), "value": value})
            self._json(200, {"ok": True, "value": value})
        except Exception as exc:  # noqa: BLE001
            self._json(400, {"ok": False, "error": str(exc)})

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    load_settings()
    threading.Thread(target=watcher, daemon=True).start()
    print("G29 stuurhoek: http://127.0.0.1:8029", flush=True)
    ThreadingHTTPServer(("127.0.0.1", 8029), Handler).serve_forever()
