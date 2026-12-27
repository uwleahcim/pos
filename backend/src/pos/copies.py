"""The lock on a copy of the hub that leaves the hub (docs/hub-copies.md).

The night's backup is on the hub's own disk, and goes with it when that disk dies. `hubctl copies` sends a copy
of it to another computer of the restaurant, with what a new hub needs beside the database (the file of the hub's
secrets). That is the customer list and every key of the house, so it leaves the hub locked. This is the lock, and
no more: what comes in on one side goes out on the other, a piece at a time, however large it is. What goes into a
copy, where it is sent and how a hub is put back from one is `hubctl`'s.

**The recovery key** opens a copy and nothing else does: four times four letters and digits
(`K7TM-2XPD-9RYF-4WCH`), made here, never picked by a person. None of them can be taken for another when it is
written down by hand: there is no 0, 1, I, L, O or Q, and who reads an S, Z, B, G or U off the paper means the 5,
2, 8, 6 or V that it looks like (`as_written`). It is typed in small letters, or without its dashes, as well.

**The lock is age's** (https://age-encryption.org/v1) with the recovery key as the passphrase, to the letter, so a
copy does not need this program, or any hub, to be opened: `age -d copy.age` on any computer asks for the
passphrase and takes the key as it stands on the paper. A copy that was changed, cut short or put together from two
is refused, and nothing after the place that is wrong is given out.

    python -m pos.copies key                              a new recovery key
    (cat typed) | python -m pos.copies read               a key as somebody typed it, as it was made
    (cat key; cat what) | python -m pos.copies lock       the key is the first line, what is to be locked the rest
    (cat key; cat copy) | python -m pos.copies open       the same the other way
    (cat key; cat copy) | python -m pos.copies check      whether a whole hub is in it; gives nothing of it out

They end with 3 when that is no key, or not the one the copy was locked with; `open` and `check` with 4 when the
copy is damaged or is none.
"""

from __future__ import annotations

import base64
import binascii
import gzip
import hashlib
import hmac
import io
import re
import secrets
import sys
import tarfile
import zlib
from collections.abc import Iterator
from typing import IO, BinaryIO

from cryptography.exceptions import InvalidTag
from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.ciphers.aead import ChaCha20Poly1305
from cryptography.hazmat.primitives.kdf.hkdf import HKDF

LETTERS = "23456789ACDEFHJKMNPRTVWXY"
"""What a recovery key is made of: digits and letters of which none looks like another."""
GROUPS, IN_A_GROUP = 4, 4
ALIKE = str.maketrans({"B": "8", "G": "6", "S": "5", "U": "V", "Z": "2"})
"""What a letter that is in no key was before somebody wrote it down."""

VERSION = b"age-encryption.org/v1"
WORK = 16
"""How long the key is chewed on before it opens anything, as a power of two: a fifth of a second and 64 MB for
one try. (Nobody tries 25 to the 16th.)"""
WORK_MOST = 20
"""The most of it a copy may ask for: one that says more is not ours, and would hold the hub up for minutes."""
PIECE = 64 * 1024
"""How much is locked at a time, each piece with a seal of its own."""
SEAL = 16
_NO_NONCE = bytes(12)
_STANZA = re.compile(rb"-> scrypt ([A-Za-z0-9+/]{22}) ([1-9][0-9]?)")


class WrongKey(Exception):
    """The key is not the one the copy was locked with, or no key at all."""


class Damaged(Exception):
    """This is no copy, or not the whole of one, or it was changed."""


# --- the recovery key -------------------------------------------------------------------------------------------


def new_key() -> str:
    """A recovery key nobody had before: `K7TM-2XPD-9RYF-4WCH`."""
    return "-".join("".join(secrets.choice(LETTERS) for _ in range(IN_A_GROUP)) for _ in range(GROUPS))


