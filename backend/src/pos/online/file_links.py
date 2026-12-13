"""A link to a file the staff sent in a text (docs/text-inbox.md, "A file as a link").

No phone company carries a spreadsheet in a text, and none carries much of anything that is not a picture.
So a file a text cannot carry stays on the hub, and the text carries a link to it:

    https://<the hub's name>/f/<token>/<the file's name>

The customer taps it and their phone fetches the file, through the same push door Twilio's calls come
through (`pos.online.door`). This module is what the door and the API share of it, and it is small on
purpose: the door runs nothing else of the POS.

**The token** is all that counts in the address; the name after it is there for the person who reads the
link, and nothing looks at it. A token is 21 bytes written as 28 letters:

- until when the link is good, in seconds (4 bytes): thirty days from when the text was written, which is
  as long as the hub keeps the file;
- 9 bytes of chance, new for every file;
- a mark (8 bytes): an HMAC over the other 13 with the links' key.

**The door checks the mark and the day before it asks the API anything**, so a made-up address, or one
that has run out, never reaches the API: it is answered "not found" at the door like every path there is
nothing behind. The API checks both again and then looks the token up: only a token the hub itself wrote
down beside a file finds one. So the mark is not what keeps a file: somebody with the links' key could
make tokens that pass the door, and would find nothing behind any of them.

**The links' key** is made from the hub's second secret for Twilio (`seal`, `pos.online.twilio_way`) and
is good for nothing else: it is not that secret and does not lead back to it. The API hands it to the door
in the same small file as the SHA-256 of the hub's word for Twilio.

**What a link gives** is one file somebody at the restaurant chose to send to a customer. Whoever has the
link has the file, as with any link: the customer, and whoever they pass it on to, until it runs out.
"""

from __future__ import annotations

import base64
import hashlib
import hmac
import re
import secrets

TOKEN = r"[A-Za-z0-9_-]{28}"
NAME = r"[A-Za-z0-9._-]{1,64}"
PATH = re.compile(rf"^/f/({TOKEN})/({NAME})$")
"""The path of a link to a file: its token, and the file's name for whoever reads the link."""
KEY = re.compile(r"^[A-Za-z0-9_-]{43}$")
"""The links' key as it is handed to the door."""
FILE_MOST = 6_000_000
"""The most of a file that is handed out by a link, in bytes: a text's files weigh four and a half million
together (`pos.texts.SEND_BYTES`)."""

_FOR = b"pos: links to the files in texts"


def link_key(seal: str) -> str:
    """The key the marks on links are made with, from the hub's second secret for Twilio."""
    made = hmac.new(seal.encode("utf-8"), _FOR, hashlib.sha256).digest()
    return base64.urlsafe_b64encode(made).rstrip(b"=").decode()


def _mark(key: str, said: bytes) -> bytes:
    return hmac.new(key.encode("utf-8"), said, hashlib.sha256).digest()[:8]


def make_token(key: str, until: int, chance: bytes | None = None) -> str:
    """A token for one file, good until `until` (seconds). `chance` is for the tests."""
    chance = (chance or secrets.token_bytes(9))[:9].ljust(9, b"\x00")
    said = max(0, min(int(until), 0xFFFFFFFF)).to_bytes(4, "big") + chance
    return base64.urlsafe_b64encode(said + _mark(key, said)).decode()


def good_until(key: str, token: str) -> int | None:
    """Until when a token is good (seconds), where its mark is one this key made. None for any other."""
    if not re.fullmatch(TOKEN, token):
        return None
    try:
        raw = base64.urlsafe_b64decode(token)
    except ValueError:
        return None
    if len(raw) != 21 or not hmac.compare_digest(_mark(key, raw[:13]), raw[13:]):
        return None
    return int.from_bytes(raw[:4], "big")


def good(key: str, token: str, now: float) -> bool:
    """Whether a token is one this key made and has not run out."""
    until = good_until(key, token)
    return until is not None and until >= now


def path_of(token: str, name: str) -> str:
    """The path of the link to a file: `name` is the file's, made of letters a link may hold."""
    return f"/f/{token}/{name}"


__all__ = [
    "FILE_MOST",
    "KEY",
    "NAME",
    "PATH",
    "TOKEN",
    "good",
    "good_until",
    "link_key",
    "make_token",
    "path_of",
]
