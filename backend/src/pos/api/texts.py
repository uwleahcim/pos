"""The conversations by text on the wire (docs/text-inbox.md). The rules live in `pos.texts`; these are the calls.

Who may: the roles that hold the power `texts` at this location (docs/roles.md). Who asks is whoever signed
in at the screen, by the token of their sign-in and not by `staff_id` (`pos.api.auth.acting`), and the hub
looks up that person's role. 401 `signed_out` with nobody signed in, 403 `not_allowed` for a role without
the power.

- `GET /texts?staff_id=&q=&limit=`: the conversations, the one with the newest text first, each with
  `phone` (+17815550142), `digits` (as the orders keep the number), `name`, `unread`, `stopped_ms` and its
  `last` text. `q` narrows to the ones that hold every word of it in the name, the number or a text. Beside
  them: `on` (the hub has a Twilio account: without one nothing comes and nothing goes), `number` (the
  number the restaurant texts from, where it is one), `unread` (how many conversations hold something
  nobody has opened) and `listening` (`ok`: whether Twilio answered when it was last asked for new texts;
  `at_ms`: when it last did; `said`: why not) and `send` (`pictures`: a text can carry pictures, because
  Twilio can fetch them from this hub; `most`: how many pictures and files; `bytes`: how big together;
  `files`: other files can go too; `carried`: the endings of the files that go in the text itself, any
  other goes as a link; `file_bytes`: how big the files in a text may be together before one goes as a
  link all the same; `link_days`: for how many days such a link works).
- `GET /texts/unread?staff_id=`: `on` and `unread` alone, for a button's badge.
- `GET /texts/with/{number}?staff_id=&before_ms=&limit=`: one conversation: `thread`, its `texts` the oldest
  first (the newest hundred, or those before `before_ms`), `more`, and `wrap` (`before`, `after`): what the
  first text to a number that has no conversation yet is sent with around it. A page never ends in the
  middle of the texts of one moment (it is then longer than `limit`), so the page before it, asked for
  by the moment of its oldest text, leaves none out. Each text: `id`, `inbound`,
  `body`, `at_ms`, `state` (`received`, `waiting`, `sent`, `delivered`, `read`, `failed`), `channel` (`sms`,
  `mms`, `rcs`), `pictures` (`n`, `type`, `image`, `kind`, and of a file the staff sent its `name` and
  whether it went as a `link`), `links` (the links in its words that the hub looks at; never the link to
  one of its own files), `code` and `said` for one that failed, `kind` (empty: a
  person typed it; `ready`, `out`, `delayed`: the POS's own text to an order; `elsewhere`: sent from the
  restaurant's number by something else), `order_id` and `by`.
- `POST /texts/with/{number}` `{staff_id, body, device, id, name, pictures, files}`: sends a text. `id` is
  the screen's own name for it (so a tap sent twice is one text), `name` what the screen knows the customer
  by, `pictures` pictures to go with it, each a JPEG, a PNG or a GIF as base64 (the words may then be
  empty), `files` any other files, each `{name, data}` with `data` as base64: five pictures and files
  together at the most. A file of a kind a text carries goes in the text (a PDF, a CSV, a contact card,
  an invitation, an RTF file, a sound, a video; while a text's files stay small enough together); any
  other is kept on the hub and the text's words end in a link to it (`GET /f/...` below), which the answer's
  `body` shows. The answer is the text, `waiting`: what becomes of it is told on the change feed. 409
  `no_service` without a Twilio account, 409 `stopped` for a customer who answered STOP, 409 `no_way` for a
  picture or a file on a hub that cannot be reached from the internet, 422 `no_number`, `no_text`,
  `too_long`, `too_many`, `too_big`, `bad_picture`, `bad_file`.
- `POST /texts/with/{number}/read` `{staff_id}`: the conversation was opened: its texts are read.
- `GET /texts/picture/{id}/{n}?staff_id=`: a picture a text carries. A customer's is fetched from Twilio
  the first time somebody looks and kept a month; one the staff sent is on the hub from the moment it was
  sent, and fetched from Twilio once the hub keeps it no longer. 404 for a text or a picture there is none
  of, 502 `not_fetched`. Anything that is no picture comes as plain bytes, unless it is asked for as what
  a screen can show (`pos.text_media`): `&as=sound` (an MP3), `&as=video` (an MP4), `&as=still` (a JPEG of
  a video), `&as=page&page=1` (a JPEG of a PDF's page), `&as=map` (the small map of a place that came as a
  contact card; 409 `off` where the location draws none). Each is made the first time it is asked for and
  kept with the picture. 422 `not_read` for a file the hub cannot read as that, 409 `no_tool` on a
  machine without the program for it, 409 `busy` while too many are being made (neither is a failure of
  the hub's: a screen that is told so does not go looking for another hub).
- `GET /texts/card/{id}/{n}?staff_id=`: what a file that is no picture is, read by the hub
  (`pos.text_media.describe`): `is` (`sound`, `video` with `seconds`; `contact`; `place`; `invite`;
  `words`, which says `of` what where they are a Word file's, a presentation's or an RTF file's; `pages`
  with how many; `sheet` with the first rows of a spreadsheet's `sheets`; `file` for what the hub cannot
  read, which a screen names and does not open). The hub goes by what the file is and not by what it was
  called: a PDF that came as "some bytes" is `pages`.
- `GET /texts/link/{id}/{n}?staff_id=`: what the text's link number `n` leads to (`pos.text_links`): `is`
  (`video`, `place`, `page`, or `none`), with `site`, `title` and so on, and `image` (whether
  `GET /texts/link/{id}/{n}/image` has a picture for it). The hub looks the first time somebody asks and
  keeps what it found a month. 409 `off` where the location turned previews off
  (`GET /settings/text_previews`). A conversation's answer carries `previews` (`links`, `maps`), so a
  screen does not ask where they are off.

A change tells the screens on the change feed (`texts`): a text came, one went, one was delivered or was
not, a conversation was read.

**Twilio's own calls** (`pos.online.twilio_way`; they come through the push door, and nothing of the POS
calls them). None is in the list of the API's calls, and each answers "not found" and nothing else unless
its path carries the hub's word for Twilio.

- `POST /twilio/{word}/text` and `POST /twilio/{word}/status`: a text came, or something became of one. The
  hub takes the text's name from the call (`MessageSid`) and nothing else, answers Twilio at once with
  "nothing to send back", and then asks Twilio for that text (`Listener.hear`). With an account that is
  used with its Auth Token the call must carry Twilio's signature (`X-Twilio-Signature`,
  `pos.online.twilio_way.signed`): 403 without it, and Twilio is asked nothing.
- `GET /twilio/{word}/media/{text}/{n}/{until}/{mark}`: Twilio fetches a picture the staff are sending. The
  address is good for an hour and only as the hub made it. A file that goes in a text is fetched the same
  way, and is handed over with its name.

**A customer's own call**, which comes through the push door too and is in no list of the API's calls:

- `GET /f/{token}/{name}`: the file a link in a text leads to (`pos.online.file_links`), for whoever has
  the link, until the link runs out (thirty days). It is handed over as a file to keep (a PDF may be shown),
  under its own name. 404 and nothing else for a token the hub did not make, one that ran out, and a file
  the hub keeps no longer.
"""

