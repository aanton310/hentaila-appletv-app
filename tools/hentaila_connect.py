#!/usr/bin/env python3
"""
Conector automático de HentaiLA para Apple TV (sin copiar cookies ni JSON).

Abre una ventana temporal limpia de Microsoft Edge o Google Chrome en
https://hentaila.com/hub para que inicies sesión normalmente (Correo, Google
o Discord). En cuanto detecta que la sesión está activa, la envía
automáticamente a tu Apple TV en la misma red Wi-Fi.
"""

from __future__ import annotations

import base64
import hashlib
import json
import os
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request


def find_browser() -> str | None:
    candidates = [
        shutil.which("msedge"),
        shutil.which("chrome"),
        shutil.which("google-chrome"),
        r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
        r"C:\Program Files\Microsoft\Edge\Application\msedge.exe",
        r"C:\Program Files\Google\Chrome\Application\chrome.exe",
        r"C:\Program Files (x86)\Google\Chrome\Application\chrome.exe",
        "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge",
        "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
    ]
    for c in candidates:
        if c and os.path.isfile(c):
            return c
    return None


def find_free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return int(s.getsockname()[1])


def normalize_tv_url(raw: str) -> str:
    cleaned = raw.strip().rstrip("/")
    if not cleaned.startswith("http://") and not cleaned.startswith("https://"):
        cleaned = f"http://{cleaned}"
    return cleaned


def check_tv_reachable(base_url: str) -> bool:
    try:
        req = urllib.request.Request(f"{base_url}/api/info", method="GET")
        with urllib.request.urlopen(req, timeout=4) as resp:
            return 200 <= resp.status < 300
    except Exception:
        return False


def cdp_get_cookies(cdp_port: int) -> list[dict]:
    with urllib.request.urlopen(f"http://127.0.0.1:{cdp_port}/json", timeout=4) as resp:
        targets = json.loads(resp.read().decode("utf-8"))

    ws_url = None
    for t in targets:
        if t.get("type") == "page" and t.get("webSocketDebuggerUrl"):
            ws_url = t["webSocketDebuggerUrl"]
            break
    if not ws_url:
        return []

    # Parse ws://127.0.0.1:<port>/devtools/page/<id>
    without_scheme = ws_url.split("ws://", 1)[1]
    host_port, path = without_scheme.split("/", 1)
    host, port_s = host_port.split(":")
    path = "/" + path

    sock = socket.create_connection((host, int(port_s)), timeout=5)
    try:
        key = base64.b64encode(os.urandom(16)).decode("ascii")
        handshake = (
            f"GET {path} HTTP/1.1\r\n"
            f"Host: {host}:{port_s}\r\n"
            "Upgrade: websocket\r\n"
            "Connection: Upgrade\r\n"
            f"Sec-WebSocket-Key: {key}\r\n"
            "Sec-WebSocket-Version: 13\r\n\r\n"
        )
        sock.sendall(handshake.encode("ascii"))

        buf = b""
        while b"\r\n\r\n" not in buf:
            chunk = sock.recv(4096)
            if not chunk:
                return []
            buf += chunk

        payload = json.dumps({"id": 1, "method": "Network.getCookies", "params": {"urls": ["https://hentaila.com"]}}).encode("utf-8")
        mask = os.urandom(4)
        header = bytearray([0x81])
        length = len(payload)
        if length < 126:
            header.append(0x80 | length)
        elif length < 65536:
            header.append(0x80 | 126)
            header.extend(struct.pack("!H", length))
        else:
            header.append(0x80 | 127)
            header.extend(struct.pack("!Q", length))
        header.extend(mask)
        masked = bytes(payload[i] ^ mask[i % 4] for i in range(length))
        sock.sendall(bytes(header) + masked)

        # Read single WebSocket frame
        data = buf.split(b"\r\n\r\n", 1)[1]
        while len(data) < 2:
            data += sock.recv(4096)
        b1, b2 = data[0], data[1]
        r_len = b2 & 0x7F
        idx = 2
        if r_len == 126:
            while len(data) < idx + 2:
                data += sock.recv(4096)
            r_len = struct.unpack("!H", data[idx:idx + 2])[0]
            idx += 2
        elif r_len == 127:
            while len(data) < idx + 8:
                data += sock.recv(4096)
            r_len = struct.unpack("!Q", data[idx:idx + 8])[0]
            idx += 8
        while len(data) < idx + r_len:
            data += sock.recv(8192)
        frame_body = data[idx:idx + r_len].decode("utf-8", "ignore")
        msg = json.loads(frame_body)
        return msg.get("result", {}).get("cookies", [])
    finally:
        sock.close()


