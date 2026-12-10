"""Event photos: the small picture a terminal takes of its operator when a major action is committed.

Stored apart from menu media and apart from the order log. A test and a laptop keep them in memory with a
cap (`PhotoStore`). A hub keeps what is known of each photo in PostgreSQL and the picture itself as a file
in its photos folder (`PgPhotoStore`), so a check's history still shows who was at the screen after the hub
started again, and for as long as the design says a photo is kept (`KEEP_DAYS`).
"""

from __future__ import annotations

import hashlib
import logging
import math
import os
import re
import threading
import time
from collections import OrderedDict
from collections.abc import Callable, Sequence
from dataclasses import dataclass
from pathlib import Path
from typing import Any

from .. import db, migrations
from ..files import write_whole
from ..sync.pgstore import ReadOnlyError
from ..words import keepable

log = logging.getLogger(__name__)

MAX_BYTES = 200_000  # a 320 px JPEG is 20 to 30 KB; refuse anything that is clearly not that
KEEP = 2_000  # in memory: the newest two thousand, then the oldest go

KEEP_DAYS = 30
"""On a hub's disk: how many days a photo is kept (docs/architecture.html, "Event photos": thirty days unless
the location says otherwise, ninety at the most). `POS_PHOTOS_DAYS` says otherwise."""
MOST_DAYS = 90
KEEP_ON_DISK = 100_000
"""And no more photos than this, the oldest going first, whatever their age: a bound on the folder (some
3 GB of 30 KB pictures; a busy day at twenty screens makes a few thousand). `POS_PHOTOS_KEEP` sets another."""
MOST_KEPT = 10_000_000
"""No hub is told to keep more than this many (`POS_PHOTOS_KEEP`): more than any disk a hub has holds of them
(300 GB), and a number PostgreSQL counts with. "All of them" (`inf`) is this many."""
PRUNE_EVERY = 60.0
"""A hub looks for photos that have had their days once a minute at the most, as photos arrive."""
SWEEP_EVERY = 24 * 3600.0
SPARED_SECONDS = 3600.0
"""Once a day the folder is gone through for files no row names (`sweep`). A picture among them is left
until it has had its days, like one with a row; what is no picture (half a file that a writing which was cut
off left beside a name) is left while it is younger than this: it may be being written this moment."""
TIDY_END = 3.0
"""How long a hub that is stopping waits for a look for what is too old that is under way (`close`): the look
ends at the next of the folder's 256 folders once it is told, so this is never used up where the disk answers."""


@dataclass(frozen=True)
class EventPhoto:
    photo_id: str
    device: str
    op_id: str | None  # the order operation it belongs to, when there is one
    event: str  # create_order | fire | close | void_line | sign_in | ...
    staff_id: str | None
    taken_at: float
    jpeg: bytes
    size: int = 0
    """How big the picture is, where it is not carried along: a hub's list of photos names them without
    reading each one off the disk (`PgPhotoStore.recent`, `for_op`), and `jpeg` is empty there."""

    @property
    def bytes(self) -> int:
        return self.size or len(self.jpeg)


class PhotoStore:
    def __init__(self, *, keep: int = KEEP) -> None:
        self._photos: OrderedDict[str, EventPhoto] = OrderedDict()
        self._by_op: dict[str, str] = {}  # the operation a photo belongs to -> the photo's id
        self._keep = keep

    def put(self, photo: EventPhoto) -> EventPhoto:
        if len(photo.jpeg) > MAX_BYTES:
            raise ValueError("photo too large")
        if photo.photo_id in self._photos:
            return self._photos[photo.photo_id]  # the same photo sent twice is one photo
        self._photos[photo.photo_id] = photo
        if photo.op_id:
            self._by_op.setdefault(photo.op_id, photo.photo_id)
        while len(self._photos) > self._keep:
            _, gone = self._photos.popitem(last=False)
            if gone.op_id and self._by_op.get(gone.op_id) == gone.photo_id:
                del self._by_op[gone.op_id]
        return photo

    def get(self, photo_id: str) -> EventPhoto | None:
        return self._photos.get(photo_id)

    def for_op(self, op_id: str) -> EventPhoto | None:
        """The photo taken with this order operation, while the store still has it: what a check's history
        shows beside the step."""
        photo_id = self._by_op.get(op_id)
        return self._photos.get(photo_id) if photo_id is not None else None

    def recent(self, limit: int = 50) -> list[EventPhoto]:
        return list(self._photos.values())[-limit:][::-1]

    def __len__(self) -> int:
        return len(self._photos)

    def close(self) -> None:
        """Nothing is held open in memory; the hub's store has a hold on the database to give up."""


