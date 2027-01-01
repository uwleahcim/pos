"""Every setting a hub takes from outside its database, in one list (docs/hub-settings.md).

A setting of this kind is a name in the surroundings of a process: `POS_SECRET`, `POS_TIMEZONE`, `DATABASE_URL`.
There are some eighty: the backend reads most with `os.environ`, the compose file takes a few for itself
(how much memory the API may use), and `hubctl` reads others out of `/opt/pos/.env`.
Until this page they were written down where each was thought of: a comment in `infra/hub/env.example`, a
line of a feature's guide, a docstring. Nothing said which of them a line in the hub's file can change at
all, and for ten the answer was "none, whatever the guide says" (the audit of 2026-12-08, its first finding;
`test_compose.py` holds those ten now).

This module is the list and what holds it. What a setting *says* is written here by hand (`SAID`), a line
each. Everything else on the page is found: which module reads the name, whether the compose file hands it to
a service out of the hub's file, sets it itself or does neither, who writes it there, and whether
`env.example` shows it. So a new `os.environ.get("POS_...")` fails a test until it has a line here, a name
nothing reads any more fails one until its line is gone, and a setting the backend reads that a hub's file
cannot reach is on a list that somebody put it on (`NOT_FROM_THE_FILE`).

    POS_SETTINGS_WRITE=1 pytest tests/hub/test_settings_list.py

writes the page again; read the difference before it is committed. Nothing here needs Docker: the compose
file is read as the YAML it is.
"""

from __future__ import annotations

import ast
import os
import re
import textwrap
from dataclasses import dataclass, field
from pathlib import Path

import yaml

from pos.keys import SLOTS

from .rig import HUB, REPO

PAGE = REPO / "docs" / "hub-settings.md"
SOURCE = REPO / "backend" / "src" / "pos"
NAME = re.compile(r"POS_[A-Z0-9_]+|DATABASE_URL")
FILE = "`/opt/pos/.env`"

# --- what each setting says, by hand ----------------------------------------------------------------------

HUB_ITSELF = "The hub itself"
CALLERS = "Who may call the hub"
STAFF = "Staff and sign-in"
MENU = "The menu, the floor and the prices"
PRINTING = "Printing"
PHONES = "Phones"
MAPS = "Maps and delivery"
ONLINE = "Online orders and texts"
OLD_POS = "The old DOS POS"

