"""The hub's certificate (docs/tls.md): the location's authority made from the hub's secret, the same on
every hub of the location; each hub's own certificate under it, for the names and addresses it is reached
by; made again when it is due, and otherwise kept."""

from __future__ import annotations

import datetime as dt
import socket
import ssl
import threading
from pathlib import Path

import pytest
from cryptography import x509

from pos.tls import (
    LEAF_DAYS,
    clean_names,
    hub_tls,
    location_ca,
    named_in,
    names_from_env,
)

ENV = {"POS_SECRET": "the-location-s-own-secret", "POS_KEYS_FILE": "/nowhere/at/all", "POS_NODE": "pos-hub1"}
OTHER_HUB = {**ENV, "POS_NODE": "pos-hub2", "POS_TLS_NAMES": "172.19.1.180"}
ELSEWHERE = {"POS_SECRET": "another location", "POS_KEYS_FILE": "/nowhere/at/all"}
NOWHERE = {"POS_KEYS_FILE": "/nowhere/at/all"}


def test_every_hub_of_a_location_makes_the_same_authority_and_another_location_another():
    one, two = location_ca(ENV), location_ca(OTHER_HUB)
    assert one is not None and two is not None
    assert one.pem == two.pem and one.fingerprint == two.fingerprint, "byte for byte, with nothing copied"
    other = location_ca(ELSEWHERE)
    assert other is not None and other.fingerprint != one.fingerprint
    constraints = one.certificate.extensions.get_extension_for_class(x509.BasicConstraints).value
    assert constraints.ca and constraints.path_length == 0


def test_a_hub_without_a_secret_has_no_authority_and_serves_plain_http_only(tmp_path: Path):
    assert location_ca(NOWHERE) is None
    assert hub_tls(NOWHERE, folder=tmp_path) is None
    assert not list(tmp_path.iterdir())


def test_the_authority_is_its_own_and_not_the_key_of_the_sign_ins():
    from pos.keys import signing_key

    ca = location_ca(ENV)
    assert ca is not None
    raw = ca.key.private_numbers().private_value.to_bytes(32, "big")
    assert raw != signing_key(ENV) and raw != signing_key(ENV, purpose="screens")


def test_the_names_are_the_hub_s_own_and_what_is_no_name_is_left_out():
    names = names_from_env({**ENV, "POS_TLS_NAMES": "172.19.1.179, POS-HUB1.local., fe80::1, not a name, ,[::1]"})
    assert names[:2] == ["172.19.1.179", "pos-hub1.local"]
    assert {"pos-hub1", "localhost", "127.0.0.1", "::1", "fe80::1"} <= set(names)
    assert "not a name" not in names and len(names) == len(set(names))
    assert clean_names(["a" * 300, "-dash", "ok-1"]) == ["ok-1"]


def test_a_hub_makes_its_certificate_once_and_keeps_it(tmp_path: Path):
    made = hub_tls(ENV, folder=tmp_path)
    assert made is not None
    assert {"pos-hub1", "pos-hub1.local", "localhost", "127.0.0.1"} <= named_in(made.certificate)
    assert made.certificate.issuer == made.ca.certificate.subject
    assert (tmp_path / "hub.key").stat().st_mode & 0o077 == 0, "the hub's key is its user's alone"
    again = hub_tls(ENV, folder=tmp_path)
    assert again is not None and again.certificate == made.certificate
    answer = made.answer()
    assert answer["ca"] == made.ca.pem and answer["port"] == 8443 and "BEGIN CERTIFICATE" in str(answer["ca"])


@pytest.mark.parametrize(
    ("then", "why"),
    [
        ({**ENV, "POS_TLS_NAMES": "172.19.1.200"}, "an address the hub took"),
        (ELSEWHERE, "another location's secret"),
    ],
)
def test_the_certificate_is_made_again_when_the_names_or_the_authority_change(tmp_path: Path, then, why):
    first = hub_tls(ENV, folder=tmp_path)
    second = hub_tls(then, folder=tmp_path)
    assert first is not None and second is not None
    assert second.certificate != first.certificate, why
    assert second.certificate.issuer == second.ca.certificate.subject


