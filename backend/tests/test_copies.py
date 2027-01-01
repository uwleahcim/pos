"""The lock on a copy of the hub (`pos.copies`): only the recovery key opens one, one that was changed or cut short
is refused, and the lock is age's, so a copy opens without a hub. What `hubctl` makes of it is in
tests/hub/test_copies.py."""

from __future__ import annotations

import base64
import gzip
import io
import itertools
import re
import tarfile

import pytest

from pos import copies
from pos.copies import PIECE, SEAL, Damaged, WrongKey, as_written, lock, main, new_key, unlock

KEY = "K7TM-2XPD-9RYF-4WCH"
OTHER = "K7TM-2XPD-9RYF-4WCJ"

BY_AGE = base64.b64decode(
    "YWdlLWVuY3J5cHRpb24ub3JnL3YxCi0+IHNjcnlwdCBkWXFQazJrQWRHOUZRNklVVERCeDVnIDE4ClY4UmFLQVZpOGovZ3RONCtGSVQwbkFKOUFl"
    "RDM0ckNrSi9MTzlON1o2WlkKLS0tIHBOV0hIU1ZIYmk3NzVIQmJ1aU9Qc09IQ0FDNXNVeW5LOFE5NHJCUmhNNmMKu4JOIOxr8CYgMgjYbXgRZUmA"
    "XE2zVpy3IguRQng3khQaerXMJCvPuYQ5NxtcC6kfLhO5WI4EmeCmI3gKDZL6dry2dCqppvBhiZppMzdIdUT+P0k8iA=="
)
"""What `age -p` (age 1.3.2) made of a line of text, with KEY typed as its passphrase."""
FOR_AGE = base64.b64decode(
    "YWdlLWVuY3J5cHRpb24ub3JnL3YxCi0+IHNjcnlwdCBFQkVTRXhRVkZoY1lHUm9iSEIwZUh3IDEwCkpvbmw4OU8zdkVoYVlTd28vUkFidXd3U1p1"
    "d2l6Y2tZcWoyV01rS2huKzAKLS0tIFcxeEswZ3I1cVhCdW1YZWdkUVZoL3dVaXdBcGdTVHplcnVZL0tncHpEZGcKICEiIyQlJicoKSorLC0uLxOj"
    "oEtbEkXaKSVxJDbuhMXDdo1SbZn0ehwUc52iWNkQW+Sl7f660scF/ITuyzlmsjzSVDgAtQ=="
)
"""What this lock makes of a line of text when its dice say 0, 1, 2 ... : `age -d` (1.3.2) opened this very file."""


WORK = copies.WORK


@pytest.fixture(autouse=True)
def quick(monkeypatch) -> None:
    """A try takes a fifth of a second on purpose; the tests make hundreds, of a lock that is chewed on for less."""
    monkeypatch.setattr(copies, "WORK", 1)


def locked(what: bytes, key: str = KEY) -> bytes:
    out = io.BytesIO()
    lock(key, io.BytesIO(what), out)
    return out.getvalue()


def opened(copy: bytes, key: str = KEY) -> bytes:
    out = io.BytesIO()
    unlock(key, io.BytesIO(copy), out)
    return out.getvalue()