SAID: dict[str, tuple[str, str]] = {
    # --- the hub itself ---
    "POSTGRES_PASSWORD": (HUB_ITSELF, "The database's password. The compose file puts it into `DATABASE_URL`."),
    "DATABASE_URL": (
        HUB_ITSELF,
        "Where the hub's PostgreSQL is. Without it the backend keeps everything in memory, as a laptop and the "
        "tests do.",
    ),
    "POS_NODE": (
        HUB_ITSELF,
        "The hub's name (`pos-hub1`): what `/health` and the screens' feed call it, and a name on its certificate.",
    ),
    "POS_MACHINE_DIR": (
        HUB_ITSELF,
        "The folder the hub's watch leaves its note in: how full the disk is, how old the last backup is, when the "
        "hub was started again. Without it nobody is told of the machine.",
    ),
    "POS_SECRET": (
        HUB_ITSELF,
        "256 random bits, the same on every hub of a location: sign-in tokens are signed with it, the keys typed "
        "in the app are sealed with it, and the location's certificate authority is made from it. Without it a "
        "hub makes a secret of its own (`POS_KEYS_FILE`).",
    ),
    "POS_KEYS_FILE": (
        HUB_ITSELF,
        "The file a hub keeps its own secret in when it has no `POS_SECRET` (`/keys/vault.key`, on the `pos-keys` "
        "volume).",
    ),
    "POS_TIMEZONE": (
        HUB_ITSELF,
        "The restaurant's time zone: the day that order numbers, reports and the time clock count through. "
        "The hub's own machine is put on it, where it was left on UTC.",
    ),
    "POS_LOCATION": (
        HUB_ITSELF,
        "What the restaurant is called in a text to a customer. A hub without it names no restaurant there.",
    ),
    "POS_DB_POOL": (HUB_ITSELF, "The most connections the hub's one pool opens to the database (16 unless set)."),
    "POS_API_MEMORY": (HUB_ITSELF, "The most memory the API's container may take."),
    "POS_DB_MEMORY": (HUB_ITSELF, "The most memory the database's container may take."),
    "POS_BACKUPS_KEEP": (HUB_ITSELF, "How many backups `hubctl backup` leaves in `/var/backups/pos` (14 unless set)."),
    "COMPOSE_PROFILES": (
        HUB_ITSELF,
        "Which of the optional services Docker Compose runs: `pbx` for the tunnel to the PBX, `oldpos` for the "
        "cable from the old DOS POS. Docker Compose reads it from the hub's file by itself.",
    ),
    # --- who may call the hub ---
    "POS_API_FROM": (
        CALLERS,
        "The networks the firewall lets reach the API's ports (`172.19.1.0/24,10.27.1.0/24`); `hubctl firewall on` "
        "writes it and puts it in force.",
    ),
    "POS_ALLOWED_ORIGINS": (
        CALLERS,
        "The websites a browser may let call the hub, comma-separated (`https://tools.example`). Empty on a "
        "restaurant's hub: the apps are not web pages and need none.",
    ),
    "POS_UNSIGNED_SCREENS": (
        CALLERS,
        "`1` for the days of a change-over: screens with an app older than the sign-in token act as they did. It "
        "holds for seven days from the first start that saw it.",
    ),
    "POS_TLS_NAMES": (
        CALLERS,
        "The names and addresses the hub's https certificate is for. `hubctl` works them out from the hub's "
        "name, its addresses and `POS_TLS_ALSO`.",
    ),
    "POS_TLS_ALSO": (
        CALLERS,
        "More names or addresses for the certificate than the hub has by itself, comma-separated; `sudo hubctl "
        "tls names` after a change.",
    ),
    "POS_TLS_DIR": (CALLERS, "The folder the hub keeps its certificate and key in (`/keys/tls`)."),
    # --- staff and sign-in ---
    "POS_STAFF": (
        STAFF,
        "The staff as the hub's file names them (`o1:Owner:owner:0000`, comma-separated), read until the staff are "
        "changed in the app. `bootstrap.sh` writes the owner.",
    ),
    "POS_STAFF_WATCH_SECONDS": (
        STAFF,
        "How often the hub looks whether the stored staff are still the ones it has in force, and puts them in "
        "force when not: a change made on the location's other hub (60 seconds unless set, never under half a "
        "second).",
    ),
    "POS_DEMO": (STAFF, "`1` on a bench or a show hub only: the demo staff's PINs from the guide sign in."),
    "POS_PHOTOS_DIR": (STAFF, "The folder the event photos are files in. Without it they are kept in memory."),
    "POS_PHOTOS_DAYS": (STAFF, "How many days an event photo is kept (30 unless set, 90 at the most)."),
    "POS_PHOTOS_KEEP": (STAFF, "How many event photos are kept (100000 unless set, 10000000 at the most)."),
    "POS_FACE_MODELS": (STAFF, "The folder the face models are in (`/app/models`, where the image has them)."),
    "POS_FACE_DETECTOR": (STAFF, "The model file that finds a face in a frame (`det_500m.onnx`)."),
    "POS_FACE_RECOGNIZER": (STAFF, "The model file that turns a face into its 512 numbers (`w600k_r50.onnx`)."),
    "POS_FACE_THRESHOLD": (STAFF, "How alike a frame and a person's enrolled views must be to be theirs (0.45)."),
    "POS_FACE_STRONG": (
        STAFF,
        "How alike they must be to sign in on one frame (0.60). Below it, two frames in a row must agree.",
    ),
    "POS_FACE_VERIFY": (
        STAFF,
        "The fewest seconds between two recognisings of the face of whoever is signed in (3.0).",
    ),
    "POS_FACE_THREADS": (STAFF, "How many threads the recognising may take (four, or as many as the hub has cores)."),
    # --- the menu, the floor and the prices ---
    "POS_MENU": (
        MENU,
        "The menu an empty database is seeded from: `gloriafood` (the default), `restaurant`, `example`, or the "
        "path of an export or a workbook. From then on the database is the menu.",
    ),
    "POS_FLOOR": (
        MENU,
        "A JSON file with the floor plan the hub starts with (the bundled `floor/data/floor.json` otherwise). A "
        "plan drawn in the floor editor stands in for it.",
    ),
    "POS_TAX_PROFILE": (
        MENU,
        "A JSON file with the location's tax profile. Without one: Massachusetts with Winchester's local option.",
    ),
    "POS_PRICING": (
        MENU,
        "A JSON file with the rules for discounts, comps and service charges. Without one: this restaurant's own.",
    ),
    # --- printing ---
    "POS_PRINTERS": (
        PRINTING,
        "The printers, as `name=host[:port][/dialect]`, comma-separated. A start only: once printers are saved in "
        "the app, the saved ones are the printers. `hubctl printers` writes it.",
    ),
    "POS_PRINT_DIRECT": (
        PRINTING,
        "`0` keeps a backend from writing to the printers itself and leaves each job for a screen to carry, which "
        "is for a backend that cannot reach the restaurant's printers. A hub prints itself.",
    ),
    "POS_CJK_FONT": (
        PRINTING,
        "A font file with Chinese in it, for tickets printed as a picture. Without it the first font the machine "
        "has out of a short list.",
    ),
    # --- phones ---
    "POS_PBX_SSH": (
        PHONES,
        "`user@host` of the PBX, for the SSH tunnel that brings its manager interface to the hub. `hubctl pbx "
        "link` writes it.",
    ),
    "POS_AMI_HOST": (
        PHONES,
        "Where the PBX's manager interface answers (`pbx`, the tunnel, on a hub). Without it the hub watches no "
        "desk phones.",
    ),
    "POS_AMI_PORT": (PHONES, "Its port. Where nothing names one: 5038, or 5039 with `POS_AMI_TLS`."),
    "POS_AMI_USER": (PHONES, "The manager-interface user the hub signs in as (`pos`)."),
    "POS_AMI_SECRET": (PHONES, "That user's secret. `hubctl pbx link` asks for it and never shows it."),
    "POS_AMI_TLS": (PHONES, "`1` when the manager interface is reached over TLS and not through the tunnel."),
    "POS_PBX_RECORDINGS": (
        PHONES,
        "`user@host` of the PBX the recorded calls are fetched from. `hubctl pbx recordings link` writes it.",
    ),
    "POS_PBX_RECORDINGS_DIR": (PHONES, "The folder with the key and host key for that (`/pbx-recordings`)."),
    "POS_RECORDINGS_CACHE": (
        PHONES,
        "Where a recording somebody listened to is kept. Without it the machine's folder for passing things.",
    ),
    "POS_APNS_KEY": (PHONES, "The file with Apple's push key, for waking a locked iPhone or iPad when a call comes."),
    "POS_APNS_KEY_ID": (PHONES, "That key's id."),
    "POS_APNS_TEAM_ID": (PHONES, "The Apple developer team the key belongs to."),
    "POS_APNS_BUNDLE_ID": (PHONES, "The app the pushes are for."),
    # --- maps and delivery ---
    "POS_MAPS": (MAPS, "Which map service a delivery's distance is asked of (`geocodio` unless set)."),
    "POS_MAPS_KEY": (MAPS, "That service's key. Without one no distance is looked up. `hubctl maps key` writes it."),
    "POS_MAPS_URL": (MAPS, "Another address for that service than its own, for a test."),
    "POS_MAPS_DAILY": (MAPS, "The most it is asked in a day (500 unless set)."),
    "POS_MAPS_GOOGLE_KEY": (
        MAPS,
        "Google Maps' key: the second service, asked when the first gives no distance, and for live traffic and "
        "the list of addresses where those are on. `hubctl maps google` writes it.",
    ),
    "POS_MAPS_GOOGLE_DAILY": (MAPS, "The most Google is asked for a distance in a day (100 unless set)."),
    "POS_MAPS_GOOGLE_URL": (MAPS, "Another address for Google's routes than its own, for a test."),
    "POS_MAPS_PLACES_URL": (MAPS, "Another address for Google's list of addresses than its own, for a test."),
    "POS_MAPS_TRAFFIC_DAILY": (MAPS, "The most Google is asked about the roads right now in a day (150 unless set)."),
    "POS_MAPS_SUGGEST_MONTHLY": (
        MAPS,
        "The most Google is asked for a list of addresses in a month (9500 unless set).",
    ),
    "POS_MAPS_SUGGEST_TYPES": (
        MAPS,
        "The kinds of place Google's list offers, comma-separated (street addresses, premises and routes unless "
        "set; `all` for every kind).",
    ),
    "POS_MAPS_MAPBOX_KEY": (MAPS, "Mapbox's key, for the list of addresses and the drive."),
    "POS_MAPS_MAPBOX_MONTHLY": (MAPS, "The most Mapbox is asked for the list in a month (95000 unless set)."),
    "POS_MAPS_MAPBOX_ROUTES_DAILY": (
        MAPS,
        "The most Mapbox is asked how far a delivery goes in a day (500 unless set).",
    ),
    "POS_MAPS_MAPBOX_TRAFFIC_DAILY": (
        MAPS,
        "The most Mapbox is asked about the drive right now in a day (500 unless set).",
    ),
    "POS_MAPS_MAPBOX_URL": (MAPS, "Another address for Mapbox than its own, for a test."),
    "POS_MAPS_AZURE_KEY": (MAPS, "Azure Maps' key, for the same two."),
    "POS_MAPS_AZURE_MONTHLY": (MAPS, "The most Azure Maps is asked for the list in a month (47500 unless set)."),
    "POS_MAPS_AZURE_ROUTES_DAILY": (
        MAPS,
        "The most Azure Maps is asked how far a delivery goes in a day (15 unless set).",
    ),
    "POS_MAPS_AZURE_TRAFFIC_DAILY": (
        MAPS,
        "The most Azure Maps is asked about the drive right now in a day (15 unless set).",
    ),
    "POS_MAPS_AZURE_URL": (MAPS, "Another address for Azure Maps than its own, for a test."),
    "POS_MAP_TILES": (
        MAPS,
        "Where the squares of the small map in a text's link preview come from (OpenStreetMap's unless set).",
    ),
    # --- the old DOS POS ---
    "POS_OLDPOS_DIR": (
        OLD_POS,
        "Where the mirror of the old DOS POS's order file is. With it the API puts the orders the old POS's relay "
        "sends on this POS; without it, it looks at nothing. `hubctl oldpos on` writes it (`/oldpos`).",
    ),
    "POS_OLDPOS_PORT": (
        OLD_POS,
        "The hub's serial port the cable from the old POS's network is on, best by its `/dev/serial/by-id` name. "
        "`hubctl oldpos on` writes it.",
    ),
    "POS_OLDPOS_BAUD": (OLD_POS, "That cable's speed, the same as the relay's `BAUD=` (38400 unless set)."),
    "POS_OLDPOS_FOLDER": (
        OLD_POS,
        "The old POS's `WELLGIN` folder on this computer, where its DOSBox-X stations keep the day's file. Mounted "
        "read-only into `oldpos-folder`, which reads it in place of the cable. `hubctl oldpos on <folder>` writes it.",
    ),
    "POS_OLDPOS_GID": (
        OLD_POS,
        "The group of that folder, which `oldpos-folder` is given so that it may read the stations' files. "
        "`hubctl oldpos on <folder>` writes it.",
    ),
    "POS_OLDPOS_PRINT": (
        OLD_POS,
        "`off`: the old POS's orders go on this POS and print nothing here, because the old POS prints its own. "
        "`on` (unless set): they print here. `hubctl oldpos on <folder>` writes `off`; `hubctl oldpos print` "
        "changes it.",
    ),
    # --- online orders and texts ---
    "POS_GLORIAFOOD_KEY": (
        ONLINE,
        "The key the hub asks GloriaFood for new orders with. `hubctl online key` writes it.",
    ),
    "POS_GLORIAFOOD_PUSH_KEY": (
        ONLINE,
        "The key GloriaFood's own pushes of an order carry. The push door is shut until the hub has one. `hubctl "
        "online push key` writes it.",
    ),
    "POS_DOOR_BIND": (
        ONLINE,
        "Where the push door listens: the hub itself unless set; `0.0.0.0` opens it to the restaurant's network.",
    ),
    "POS_DOOR_TO": (ONLINE, "Where the push door hands a push on to: the API."),
    "POS_DOOR_URL": (ONLINE, "The push door as the API reaches it (`http://door:8090`)."),
    "POS_DOOR_DIR": (ONLINE, "The folder the API tells the door of its key in (`/door`)."),
    "POS_TUNNEL_TOKEN": (
        ONLINE,
        "A Cloudflare Tunnel's token, the built-in way in for those pushes. `hubctl online tunnel token` writes it.",
    ),
    "POS_TUNNEL_DIR": (ONLINE, "The folder the API leaves the tunnel its token in (`/tunnel`)."),
    "POS_TUNNEL_IMAGE": (
        ONLINE,
        "Another image to take Cloudflare's tunnel program from at `hubctl update` than the version "
        "`backend/Dockerfile` names.",
    ),
    "POS_MESSAGING": (
        ONLINE,
        "Names no texting service any more: Twilio is typed in the app, and anything but `log` here is warned "
        "about at the start.",
    ),
}