_FILE = re.compile(r"[0-9a-f]{2}/[0-9a-f]{32}\.jpg")
_PART = re.compile(r"[0-9a-f]{2}")
_COLUMNS = "photo_id, device, op_id, event, staff_id, taken_at, size, file"


def _own_folder(entry: os.DirEntry[str]) -> bool:
    """Whether what is listed is a folder itself, and no link to one."""
    try:
        return entry.is_dir(follow_symlinks=False)
    except OSError:
        return False


def file_of(photo_id: str) -> str:
    """Where a photo's picture lies in the photos folder: a name made of the id's digest, in one of 256
    folders by its first two letters. Nothing of the id itself is in the name, so an id that a screen sends
    (`../../etc/passwd`, a name with a slash or a NUL in it) names a file in the folder like any other."""
    name = hashlib.sha256(photo_id.encode("utf-8", "surrogatepass")).hexdigest()[:32]
    return f"{name[:2]}/{name}.jpg"


def _text(value: str | None) -> str | None:
    """What a screen sent as PostgreSQL can keep it: no NUL, no half of a surrogate pair. A body comes
    without them (`pos.api.bodies`); an id in a path does not."""
    return None if value is None else keepable(value)


class PgPhotoStore(PhotoStore):
    """The same calls for a hub: what is known of a photo is a row in PostgreSQL (`event_photo`), the
    picture a file in `folder` (`/opt/pos/photos` on a hub, `POS_PHOTOS_DIR`).

    **The folder** is the API's own user's and nobody else's (0700, as are the folders in it; each picture
    0600): they are pictures of the staff. A picture is written beside its name and takes the name once it
    is whole and on the disk (`write_whole`), so a file that carries a photo's name is the whole picture.
    Its name is made from the id's digest (`file_of`), never from the id, and a name read back from the
    database is used only if it has that shape.

    **A photo is its row.** The row is written in one transaction with the file: no row without its
    picture on this hub's disk, and a picture whose row never came to be (the hub lost its power in
    between) is a file nobody names, taken away by `sweep`. The same photo sent twice is one photo.

    **How long.** `days` (thirty unless said, ninety at the most) and `keep` photos at the most, the oldest
    first: `prune` takes the rows and then their files, once a minute at the most as photos arrive.

    **Beside the arrival.** A photo that arrives is kept and answered. Looking for what is too old, and once
    a day going through the whole folder, is begun by an arrival and done on a thread of its own
    (`_tidy_soon`), one at a time: a screen waits two seconds for its answer, and a full folder takes
    longer to go through. `close` tells a look that is under way to end and waits for it a moment, so it
    does not run into a database the hub has let go of.

    **Two hubs.** The rows reach the standby with everything else in the database; the pictures are files
    on the disk of the hub that took them, and stay there. A hub that takes over lists every photo and has
    the pictures it took itself: `get` gives None for one whose picture is on the other hub's disk, as for
    a photo that is gone. A standby keeps nothing new: `put` raises `ReadOnlyError` (the API answers 503
    `read_only`, the screen sends the photo to the hub in charge), and it prunes nothing: its primary does."""

    def __init__(
        self,
        dsn: str,
        folder: str | os.PathLike[str],
        *,
        keep: int = KEEP_ON_DISK,
        days: float = KEEP_DAYS,
        clock: Callable[[], float] = time.time,
        ticks: Callable[[], float] = time.monotonic,
    ) -> None:
        super().__init__(keep=max(1, min(int(keep), MOST_KEPT)))

        self._folder = Path(folder)
        self._days = min(float(MOST_DAYS), max(0.0, days))
        self._clock = clock  # the wall clock: when a photo was kept, written down and read after a restart
        self._ticks = ticks  # how long since this program last pruned
        self._pruned: float | None = None
        self._swept: float | None = None
        # Who looks for what is too old, when it was last looked for, and the pictures that are being kept
        # this moment: read and changed under `_tidying`, which is never held while the database is asked
        # anything, nor over more of the disk than the removal of one file.
        self._tidying = threading.Lock()
        self._tidier: threading.Thread | None = None
        self._arriving: dict[str, int] = {}  # file -> how many arrivals are writing it right now
        self._closing = threading.Event()
        self._pool = db.pool(dsn)
        self._prepare()

    def close(self) -> None:
        """Lets go of the database, after the look for what is too old that is under way, if one is: it is
        told to end, and waited for `TIDY_END` seconds at the most. No look is begun after this."""
        self._closing.set()
        self.tidied(TIDY_END)
        self._pool.close()

    @property
    def folder(self) -> Path:
        return self._folder

    def _prepare(self) -> None:
        """The folder is there and closed to everybody else, where that is this program's to say. A folder
        that cannot be made or written is said once, here: photos are then refused one by one (`put`)."""
        try:
            self._folder.mkdir(mode=0o700, parents=True, exist_ok=True)
            if self._folder.stat().st_uid == os.geteuid():
                self._folder.chmod(0o700)
            if not os.access(self._folder, os.W_OK | os.X_OK):
                raise PermissionError(f"{self._folder} is not this program's to write")
        except OSError as err:
            log.warning(
                "event photos: the folder %s cannot be written (%s): no photo is kept until it can. On a hub: "
                "sudo hubctl update makes it the API's own.",
                self._folder,
                type(err).__name__,
            )

    def _path(self, file: str) -> Path | None:
        """The file a row names, or None for a name that is not one of this store's: never a path of the
        database's choosing."""
        return self._folder / file if _FILE.fullmatch(file) else None

    @staticmethod
    def _photo(row: Sequence[Any], jpeg: bytes = b"") -> EventPhoto:
        photo_id, device, op_id, event, staff_id, taken_at, size, _ = row
        return EventPhoto(
            str(photo_id),
            str(device),
            None if op_id is None else str(op_id),
            str(event),
            None if staff_id is None else str(staff_id),
            float(taken_at),
            jpeg,
            int(size),
        )

    def _rows(self, rest: str, args: Sequence[Any]) -> list[tuple[Any, ...]]:
        from psycopg import errors

        try:
            with self._pool.connection() as conn:
                return conn.execute(f"SELECT {_COLUMNS} FROM event_photo {rest}", args).fetchall()
        except errors.UndefinedTable:
            return []  # a standby whose primary has not been updated yet

    def put(self, photo: EventPhoto) -> EventPhoto:
        from psycopg import errors

        if len(photo.jpeg) > MAX_BYTES:
            raise ValueError("photo too large")
        photo_id = _text(photo.photo_id) or ""
        file = file_of(photo_id)
        path = self._folder / file
        row = (
            photo_id,
            _text(photo.device),
            _text(photo.op_id) or None,
            _text(photo.event),
            _text(photo.staff_id),
            float(photo.taken_at),
            self._clock(),
            len(photo.jpeg),
            file,
        )

        def keep() -> bool:
            with self._pool.connection() as conn:
                # the row first, and it is refused before anything is written where the database takes no
                # writes; the picture inside the same transaction, so a row that stays has its file.
                # `ON CONFLICT` names no column on purpose: the table has two more unique indexes (`file`,
                # `seq`), and PostgreSQL waits out a row that is arriving this moment only on the ones the
                # statement goes by. Told to go by `photo_id` alone, the same photo sent twice in the same
                # instant was now and then refused by the index on `file` (a `UniqueViolation`, which the
                # screen got as a 500). A file name is the digest of the id, so the two say the same.
                made = conn.execute(
                    """
                    INSERT INTO event_photo (photo_id, device, op_id, event, staff_id, taken_at, kept_at, size, file)
                    VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s) ON CONFLICT DO NOTHING
                    """,
                    row,
                )
                if made.rowcount == 0:
                    return False  # the same photo sent twice is one photo
                path.parent.mkdir(mode=0o700, exist_ok=True)
                write_whole(path, photo.jpeg)
                return True

        # Until its transaction has ended nobody else sees the row, and the picture is a file no row names:
        # said here, so that a look through the folder in this moment leaves it alone (`sweep`).
        with self._tidying:
            self._arriving[file] = self._arriving.get(file, 0) + 1
        try:
            try:
                new = keep()
            except errors.UndefinedTable:
                # this database was a standby of an older hub when this one started; it says so itself if
                # it still is one (nothing is raised for that)
                if not migrations.migrate(self._pool).current:
                    raise ReadOnlyError("standby database") from None
                new = keep()
        except errors.ReadOnlySqlTransaction as err:
            raise ReadOnlyError("standby database") from err
        finally:
            with self._tidying:
                if self._arriving[file] > 1:
                    self._arriving[file] -= 1
                else:
                    del self._arriving[file]
        if not new:
            found = self._rows("WHERE photo_id = %s", (photo_id,))
            return self._photo(found[0]) if found else photo
        self._tidy_soon()
        return photo

    def get(self, photo_id: str) -> EventPhoto | None:
        found = self._rows("WHERE photo_id = %s", (_text(photo_id),))
        path = self._path(str(found[0][7])) if found else None
        if path is None:
            return None
        try:
            jpeg = path.read_bytes()
        except OSError:
            return None  # on the other hub's disk, or gone
        return self._photo(found[0], jpeg)

    def for_op(self, op_id: str) -> EventPhoto | None:
        """The first photo taken with this order operation, without the picture (`get` reads that)."""
        found = self._rows("WHERE op_id = %s ORDER BY seq LIMIT 1", (_text(op_id),))
        return self._photo(found[0]) if found else None

    def recent(self, limit: int = 50) -> list[EventPhoto]:
        """The newest photos first, without the pictures."""
        return [self._photo(row) for row in self._rows("ORDER BY seq DESC LIMIT %s", (max(0, limit),))]

    def __len__(self) -> int:
        from psycopg import errors

        try:
            with self._pool.connection() as conn:
                counted: Any = conn.execute("SELECT count(*) FROM event_photo").fetchone()
        except errors.UndefinedTable:
            return 0
        return int(counted[0])

    # What has had its days -------------------------------------------------------------------------------

    def _tidy_soon(self) -> None:
        """As a photo arrives: what has had its days goes, once a minute at the most, and the folder is gone
        through once a day (and both with the first photo after a start). Decided here, by the clock, and
        done on a thread of its own, which the arrival does not wait for. One look at a time: a photo that
        arrives while one is under way begins none, and the next one after it asks again."""
        now = self._ticks()
        with self._tidying:
            if self._closing.is_set() or (self._tidier is not None and self._tidier.is_alive()):
                return
            prune = self._pruned is None or now - self._pruned >= PRUNE_EVERY
            sweep = self._swept is None or now - self._swept >= SWEEP_EVERY
            if not (prune or sweep):
                return
            if prune:
                self._pruned = now
            if sweep:
                self._swept = now
            tidier = threading.Thread(target=self._tidy, args=(prune, sweep), name="photo-tidy", daemon=True)
            try:
                tidier.start()
            except RuntimeError as err:  # no thread to be had: the photo is kept all the same
                log.warning("event photos: what is too old could not be looked for (%s)", err)
                return
            self._tidier = tidier

    def _tidy(self, prune: bool, sweep: bool) -> None:
        """What `_tidy_soon` decided, on its thread. Never the photo's loss (it is kept by now), and never
        raises: what could not be taken away is looked for again when its time has come round."""
        try:
            if prune and not self._closing.is_set():
                self.prune()
            if sweep and not self._closing.is_set():
                self.sweep()
        except db.Closed:
            pass  # the hub stopped under it
        except Exception as err:  # noqa: BLE001 - see above
            log.warning("event photos: what is too old could not be taken away (%s)", type(err).__name__)

    def tidied(self, timeout: float | None = 30.0) -> bool:
        """Waits until no look for what is too old is under way, `timeout` seconds at the most (for good
        with None), and says whether none is. For `close`, and for a test that wants to see what a photo's
        arrival took away."""
        with self._tidying:
            tidier = self._tidier
        if tidier is None or tidier is threading.current_thread():
            return True
        tidier.join(timeout)
        return not tidier.is_alive()

    def prune(self) -> int:
        """Takes away the photos older than the days kept, and the oldest past the most kept: their rows in
        one statement, then the files those rows named. How many went. Nothing on a standby (its primary
        does it, and the rows go from here as they go there); the pictures a hub holds of rows that went
        while it was the standby are files nobody names, and `sweep` takes those once they have had their
        days too."""
        from psycopg import errors

        before = self._clock() - self._days * 24 * 3600.0
        try:
            with self._pool.connection() as conn:
                gone = conn.execute(
                    """
                    DELETE FROM event_photo
                     WHERE kept_at < %s
                        OR seq <= COALESCE((SELECT seq FROM event_photo ORDER BY seq DESC OFFSET %s LIMIT 1), 0)
                    RETURNING file
                    """,
                    (before, self._keep),
                ).fetchall()
        except (errors.ReadOnlySqlTransaction, errors.UndefinedTable):
            return 0
        for (file,) in gone:
            self._unlink(self._path(str(file)))
        return len(gone)

    def sweep(self, spared: float = SPARED_SECONDS) -> int:
        """Takes away the files in the folder that no row names and that have had their time. How many went.

        A picture no row names (its row never came to be; it was pruned while the file could not be removed,
        or by the other hub while this one was the standby; a backup that was put back no longer knows it)
        is kept as long as one with a row is: the days kept, by the file's own time. So nothing outlives its
        days here, and a backup put back and then undone (`hubctl restore undo`) finds the pictures of the
        rows that come back with it. What is no picture, half a file that a writing which was cut off left
        beside a name, goes once it is older than `spared` seconds.

        A picture that is being kept this moment is left alone whatever its age (`put` says which they are):
        its row is not to be seen until its arrival has ended. One of the 256 folders that cannot be listed
        is passed over, and the others are gone through all the same. A hub that is stopping ends the look
        at the next folder."""
        from psycopg import errors

        now = self._clock()
        half, picture = now - spared, now - max(spared, self._days * 24 * 3600.0)
        try:
            with os.scandir(self._folder) as listed:
                parts = sorted(entry.name for entry in listed if _PART.fullmatch(entry.name) and _own_folder(entry))
        except OSError:
            return 0  # no folder, or not this program's to read: said when the hub started (`_prepare`)
        taken = 0
        for part in parts:
            if self._closing.is_set():
                break  # the hub is stopping: the rest is gone through another day
            old: list[tuple[str, str]] = []  # (the name a row would have for it, where it lies)
            try:
                # One listing for each of the 256 folders and one look at each file in it, never through a
                # link: what a link in the folder points at lies somewhere else, and is not the store's.
                with os.scandir(self._folder / part) as listed:
                    for entry in listed:
                        name = f"{part}/{entry.name}"
                        try:
                            if not entry.is_file(follow_symlinks=False):
                                continue
                            if entry.stat(follow_symlinks=False).st_mtime > (
                                picture if _FILE.fullmatch(name) else half
                            ):
                                continue
                        except OSError:
                            continue
                        old.append((name, entry.path))
            except OSError:
                continue  # this one cannot be listed (not the API's own, a disk error): on to the next
            old.sort()
            for at in range(0, len(old), 500):
                some = old[at : at + 500]
                names = [name for name, _ in some if _FILE.fullmatch(name)]
                with self._tidying:
                    # looked at before the rows are: a picture whose arrival ended in between has its row
                    arriving = set(self._arriving)
                try:
                    with self._pool.connection() as conn:
                        asked = conn.execute("SELECT file FROM event_photo WHERE file = ANY(%s)", (names,))
                        named = {row[0] for row in asked}
                except errors.UndefinedTable:
                    return taken  # a standby whose primary has not been updated yet: nothing is known here
                for name, path in some:
                    if name in named or name in arriving:
                        continue
                    with self._tidying:
                        if name not in self._arriving:  # (nor did it begin to arrive since)
                            taken += self._unlink(Path(path))
        return taken

    @staticmethod
    def _unlink(path: Path | None) -> int:
        if path is None:
            return 0
        try:
            path.unlink()
        except OSError:
            return 0  # gone already, or on the other hub's disk
        return 1


