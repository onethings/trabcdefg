#!/usr/bin/env python3
"""Local mock Traccar server for measuring the app against a live position stream.

Serves the REST subset the app calls on startup plus an RFC 6455 WebSocket at
/api/socket that pushes one packet of positions per tick. Every device walks a
deterministic loop around Taichung so the map has spread but stays on screen.

    python3 scripts/mock_traccar_server.py --port 8082 --devices 100 --rate 1

Point the app at http://<this-mac-lan-ip>:8082 and log in with any email and
password.
"""

import argparse
import base64
import hashlib
import json
import math
import random
import socket
import threading
import time
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

CITY_LAT, CITY_LNG = 24.1477, 120.6736  # Taichung
WS_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
SERVER_VERSION = "6.18.1"
# Points in one history track, the answer to a /api/positions request that names
# a device and a window.
TRACK_POINTS = 2000
KNOTS_PER_MPS = 1.943844
CATEGORIES = ("truck", "car", "van", "bus")

LOCK = threading.Lock()
DEVICES = []          # device JSON, shared with every response
WALK = {}             # deviceId -> motion state
POSITIONS = []        # last computed position per device
NEXT_POSITION_ID = 0

ARGS = argparse.Namespace(port=8082, host="0.0.0.0", devices=100, rate=1.0, seed=7)

USER = {
    "id": 1,
    "name": "Mock Operator",
    "email": "mock@local",
    "phone": "",
    "readonly": False,
    "administrator": True,
    "map": "osm",
    "latitude": CITY_LAT,
    "longitude": CITY_LNG,
    "zoom": 12,
    "coordinateFormat": "dd",
    "disabled": False,
    "deviceLimit": -1,
    "userLimit": -1,
    "deviceReadonly": False,
    "limitCommands": False,
    "fixedEmail": True,
    "attributes": {},
}


def iso_now():
    return datetime.now(timezone.utc).isoformat(timespec="milliseconds").replace("+00:00", "Z")


def haversine_m(lat1, lng1, lat2, lng2):
    d_lat = math.radians(lat2 - lat1)
    d_lng = math.radians(lng2 - lng1)
    a = math.sin(d_lat / 2) ** 2 + math.cos(math.radians(lat1)) * math.cos(math.radians(lat2)) * math.sin(d_lng / 2) ** 2
    return 2 * 6371000.0 * math.asin(math.sqrt(a))


def bearing_deg(lat1, lng1, lat2, lng2):
    d_lng = math.radians(lng2 - lng1)
    y = math.sin(d_lng) * math.cos(math.radians(lat2))
    x = math.cos(math.radians(lat1)) * math.sin(math.radians(lat2)) - math.sin(math.radians(lat1)) * math.cos(math.radians(lat2)) * math.cos(d_lng)
    return (math.degrees(math.atan2(y, x)) + 360.0) % 360.0


def build_devices(count, seed):
    """Give every device a fixed anchor near the city and its own looping track."""
    rng = random.Random(seed)
    for device_id in range(1, count + 1):
        anchor_lat = CITY_LAT + rng.uniform(-0.03, 0.03)
        anchor_lng = CITY_LNG + rng.uniform(-0.035, 0.035)
        radius = rng.uniform(0.002, 0.006)
        phase = rng.uniform(0.0, math.tau)
        WALK[device_id] = {
            # Start on the track itself, so the first step is a small arc and not
            # a jump from the anchor that would report an absurd speed.
            "lat": anchor_lat + radius * math.sin(phase),
            "lng": anchor_lng + radius * math.cos(phase),
            "anchorLat": anchor_lat,
            "anchorLng": anchor_lng,
            "radius": radius,
            "phase": phase,
            "omega": rng.uniform(0.020, 0.050),
            "seconds": 0.0,
            "course": 0.0,
            "speed": 0.0,
            "odometer": rng.uniform(2000.0, 90000.0),
            "battery": rng.uniform(40.0, 100.0),
        }
        DEVICES.append({
            "id": device_id,
            "name": "truck-%03d" % device_id,
            "uniqueId": "mock-%04d" % device_id,
            "status": "online",
            "disabled": False,
            "lastUpdate": iso_now(),
            "positionId": 0,
            "groupId": 1,
            "category": CATEGORIES[device_id % len(CATEGORIES)],
            "attributes": {"motion": True, "speedLimit": 60},
        })