GROUPS = (HUB_ITSELF, CALLERS, STAFF, MENU, PRINTING, PHONES, MAPS, ONLINE, OLD_POS)

# What the backend reads and the compose file hands to no service: a line for one of these in /opt/pos/.env
# changes nothing on a hub. Each is here because somebody looked. Most say where the image or the compose
# file has put something (a folder, a model file, the door's address) and are for a laptop and the tests;
# the four files of the menu, the floor, the taxes and the prices have no way onto a hub at all yet, and a
# hub runs on what the database and the backend's own defaults hold. A setting that should be set on a hub
# gets a line in infra/hub/docker-compose.yml, and leaves this list.
NOT_FROM_THE_FILE = {
    "POS_CJK_FONT",
    "POS_DOOR_DIR",
    "POS_DOOR_URL",
    "POS_FACE_DETECTOR",
    "POS_FACE_MODELS",
    "POS_FACE_RECOGNIZER",
    "POS_FACE_STRONG",
    "POS_FACE_THREADS",
    "POS_FACE_THRESHOLD",
    "POS_FACE_VERIFY",
    "POS_FLOOR",
    "POS_KEYS_FILE",
    "POS_MAPS_AZURE_URL",
    "POS_MAPS_GOOGLE_URL",
    "POS_MAPS_MAPBOX_URL",
    "POS_MAPS_PLACES_URL",
    "POS_MAPS_URL",
    "POS_MAP_TILES",
    "POS_MENU",
    "POS_PBX_RECORDINGS_DIR",
    "POS_PRICING",
    "POS_TAX_PROFILE",
    "POS_TLS_DIR",
    "POS_TUNNEL_DIR",
}