def _number(name: str, otherwise: float) -> float:
    try:
        return float(os.environ.get(name, ""))
    except ValueError:
        return otherwise


def default_photos() -> PhotoStore:
    """On a hub (DATABASE_URL and POS_PHOTOS_DIR are set): rows in PostgreSQL, pictures in that folder, kept
    `POS_PHOTOS_DAYS` days (thirty unless set) and `POS_PHOTOS_KEEP` at the most. In memory otherwise: a
    test, a laptop, and a program with a database and no folder to keep pictures in."""
    dsn, folder = os.environ.get("DATABASE_URL"), os.environ.get("POS_PHOTOS_DIR")
    if not dsn or not folder:
        return PhotoStore()
    keep, days = _number("POS_PHOTOS_KEEP", KEEP_ON_DISK), _number("POS_PHOTOS_DAYS", KEEP_DAYS)
    # A number that makes no sense (0, -1, nan) is no word to keep nothing: the usual is kept. And one that
    # is no number a hub can count to (inf, 1e30) is the most it can be told (`MOST_KEPT`): as a whole
    # number the one would not start the hub, and the other would fail every look for what is too old.
    kept = int(min(keep, MOST_KEPT)) if not math.isnan(keep) and keep >= 1 else KEEP_ON_DISK
    return PgPhotoStore(dsn, folder, keep=kept, days=days if days > 0 else KEEP_DAYS)


def now() -> float:
    return time.time()
