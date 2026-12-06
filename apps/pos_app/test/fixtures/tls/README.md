# TLS fixtures (test only)

`test/hub_tls_test.dart` makes a real https connection with these: `ca.pem` is a location's authority,
`other_ca.pem` another location's, and `hub.pem` / `hub.key` a hub's certificate for `127.0.0.1` alone under the
first, good for a hundred years. They were made by the hub's own code (`backend/src/pos/tls.py`: `ca_from`,
`hub_certificate`) from two fixed test secrets. The key is a test key and opens nothing anywhere else.

To make them again, from `backend/` with its venv:

```python
import datetime as dt
from pathlib import Path
from cryptography.hazmat.primitives import serialization
from pos.tls import ca_from, hub_certificate

out = Path("../apps/pos_app/test/fixtures/tls")
ca = ca_from(b"fixture location secret, for tests only".ljust(32, b"."))
other = ca_from(b"another location, for tests only".ljust(32, b"."))
key, cert = hub_certificate(ca, ["127.0.0.1"], now=dt.datetime(2026, 1, 1, tzinfo=dt.UTC), days=36500)
pem = serialization.Encoding.PEM
(out / "ca.pem").write_bytes(ca.certificate.public_bytes(pem))
(out / "other_ca.pem").write_bytes(other.certificate.public_bytes(pem))
(out / "hub.pem").write_bytes(cert.public_bytes(pem) + ca.certificate.public_bytes(pem))
(out / "hub.key").write_bytes(key.private_bytes(pem, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()))
```