# --- what is found --------------------------------------------------------------------------------------


def module_of(path: Path) -> str:
    parts = path.relative_to(SOURCE).with_suffix("").parts
    return ".".join(("pos", *(part for part in parts if part != "__init__")))


def read_by_the_backend() -> tuple[dict[str, set[str]], dict[str, set[str]]]:
    """The names the backend's code spells out, each with the modules that do, and the ones it puts together
    (`f"POS_MAPS_{name.upper()}_ROUTES_DAILY"`), as a pattern each. A name in a docstring or a comment is
    words about a setting and not a reading of it, and is left out."""
    spelled: dict[str, set[str]] = {}
    put_together: dict[str, set[str]] = {}
    for path in sorted(SOURCE.rglob("*.py")):
        tree = ast.parse(path.read_text(encoding="utf-8"))
        words = {
            id(node.value)
            for node in ast.walk(tree)
            if isinstance(node, ast.Expr) and isinstance(node.value, ast.Constant)
        }
        for node in ast.walk(tree):
            if isinstance(node, ast.JoinedStr):
                pieces = [
                    re.escape(part.value) if isinstance(part, ast.Constant) else "[A-Z0-9]+" for part in node.values
                ]
                words.update(id(part) for part in node.values)
                if isinstance(node.values[0], ast.Constant) and str(node.values[0].value).startswith("POS_"):
                    put_together.setdefault("".join(pieces), set()).add(module_of(path))
        for node in ast.walk(tree):
            if isinstance(node, ast.Constant) and isinstance(node.value, str) and id(node) not in words:
                if NAME.fullmatch(node.value):
                    spelled.setdefault(node.value, set()).add(module_of(path))
    return spelled, put_together


