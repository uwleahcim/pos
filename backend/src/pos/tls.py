"""The hub's certificate: how a screen's calls on the restaurant's network are encrypted (docs/tls.md).

The hub answered plain http on the restaurant's network, and every call carried who was signed in and the
screen's key. Now it also answers https, on a port of its own (`PORT`), with a certificate that a screen
trusts because the screen was handed the location's own authority (`LocationCA`), not because any company
vouched for it: a hub has no name on the internet, and its address is a number in a building.

**The location's authority is made from the hub's secret.** Its key is derived from `POS_SECRET` (or the
hub's own file where it has none: `pos.keys.signing_key`, purpose `tls`), the way the keys that sign
sign-ins and screens' keys are, and its certificate is signed deterministically, with fixed dates. So every
hub of a location makes the very same authority, byte for byte, with nothing copied between them: a screen
that trusts the authority of hub 1 trusts hub 2 as it takes over. A hub with neither secret (a laptop) has
no authority and answers plain http only.

**Each hub makes its own certificate** under that authority, with a key of its own that never leaves it
(`/keys/tls/`, the volume the hub's own secret is in, in no backup), for the names and addresses it is
reached by: the ones `hubctl` writes into the hub's file (`POS_TLS_NAMES`: the hub's name, `<name>.local`,
its addresses), and `localhost`. It is made again when those change, when it has less than a month left, when
the authority changed, and when a server cannot open what is on file (a key that is empty, cut short or
another certificate's: what a power cut leaves as the two files are written). Each file is written whole
(`pos.files.write_whole`), the key first.

A screen takes the authority from its hub once (`GET /screens/tls`, `pos.api.screens`), and from then on
reaches every address of the restaurant's network over https, trusting that authority and no other.
"""

from __future__ import annotations

import datetime as dt
import hashlib
import ipaddress
import logging
import os
import re
import ssl
from collections.abc import Iterable, Mapping
from dataclasses import dataclass
from pathlib import Path

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.x509.oid import ExtendedKeyUsageOID, NameOID

from .files import write_whole
from .keys import signing_key

log = logging.getLogger(__name__)

PORT = 8443
"""The port the hub answers https on, beside plain http on 8000."""
TLS_DIR = "/keys/tls"
"""Where a hub keeps its own certificate and its key (`POS_TLS_DIR` names another place): the `pos-keys`
volume, which no backup holds."""
LEAF_DAYS = 397
"""How long a hub's certificate runs."""
RENEW_DAYS = 30
"""A certificate with fewer days left than this is made again."""
CA_FROM = dt.datetime(2026, 1, 1, tzinfo=dt.UTC)
CA_UNTIL = dt.datetime(2046, 1, 1, tzinfo=dt.UTC)
"""The authority's days: fixed, so every hub of a location makes the same certificate."""
_NAME = re.compile(r"^[A-Za-z0-9]([A-Za-z0-9-]{0,62})(\.[A-Za-z0-9]([A-Za-z0-9-]{0,62}))*$")
ALWAYS = ("localhost", "127.0.0.1", "::1")
"""What every hub's certificate names: the hub itself, as its own terminal reaches it."""


@dataclass(frozen=True)
class LocationCA:
    """The location's authority: its key, made from the hub's secret, and its certificate."""

    key: ec.EllipticCurvePrivateKey
    certificate: x509.Certificate

    @property
    def pem(self) -> str:
        return self.certificate.public_bytes(serialization.Encoding.PEM).decode()

    @property
    def fingerprint(self) -> str:
        """The SHA-256 of the authority's certificate, as `openssl x509 -fingerprint -sha256` shows it."""
        return fingerprint_of(self.certificate)


def fingerprint_of(certificate: x509.Certificate) -> str:
    digest = hashlib.sha256(certificate.public_bytes(serialization.Encoding.DER)).hexdigest().upper()
    return ":".join(digest[i : i + 2] for i in range(0, len(digest), 2))


def _key_from(material: bytes) -> ec.EllipticCurvePrivateKey:
    """A P-256 key from 32 bytes: the same bytes, the same key."""
    order = 0xFFFFFFFF00000000FFFFFFFFFFFFFFFFBCE6FAADA7179E84F3B9CAC2FC632551
    return ec.derive_private_key(int.from_bytes(material, "big") % (order - 1) + 1, ec.SECP256R1())


def location_ca(environ: Mapping[str, str] | None = None) -> LocationCA | None:
    """The location's authority, made from the hub's secret; None for a hub without one (a laptop)."""
    material = signing_key(environ, purpose="tls")
    if material is None:
        return None
    return ca_from(material)