def as_written(typed: str) -> str:
    """A key somebody typed off a piece of paper, as it was made: capitals, its dashes where they belong, and
    a letter that is in no key as the one it was taken for. `WrongKey`, in words for whoever typed it, when it
    cannot be one."""
    kept = re.sub(r"[\s.–—-]", "", typed).upper().translate(ALIKE)
    if len(kept) != GROUPS * IN_A_GROUP:
        raise WrongKey(f"A recovery key is {GROUPS * IN_A_GROUP} letters and digits, and that is {len(kept)}.")
    other = sorted({letter for letter in kept if letter not in LETTERS})
    if other:
        raise WrongKey(f"There is no {' and no '.join(other)} in a recovery key.")
    return "-".join(kept[at : at + IN_A_GROUP] for at in range(0, len(kept), IN_A_GROUP))


# --- the lock ---------------------------------------------------------------------------------------------------


def _said(raw: bytes) -> bytes:
    return base64.b64encode(raw).rstrip(b"=")


def _read(said: bytes, size: int) -> bytes:
    """What `_said` made of `size` bytes, and nothing that only comes close to it."""
    try:
        raw = base64.b64decode(said + b"=" * (-len(said) % 4), validate=True)
    except (binascii.Error, ValueError):
        raw = b""
    if len(raw) != size or _said(raw) != said:
        raise Damaged("its first lines are not those of a copy")
    return raw


def _derived(secret: bytes, salt: bytes, what: bytes) -> bytes:
    return HKDF(algorithm=hashes.SHA256(), length=32, salt=salt, info=what).derive(secret)


def _wrapping(key: str, salt: bytes, work: int) -> ChaCha20Poly1305:
    """What the recovery key comes to for the copy with this salt."""
    n = 1 << work
    chewed = hashlib.scrypt(
        key.encode(), salt=VERSION + b"/scrypt" + salt, n=n, r=8, p=1, maxmem=1024 * (n + 16), dklen=32
    )
    return ChaCha20Poly1305(chewed)


def _seal_of(file_key: bytes, head: bytes) -> bytes:
    return hmac.digest(_derived(file_key, b"", b"header"), head, "sha256")


def _nonce(at: int, last: bool) -> bytes:
    return at.to_bytes(11, "big") + (b"\x01" if last else b"\x00")


def _pieces(source: BinaryIO, size: int) -> Iterator[tuple[int, bytes, bool]]:
    """What comes in, in pieces of `size`: which one, the piece, and whether it is the last. Nothing at all is
    one empty piece."""
    at, piece = 0, source.read(size)
    while True:
        after = source.read(size) if len(piece) == size else b""
        yield at, piece, not after
        if not after:
            return
        at, piece = at + 1, after


def lock(key: str, source: BinaryIO, target: BinaryIO) -> None:
    """Writes what `source` holds to `target`, locked with the recovery key (as `new_key` made it)."""
    file_key, salt, nonce = secrets.token_bytes(16), secrets.token_bytes(16), secrets.token_bytes(16)
    wrapped = _wrapping(key, salt, WORK).encrypt(_NO_NONCE, file_key, None)
    head = b"%s\n-> scrypt %s %d\n%s\n---" % (VERSION, _said(salt), WORK, _said(wrapped))
    target.write(b"%s %s\n%s" % (head, _said(_seal_of(file_key, head)), nonce))
    sealed = ChaCha20Poly1305(_derived(file_key, nonce, b"payload"))
    for at, piece, last in _pieces(source, PIECE):
        target.write(sealed.encrypt(_nonce(at, last), piece, None))


def opened(key: str, source: BinaryIO) -> Iterator[bytes]:
    """What a copy holds, a piece at a time. `WrongKey` when it was locked with another key, before there is any;
    `Damaged` as soon as a piece of it is not as it was locked, so what was given out until then is as it was
    and is not all of it."""
    first, stanza, body, seal = (source.readline(200) for _ in range(4))
    if first != VERSION + b"\n":
        raise Damaged("this is no copy of a hub")
    said = _STANZA.fullmatch(stanza.removesuffix(b"\n"))
    if said is None or not seal.startswith(b"--- ") or not seal.endswith(b"\n"):
        raise Damaged("its first lines are not those of a copy")
    work = int(said[2])
    if work > WORK_MOST:
        raise Damaged("its first lines ask for more work than any copy does")
    wrapped = _read(body.removesuffix(b"\n"), 16 + SEAL)
    try:
        file_key = _wrapping(key, _read(said[1], 16), work).decrypt(_NO_NONCE, wrapped, None)
    except InvalidTag:
        raise WrongKey("That is not the recovery key this copy was locked with.") from None
    head = first + stanza + body + b"---"
    if not hmac.compare_digest(_read(seal[4:-1], 32), _seal_of(file_key, head)):
        raise Damaged("its first lines were changed")
    nonce = source.read(16)
    if len(nonce) != 16:
        raise Damaged("it is cut short")
    sealed = ChaCha20Poly1305(_derived(file_key, nonce, b"payload"))
    for at, piece, last in _pieces(source, PIECE + SEAL):
        try:
            plain = sealed.decrypt(_nonce(at, last), piece, None)
        except InvalidTag:
            raise Damaged("it is cut short or was changed") from None
        if last and at and not plain:
            raise Damaged("it does not end as a copy ends")
        yield plain