@dataclass
class Found:
    """What the repository says of one name."""

    name: str
    modules: set[str] = field(default_factory=set)  # the backend's modules that read it
    from_file: dict[str, str] = field(default_factory=dict)  # service -> what it gets when the file is silent
    needed: bool = False  # the compose file refuses to start without it
    fixed: dict[str, str] = field(default_factory=dict)  # service -> the value the compose file sets itself
    compose_itself: bool = False  # the compose file takes it for something that is no service's setting
    hubctl_reads: bool = False
    hubctl_writes: bool = False
    bootstrap_writes: bool = False
    in_the_app: bool = False
    shown: bool = False  # in env.example

    @property
    def backend_only(self) -> bool:
        """Read by the backend, and nothing on a hub gives it a value."""
        return bool(self.modules) and not (self.from_file or self.fixed)


def found() -> dict[str, Found]:
    spelled, put_together = read_by_the_backend()
    compose_text = (HUB / "docker-compose.yml").read_text(encoding="utf-8")
    services = yaml.safe_load(compose_text)["services"]
    hubctl = (HUB / "hubctl").read_text(encoding="utf-8")
    bootstrap = (HUB / "bootstrap.sh").read_text(encoding="utf-8")
    example = (HUB / "env.example").read_text(encoding="utf-8")

    taken = set(re.findall(r"\$\{([A-Z][A-Z0-9_]*)", compose_text))  # every ${NAME...} of the compose file
    hubctl_reads = set(re.findall(r"\benv_get ([A-Z][A-Z0-9_]*)", hubctl))
    hubctl_writes = set(re.findall(r"\benv_set ([A-Z][A-Z0-9_]*)", hubctl))
    bootstrap_writes = set(re.findall(r"(?:['^]|\\n)([A-Z][A-Z0-9_]*)=", bootstrap))
    shown = set(re.findall(r"^#?([A-Z][A-Z0-9_]*)=", example, re.M))
    typed = {name for slot in SLOTS.values() for name in slot.env}

    names = set(spelled) | taken | hubctl_reads | hubctl_writes | bootstrap_writes | shown | set(SAID)
    out: dict[str, Found] = {}
    for name in sorted(names):
        one = Found(name, modules=set(spelled.get(name, ())))
        for pattern, modules in put_together.items():
            if re.fullmatch(pattern, name):
                one.modules |= modules
        in_a_service = False
        for service, spec in services.items():
            for key, raw in (spec.get("environment") or {}).items():
                if key != name:
                    continue
                value = "" if raw is None else str(raw)
                asked = re.fullmatch(rf"\$\{{{name}(?::?([-?])(.*))?\}}", value, re.S)
                if asked is None:
                    one.fixed[service] = value
                else:
                    in_a_service = True
                    one.needed = one.needed or asked.group(1) == "?"
                    one.from_file[service] = (asked.group(2) or "") if asked.group(1) == "-" else ""
        one.compose_itself = name in taken and not in_a_service and name not in one.fixed
        one.hubctl_reads = name in hubctl_reads
        one.hubctl_writes = name in hubctl_writes
        one.bootstrap_writes = name in bootstrap_writes
        one.in_the_app = name in typed
        one.shown = name in shown
        out[name] = one
    return out