def ca_from(material: bytes) -> LocationCA:
    key = _key_from(material)
    public = key.public_key()
    ski = x509.SubjectKeyIdentifier.from_public_key(public)
    short = ski.digest.hex()[:8]
    name = x509.Name(
        [
            x509.NameAttribute(NameOID.ORGANIZATION_NAME, "POS location"),
            x509.NameAttribute(NameOID.COMMON_NAME, f"POS location authority {short}"),
        ]
    )
    certificate = (
        x509.CertificateBuilder()
        .subject_name(name)
        .issuer_name(name)
        .public_key(public)
        .serial_number(int.from_bytes(ski.digest[:16], "big") >> 1 or 1)
        .not_valid_before(CA_FROM)
        .not_valid_after(CA_UNTIL)
        .add_extension(x509.BasicConstraints(ca=True, path_length=0), critical=True)
        .add_extension(
            x509.KeyUsage(
                digital_signature=False,
                content_commitment=False,
                key_encipherment=False,
                data_encipherment=False,
                key_agreement=False,
                key_cert_sign=True,
                crl_sign=True,
                encipher_only=False,
                decipher_only=False,
            ),
            critical=True,
        )
        .add_extension(ski, critical=False)
        .sign(key, hashes.SHA256(), ecdsa_deterministic=True)
    )
    return LocationCA(key, certificate)


def names_from_env(environ: Mapping[str, str] | None = None) -> list[str]:
    """What the hub's certificate names: `POS_TLS_NAMES` (comma-separated names and addresses, written by
    `hubctl`), `POS_NODE` and `<POS_NODE>.local`, and `ALWAYS`. Whatever is neither a name nor an address is
    left out and said in the log."""
    env = os.environ if environ is None else environ
    said = [part.strip() for part in (env.get("POS_TLS_NAMES") or "").split(",")]
    node = (env.get("POS_NODE") or "").strip()
    if node:
        said += [node, f"{node}.local"]
    return clean_names([*said, *ALWAYS])


def clean_names(said: Iterable[str]) -> list[str]:
    names: list[str] = []
    for raw in said:
        name = raw.strip().strip("[]").rstrip(".").lower()
        if not name:
            continue
        try:
            name = str(ipaddress.ip_address(name))
        except ValueError:
            if not _NAME.fullmatch(name) or len(name) > 253:
                log.warning("tls: %r is neither a name nor an address; the certificate does not name it", raw[:80])
                continue
        if name not in names:
            names.append(name)
    return names


def _alt_names(names: Iterable[str]) -> list[x509.GeneralName]:
    alt: list[x509.GeneralName] = []
    for name in names:
        try:
            alt.append(x509.IPAddress(ipaddress.ip_address(name)))
        except ValueError:
            alt.append(x509.DNSName(name))
    return alt


def named_in(certificate: x509.Certificate) -> set[str]:
    try:
        alt = certificate.extensions.get_extension_for_class(x509.SubjectAlternativeName).value
    except x509.ExtensionNotFound:
        return set()
    return {str(ip) for ip in alt.get_values_for_type(x509.IPAddress)} | {
        name.lower() for name in alt.get_values_for_type(x509.DNSName)
    }


def hub_certificate(
    ca: LocationCA,
    names: list[str],
    *,
    key: ec.EllipticCurvePrivateKey | None = None,
    now: dt.datetime | None = None,
    days: int = LEAF_DAYS,
) -> tuple[ec.EllipticCurvePrivateKey, x509.Certificate]:
    """A certificate for this hub under the location's authority, for `names`, with a key of its own."""
    key = key or ec.generate_private_key(ec.SECP256R1())
    now = now or dt.datetime.now(dt.UTC)
    first = next((n for n in names if n not in ALWAYS), names[0] if names else "pos-hub")
    certificate = (
        x509.CertificateBuilder()
        .subject_name(x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, first[:64])]))
        .issuer_name(ca.certificate.subject)
        .public_key(key.public_key())
        .serial_number(x509.random_serial_number())
        .not_valid_before(now - dt.timedelta(hours=1))
        .not_valid_after(now + dt.timedelta(days=days))
        .add_extension(x509.BasicConstraints(ca=False, path_length=None), critical=True)
        .add_extension(
            x509.KeyUsage(
                digital_signature=True,
                content_commitment=False,
                key_encipherment=False,
                data_encipherment=False,
                key_agreement=False,
                key_cert_sign=False,
                crl_sign=False,
                encipher_only=False,
                decipher_only=False,
            ),
            critical=True,
        )
        .add_extension(x509.ExtendedKeyUsage([ExtendedKeyUsageOID.SERVER_AUTH]), critical=False)
        .add_extension(x509.SubjectAlternativeName(_alt_names(names)), critical=False)
        .add_extension(x509.SubjectKeyIdentifier.from_public_key(key.public_key()), critical=False)
        .add_extension(
            x509.AuthorityKeyIdentifier.from_issuer_public_key(ca.certificate.public_key()),  # type: ignore[arg-type]
            critical=False,
        )
        .sign(ca.key, hashes.SHA256())
    )
    return key, certificate