def unlock(key: str, source: BinaryIO, target: BinaryIO) -> None:
    """Writes what a copy holds to `target`, as far as it is whole (`opened`)."""
    for plain in opened(key, source):
        target.write(plain)


# --- whether one is worth sending -------------------------------------------------------------------------------

PARTS = ("database", "about", "env", "keys.tar", "folders.tar")
"""What is in a copy, as `hubctl` puts it there (infra/hub/copies/copies.sh)."""
_DATABASE = re.compile(r"pos-[0-9]{8}-[0-9]{6}\.sql\.gz")
_ITS_END = b"\n-- PostgreSQL database dump complete\n"


class _Read(io.RawIOBase):
    """A copy's pieces, for one that reads a file: it asks for `PIECE` bytes, and takes what it gets."""

    def __init__(self, pieces: Iterator[bytes]) -> None:
        self._pieces = pieces

    def read(self, size: int = PIECE, /) -> bytes:
        return next(self._pieces, b"")


def _dump_is_whole(packed: IO[bytes]) -> None:
    end = b""
    try:
        with gzip.GzipFile(fileobj=packed) as dump:
            while some := dump.read(1 << 20):
                end = (end + some)[-1000:]
    except (EOFError, gzip.BadGzipFile, zlib.error):
        raise Damaged("the database in it does not unpack whole") from None
    if _ITS_END not in end:
        raise Damaged("the database in it does not end as a dump ends")


def check(key: str, source: BinaryIO) -> None:
    """Opens a copy and gives nothing of it out: `Damaged` unless everything a new hub needs is in it, and its
    database unpacks and is whole."""
    pieces = opened(key, source)
    there = set()
    try:
        with tarfile.open(fileobj=_Read(pieces), mode="r|", bufsize=PIECE) as tar:
            for part in tar:
                held = tar.extractfile(part)
                if held is not None and _DATABASE.fullmatch(part.name):
                    _dump_is_whole(held)
                    there.add("database")
                there.add(part.name)
    except tarfile.TarError:
        raise Damaged("what is in it is no copy of a hub") from None
    missing = [part for part in PARTS if part not in there]
    if missing:
        raise Damaged(f"there is no {' and no '.join(missing)} in it")
    for _ in pieces:  # (a tar says itself where it ends, and what is behind that has its seals too)
        pass


def main(argv: list[str] | None = None) -> int:
    asked = sys.argv[1:] if argv is None else argv
    if asked == ["key"]:
        print(new_key())
        return 0
    if asked not in (["read"], ["lock"], ["open"], ["check"]):
        print("usage: python -m pos.copies key | read | lock | open | check", file=sys.stderr)
        return 2
    source, target = sys.stdin.buffer, sys.stdout.buffer
    try:
        key = as_written(source.readline(200).decode("utf-8", "replace"))
        if asked == ["read"]:
            print(key)
        elif asked == ["check"]:
            check(key, source)
        else:
            (lock if asked == ["lock"] else unlock)(key, source, target)
            target.flush()
    except WrongKey as err:
        print(err, file=sys.stderr)
        return 3
    except Damaged as err:
        print(f"This copy cannot be used: {err}.", file=sys.stderr)
        return 4
    return 0


if __name__ == "__main__":
    sys.exit(main())