def put_together_by_the_backend() -> dict[str, set[str]]:
    return read_by_the_backend()[1]


# --- the page -------------------------------------------------------------------------------------------


OTHERS = {"COMPOSE_PROFILES": "Docker Compose", "POSTGRES_PASSWORD": "PostgreSQL"}
"""The two names a program that is not the hub's own takes."""
MANY = 4
"""More modules than this are counted on the page and not named: every store reads `DATABASE_URL`."""


def both(parts: list[str]) -> str:
    return " and ".join(parts) if len(parts) < 3 else ", ".join(parts[:-1]) + " and " + parts[-1]


def on_a_hub(one: Found) -> str:
    said: list[str] = []
    if one.from_file:
        services = both([f"`{service}`" for service in sorted(one.from_file)])
        unless = {value for value in one.from_file.values() if value}
        line = f"From {FILE}, to {services}"
        if one.needed:
            line += "; the hub does not start without it"
        elif unless:
            line += "; " + both([f"`{value}`" for value in sorted(unless)]) + " when the file does not say"
        said.append(line)
    for service, value in sorted(one.fixed.items()):
        said.append(f"Set by the compose file for `{service}`: `{value}`")
    if one.compose_itself:
        said.append(f"From {FILE}, taken by the compose file itself")
    if not (one.from_file or one.compose_itself):
        readers = [OTHERS[one.name]] if one.name in OTHERS else []
        if one.hubctl_reads:
            readers.append("`hubctl`")
        if readers:
            said.append(f"From {FILE}, read by {both(readers)}")
    if not said:
        return "**Not from the hub's file.**"
    return ". ".join(said) + "."