@dataclass(frozen=True)
class HubTls:
    """What the hub serves https with: the authority, its own certificate, and where the files are."""

    ca: LocationCA
    certificate: x509.Certificate
    cert_file: Path
    key_file: Path

    def context(self) -> ssl.SSLContext:
        """A server's context with this certificate: TLS 1.2 and up."""
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.minimum_version = ssl.TLSVersion.TLSv1_2
        context.load_cert_chain(self.cert_file, self.key_file)
        return context

    def answer(self, port: int = PORT) -> dict[str, object]:
        """What a screen is told (`GET /screens/tls`): the authority to trust, its fingerprint, the port."""
        return {
            "ca": self.ca.pem,
            "fingerprint": self.ca.fingerprint,
            "port": port,
            "names": sorted(named_in(self.certificate)),
            "expires": int(self.certificate.not_valid_after_utc.timestamp()),
        }


def _due(certificate: x509.Certificate, ca: LocationCA, names: list[str], now: dt.datetime) -> str | None:
    """Why the certificate on file is to be made again, or None when it serves."""
    if certificate.issuer != ca.certificate.subject:
        return "another authority made it"
    try:
        ca.certificate.public_key().verify(  # type: ignore[union-attr,call-arg]
            certificate.signature,
            certificate.tbs_certificate_bytes,
            ec.ECDSA(hashes.SHA256()),  # type: ignore[arg-type]
        )
    except Exception:
        return "another authority signed it"
    if certificate.not_valid_after_utc - now < dt.timedelta(days=RENEW_DAYS):
        return "it runs out within a month"
    if named_in(certificate) != set(names):
        return "the hub's names or addresses changed"
    return None


def _shut(on_file: HubTls) -> str | None:
    """Why a server cannot start https with what is on file, or None when it can. Opened here the very way
    the server opens it (`HubTls.context`): that the key is there, is whole and is this certificate's own,
    and that the certificate's file is whole to its end. A hub that only looked whether the key's file was
    there found out when it built its server, and stopped at every start from then on."""
    try:
        on_file.context()
    except (OSError, ValueError):  # `ssl.SSLError` is an OSError
        return "it does not open with the key on file"
    return None


def hub_tls(
    environ: Mapping[str, str] | None = None, *, folder: str | Path | None = None, now: dt.datetime | None = None
) -> HubTls | None:
    """The hub's certificate as it stands on file, made (again) where it is due; None on a hub without a
    secret, or where nothing can be written (then the hub answers plain http only, and says so)."""
    env = os.environ if environ is None else environ
    ca = location_ca(env)
    if ca is None:
        log.warning("tls: this hub has no secret to make the location's authority from; plain http only")
        return None
    where = Path(folder or (env.get("POS_TLS_DIR") or "").strip() or TLS_DIR)
    cert_file, key_file = where / "hub.pem", where / "hub.key"
    names = names_from_env(env)
    now = now or dt.datetime.now(dt.UTC)
    why: str | None = "there is none yet"
    try:
        current = x509.load_pem_x509_certificate(cert_file.read_bytes())
        why = _due(current, ca, names, now) or _shut(HubTls(ca, current, cert_file, key_file))
    except (OSError, ValueError):
        current = None
    if why is None and current is not None:
        return HubTls(ca, current, cert_file, key_file)
    try:
        key, certificate = hub_certificate(ca, names, now=now)
        where.mkdir(mode=0o700, parents=True, exist_ok=True)
        # Each whole, and the hub's user's alone (`write_whole`). The key first: a hub that loses its power
        # between the two has the new key beside the old certificate, which `_shut` finds at the next start.
        write_whole(
            key_file,
            key.private_bytes(
                serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()
            ),
        )
        chain = certificate.public_bytes(serialization.Encoding.PEM) + ca.certificate.public_bytes(
            serialization.Encoding.PEM
        )
        write_whole(cert_file, chain)
    except OSError as err:
        log.warning("tls: the hub's certificate cannot be written in %s (%s); plain http only", where, err)
        return None
    log.info("tls: made the hub's certificate (%s), for %s", why, ", ".join(names))
    return HubTls(ca, certificate, cert_file, key_file)
