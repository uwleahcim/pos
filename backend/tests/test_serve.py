"""The hub's server as the image starts it (`python -m pos.serve`, backend/Dockerfile; docs/tls.md): one
process, the same hub on plain http and on https, and a stop signal that ends both."""

from __future__ import annotations

import asyncio
import logging
import os
import signal
import socket
import ssl
import subprocess
import sys
import time
from pathlib import Path

import httpx
import pytest
from cryptography import x509
from fastapi import FastAPI

from pos import serve as serve_module
from pos.tls import hub_tls

from .test_feed import waited
from .test_tls import SPOILED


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
    # What the hub notes of its own work is in its log, once, beside the server's lines. (It was in none: a log
    # nobody set up takes warnings and drops the rest, "a key was set by Mike" and "listened to call 7" with it.)
    assert errors.count("INFO:     tls: made the hub's certificate") == 1, errors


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
    (said,) = [line for line in errors.splitlines() if "plain http only" in line]
    assert said.startswith("WARNING:  tls: ")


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


# A certificate or key damaged on the hub's disk (docs/tls.md, "A damaged certificate or key") -----------------


@pytest.mark.parametrize(
    "found", ["an empty key", "the key of another certificate", "a certificate cut short in the authority's part"]
)
def test_a_hub_that_finds_its_certificate_or_key_damaged_starts_and_has_a_good_pair_again(tmp_path: Path, found: str):
    """The hub lost its power as it wrote the two files. It used to stop at every start from then on, plain
    http with it: the whole restaurant down until somebody took the files away by hand."""
    env = _env(POS_SECRET="the-location-s-own-secret", POS_TLS_DIR=str(tmp_path / "tls"), POS_NODE="pos-hub1")
    before = hub_tls(env)
    assert before is not None
    SPOILED[found](tmp_path / "tls")
    hub, plain, secure = _start(env)
    try:
        with httpx.Client(base_url=f"http://127.0.0.1:{plain}", timeout=10) as client:

            def up() -> bool:
                try:
                    return client.get("/health").status_code == 200
                except httpx.TransportError:
                    return False

            assert waited(lambda: up() or hub.poll() is not None, 30) and hub.poll() is None, "the hub did not start"
            assert waited(lambda: client.get("/screens/tls").status_code == 200, 10), "and https is back"
            told = client.get("/screens/tls").json()
            assert told["ca"] == before.ca.pem, "the authority the screens hold already: nothing to do at a screen"
            trusted = ssl.create_default_context(cadata=told["ca"])
            with httpx.Client(base_url=f"https://127.0.0.1:{secure}", timeout=10, verify=trusted) as tls:
                assert waited(lambda: tls.get("/health").status_code == 200, 10)
        hub.send_signal(signal.SIGTERM)
        hub.wait(5)
    finally:
        if hub.poll() is None:
            hub.kill()
        errors = hub.stderr.read() if hub.stderr else ""
        hub.wait()
    assert "Traceback" not in errors, errors
    made = x509.load_pem_x509_certificate((tmp_path / "tls" / "hub.pem").read_bytes())
    assert made != before.certificate, "a certificate of the hub's own, made at this start"


@pytest.mark.parametrize("trouble", ["cannot be opened", "cannot be looked at"])
def test_a_certificate_the_server_cannot_start_https_with_leaves_plain_http_serving(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, caplog: pytest.LogCaptureFixture, trouble: str
):
    """Whatever goes wrong with the certificate, the hub starts: https is one of its two doors, and plain
    http is the one the hub's own terminal and its health check come in by."""
    held = hub_tls({"POS_SECRET": "the-location-s-own-secret", "POS_KEYS_FILE": "/nowhere/at/all"}, folder=tmp_path)
    assert held is not None
    (tmp_path / "hub.key").write_bytes(b"")  # damaged after it was looked at

    def looked() -> object:
        if trouble == "cannot be looked at":
            raise RuntimeError("something nobody thought of")
        return held

    monkeypatch.setattr(serve_module, "hub_tls", looked)
    servers: list[serve_module._Plain] = []

    class Held(serve_module._Plain):
        def __init__(self, config: object) -> None:
            super().__init__(config)  # type: ignore[arg-type]
            servers.append(self)

    monkeypatch.setattr(serve_module, "_Plain", Held)
    app = FastAPI()
    app.get("/health")(lambda: {"ok": True})
    plain, secure = _free_port(), _free_port()
    answered: list[int] = []

    async def started_and_asked() -> None:
        serving = asyncio.create_task(serve_module.serve(app, host="127.0.0.1", port=plain, tls_port=secure))
        try:
            while not serving.done() and not (servers and servers[0].started):
                await asyncio.sleep(0.02)
            if serving.done():
                await serving  # what stopped the hub
            async with httpx.AsyncClient(base_url=f"http://127.0.0.1:{plain}", timeout=10) as client:
                answered.append((await client.get("/health")).status_code)
            with socket.socket() as probe:
                assert probe.connect_ex(("127.0.0.1", secure)) != 0, "nothing listens for https"
        finally:
            for server in servers:
                server.should_exit = True
            await asyncio.wait_for(serving, 10)

    with caplog.at_level(logging.WARNING, logger="pos.serve"):
        asyncio.run(started_and_asked())
    assert answered == [200]
    assert "plain http only" in caplog.text
    assert not hasattr(app.state, "tls"), "no https is told to the screens"


def test_a_day_the_certificate_cannot_be_looked_at_or_loaded_leaves_the_one_in_force(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, caplog: pytest.LogCaptureFixture
):
    """The running hub looks at its certificate once a day. Whatever that look finds, it looks again the
    next day, and the certificate made meanwhile is loaded into the server as it runs."""
    env = {"POS_SECRET": "the-location-s-own-secret", "POS_KEYS_FILE": "/nowhere/at/all"}
    held = hub_tls(env, folder=tmp_path / "held")
    spoiled = hub_tls(env, folder=tmp_path / "spoiled")
    renewed = hub_tls(env, folder=tmp_path / "renewed")
    assert held is not None and spoiled is not None and renewed is not None
    (tmp_path / "spoiled" / "hub.key").write_bytes(b"")
    context, days = held.context(), iter(["broken", spoiled, None, held, renewed])
    looked: list[object] = []

    def look() -> object:
        found = next(days, renewed)
        looked.append(found)
        if found == "broken":
            raise RuntimeError("something nobody thought of")
        return found

    monkeypatch.setattr(serve_module, "hub_tls", look)

    async def a_week() -> None:
        looking = asyncio.create_task(serve_module._recheck(held, context, every=0.001))
        try:
            while len(looked) < 7 and not looking.done():
                await asyncio.sleep(0.005)
            assert not looking.done(), "it goes on looking, whatever a day brought"
        finally:
            looking.cancel()

    with caplog.at_level(logging.INFO, logger="pos.serve"):
        asyncio.run(a_week())
    said = [record.getMessage() for record in caplog.records]
    assert said == [
        "tls: the hub's certificate could not be made ready; the one in force stays",
        "tls: the new certificate could not be loaded (SSLError)",
        "tls: the new certificate is in force",  # once: the days after find the same one
    ]
