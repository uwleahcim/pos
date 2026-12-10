"""The hub's server as the image starts it (`python -m pos.serve`, backend/Dockerfile; docs/tls.md): one
process, the same hub on plain http and on https, and a stop signal that ends both."""

from __future__ import annotations

import os
import signal
import socket
import ssl
import subprocess
import sys
import time
from pathlib import Path

import httpx

from .test_feed import waited


def _free_port() -> int:
    sock = socket.socket()
    sock.bind(("127.0.0.1", 0))
    port = sock.getsockname()[1]
    sock.close()
    return port


def _start(env: dict[str, str]) -> tuple[subprocess.Popen[str], int, int]:
    plain, secure = _free_port(), _free_port()
    command = [sys.executable, "-m", "pos.serve", "--host", "127.0.0.1", "--port", str(plain)]
    command += ["--tls-port", str(secure)]
    return subprocess.Popen(command, env=env, stderr=subprocess.PIPE, text=True), plain, secure


def _env(**more: str) -> dict[str, str]:
    env = {k: v for k, v in os.environ.items() if k not in ("DATABASE_URL", "MENU_DATABASE_URL", "POS_SECRET")}
    return {**env, "POS_KEYS_FILE": "/nowhere/at/all", **more}


def test_one_hub_answers_plain_http_and_https_and_stops_on_one_signal(tmp_path: Path):
    env = _env(POS_SECRET="the-location-s-own-secret", POS_TLS_DIR=str(tmp_path / "tls"), POS_NODE="pos-hub1")
    hub, plain, secure = _start(env)
    try:
        with httpx.Client(base_url=f"http://127.0.0.1:{plain}", timeout=10) as client:

            def up() -> bool:
                try:
                    return client.get("/health").status_code == 200
                except httpx.TransportError:
                    return False

            assert waited(up, 30), "the hub did not start"
            # the screens are told of https once its port is open, a moment after the hub answers
            assert waited(lambda: client.get("/screens/tls").status_code == 200, 10)
            told = client.get("/screens/tls").json()
            assert told["port"] == secure and "127.0.0.1" in told["names"]
            trusted = ssl.create_default_context(cadata=told["ca"])
            with httpx.Client(base_url=f"https://127.0.0.1:{secure}", timeout=10, verify=trusted) as tls:
                assert waited(lambda: tls.get("/health").status_code == 200, 10)
                assert tls.get("/screens/me").json()["encrypted"] is True
                assert client.get("/screens/me").json()["encrypted"] is False
                # a caller's word is not the port's, even from the hub itself
                said = client.get("/screens/me", headers={"x-forwarded-proto": "https"}).json()
                assert said["encrypted"] is False
                # one hub behind both: what one port is told, the other hears
                with tls.stream("GET", "/live") as stream:
                    lines = stream.iter_lines()
                    assert next(lines) == "event: hello"
                    assert client.get("/health").json()["screens"] == 1
                    started = time.monotonic()
                    hub.send_signal(signal.SIGTERM)
                    list(lines)  # the stream over https ends, cleanly
        hub.wait(5)
        assert time.monotonic() - started < 3.0
        assert hub.returncode in (0, -signal.SIGTERM)
    finally:
        if hub.poll() is None:
            hub.kill()
        errors = hub.stderr.read() if hub.stderr else ""
        hub.wait()
    assert "Traceback" not in errors, errors
    assert (tmp_path / "tls" / "hub.pem").exists()


def test_a_hub_without_a_secret_serves_plain_http_alone(tmp_path: Path):
    hub, plain, secure = _start(_env(POS_TLS_DIR=str(tmp_path / "tls")))
    try:
        with httpx.Client(base_url=f"http://127.0.0.1:{plain}", timeout=10) as client:

            def up() -> bool:
                try:
                    return client.get("/health").status_code == 200
                except httpx.TransportError:
                    return False

            assert waited(up, 30), "the hub did not start"
            assert client.get("/screens/tls").status_code == 404
            with socket.socket() as probe:
                assert probe.connect_ex(("127.0.0.1", secure)) != 0, "nothing listens for https"
        hub.send_signal(signal.SIGTERM)
        hub.wait(5)
    finally:
        if hub.poll() is None:
            hub.kill()
        errors = hub.stderr.read() if hub.stderr else ""
        hub.wait()
    assert "Traceback" not in errors, errors
    assert "plain http only" in errors


