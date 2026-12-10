"""Words somebody typed or a service sent, put on one line: the one way it is done.

A name, a note, a reason: whatever of it cannot be printed (a tab, a line break, a control character pasted
in with the rest) becomes a blank, and a run of blanks becomes one. Seven modules each wrote this out for
themselves (the audit of 2026-12-08, "Small readers copied"). What differs between them stays with each: what
it takes for words at all, how long they may be, and what it says when they will not do.

`keepable` is for text that is kept as it came, line breaks and all: it takes out the two things no store
of the hub can keep (the audit of 2026-12-09, "A note cut through an emoji"). `kept` does that for every
text of something read from JSON: a call's body (`pos.api.bodies`), an order from the website
(`pos.online.gloriafood`), and what Twilio answers, a customer's text among it (`pos.twilio`).
"""

from __future__ import annotations

from typing import Any


def one_line(text: str) -> str:
    """`text` on one line: nothing that cannot be printed, no run of blanks, none at either end."""
    return " ".join("".join(ch if ch.isprintable() else " " for ch in text).split())


def keepable(text: str) -> str:
    """`text` as the hub can keep it and send it on: without a NUL, and without half of a surrogate pair
    (what is left of an emoji that was cut through the middle).

    PostgreSQL takes neither in a `text` or a `jsonb` column: the write fails. And no answer of the hub can
    be written with half a pair in it, so whatever held one could not be read by anybody afterwards. They
    are taken out and nothing is put in their place: a note that ends in half an emoji ends where its words
    do, and a kitchen reads no `?` behind an allergy. Text that holds neither is handed back as it is, the
    same object."""
    if "\x00" in text:
        text = text.replace("\x00", "")
    if text.isascii():
        return text
    try:
        text.encode("utf-8")
    except UnicodeEncodeError:
        return text.encode("utf-8", "ignore").decode("utf-8")
    return text


def kept(value: Any) -> Any:
    """`value`, as it was parsed from JSON, with every text in it as the hub can keep it (`keepable`): each
    string, and each key.

    It is changed in place, since nobody else holds what a parser has just made, and what needed no change
    is the very object the parser made. The walk keeps a list of what is left to look at and does not call
    itself: a body nested five thousand deep is an odd body to refuse (422), not one to fall over on. Plain
    ASCII with no NUL in it is most of what a screen sends (every key, every id) and is passed by with two
    looks and no call."""
    if isinstance(value, str):
        return keepable(value)
    todo = [value]
    while todo:
        holder = todo.pop()
        if isinstance(holder, list):
            for at, item in enumerate(holder):
                if isinstance(item, str):
                    if not item.isascii() or "\x00" in item:
                        holder[at] = keepable(item)
                elif isinstance(item, _HOLDERS):
                    todo.append(item)
        elif isinstance(holder, dict):
            odd: list[str] = []
            for key, item in holder.items():
                if isinstance(item, str):
                    if not item.isascii() or "\x00" in item:
                        holder[key] = keepable(item)  # under the key it has: the dict stays the size it is
                elif isinstance(item, _HOLDERS):
                    todo.append(item)
                if (not key.isascii() or "\x00" in key) and keepable(key) != key:
                    odd.append(key)
            for key in odd:
                holder[keepable(key)] = holder.pop(key)
    return value


_HOLDERS = (dict, list)