def set_by(one: Found) -> str:
    """Who puts a value for the name where a hub takes it from. A key typed in the app is not written into
    the hub's file: it is kept sealed in the database, and is in force over the line there."""
    if one.backend_only or (one.fixed and not one.from_file):
        return "Nobody on a hub"
    who = [name for name, does in (("`bootstrap.sh`", one.bootstrap_writes), ("`hubctl`", one.hubctl_writes)) if does]
    said = both(who) if who else "By hand"
    if one.in_the_app:
        said += ", or typed in the app"
    return said + ("; shown in `env.example`" if one.shown else "")


def read_by(one: Found) -> str:
    who = [f"`{module}`" for module in sorted(one.modules)]
    if len(who) > MANY:
        who = [f"{len(who)} modules of the backend"]
    if one.name in OTHERS:
        who.append(OTHERS[one.name])
    if one.compose_itself:
        who.append("the compose file")
    if one.hubctl_reads:
        who.append("`hubctl`")
    return ", ".join(who)


HEAD = """\
# Every setting of the hub, in one list

A hub takes two kinds of settings. What a manager sets in the app (the location's settings, the printers, the
staff, the keys) is kept in the hub's database and is in `docs/location-settings.md`, `docs/hub-keys.md` and
each feature's own page. This page is the other kind: the **names in the surroundings of the hub's programs**,
`POS_SECRET` and its like, which on a hub come out of `/opt/pos/.env`.

**This page is written by a test and held by it** (`backend/tests/hub/test_settings_list.py`). What a setting
says is a line kept by hand there; every other column is read out of the code, the compose file, `hubctl`,
`bootstrap.sh` and `env.example`. A name the backend starts to read, or stops reading, fails the test until
the list follows. After a change:

    cd backend && POS_SETTINGS_WRITE=1 .venv/bin/python -m pytest tests/hub/test_settings_list.py

## How a setting reaches a hub's programs

A line in `/opt/pos/.env` reaches a program only when `infra/hub/docker-compose.yml` hands it on: Docker
Compose gives a container the names its service lists and no other, and the compose file names no
`env_file`. That is what the third column says of each name:

- **From `/opt/pos/.env`, to `api`**: the compose file hands the line to that service. Where the file says
  nothing the service gets nothing, or the value named, and the backend goes by what "What it says" gives
  as "unless set".
- **Set by the compose file**: the service gets the value the compose file has, whatever the hub's file says.
- **Taken by the compose file itself**, or **read by `hubctl`**: the line is no program's setting; it
  changes how the services are run or what a `hubctl` command does.
- **Not from the hub's file**: the backend reads the name and no service is handed it, so a line in
  `/opt/pos/.env` changes nothing. It is for a laptop and the tests, or says where the image has put
  something. They are listed again at the end.

A changed line is in force after `sudo hubctl update`, which starts the services again as the file now has
them. A key that can be typed in the app is, once typed there, the one in force over the line here
(`docs/hub-keys.md`).
"""

TAIL_HEAD = """\
## What a hub's file cannot set

{count} of the names above are read by the backend and handed to no service, so on a hub each has the value
given under "What it says" and a line in `/opt/pos/.env` does not change it. The list is held by the same
test (`NOT_FROM_THE_FILE`): a new setting has to be handed on in the compose file or be put on it.
"""