def test_an_https_port_that_cannot_be_opened_leaves_plain_http_serving(tmp_path: Path):
    env = _env(POS_SECRET="the-location-s-own-secret", POS_TLS_DIR=str(tmp_path / "tls"))
    taken = socket.socket()
    taken.bind(("127.0.0.1", 0))
    taken.listen(1)
    plain = _free_port()
    command = [sys.executable, "-m", "pos.serve", "--host", "127.0.0.1", "--port", str(plain)]
    command += ["--tls-port", str(taken.getsockname()[1])]
    hub = subprocess.Popen(command, env=env, stderr=subprocess.PIPE, text=True)
    try:
        with httpx.Client(base_url=f"http://127.0.0.1:{plain}", timeout=10) as client:

            def up() -> bool:
                try:
                    return client.get("/health").status_code == 200
                except httpx.TransportError:
                    return False

            assert waited(up, 30), "the hub did not start"
            time.sleep(1)
            assert hub.poll() is None, "the hub is still up"
            assert client.get("/screens/tls").status_code == 404, "no https is told to the screens"
        hub.send_signal(signal.SIGTERM)
        hub.wait(5)
    finally:
        taken.close()
        if hub.poll() is None:
            hub.kill()
        errors = hub.stderr.read() if hub.stderr else ""
        hub.wait()
    assert "could not be opened; plain http only" in errors


def _answer(conn: ssl.SSLSocket) -> bytes:
    """One whole answer off a connection that stays open: its head, and as much body as the head says."""
    got = b""
    while b"\r\n\r\n" not in got:
        more = conn.recv(65536)
        if not more:
            return got  # closed on us
        got += more
    head, _, body = got.partition(b"\r\n\r\n")
    length = next(
        int(line.split(b":")[1]) for line in head.split(b"\r\n") if line.lower().startswith(b"content-length")
    )
    while len(body) < length:
        more = conn.recv(65536)
        if not more:
            break
        body += more
    return head + b"\r\n\r\n" + body


def test_a_connection_nobody_calls_on_is_kept_longer_than_a_screen_keeps_one(tmp_path: Path):
    # The hub closed an idle connection after uvicorn's own five seconds. A screen on https did not learn of
    # it, sent its next call on that connection and was never answered ("no backend answers", after two
    # seconds). The hub now keeps one for longer than the app's client does (15 seconds), so the screen closes.
    from pos.serve import KEEP_ALIVE

    assert KEEP_ALIVE > 15
    env = _env(POS_SECRET="the-location-s-own-secret", POS_TLS_DIR=str(tmp_path / "tls"))
    hub, plain, secure = _start(env)
    try:
        with httpx.Client(base_url=f"http://127.0.0.1:{plain}", timeout=10) as client:

            def up() -> bool:
                try:
                    return client.get("/screens/tls").status_code == 200
                except httpx.TransportError:
                    return False

            assert waited(up, 30), "the hub did not start"
            trusted = ssl.create_default_context(cadata=client.get("/screens/tls").json()["ca"])
        ask = b"GET /health HTTP/1.1\r\nhost: 127.0.0.1\r\n\r\n"
        with socket.create_connection(("127.0.0.1", secure), timeout=5) as raw:
            with trusted.wrap_socket(raw, server_hostname="127.0.0.1") as one:  # one connection, held by hand
                one.sendall(ask)
                first = _answer(one)
                assert first.startswith(b"HTTP/1.1 200")
                # said to the screen, which keeps its connections by it (the app's `keptFor`)
                assert f"\r\nkeep-alive: timeout={KEEP_ALIVE}\r\n".encode() in first.lower()
                time.sleep(6.5)  # past the five seconds after which the hub used to close it
                one.sendall(ask)
                assert _answer(one).startswith(b"HTTP/1.1 200")
    finally:
        if hub.poll() is None:
            hub.kill()
        hub.wait()