def bytes_of(size: int) -> bytes:
    """So many bytes of which no piece is like another."""
    return b"".join(at.to_bytes(4, "big") for at in range(size // 4 + 1))[:size]


def pieces_of(copy: bytes) -> tuple[bytes, list[bytes]]:
    """A copy as its first lines with the nonce behind them, and its pieces as they were sealed."""
    head = re.match(rb"(?:[^\n]*\n){4}.{16}", copy, re.DOTALL).group()
    rest = copy[len(head) :]
    return head, [rest[at : at + PIECE + SEAL] for at in range(0, len(rest), PIECE + SEAL)]


SIZES = [0, 1, PIECE - 1, PIECE, PIECE + 1, 3 * PIECE, 3 * PIECE + 17]


@pytest.mark.parametrize("size", SIZES)
def test_what_went_in_comes_out(size):
    what = bytes_of(size)
    copy = locked(what)
    assert opened(copy) == what
    head, pieces = pieces_of(copy)
    # every piece is whole but the last, and only a copy of nothing has an empty one
    assert len(pieces) == max(1, -(-size // PIECE))
    assert len(copy) == len(head) + size + SEAL * len(pieces)


def test_two_copies_of_the_same_have_nothing_in_common():
    one, two = locked(b"the same"), locked(b"the same")
    assert one != two and one.splitlines()[2] != two.splitlines()[2]


@pytest.mark.parametrize("size", SIZES)
def test_another_key_opens_nothing_and_nothing_is_given_out(size):
    copy, out = locked(bytes_of(size)), io.BytesIO()
    with pytest.raises(WrongKey, match="not the recovery key this copy was locked with"):
        unlock(OTHER, io.BytesIO(copy), out)
    assert out.getvalue() == b""


@pytest.mark.parametrize("size", [0, 1, PIECE, 2 * PIECE, 2 * PIECE + 5])
def test_one_that_was_cut_short_is_refused_wherever_it_was_cut(size):
    copy = locked(bytes_of(size))
    head, pieces = pieces_of(copy)
    ends = list(itertools.accumulate([len(head), *(len(piece) for piece in pieces)]))
    cuts = {0, 5, 22, 40, len(head) - 17, len(head) - 16, len(copy) - 1, *ends[:-1], *(end - 1 for end in ends)}
    cuts |= {end + 1 for end in ends[:-1]} | {end + SEAL for end in ends[:-1]}
    for cut in sorted(cuts - {len(copy)}):
        with pytest.raises(Damaged):
            opened(copy[:cut])


def test_one_that_was_changed_anywhere_is_refused():
    """A bit of every byte before the pieces, and of the first, a middle and the last byte of every piece. In the
    line with the locked key that is a wrong key, for nobody can tell the two apart; never is it a hub."""
    what = bytes_of(2 * PIECE + 9)
    copy = locked(what)
    head, pieces = pieces_of(copy)
    places = list(range(len(head)))
    for at in range(len(pieces)):
        first = len(head) + sum(len(piece) for piece in pieces[:at])
        places += [first, first + len(pieces[at]) // 2, first + len(pieces[at]) - 1]
    for place in places:
        for bit in (1, 128):
            changed = bytearray(copy)
            changed[place] ^= bit
            with pytest.raises((Damaged, WrongKey)):
                opened(bytes(changed))


def test_what_was_whole_before_the_place_that_is_wrong_is_given_out_and_no_more():
    what = bytes_of(3 * PIECE)
    copy = bytearray(locked(what))
    copy[-1] ^= 1
    out = io.BytesIO()
    with pytest.raises(Damaged, match="cut short or was changed"):
        unlock(KEY, io.BytesIO(bytes(copy)), out)
    assert out.getvalue() == what[: 2 * PIECE]


def test_pieces_in_another_order_or_twice_or_of_another_copy_are_refused():
    copy, another = locked(bytes_of(3 * PIECE)), locked(bytes_of(3 * PIECE))
    head, (one, two, three) = pieces_of(copy)
    _, (other, *_) = pieces_of(another)
    made = [(two, one, three), (one, one, two, three), (one, three), (other, two, three), (one, two, three, three)]
    for made_up in made:
        with pytest.raises(Damaged):
            opened(head + b"".join(made_up))
    assert opened(head + one + two + three) == bytes_of(3 * PIECE)
    with pytest.raises(Damaged):
        opened(copy + b"\n")


def test_one_that_ends_in_an_empty_piece_was_not_made_by_a_lock(monkeypatch):
    """age's own rule: only a copy of nothing at all ends so. Otherwise one copy could be written in two ways."""

    def one_too_many(source, size):
        yield 0, source.read(size), False
        yield 1, b"", True

    whole = copies._pieces
    monkeypatch.setattr(copies, "_pieces", one_too_many)
    copy = locked(bytes_of(PIECE))
    monkeypatch.setattr(copies, "_pieces", whole)
    with pytest.raises(Damaged, match="does not end as a copy ends"):
        opened(copy)


@pytest.mark.parametrize(
    "not_one",
    [
        b"",
        b"\n",
        b"PK\x03\x04 a zip file",
        b"age-encryption.org/v2\n-> scrypt AAAAAAAAAAAAAAAAAAAAAA 16\n",
        b"age-encryption.org/v1\n-> X25519 %s\n%s\n--- %s\n" % ((b"A" * 43,) * 3) + bytes(64),
        b"age-encryption.org/v1\n" + b"-> scrypt " * 5000,
        b"x" * 1_000_000,
    ],
)
def test_what_is_no_copy_is_said_to_be_none(not_one):
    with pytest.raises(Damaged):
        opened(not_one)


def test_one_that_asks_for_hours_of_work_is_refused_at_once(monkeypatch):
    copy = locked(b"x").replace(b" 1\n", b" 21\n", 1)
    monkeypatch.setattr(copies.hashlib, "scrypt", lambda *a, **k: pytest.fail("it went to work on it"))
    with pytest.raises(Damaged, match="more work than any copy"):
        opened(copy)


def test_a_large_one_goes_through_a_piece_at_a_time():
    """A hub's copy is hundreds of megabytes, and the lock runs in a container with 512."""

    class Pipe:
        """What comes in as from a pipe, and how far ahead of what went out it was read."""

        def __init__(self, size: int) -> None:
            self.left, self.ahead, self.most = size, 0, 0

        def read(self, size: int) -> bytes:
            size = min(size, self.left)
            self.left -= size
            self.ahead += size
            self.most = max(self.most, self.ahead)
            return bytes(size)

        def write(self, what: bytes) -> int:
            self.ahead -= len(what)
            return len(what)

    pipe = Pipe(40 * PIECE + 3)
    lock(KEY, pipe, pipe)
    assert pipe.left == 0 and pipe.most <= 3 * PIECE


def test_a_copy_made_with_the_program_age_opens():
    assert opened(BY_AGE) == b"A copy of the hub, locked by the age program itself.\n"
    with pytest.raises(WrongKey):
        opened(BY_AGE, OTHER)


def test_the_program_age_opens_a_copy(monkeypatch):
    """The lock writes to the byte what that program was seen to open."""
    dice = iter([bytes(range(at, at + 16)) for at in (0, 16, 32)])
    monkeypatch.setattr(copies.secrets, "token_bytes", lambda size: next(dice))
    monkeypatch.setattr(copies, "WORK", 10)
    assert locked(b"A copy of the hub, locked by the hub.\n") == FOR_AGE


def test_a_real_one_is_chewed_on_for_a_while(monkeypatch):
    monkeypatch.setattr(copies, "WORK", WORK)
    copy = locked(b"x")
    assert copy.splitlines()[1].endswith(b" 16") and opened(copy) == b"x"


# --- the recovery key -------------------------------------------------------------------------------------------------


def test_a_new_key_is_one_that_can_be_written_down():
    keys = {new_key() for _ in range(500)}
    assert len(keys) == 500
    for key in keys:
        assert re.fullmatch(r"([2-9A-Y]{4}-){3}[2-9A-Y]{4}", key) and not set(key) & set("01BGILOQSUZ")
        assert as_written(key) == key


@pytest.mark.parametrize(
    "typed",
    [
        "K7TM-2XPD-9RYF-4WCH\n",
        "k7tm-2xpd-9ryf-4wch",
        "K7TM2XPD9RYF4WCH",
        "  k7tm 2xpd 9ryf 4wch  ",
        "K7TM–2XPD—9RYF.4WCH",  # as a Mac makes of dashes, and as people write them
        "K7TM-ZXPD-9RYF-4WCH",  # a 2 that looks like a Z
    ],
)
def test_a_key_is_read_as_people_type_it(typed):
    assert as_written(typed) == KEY


def test_a_letter_that_is_in_no_key_is_the_one_it_was_taken_for():
    assert as_written("SZBG-UUSS-ZZBB-GGSZ") == "5286-VV55-2288-6652"


@pytest.mark.parametrize(
    ("typed", "words"),
    [
        ("", "that is 0"),
        ("K7TM-2XPD-9RYF-4WC", "that is 15"),
        ("K7TM-2XPD-9RYF-4WCHH", "that is 17"),
        ("K7TM-2XPD-9RYF-4WC0", "There is no 0 in"),
        ("K7T1-2XPD-9RYF-4WCO", "There is no 1 and no O in"),
        ("K7T☃-2XPD-9RYF-4WCH", "There is no ☃ in"),
    ],
)
def test_what_cannot_be_a_key_is_said_in_words(typed, words):
    with pytest.raises(WrongKey, match=words):
        as_written(typed)


# --- as hubctl runs it ------------------------------------------------------------------------------------------------


@pytest.fixture
def run(monkeypatch, capfdbinary):
    """`python -m pos.copies WORD`, given that on its standard input: how it ended, what it wrote, what it said."""

    def go(word: str, given: bytes = b"") -> tuple[int, bytes, str]:
        monkeypatch.setattr("sys.stdin", io.TextIOWrapper(io.BytesIO(given)))
        ended = main([word] if word else [])
        out, err = capfdbinary.readouterr()
        return ended, out, err.decode()

    return go


def test_a_copy_there_and_back(run):
    ended, key, _ = run("key")
    assert ended == 0
    what = bytes_of(PIECE + 1)
    ended, copy, said = run("lock", key + what)
    assert (ended, said) == (0, "")
    assert run("open", key.lower() + copy) == (0, what, "")


def test_how_it_ends_says_what_was_wrong(run):
    copy = locked(b"the hub")
    assert run("open", OTHER.encode() + b"\n" + copy)[::2] == (
        3, "That is not the recovery key this copy was locked with.\n"
    )  # fmt: skip
    assert run("open", b"hello\n" + copy)[0] == run("read", b"hello\n")[0] == 3
    ended, _, said = run("open", KEY.encode() + b"\n" + copy[:-1])
    assert ended == 4 and said == "This copy cannot be used: it is cut short or was changed.\n"
    assert run("read", b"k7tm 2xpd 9ryf 4wch\n") == (0, KEY.encode() + b"\n", "")
    for word in ("", "unlock", "--help"):
        ended, out, said = run(word)
        assert (ended, out) == (2, b"") and "usage" in said


# --- whether one is worth sending -------------------------------------------------------------------------------------

DUMP = (
    b"CREATE TABLE ops (id bigint);\n" * 90_000
    + b"--\n-- PostgreSQL database dump complete\n--\n\n\\unrestrict x7Gq\n\n"
)
WHOLE = {
    "about": b"copy 1\nhub pos-hub-mac\n",
    "env": b"POS_SECRET=aa11\n",
    "keys.tar": b"keys",
    "folders.tar": b"folders",
    "pos-20261227-112003.sql.gz": gzip.compress(DUMP),
}


def tar_of(files: dict[str, bytes]) -> bytes:
    """What `tar -cf - about env ...` makes of the files of a hub."""
    out = io.BytesIO()
    with tarfile.open(fileobj=out, mode="w") as tar:
        for name, held in files.items():
            member = tarfile.TarInfo(name)
            member.size = len(held)
            tar.addfile(member, io.BytesIO(held))
    return out.getvalue()


def test_a_copy_that_has_the_whole_hub_in_it_is_good_and_nothing_of_it_is_given_out(run):
    copy = locked(tar_of(WHOLE))
    assert run("check", KEY.encode() + b"\n" + copy) == (0, b"", "")
    assert run("check", OTHER.encode() + b"\n" + copy)[0] == 3


@pytest.mark.parametrize("missing", list(WHOLE))
def test_a_copy_without_one_of_its_parts_is_not(run, missing):
    copy = locked(tar_of({name: held for name, held in WHOLE.items() if name != missing}))
    ended, out, said = run("check", KEY.encode() + b"\n" + copy)
    assert (ended, out) == (4, b"")
    assert f"no {'database' if 'sql' in missing else missing} in it" in said


@pytest.mark.parametrize(
    ("dump", "words"),
    [
        (WHOLE["pos-20261227-112003.sql.gz"][:-9], "does not unpack whole"),
        (WHOLE["pos-20261227-112003.sql.gz"][:4000], "does not unpack whole"),
        (WHOLE["pos-20261227-112003.sql.gz"][:-6] + b"\0\0\0\0\0\0", "does not unpack whole"),
        (
            WHOLE["pos-20261227-112003.sql.gz"][:10] + b"\xff" * 9 + WHOLE["pos-20261227-112003.sql.gz"][19:],
            "does not unpack",
        ),
        (b"pg_dump: error: connection to server failed", "does not unpack whole"),
        (b"", "does not end as a dump ends"),
        (gzip.compress(DUMP[:2_000_000]), "does not end as a dump ends"),
        (gzip.compress(b""), "does not end as a dump ends"),
    ],
    ids=["no end", "half", "another sum", "changed", "no gzip", "empty", "a dump cut short", "a dump of nothing"],
)
def test_a_copy_whose_database_is_not_whole_is_not(run, dump, words):
    copy = locked(tar_of({**WHOLE, "pos-20261227-112003.sql.gz": dump}))
    ended, out, said = run("check", KEY.encode() + b"\n" + copy)
    assert (ended, out) == (4, b"") and words in said


def test_a_dump_is_whole_wherever_its_last_lines_fall(run):
    """It is read a megabyte at a time, and its last line but a few may lie across two of them."""
    for behind in (0, 1, 20, 60, 400):
        dump = DUMP[-(1 << 20) - behind :]
        copy = locked(tar_of({**WHOLE, "pos-20261227-112003.sql.gz": gzip.compress(dump)}))
        assert run("check", KEY.encode() + b"\n" + copy) == (0, b"", ""), behind


def test_a_copy_that_is_no_tar_or_not_all_of_one_is_not(run):
    whole = tar_of(WHOLE)
    for held in (b"", b"the hub", bytes_of(PIECE), whole[: len(whole) // 2], whole[:700]):
        assert run("check", KEY.encode() + b"\n" + locked(held))[0] == 4, len(held)


def test_a_copy_is_read_to_its_very_end(run):
    """A tar says where it ends, before the last pieces of the copy: those are looked at all the same."""
    copy = locked(tar_of(WHOLE) + bytes(5 * PIECE))
    assert run("check", KEY.encode() + b"\n" + copy)[0] == 0
    assert run("check", KEY.encode() + b"\n" + copy[:-1])[0] == 4
    assert run("check", KEY.encode() + b"\n" + copy[: -2 * (PIECE + SEAL)])[0] == 4