def advance(dt):
    """Move every device one step. Deterministic in dt and the seed."""
    global NEXT_POSITION_ID
    now = iso_now()
    with LOCK:
        for device in DEVICES:
            device_id = device["id"]
            walk = WALK[device_id]
            prev_lat, prev_lng = walk["lat"], walk["lng"]

            walk["seconds"] += dt
            angle = walk["phase"] + walk["omega"] * walk["seconds"]
            lat = walk["anchorLat"] + walk["radius"] * math.sin(angle)
            lng = walk["anchorLng"] + walk["radius"] * math.cos(angle)

            moved = haversine_m(prev_lat, prev_lng, lat, lng)
            if dt > 0:
                walk["speed"] = moved / dt * KNOTS_PER_MPS
                walk["course"] = bearing_deg(prev_lat, prev_lng, lat, lng)
            walk["odometer"] += moved
            walk["lat"], walk["lng"] = lat, lng

            NEXT_POSITION_ID += 1
            device["positionId"] = NEXT_POSITION_ID
            device["lastUpdate"] = now
            position = {
                "id": NEXT_POSITION_ID, "deviceId": device_id, "protocol": "mock",
                "deviceTime": now, "fixTime": now, "serverTime": now, "valid": True,
                "latitude": round(lat, 6), "longitude": round(lng, 6), "altitude": 35.0,
                "speed": round(walk["speed"], 2), "course": round(walk["course"], 1),
                "address": "Taichung", "accuracy": 5.0, "network": None, "geofenceIds": [],
                "attributes": {
                    "ignition": True, "motion": True,
                    "batteryLevel": round(walk["battery"], 1),
                    "totalDistance": round(walk["odometer"], 1),
                },
            }
            index = device_id - 1
            if index < len(POSITIONS):
                POSITIONS[index] = position
            else:
                POSITIONS.append(position)


def packet_bytes(include_devices):
    with LOCK:
        packet = {"positions": list(POSITIONS)}
        if include_devices:
            packet["devices"] = list(DEVICES)
        return json.dumps(packet, separators=(",", ":")).encode("utf-8")


def json_bytes(payload):
    with LOCK:
        return json.dumps(payload, separators=(",", ":")).encode("utf-8")


def ws_frame(opcode, payload):
    """One unmasked, unfragmented frame, server to client."""
    header = bytes([0x80 | opcode])
    length = len(payload)
    if length < 126:
        header += bytes([length])
    elif length < 65536:
        header += bytes([126]) + length.to_bytes(2, "big")
    else:
        header += bytes([127]) + length.to_bytes(8, "big")
    return header + payload


def ws_wait(sock, seconds):
    """Sleep up to `seconds`, returning False once the client is gone."""
    deadline = time.monotonic() + seconds
    while True:
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            return True
        try:
            sock.settimeout(remaining)
            chunk = sock.recv(4096)
        except socket.timeout:
            return True
        except OSError:
            return False
        if not chunk:
            return False
        if chunk[0] & 0x0F == 0x8:  # client close frame
            sock.sendall(ws_frame(0x8, b""))
            return False



def track(device_id, from_text, to_text):
    """One day of positions for [device_id], on the same loop it walks live.

    Times are spread across the requested window when one is given, so a route
    screen loading "today" gets a day-long track to play back.
    """
    walk = WALK.get(device_id)
    if walk is None:
        return []
    start = parse_iso(from_text)
    end = parse_iso(to_text)
    if start is None:
        end = end or datetime.now(timezone.utc)
        start = end - timedelta(days=1)
    if end is None or end <= start:
        end = start + timedelta(days=1)
    count = TRACK_POINTS
    step = (end - start) / max(1, count - 1)
    points = []
    for i in range(count):
        at = start + step * i
        seconds = (at - start).total_seconds()
        angle = walk["phase"] + walk["omega"] * seconds
        lat = walk["anchorLat"] + walk["radius"] * math.sin(angle)
        lng = walk["anchorLng"] + walk["radius"] * math.cos(angle)
        points.append({
            "id": 1000000 + device_id * 100000 + i, "deviceId": device_id, "protocol": "mock",
            "deviceTime": iso_at(at), "fixTime": iso_at(at), "serverTime": iso_at(at), "valid": True,
            "latitude": round(lat, 6), "longitude": round(lng, 6), "altitude": 35.0,
            "speed": round(walk["speed"], 2), "course": round((math.degrees(angle) + 90.0) % 360.0, 1),
            "address": "Taichung", "accuracy": 5.0, "network": None, "geofenceIds": [],
            "attributes": {"ignition": True, "motion": True, "batteryLevel": round(walk["battery"], 1),
                           "totalDistance": round(walk["odometer"], 1)},
        })
    return points


def parse_iso(text):
    if not text:
        return None
    text = text.strip().replace("Z", "+00:00")
    for candidate in (text, text.replace("+0000", "+00:00")):
        try:
            parsed = datetime.fromisoformat(candidate)
        except ValueError:
            continue
        if parsed.tzinfo is None:
            parsed = parsed.replace(tzinfo=timezone.utc)
        return parsed.astimezone(timezone.utc)
    return None


def iso_at(moment):
    return moment.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.000Z")


