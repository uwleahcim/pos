"""A small file of the hub's, written whole.

The hub keeps a few things in files beside its database: the token of the way in from the internet and what
the tunnel says of itself (`pos.online.wayin`, `pos.online.tunnel`), and a copy of each photo of the staff
(`pos.identity.photos`). Each is read by another process, or after a power cut, so each is written the one
way here. It stands with what everything is built on (docs/module-map.md): whoever keeps a file may know of
it, and it knows of nobody.
"""

from __future__ import annotations

import os
import tempfile
from pathlib import Path


def write_whole(path: Path, text: str | bytes) -> None:
    """Writes a small file so that whoever reads it finds the old one or the new one, never a part: beside
    it first, the hub's own user's alone, then in its place. Text, or bytes as they are (a picture).

    Beside it under a name nobody else has: two who wrote the same file at one time shared the one name,
    and one of them moved the other's half away. And on the disk before it takes the file's place: a hub
    that loses its power in that moment starts with the old file or the new one, not an empty one. A
    writing that fails leaves nothing beside the file."""
    fd, beside = tempfile.mkstemp(dir=path.parent, prefix=f".{path.name}.", suffix=".new")  # 0600
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(text.encode("utf-8") if isinstance(text, str) else text)
            f.flush()
            os.fsync(f.fileno())
        os.replace(beside, path)
    except BaseException:
        try:
            os.unlink(beside)
        except OSError:
            pass
        raise
    try:  # and the folder's own note of the new file, where the disk takes such an asking
        folder = os.open(path.parent, os.O_RDONLY)
    except OSError:
        return
    try:
        os.fsync(folder)
    except OSError:
        pass
    finally:
        os.close(folder)