from __future__ import annotations

import base64
import binascii
import json
import logging
from typing import TYPE_CHECKING, Annotated, Any, Protocol
from urllib.parse import parse_qsl

import psycopg
from fastapi import BackgroundTasks, FastAPI, HTTPException, Query, Request
from fastapi.concurrency import run_in_threadpool
from fastapi.responses import Response
from pydantic import BaseModel, Field

from .. import db, localtime
from ..identity.powers import holds
from ..identity.staff import Staff
from ..online.file_links import good, link_key
from ..online.twilio_way import CALL_MOST, TWIML, Knocks, TwilioWay, same, signed
from ..text_links import Previews, place_of
from ..text_media import (
    CARD,
    DOC,
    FILE,
    PAGES,
    PAGES_MOST,
    PICTURES,
    SHEET,
    SLIDES,
    SOUND,
    VIDEO,
    Busy,
    NoTool,
    Tools,
    Turns,
    describe,
    kind_of,
    read_place,
)
from ..text_out import CARRIED, CARRIED_BYTES, LINK_NAME_MOST, TWILIO_NAME_MOST, plain_name
from ..texts import (
    BODY_MAX,
    OWN,
    PAGE,
    PICTURES_KEPT_MS,
    SEND_BYTES,
    SEND_MOST,
    THREADS,
    Listener,
    ReadOnlyError,
    Refused,
    Text,
    Texts,
    number_of,
)
from ..twilio import SERVICE_SID, TEXT_SID, TwilioMessenger
from .answers import gives
from .answers.texts import CustomerText, TextCard, TextLink, TextsUnread, TextsWith, TextThread, TextThreads
from .auth import Signing, acting, powers_of