class MockTraccar(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    server_version = "MockTraccar"
    sys_version = ""

    def log_message(self, fmt, *args):
        """Quiet: the tick line printed by the pusher is the audit trail."""

    def _cors(self):
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Headers", "*")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, PUT, DELETE, OPTIONS")
        self.send_header("Access-Control-Max-Age", "600")

    def _send(self, body, status=200, content_type="application/json", extra_headers=()):
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self._cors()
        for key, value in extra_headers:
            self.send_header(key, value)
        self.end_headers()
        self.wfile.write(body)

    def do_OPTIONS(self):
        self._send(b"", status=200)

    def do_GET(self):
        path = urlparse(self.path).path.rstrip("/") or "/"
        if path == "/api/socket":
            self._handle_socket()
            return
        if path == "/api/session":
            self._send(json_bytes(USER))
        elif path == "/api/devices":
            self._send(json_bytes(list(DEVICES)))
        elif path == "/api/positions":
            query = parse_qs(urlparse(self.path).query)
            device_id = (query.get("deviceId") or [None])[0]
            if device_id and device_id.isdigit():
                # A history request: the route screen asks for one device over a
                # window. Answer with a whole day of points on that device's own
                # loop so playback has something to play.
                self._send(json_bytes(track(int(device_id), query.get("from", [""])[0], query.get("to", [""])[0])))
            else:
                self._send(json_bytes(list(POSITIONS)))
        elif path == "/api/reports/summary":
            self._send(json_bytes(self._summaries()))
        elif path == "/api/server":
            self._send(json_bytes({"id": 1, "version": SERVER_VERSION, "latitude": CITY_LAT, "longitude": CITY_LNG, "zoom": 12, "map": "osm"}))
        else:
            self._send(b"[]")

    def do_POST(self):
        path = urlparse(self.path).path.rstrip("/") or "/"
        length = int(self.headers.get("Content-Length") or 0)
        if length:
            self.rfile.read(length)  # credentials are ignored: any login succeeds
        if path == "/api/session":
            self._send(json_bytes(USER), extra_headers=[("Set-Cookie", "JSESSIONID=mock; Path=/")])
        else:
            self._send(b"{}")

    def do_PUT(self):
        self.do_POST()

    def do_DELETE(self):
        length = int(self.headers.get("Content-Length") or 0)
        if length:
            self.rfile.read(length)
        self._send(b"{}")

    @staticmethod
    def _summaries():
        with LOCK:
            return [{
                "deviceId": device["id"], "deviceName": device["name"],
                "maxSpeed": 30.5, "averageSpeed": 12.25, "spentFuel": 1.5, "engineHours": 1,
                "distance": round(WALK[device["id"]]["odometer"] % 50000.0, 1),
            } for device in DEVICES]

    def _handle_socket(self):
        key = self.headers.get("Sec-WebSocket-Key", "")
        accept = base64.b64encode(hashlib.sha1((key + WS_GUID).encode("ascii")).digest()).decode("ascii")
        self.send_response(101, "Switching Protocols")
        self.send_header("Upgrade", "websocket")
        self.send_header("Connection", "Upgrade")
        self.send_header("Sec-WebSocket-Accept", accept)
        self.end_headers()
        self.wfile.flush()
        self.close_connection = True

        sock = self.connection
        interval = 1.0 / ARGS.rate
        tick = 0
        last_log = 0.0
        try:
            while True:
                advance(interval)
                tick += 1
                sock.sendall(ws_frame(0x1, packet_bytes(include_devices=tick == 1)))
                now = time.monotonic()
                if now - last_log >= 1.0:
                    last_log = now
                    print("tick %d: pushed %d positions" % (tick, len(POSITIONS)), flush=True)
                if not ws_wait(sock, interval):
                    break
        except (OSError, ValueError):
            pass
        finally:
            try:
                sock.sendall(ws_frame(0x8, b""))
            except OSError:
                pass


def parse_args():
    parser = argparse.ArgumentParser(description="Mock Traccar server for the Flutter app.")
    parser.add_argument("--port", type=int, default=8082)
    parser.add_argument("--host", default="0.0.0.0")
    parser.add_argument("--devices", type=int, default=100)
    parser.add_argument("--rate", type=float, default=1.0, help="websocket pushes per second")
    parser.add_argument("--seed", type=int, default=7, help="deterministic motion seed")
    return parser.parse_args()


def main():
    global ARGS
    ARGS = parse_args()
    if ARGS.rate <= 0:
        raise SystemExit("--rate must be positive")
    build_devices(ARGS.devices, ARGS.seed)
    advance(1.0 / ARGS.rate)  # seed positions so REST has data before any client connects

    ThreadingHTTPServer.allow_reuse_address = True
    ThreadingHTTPServer.daemon_threads = True
    server = ThreadingHTTPServer((ARGS.host, ARGS.port), MockTraccar)
    print("mock traccar on http://%s:%d  devices=%d rate=%.2fHz" % (ARGS.host, ARGS.port, ARGS.devices, ARGS.rate), flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("stopping", flush=True)
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