NEVER_SET = """\
## What is on this page and what is not

{names} names: {backend} the backend reads, and {hub} more that only the hub's own files take. Not here: the
variables `hubctl` and `bootstrap.sh` keep for themselves while they run (`POS_HOME`, `POS_BACKUPS` and the
like), which are no setting of a hub's.
"""


def cell(text: str) -> str:
    return text.replace("|", "\\|")


def page() -> str:
    all_found = found()
    out = [HEAD]
    for group in GROUPS:
        out.append(f"## {group}\n")
        out.append("| Setting | What it says | On a hub | Set by | Read by |")
        out.append("| --- | --- | --- | --- | --- |")
        for name, (its_group, says) in SAID.items():
            if its_group != group or name not in all_found:
                continue
            one = all_found[name]
            out.append(
                f"| `{name}` | {cell(says)} | {cell(on_a_hub(one))} | {cell(set_by(one))} | {cell(read_by(one))} |"
            )
        out.append("")
    kept = sorted(name for name, one in all_found.items() if one.backend_only)
    out.append(TAIL_HEAD.format(count=len(kept)))
    out.append(textwrap.fill(", ".join(f"`{name}`" for name in kept) + ".", width=110) + "\n")
    backend = sum(1 for one in all_found.values() if one.modules)
    out.append(NEVER_SET.format(names=len(all_found), backend=backend, hub=len(all_found) - backend))
    return "\n".join(out)


# --- the tests ------------------------------------------------------------------------------------------


def test_every_setting_anything_reads_has_a_line_and_no_line_is_of_a_setting_nothing_reads():
    all_found = found()
    unsaid = sorted(set(all_found) - set(SAID))
    assert not unsaid, f"read or written somewhere, and SAID has no line for it: {unsaid}"
    nothing = sorted(
        name
        for name, one in all_found.items()
        if not (one.modules or one.from_file or one.fixed or one.compose_itself or one.hubctl_reads)
        and name not in OTHERS
    )
    assert not nothing, f"SAID has a line for it, and nothing reads it: {nothing}"


def test_a_name_the_backend_puts_together_is_on_the_list_spelled_out():
    """`f"POS_MAPS_{name.upper()}_ROUTES_DAILY"` is spelled out nowhere in the code: the list has to name
    every setting such a line reads, or the page would be silent on them."""
    for pattern, modules in put_together_by_the_backend().items():
        named = [name for name in SAID if re.fullmatch(pattern, name)]
        assert named, f"{sorted(modules)} put a name together as {pattern}, and SAID spells none of them out"


def test_every_group_is_one_the_page_has():
    assert {group for group, _ in SAID.values()} == set(GROUPS)


def test_what_the_backend_reads_and_a_hub_is_not_handed_is_on_the_list_of_those():
    """The audit's first finding, for every setting and not the ten it named: the backend read a name, the
    guide said to write it in the hub's file, and the compose file handed it to nobody."""
    kept = {name for name, one in found().items() if one.backend_only}
    new = sorted(kept - NOT_FROM_THE_FILE)
    assert not new, (
        f"the backend reads {new} and infra/hub/docker-compose.yml hands it to no service: a line in "
        "/opt/pos/.env would change nothing. Hand it on there, or put it on NOT_FROM_THE_FILE"
    )
    gone = sorted(NOT_FROM_THE_FILE - kept)
    assert not gone, f"on NOT_FROM_THE_FILE, and handed on by now or read no more: {gone}"


def test_a_setting_the_example_file_shows_can_be_set_in_the_hubs_file():
    for name, one in found().items():
        if one.shown:
            assert not one.backend_only, f"env.example shows {name}, and a line for it changes nothing on a hub"


def test_the_page_is_the_list():
    written = page()
    if os.environ.get("POS_SETTINGS_WRITE"):
        PAGE.write_text(written, encoding="utf-8")
    assert PAGE.read_text(encoding="utf-8") == written, (
        "docs/hub-settings.md is not what the code and the hub's files say now: "
        "POS_SETTINGS_WRITE=1 pytest tests/hub/test_settings_list.py writes it again"
    )