if TYPE_CHECKING:
    from collections.abc import Callable

    from ..messaging import Messenger
    from ..settings import SettingStore
    from ..sync.oplog import OpStore
    from ..sync.pgstore import PgOpStore

log = logging.getLogger(__name__)

POWER = "texts"
SHOWN = PICTURES
"""What a picture is handed to a screen as. Anything else a text carries goes as plain bytes, unless a
screen asks for it as something it can show (`MADE`)."""
MADE = {
    "sound": "audio/mpeg",
    "video": "video/mp4",
    "still": "image/jpeg",
    "page": "image/jpeg",
    "map": "image/jpeg",
}
"""What the hub makes of a file that is no picture, and what each is handed to a screen as."""
LINK = "link:"
"""What a link's preview is kept under, before the text's id, beside the pictures."""


PICTURE_TYPED = SEND_BYTES * 4 // 3 + 16
"""The most letters one picture may have as it comes from a screen (base64 of the most a text carries)."""


class FileIn(BaseModel):
    """A file to go with a text: what it is called, and what it holds as base64."""

    name: str = Field("", max_length=300)
    data: str = Field(max_length=PICTURE_TYPED)


class TextIn(BaseModel):
    staff_id: str = Field(max_length=120)
    body: str = Field("", max_length=BODY_MAX * 2)
    device: str = Field("", max_length=120)
    id: str = Field("", max_length=64)
    name: str = Field("", max_length=200)
    pictures: list[Annotated[str, Field(max_length=PICTURE_TYPED)]] = Field(default_factory=list, max_length=SEND_MOST)
    files: list[FileIn] = Field(default_factory=list, max_length=SEND_MOST)


class ReadIn(BaseModel):
    staff_id: str = Field(max_length=120)


