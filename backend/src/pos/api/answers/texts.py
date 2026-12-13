"""The texts between the restaurant and its customers, as the screens read them (`pos.api.texts`,
`pos.texts`, docs/texts.md). A text about an order names it (`order_id`) and reads nothing of it."""

from __future__ import annotations

from typing import Literal, NotRequired, TypedDict

from .settings import TextPreviewsKept


class TextsListening(TypedDict):
    """How the hub's asking Twilio for new texts stands."""

    ok: bool | None  # whether the last asking was answered; null before the first
    at_ms: int | None  # when Twilio last answered
    said: str  # why it did not, in words; empty where it did


class TextsCarry(TypedDict):
    """What a text of the staff's can carry."""

    pictures: bool  # only where Twilio can fetch them from this hub
    most: int  # how many pictures and files together
    bytes: int  # how big together
    files: bool  # other files too: where a customer's phone can fetch one from this hub by a link
    carried: list[str]  # the endings of the files that go in a text itself (`pdf`, `vcf`); others go as a link
    file_bytes: int  # how big a text's files that are no pictures may be together and still go in the text
    link_days: int  # for how many days a link to a file works: as long as the hub keeps the file


class ThreadLast(TypedDict):
    """The newest text of a conversation, for a list."""

    body: str
    at_ms: int
    inbound: bool
    state: str
    pictures_n: int
    kinds: list[str]  # what each file it carries is (`TextFile.kind`)
    kind: str  # what the text is about: empty for one a person wrote, `ready` for an order's


class TextThread(TypedDict):
    """Everything with one number, as a list shows it: `POST /texts/with/{number}/read` answers one."""

    phone: str
    digits: str
    name: str
    unread: int  # how many of the customer's texts nobody has opened
    read_by: str
    stopped_ms: int | None  # since when they want no more texts
    last: ThreadLast | None


class TextThreads(TypedDict):
    """`GET /texts`: the conversations, the one with the newest text first."""

    on: bool  # the hub has a Twilio account
    number: str  # the number the restaurant texts from; empty where a Messaging Service picks it
    listening: TextsListening
    send: TextsCarry
    unread: int  # how many conversations hold a text nobody has opened
    threads: list[TextThread]


class TextsUnread(TypedDict):
    """`GET /texts/unread`: the number on a screen's button."""

    on: bool
    unread: int


class TextFile(TypedDict):
    """A picture, or whatever else a text carries."""

    n: int
    type: str  # as Twilio says it: image/jpeg, audio/amr
    image: bool
    # picture | sound | video | card | invite | pages | words | sheet | doc | slides | file
    kind: str  # (`pos.text_media.kind_of`)
    name: str  # what a file the staff sent is called; empty for a picture and for a customer's
    link: bool  # the staff sent it as a link in the text's words: no phone company carries it in a text


class CustomerText(TypedDict):
    """One text, in or out: what `POST /texts/with/{number}` answers for the one it sent."""

    id: str
    phone: str  # the customer's number, whichever way the text went
    inbound: bool
    body: str
    at_ms: int
    state: str  # waiting | sent | delivered | failed | received
    channel: str  # sms | mms
    pictures: list[TextFile]
    pictures_n: int  # how many Twilio says it carries; `pictures` lists the ones the hub has learned of
    links: list[str]  # the links in `body` that are looked at
    code: int | None  # Twilio's number for why it failed
    said: str
    kind: str
    order_id: str
    by: str


class TextWrap(TypedDict):
    """What stands before and after the first text to a number: who it is from, and how to make it stop."""

    before: str
    after: str


class TextsWith(TypedDict):
    """`GET /texts/with/{number}`: one conversation, its texts the oldest first."""

    on: bool
    send: TextsCarry
    previews: TextPreviewsKept
    thread: TextThread
    texts: list[CustomerText]
    more: bool  # there are older ones
    wrap: TextWrap


class CardPhone(TypedDict):
    number: str
    label: str


class CardSheet(TypedDict):
    """One sheet of a workbook, or a CSV file: its first rows, each a list of cells as they would be read."""

    name: str
    rows: list[list[str]]
    more: bool  # it has more rows or columns than are shown
    all: int | None  # how many rows the file says it has; null where it does not say


# (`is` is a word of the language, so these two are written the other way)
TextCard = TypedDict(
    "TextCard",
    {
        "is": Literal["sound", "video", "contact", "place", "invite", "words", "pages", "sheet", "file"],
        # a sheet: `excel` or `csv`; words out of a file: `word`, `powerpoint` or `rtf`; a file: `old` for an
        # Office file from before 2007 or one with a password on it, which the hub does not open
        "of": NotRequired[str],
        "sheets": NotRequired[list[CardSheet]],  # a spreadsheet: its first sheets
        "slides": NotRequired[int],  # a presentation: how many slides
        "seconds": NotRequired[float | None],  # a sound or a video: how long, where the file says
        "pages": NotRequired[int],  # a PDF: how many of its pages are shown
        # a contact or a place: the other cards in the file; pages: those not shown; words: whether there are
        # more; a spreadsheet: the sheets not shown
        "more": NotRequired[int | bool],
        "name": NotRequired[str],  # a contact or a place
        "org": NotRequired[str],  # a contact, as are the four below
        "phones": NotRequired[list[CardPhone]],
        "emails": NotRequired[list[str]],
        "note": NotRequired[str],
        "address": NotRequired[str],  # a contact or a place
        "url": NotRequired[str],
        "lat": NotRequired[float | None],  # a place; null where the card names it and does not say where
        "lng": NotRequired[float | None],
        "title": NotRequired[str],  # an invitation, as are the five below
        "starts_ms": NotRequired[int | None],
        "ends_ms": NotRequired[int | None],
        "all_day": NotRequired[bool],
        "where": NotRequired[str],
        "about": NotRequired[str],
        "words": NotRequired[str],  # a text file: its first letters
    },
)
"""`GET /texts/card/{text_id}/{n}`: what a file that is no picture is, read by the hub
(`pos.text_media.describe`). `is` says which of the rest are there; `file` has none of them."""


TextLink = TypedDict(
    "TextLink",
    {
        "is": Literal["video", "place", "page", "none"],
        "url": str,
        "host": NotRequired[str],  # all but `none` have these three
        "site": NotRequired[str],
        "image": NotRequired[bool],  # there is a picture to go with it: `GET /texts/link/{text_id}/{n}/image`
        "title": NotRequired[str],  # a video or a page
        "by": NotRequired[str],  # a video
        "about": NotRequired[str],  # a page
        "name": NotRequired[str],  # a place, as are the three below
        "address": NotRequired[str],
        "lat": NotRequired[float | None],
        "lng": NotRequired[float | None],
    },
)
"""`GET /texts/link/{text_id}/{n}`: what a link in a text leads to (`pos.text_links.Previews.of`); `none` for
one the hub cannot show."""


__all__ = ["CustomerText", "TextCard", "TextLink", "TextThread", "TextThreads", "TextsUnread", "TextsWith"]