def check_hentaila_authenticated(session_header: str) -> str | None:
    req = urllib.request.Request(
        "https://hentaila.com/hub/__data.json",
        headers={
            "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
            "Accept": "application/json",
            "Cookie": session_header,
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=8) as resp:
            root = json.loads(resp.read().decode("utf-8", "ignore"))
    except Exception:
        return None

    for node in root.get("nodes", []):
        if not isinstance(node, dict) or node.get("type") != "data":
            continue
        pool = node.get("data")
        if not isinstance(pool, list) or not pool or not isinstance(pool[0], dict):
            continue
        user_ref = pool[0].get("user")
        if isinstance(user_ref, int) and 0 <= user_ref < len(pool) and isinstance(pool[user_ref], dict):
            uname_ref = pool[user_ref].get("username")
            if isinstance(uname_ref, int) and 0 <= uname_ref < len(pool) and isinstance(pool[uname_ref], str):
                return pool[uname_ref]
    return None


def send_to_apple_tv(base_url: str, session_header: str) -> dict:
    payload = json.dumps({"session": session_header}).encode("utf-8")
    req = urllib.request.Request(
        f"{base_url}/api/pair",
        data=payload,
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=10) as resp:
        return json.loads(resp.read().decode("utf-8"))


def main() -> int:
    print("=== Conector Automático HentaiLA Apple TV ===")
    raw_tv = sys.argv[1] if len(sys.argv) > 1 else input("Escribe la dirección que aparece bajo el QR en tu Apple TV (ej. 192.168.1.50:8787): ")
    tv_url = normalize_tv_url(raw_tv)

    if not check_tv_reachable(tv_url):
        print(f"No se pudo contactar al Apple TV en {tv_url}. Abre la pestaña 'Iniciar sesión' en tu Apple TV y verifica que estés en el mismo Wi-Fi.")
        return 1

    browser = find_browser()
    if not browser:
        print("No se encontró Microsoft Edge ni Google Chrome instalado en este equipo.")
        return 1

    cdp_port = find_free_port()
    with tempfile.TemporaryDirectory(prefix="hentaila_connect_") as tmp_dir:
        print("Abriendo ventana de hentaila.com... Inicia sesión normalmente (Correo, Google o Discord).")
        proc = subprocess.Popen([
            browser,
            f"--remote-debugging-port={cdp_port}",
            f"--user-data-dir={tmp_dir}",
            "--no-first-run",
            "--no-default-browser-check",
            "--app=https://hentaila.com/hub",
        ])

        try:
            while proc.poll() is None:
                time.sleep(2.0)
                try:
                    cookies = cdp_get_cookies(cdp_port)
                except Exception:
                    continue
                site_cookies = [c for c in cookies if "hentaila.com" in c.get("domain", "").lower() and c.get("name") and c.get("value")]
                if not site_cookies:
                    continue
                session_header = "; ".join(f"{c['name']}={c['value']}" for c in site_cookies)
                username = check_hentaila_authenticated(session_header)
                if username:
                    print(f"Sesión detectada ({username}). Enviando automáticamente al Apple TV...")
                    res = send_to_apple_tv(tv_url, session_header)
                    print(f"Listo: conectado en el Apple TV como {res.get('username', username)}.")
                    proc.terminate()
                    return 0
        finally:
            if proc.poll() is None:
                proc.terminate()

    print("La ventana se cerró antes de completar el inicio de sesión.")
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