def test_the_certificate_is_made_again_in_its_last_month(tmp_path: Path):
    now = dt.datetime.now(dt.UTC)
    first = hub_tls(ENV, folder=tmp_path, now=now)
    assert first is not None
    nearly = hub_tls(ENV, folder=tmp_path, now=now + dt.timedelta(days=LEAF_DAYS - 31))
    assert nearly is not None and nearly.certificate == first.certificate
    late = hub_tls(ENV, folder=tmp_path, now=now + dt.timedelta(days=LEAF_DAYS - 29))
    assert late is not None and late.certificate != first.certificate


def test_a_damaged_certificate_on_file_is_made_again(tmp_path: Path):
    assert hub_tls(ENV, folder=tmp_path) is not None
    (tmp_path / "hub.pem").write_text("not a certificate")
    assert hub_tls(ENV, folder=tmp_path) is not None
    x509.load_pem_x509_certificate((tmp_path / "hub.pem").read_bytes())


def test_a_hub_that_cannot_write_its_certificate_serves_plain_http(tmp_path: Path):
    (tmp_path / "taken").write_text("a file where the folder would be")
    assert hub_tls(ENV, folder=tmp_path / "taken" / "tls") is None


def _serve_once(context: ssl.SSLContext) -> tuple[int, threading.Thread]:
    listener = socket.socket()
    listener.bind(("127.0.0.1", 0))
    listener.listen(1)
    port = listener.getsockname()[1]

    def one() -> None:
        with listener:
            conn, _ = listener.accept()
            try:
                with context.wrap_socket(conn, server_side=True) as tls:
                    tls.sendall(b"hub")
            except (ssl.SSLError, OSError):
                pass

    thread = threading.Thread(target=one, daemon=True)
    thread.start()
    return port, thread


def _client(ca_pem: str) -> ssl.SSLContext:
    context = ssl.create_default_context(cadata=ca_pem)
    return context


def test_a_screen_that_trusts_the_authority_reaches_the_other_hub_by_its_address(tmp_path: Path):
    """Hub 2 made its own certificate; a screen that was handed hub 1's authority takes it."""
    one = hub_tls(ENV, folder=tmp_path / "one")
    two = hub_tls({**OTHER_HUB, "POS_TLS_NAMES": "172.19.1.180,127.0.0.1"}, folder=tmp_path / "two")
    assert one is not None and two is not None
    port, thread = _serve_once(two.context())
    with socket.create_connection(("127.0.0.1", port), timeout=5) as raw:
        with _client(one.ca.pem).wrap_socket(raw, server_hostname="127.0.0.1") as tls:
            assert tls.recv(3) == b"hub"
            assert tls.version() in ("TLSv1.2", "TLSv1.3")
    thread.join(5)


def test_a_screen_turns_away_another_location_s_hub(tmp_path: Path):
    ours = location_ca(ENV)
    theirs = hub_tls(ELSEWHERE, folder=tmp_path)
    assert ours is not None and theirs is not None
    port, thread = _serve_once(theirs.context())
    with socket.create_connection(("127.0.0.1", port), timeout=5) as raw:
        with pytest.raises(ssl.SSLCertVerificationError):
            _client(ours.pem).wrap_socket(raw, server_hostname="127.0.0.1")
    thread.join(5)


def test_a_screen_turns_away_a_certificate_for_another_address(tmp_path: Path):
    tls = hub_tls({**ENV, "POS_TLS_NAMES": "172.19.1.179"}, folder=tmp_path)
    assert tls is not None
    port, thread = _serve_once(tls.context())
    with socket.create_connection(("127.0.0.1", port), timeout=5) as raw:
        with pytest.raises(ssl.SSLCertVerificationError):
            _client(tls.ca.pem).wrap_socket(raw, server_hostname="172.19.1.181")
    thread.join(5)
