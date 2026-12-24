"""The web dashboard: the page a browser opens at the hub's own address, and its files (docs/web-dashboard.md).

A manager types `http://<hub>:8000/dashboard` (or `https://<hub>:8443/dashboard`) into any browser on the
restaurant's network and gets one page, which shows how the hub and the night stand and changes the
location's everyday settings. Nothing is installed: the page and its files are kept beside the hub's code
(`pos/api/web/`), are part of the hub's image, and change with `hubctl update`.

- `GET /dashboard`: the page.
- `GET /dashboard/{name}`: one of its files (a style sheet, a script, a picture), by its own name and
  nothing else. 404 for a name that is no file of the dashboard, as for any path nothing serves: a name is
  looked up in the list that was read when the hub started, never on the disk.

**The files hold nothing of the restaurant.** No figure, no name and no setting is written into them: the
page asks the hub for each, with the calls the screens use, under a manager's session (`POST
/admin/session`, with the power `settings`, which no table hands out). So the page and its files are
anybody's to fetch, as the hub's own description of itself is, and what they show is the manager's alone.
They are served to a browser without a screen's key under either of the location's rules
(`pos.api.screens`: `OPEN`, `PLAIN_OPEN`), so that the page can say what the rule asks instead of a browser
showing a refusal in JSON; every call the page then makes meets the gate as any other call does.

**What a browser is told with each file:**

- to load scripts, styles and pictures from the hub alone, to call the hub alone, and to run nothing that
  is written into the page itself (`Content-Security-Policy`). The page names no other server, and a hub
  with no internet serves all of it.
- that no other page may show it inside itself (`frame-ancestors`, `X-Frame-Options`), so no page can lay
  something over the PIN pad.
- to take a file for the kind the hub says it is, and to send no address of the dashboard to anybody.
- to ask again before using a copy it kept (`Cache-Control: no-cache`, with an `ETag`): the page a browser
  shows after `hubctl update` is the new hub's, and one that has not changed is answered 304 with no body.
"""

from __future__ import annotations

import functools
import re
from pathlib import Path
from typing import NamedTuple

from fastapi import FastAPI, HTTPException, Request, Response

from .conditional import etag_of

HOME = Path(__file__).resolve().parent / "web"
"""Where the dashboard's files are kept: `pos/api/web`, beside this module, copied into the hub's image with
the code. (No folder of its own at the root of `pos`: every folder there is a part of the hub with a rule
of what it may import, `tests/test_module_map.py`, and these files are no Python.)"""

PAGE = "index.html"

KINDS = {
    ".html": "text/html; charset=utf-8",
    ".css": "text/css; charset=utf-8",
    ".js": "text/javascript; charset=utf-8",
    ".svg": "image/svg+xml",
    ".png": "image/png",
}
"""What the dashboard is made of, and what a browser is told each file is. A file of another kind in the
folder is not served."""

NAME = re.compile(r"[a-z0-9][a-z0-9_-]*\.[a-z]+")
"""A file's name as the page asks for it: small letters, digits, `-` and `_`, and what kind it is."""

POLICY = "; ".join(
    (
        "default-src 'none'",
        "script-src 'self'",
        "style-src 'self'",
        "img-src 'self' data:",
        "connect-src 'self'",
        "base-uri 'none'",
        "form-action 'none'",
        "frame-ancestors 'none'",
    )
)
"""What the page may load and call: the hub it came from, and nothing written into the page itself."""

HEADERS = {
    "Cache-Control": "no-cache",
    "Content-Security-Policy": POLICY,
    "Referrer-Policy": "no-referrer",
    "X-Content-Type-Options": "nosniff",
    "X-Frame-Options": "DENY",
}


class File(NamedTuple):
    body: bytes
    kind: str
    etag: str


@functools.cache
def files(home: Path = HOME) -> dict[str, File]:
    """The dashboard's files by name, read once: what `home` holds of the kinds in `KINDS`."""
    found: dict[str, File] = {}
    for path in sorted(home.iterdir()) if home.is_dir() else ():
        kind = KINDS.get(path.suffix)
        if kind is None or not path.is_file() or not NAME.fullmatch(path.name):
            continue
        body = path.read_bytes()
        found[path.name] = File(body, kind, etag_of(body))
    return found


def _has(request: Request, etag: str) -> bool:
    """Whether the browser says it has the file as it is now (`If-None-Match`)."""
    bare = etag.removeprefix("W/")
    wanted = request.headers.get("if-none-match", "")
    return any(tag.strip().removeprefix("W/") == bare for tag in wanted.split(","))


def _handed(request: Request, name: str) -> Response:
    file = files().get(name)
    if file is None:
        raise HTTPException(404)  # as any path nothing serves
    headers = {**HEADERS, "ETag": file.etag}
    if _has(request, file.etag):
        return Response(status_code=304, headers=headers)
    return Response(file.body, media_type=file.kind, headers=headers)


def add_dashboard(app: FastAPI) -> None:
    """`GET /dashboard` and `GET /dashboard/{name}`."""

    @app.get("/dashboard")
    def read_dashboard(request: Request) -> Response:
        """The dashboard's page. It holds nothing of the restaurant: it asks the hub for what it shows, under
        a manager's session."""
        return _handed(request, PAGE)

    @app.get("/dashboard/{name}")
    def read_dashboard_file(name: str, request: Request) -> Response:
        """One of the files the page is made of, by its name. 404 for anything else."""
        if name == PAGE:  # the page has one address
            raise HTTPException(404)
        return _handed(request, name)
