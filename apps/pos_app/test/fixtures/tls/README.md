# TLS fixtures (test only)

`test/hub_tls_test.dart` makes a real https connection with these: `ca.pem` is a location's authority,
`other_ca.pem` another location's, and `hub.pem` / `hub.key` a hub's certificate for `127.0.0.1` alone under the
first, good for a hundred years. They were made by the hub's own code (`backend/src/pos/tls.py`: `ca_from`,
`hub_certificate`) from two fixed test secrets. The key is a test key and opens nothing anywhere else.

`test/device_date_test.dart` uses two more under the same authority and with the same key: `hub_past.pem`,
which ran out in 2021, and `hub_ahead.pem`, which is good from 2099. To a screen they are what a hub's good
certificate is to a device whose own date is wrong: expired, or not yet valid.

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
for name, year in (("hub_past", 2020), ("hub_ahead", 2099)):
    _, dated = hub_certificate(ca, ["127.0.0.1"], key=key, now=dt.datetime(year, 1, 1, tzinfo=dt.UTC), days=397)
    (out / f"{name}.pem").write_bytes(dated.public_bytes(pem) + ca.certificate.public_bytes(pem))
```