class Needs(Signing, Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    messenger: Messenger
    settings: SettingStore
    store: OpStore | PgOpStore
    text_listener: Listener
    text_previews: Previews
    text_tools: Tools
    text_turns: Turns
    texts: Texts
    texts_way: Callable[..., Any]
    way_knocks: Knocks
    way_secret: Any


def add_texts(app: FastAPI) -> None:
    hub: Needs = app.state

    def texts() -> Texts:
        return hub.texts

    def twilio() -> TwilioMessenger | None:
        messenger = hub.messenger
        return messenger if isinstance(messenger, TwilioMessenger) else None

    def reader(staff_id: str) -> Staff:
        """Who reads or writes: whoever signed in at the screen (`pos.api.auth.acting`), when their role
        may."""
        person = acting(hub, staff_id)
        if not holds(powers_of(hub), person.role, POWER):
            raise HTTPException(403, {"error": "not_allowed", "role": person.role, "power": POWER})
        return person

    def phone_of(number: str) -> str:
        phone = number_of(number)
        if phone is None:
            raise HTTPException(422, {"error": "no_number", "message": "That is not a number a text can go to."})
        return phone

    def refused(err: Refused) -> HTTPException:
        status = 409 if err.code in ("stopped", "no_way") else 422
        return HTTPException(status, {"error": err.code, "message": err.message})

    def listening() -> dict[str, Any]:
        listener: Listener = hub.text_listener
        messenger = twilio()
        return {**listener.about(), "said": messenger.heard_fault if messenger is not None else ""}

    def way() -> TwilioWay | None:
        """Twilio's way to this hub, where it is turned on and the hub has a name on the internet."""
        found: TwilioWay | None = hub.texts_way()
        return found

    def clock() -> float:
        return float(hub.store.now_ms()) / 1000

    def sends() -> dict[str, Any]:
        """What a text of the staff's can carry: pictures where Twilio can fetch them from this hub, and
        other files where it can, or a customer's phone can by a link."""
        reached = twilio() is not None and way() is not None
        return {
            "pictures": reached,
            "most": SEND_MOST,
            "bytes": SEND_BYTES,
            "files": reached,
            "carried": list(CARRIED),
            "file_bytes": CARRIED_BYTES,
            "link_days": PICTURES_KEPT_MS // 86_400_000,
        }

    def number() -> str:
        """The number the restaurant texts from, where the account names one (a Messaging Service picks)."""
        messenger = twilio()
        if messenger is None or SERVICE_SID.fullmatch(messenger.config.sender):
            return ""
        return messenger.config.sender

    @app.get("/texts", responses=gives(TextThreads))
    def read_texts(
        staff_id: str = Query(..., max_length=120),
        q: str = Query("", max_length=120),
        limit: int = Query(THREADS, ge=1, le=THREADS),
    ) -> dict[str, Any]:
        """The conversations, the one with the newest text first."""
        reader(staff_id)
        return {
            "on": twilio() is not None,
            "number": number(),
            "listening": listening(),
            "send": sends(),
            **texts().threads(q=q, limit=limit),
        }

    @app.get("/texts/unread", responses=gives(TextsUnread))
    def read_unread(staff_id: str = Query(..., max_length=120)) -> dict[str, Any]:
        """How many conversations hold a text nobody has opened: the number on a screen's button."""
        reader(staff_id)
        return {"on": twilio() is not None, "unread": texts().store.unread()}

    @app.get("/texts/with/{number}", responses=gives(TextsWith))
    def read_thread(
        number: str,
        staff_id: str = Query(..., max_length=120),
        before_ms: int | None = Query(None, ge=0),
        limit: int = Query(PAGE, ge=1, le=PAGE),
    ) -> dict[str, Any]:
        """One conversation: its texts, the oldest first."""
        reader(staff_id)
        phone = phone_of(number)
        answer = texts().thread(phone, before_ms=before_ms, limit=limit)
        return {"on": twilio() is not None, "send": sends(), "previews": previews_on(), **answer}

    @app.post("/texts/with/{number}", responses=gives(CustomerText))
    def send_text(number: str, body: TextIn) -> dict[str, Any]:
        """A person's text to a customer: written down in the conversation and handed to Twilio. Its
        pictures and files are kept on the hub. Twilio is told where to fetch each one that goes in the
        text; a file no text carries goes as a link at the end of the words."""
        person = reader(body.staff_id)
        messenger = twilio()
        if messenger is None:
            message = "This hub has no Twilio account yet: Location, Keys and connections."
            raise HTTPException(409, {"error": "no_service", "message": message})
        out = way()
        if (body.pictures or body.files) and out is None:
            what = "A file" if body.files else "A picture"
            message = f"{what} needs the hub's way in from the internet: Location, Keys and connections."
            raise HTTPException(409, {"error": "no_way", "message": message})
        if len(body.pictures) + len(body.files) > SEND_MOST:
            raise refused(Refused("too_many", f"A text carries {SEND_MOST} pictures and files at the most."))
        # Weighed as the letters they come as, before any is decoded: each four letters are three bytes,
        # give or take two at a picture's end (docs/security.md, "How much the hub takes").
        typed_all = [*body.pictures, *(file.data for file in body.files)]
        if sum(len(typed) // 4 * 3 - 2 for typed in typed_all) > SEND_BYTES:
            what = "pictures and files" if body.files else "pictures"
            raise refused(Refused("too_big", f"Those {what} are too big together for one text."))
        try:
            pictures = [base64.b64decode(typed, validate=True) for typed in body.pictures]
        except (binascii.Error, ValueError):
            message = "That picture did not arrive whole. Try it again."
            raise HTTPException(422, {"error": "bad_picture", "message": message}) from None
        try:
            files = [(file.name, base64.b64decode(file.data, validate=True)) for file in body.files]
        except (binascii.Error, ValueError):
            message = "That file did not arrive whole. Try it again."
            raise HTTPException(422, {"error": "bad_file", "message": message}) from None
        try:
            text, new = texts().compose(
                number,
                body.body,
                by_id=person.staff_id,
                by_name=person.name,
                device=body.device,
                text_id=body.id,
                name=body.name,
                pictures=pictures,
                files=files,
                link=None if out is None else out.file_link,
            )
        except Refused as err:
            raise refused(err) from err
        except ReadOnlyError as err:
            raise HTTPException(503, {"error": "read_only"}) from err
        if new:
            # Twilio fetches what goes in the text; a file that went as a link is in the words already
            media = (
                ()
                if out is None
                else tuple(
                    out.picture_url(text.text_id, n, clock())
                    for n, carried in enumerate(text.pictures)
                    if not carried.link
                )
            )
            messenger.deliver(text.text_id, text.phone, text.body, media)
        return text.as_json()

    @app.post("/texts/with/{number}/read", responses=gives(TextThread))
    def mark_read(number: str, body: ReadIn) -> dict[str, Any]:
        """Somebody opened the conversation: what the customer wrote in it is read, for everybody."""
        person = reader(body.staff_id)
        phone = phone_of(number)
        try:
            thread = texts().read(phone, by=person.name)
        except ReadOnlyError as err:
            raise HTTPException(503, {"error": "read_only"}) from err
        if thread is None:
            raise HTTPException(404, {"error": "unknown_thread", "message": "There are no texts with this number."})
        return thread.as_json()

    def previews_on() -> dict[str, bool]:
        """Whether the hub looks at the links in a text, and whether it draws a place's small map."""
        held = hub.settings.get("text_previews")
        return {"links": held.get("links") is True, "maps": held.get("maps") is True}

    def keep(under: str, n: int, kind: str, data: bytes) -> None:
        try:
            texts().store.keep_picture(under, n, kind, data, hub.store.now_ms())
        except (ReadOnlyError, psycopg.Error, db.Closed):
            pass  # a standby keeps nothing, nor a database that is away: the picture is shown all the same

    def carried(text_id: str, n: int) -> tuple[Text, str]:
        """A text and what its file number `n` is kept under: 404 where there is no such file."""
        text = texts().store.get(text_id)
        if text is None or not 0 <= n < len(text.pictures):
            raise HTTPException(404, {"error": "unknown_picture", "message": "There is no such picture."})
        own = not text.pictures[n].sid  # the hub's own: Twilio's name for it was never asked
        return text, (f"{OWN}{text.text_id}" if own else text.sid)

    def fetched(text: Text, under: str, n: int) -> tuple[str, bytes]:
        """A file a text carries, as it came: what it says it is, and its bytes. A customer's is Twilio's
        to keep: the hub fetches it the first time somebody looks. One the staff sent is on the hub, and
        fetched from Twilio once it is there no longer."""
        store = texts().store
        kept = store.picture(under, n) if under else None
        if kept is None and text.pictures[n].link:
            # it went as a link and never to Twilio: once the hub keeps it no longer, nobody has it
            message = "The hub keeps a file it sent for a month, and this one is older."
            raise HTTPException(404, {"error": "unknown_picture", "message": message})
        if kept is None:
            messenger = twilio()
            named = text.pictures[n].sid
            if not named and text.sid and messenger is not None:
                listed = messenger.pictures_of(text.sid) or []
                named = listed[n].sid if n < len(listed) else ""
            kept = messenger.picture(text.sid, named) if messenger is not None and text.sid and named else None
            if kept is None:
                raise HTTPException(502, {"error": "not_fetched", "message": "Twilio did not hand the picture over."})
            keep(under, n, kept[0], kept[1])
        return kept

    def made(under: str, n: int, what: str, make: Callable[[], tuple[str, bytes] | None]) -> tuple[str, bytes]:
        """What the hub made of a file (`what`: `sound`, `page3`, `card`), made now where it was not yet
        and kept beside the file. Two screens that ask in the same moment have it made once."""
        store = texts().store
        name = f"{under}~{what}"
        turns: Turns = hub.text_turns
        with turns.of(f"{name}/{n}"):
            kept = store.picture(name, n) if under else None
            if kept is not None:
                return kept
            try:
                found = make()
            except NoTool:
                message = "This hub cannot open that kind of file yet. Update the hub."
                raise HTTPException(409, {"error": "no_tool", "message": message}) from None
            except Busy:
                message = "The hub is busy with other files just now."
                raise HTTPException(409, {"error": "busy", "message": message}) from None
            if found is None:
                raise HTTPException(422, {"error": "not_read", "message": "The hub could not read that file."})
            if under:
                keep(name, n, found[0], found[1])
            return found

    @app.get("/texts/picture/{text_id}/{n}")
    def read_picture(
        text_id: str,
        n: int,
        staff_id: str = Query(..., max_length=120),
        as_: str = Query("", alias="as", max_length=12),
        page: int = Query(1, ge=1, le=PAGES_MOST),
    ) -> Response:
        """A file a text carries: a picture as it is, anything else as plain bytes, or (`as`) as what the
        hub makes of it for a screen: a sound as an MP3, a video as an MP4 or a still of it, a PDF's page
        as a JPEG."""
        reader(staff_id)
        text, under = carried(text_id, n)
        headers = {"Cache-Control": "private, max-age=86400", "X-Content-Type-Options": "nosniff"}
        if not as_:
            kind, data = fetched(text, under, n)
            return Response(data, media_type=kind if kind in SHOWN else "application/octet-stream", headers=headers)
        if as_ not in MADE:
            raise HTTPException(422, {"error": "not_read", "message": "The hub makes no such thing of a file."})
        is_ = kind_of(text.pictures[n].type)
        moving = (SOUND, VIDEO)  # a phone's voice clip often comes called a video: the file says which
        # a file is read by what it is and not by what it was called (`pos.text_media.describe`): a PDF or
        # a card that came as "some bytes", or under an Office file's name, is asked for as what it is
        unsaid = (FILE, SHEET, DOC, SLIDES)
        fits = {"sound": moving, "video": moving, "still": moving, "page": (PAGES, *unsaid), "map": (CARD, *unsaid)}
        if is_ not in fits[as_]:
            raise HTTPException(422, {"error": "not_read", "message": "That file is not one of those."})
        if as_ == "map" and not previews_on()["maps"]:
            message = "This location draws no maps for texts: Location, Texts."
            raise HTTPException(409, {"error": "off", "message": message})
        tools: Tools = hub.text_tools

        def make() -> tuple[str, bytes] | None:
            data = fetched(text, under, n)[1]
            if as_ == "page":
                out = tools.page(data, page)
            elif as_ == "map":
                place = read_place(data, place_of=place_of)
                looker: Previews = hub.text_previews
                out = None if place is None else looker.map_of(place[0], place[1])
            else:
                out = {"sound": tools.sound, "video": tools.video, "still": tools.still}[as_](data)
            return None if out is None else (MADE[as_], out)

        kind, data = made(under, n, f"page{page}" if as_ == "page" else as_, make)
        return Response(data, media_type=kind, headers=headers)

    @app.get("/texts/card/{text_id}/{n}", responses=gives(TextCard))
    def read_card(text_id: str, n: int, staff_id: str = Query(..., max_length=120)) -> dict[str, Any]:
        """What a file that is no picture is, read by the hub: a sound or a video and how long, a contact,
        a place, an invitation, words, a PDF's pages, a spreadsheet's cells; `file` for what the hub cannot
        read."""
        reader(staff_id)
        text, under = carried(text_id, n)
        is_ = kind_of(text.pictures[n].type)
        tools: Tools = hub.text_tools

        def make() -> tuple[str, bytes] | None:
            data = fetched(text, under, n)[1]
            found = describe(is_, data, tools, place_of=place_of, here=localtime.zone())
            return "application/json", json.dumps(found).encode()

        # `card2`: what was read before the hub read Office files, and looked at what a file is, is read
        # again
        answer: dict[str, Any] = json.loads(made(under, n, "card2", make)[1])
        return answer

    def linked(text_id: str, n: int) -> tuple[Text, str]:
        """A text and its link number `n`: 404 where there is none, 409 where previews are off."""
        text = texts().store.get(text_id)
        links = [] if text is None else text.links()
        if text is None or not 0 <= n < len(links):
            raise HTTPException(404, {"error": "unknown_link", "message": "There is no such link."})
        if not previews_on()["links"]:
            message = "This location does not look at the links in texts: Location, Texts."
            raise HTTPException(409, {"error": "off", "message": message})
        return text, links[n]

    def preview(text: Text, url: str, n: int) -> dict[str, Any]:
        """What a link leads to, looked at now where it was not yet, and kept a month beside the pictures."""
        store = texts().store
        under = f"{LINK}{text.text_id}"
        maps = previews_on()["maps"]
        turns: Turns = hub.text_turns
        with turns.of(f"{under}/{n}"):
            kept = store.picture(under, n)
            if kept is not None:
                try:
                    found: dict[str, Any] = json.loads(kept[1])
                except ValueError:
                    found = {}
                # kept for this very link, and with its map where maps are drawn now
                if found.get("url") == url and (found.get("mapped", True) or not maps):
                    return found
            looker: Previews = hub.text_previews
            looked = looker.of(url, maps=maps)
            if looked is None:
                return {"is": "none", "url": url}
            found, image = looked
            if found.get("is") == "place":
                found["mapped"] = maps or found.get("lat") is None
            keep(under, n, "application/json", json.dumps(found).encode())
            if image is not None:
                keep(f"{under}~image", n, "image/jpeg", image)
            return found

    @app.get("/texts/link/{text_id}/{n}", responses=gives(TextLink))
    def read_link(text_id: str, n: int, staff_id: str = Query(..., max_length=120)) -> dict[str, Any]:
        """What a link in a text leads to: a video, a place or a page; `none` for one the hub cannot show."""
        reader(staff_id)
        text, url = linked(text_id, n)
        found = preview(text, url, n)
        if found.get("is") == "place" and not previews_on()["maps"]:
            found = {**found, "image": False}
        return {key: value for key, value in found.items() if key != "mapped"}

    @app.get("/texts/link/{text_id}/{n}/image")
    def read_link_image(text_id: str, n: int, staff_id: str = Query(..., max_length=120)) -> Response:
        """The picture that goes with a link: a video's still, a page's picture, a place's small map."""
        reader(staff_id)
        text, url = linked(text_id, n)
        found = preview(text, url, n)
        kept = texts().store.picture(f"{LINK}{text.text_id}~image", n) if found.get("image") else None
        if kept is None or (found.get("is") == "place" and not previews_on()["maps"]):
            raise HTTPException(404, {"error": "unknown_picture", "message": "There is no picture for that link."})
        return Response(
            kept[1],
            media_type="image/jpeg",
            headers={"Cache-Control": "private, max-age=86400", "X-Content-Type-Options": "nosniff"},
        )

    # --- Twilio's own calls, which come through the push door (`pos.online.twilio_way`) ---------------------------

    def held(word: str) -> dict[str, str] | None:
        """The hub's word for Twilio and its second secret, where the call's path carries that word."""
        secret: dict[str, str] | None = hub.way_secret
        return secret if secret and same(word, secret["key"]) else None

    def from_twilio(what: str, fields: list[tuple[str, str]], given: str | None) -> bool:
        """Whether a call about a text is Twilio's own, by the signature it puts on its calls. That can be
        checked with an account that is used with its Auth Token: the call must then be signed for this
        hub's own address for that call and for exactly what it carries. An account that is used with an
        API key cannot check it, and goes on as before: nothing of a call is believed but a text's name."""
        messenger = twilio()
        if messenger is None or messenger.config.key_sid:
            return True
        found = way()
        if found is None:
            return False  # the hub has no name on the internet: no address of its own was signed
        url = found.text_url if what == "text" else found.status_url
        return signed(messenger.config.secret, url, fields, given)

    async def called(word: str, what: str, request: Request, background: BackgroundTasks) -> Response:
        knocks: Knocks = hub.way_knocks
        if held(word) is None:
            # A try of the hub's own way in from outside carries a word made for that one call where the
            # hub's word would be, so that the hub's word goes nowhere (`pos.online.wayin`).
            if what == "text" and hub.way_secret and knocks.came(word):
                return Response(TWIML, media_type="text/xml")
            return Response(status_code=404)
        said = request.headers.get("content-length", "")
        if said.isdigit() and int(said) > CALL_MOST:
            return Response(status_code=413)
        raw = await request.body()
        if len(raw) > CALL_MOST:
            return Response(status_code=413)
        fields = parse_qsl(raw.decode("utf-8", "replace"), keep_blank_values=True)
        form = dict(fields)
        knock = form.get("Knock")
        if knock and knocks.came(knock):
            # the hub's own try of the way in, at its door: nothing is asked of Twilio for it
            return Response(TWIML, media_type="text/xml")
        # the hub's own address is a setting, read from the database: on a thread, never on the server's loop
        if not await run_in_threadpool(from_twilio, what, fields, request.headers.get("x-twilio-signature")):
            return Response(status_code=403)
        sid = form.get("MessageSid") or form.get("SmsSid") or ""
        if TEXT_SID.fullmatch(sid):
            listener: Listener = hub.text_listener
            # Twilio is answered first and asked after: it waits for nobody, and nothing of its call is
            # believed but which text it is about
            background.add_task(listener.hear, sid)
        return Response(TWIML, media_type="text/xml")

    @app.post("/twilio/{word}/text", include_in_schema=False)
    async def twilio_says_a_text_came(word: str, request: Request, background: BackgroundTasks) -> Response:
        """Twilio's call the moment a text comes to the restaurant's number."""
        return await called(word, "text", request, background)

    @app.post("/twilio/{word}/status", include_in_schema=False)
    async def twilio_says_what_became(word: str, request: Request, background: BackgroundTasks) -> Response:
        """Twilio's call when a text the restaurant sent was sent on, delivered, read or not delivered."""
        return await called(word, "status", request, background)

    @app.api_route(
        "/twilio/{word}/media/{text_id}/{n}/{until}/{mark}", methods=["GET", "HEAD"], include_in_schema=False
    )
    def twilio_fetches_a_picture(word: str, text_id: str, n: int, until: int, mark: str, request: Request) -> Response:
        """A picture of a text the staff are sending, for Twilio, which was given this address for it.
        Twilio asks with `HEAD` first: that is answered with what the picture is and how much it weighs,
        and the picture itself is not sent."""
        secret = held(word)
        if secret is None or not TwilioWay("", secret["key"], secret["seal"]).good(text_id, n, until, mark, clock()):
            return Response(status_code=404)
        kept = texts().sent_picture(text_id, n)
        if kept is None:
            return Response(status_code=404)
        headers = {"Cache-Control": "private, no-store", "X-Content-Type-Options": "nosniff"}
        text = texts().store.get(text_id)
        called = text.pictures[n].name if text is not None and 0 <= n < len(text.pictures) else ""
        if called:
            # a file goes under its name, in the few letters Twilio takes of one
            headers["Content-Disposition"] = f'attachment; filename="{plain_name(called, TWILIO_NAME_MOST, kept[0])}"'
        if request.method == "HEAD":
            return Response(b"", media_type=kept[0], headers={**headers, "Content-Length": str(len(kept[1]))})
        return Response(kept[1], media_type=kept[0], headers=headers)

    # --- a customer's own call, which comes through the push door too (`pos.online.file_links`) -------------------

    @app.api_route("/f/{token}/{name}", methods=["GET", "HEAD"], include_in_schema=False)
    def customer_fetches_a_file(token: str, name: str, request: Request) -> Response:
        """The file a link in a text leads to, for whoever has the link: a customer's phone. The name in
        the address is for the person who reads the link; the token alone says which file. Not found for a
        token the hub did not make, one that ran out, and a file the hub keeps no longer."""
        secret: dict[str, str] | None = hub.way_secret
        if not secret or not good(link_key(secret["seal"]), token, clock()):
            return Response(status_code=404)
        found = texts().linked_file(token)
        if found is None:
            return Response(status_code=404)
        called, kind, data = found
        shown = "inline" if kind == "application/pdf" else "attachment"
        headers = {
            "Cache-Control": "private, no-store",
            "X-Content-Type-Options": "nosniff",
            "Content-Security-Policy": "sandbox; default-src 'none'",
            "Content-Disposition": f'{shown}; filename="{plain_name(called, LINK_NAME_MOST, kind)}"',
        }
        if request.method == "HEAD":
            return Response(b"", media_type=kind, headers={**headers, "Content-Length": str(len(data))})
        return Response(data, media_type=kind, headers=headers)
