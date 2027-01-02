"""The menu editor's calls: read the whole menu, save checked changes, the spreadsheet round-trip, the
audit log. Managers only: a manager signs in with a PIN at /admin/session and sends the token after that.

Every save is checked first (`pos.menu.admin.problems`): a change that would leave a dish without a size,
point at a missing group or break a recipe is refused with the reasons, and nothing is written. A save
names the revision the editor started from, so two managers editing at once cannot overwrite each other.
"""

from __future__ import annotations

import io
import tempfile
import zipfile
from pathlib import Path
from typing import Annotated, Any, Protocol

from fastapi import Depends, FastAPI, HTTPException, Query, Request, Response
from pydantic import BaseModel, Field
from starlette.concurrency import run_in_threadpool

from ..identity.powers import held, holds, opens_back_office
from ..identity.staff import Directory, Locked
from ..identity.tokens import Grant, Tokens
from ..menu import admin
from ..menu.defs import Definitions, ReadOnlyError, StaleMenu
from ..menu.service import MenuService
from ..menu.sheet import export_workbook, import_workbook
from .answers import gives
from .answers.menu_editor import MenuAudit, MenuHistory, MenuRead, MenuSaved, WorkbookRead
from .answers.staff import BackOfficeSession
from .auth import Allowing, address_of, holder, powers_of

XLSX = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"


class SessionIn(BaseModel):
    device: str
    pin: str
    power: str | None = Field(None, max_length=40, description="what the session is opened for, e.g. `rush`")


class ChangesIn(BaseModel):
    changes: list[Annotated[dict[str, Any], Field(max_length=200)]] = Field(max_length=5000)
    revision: int | None = Field(None, description="the revision the editor read; refused if the menu moved")
    dry_run: bool = False


WORKBOOK_MOST = 4_000_000
"""The most an uploaded workbook may weigh as it comes, in bytes. The restaurant's whole menu is under a
hundred thousand."""
UNPACKED_MOST = 16_000_000
"""The most it may weigh unzipped. A workbook is a zip file, and a few thousand bytes of zip can unfold into
gigabytes. The restaurant's menu unzips to under a million."""
PARTS_MOST = 2_000
"""The most parts (sheets, styles, and so on) a workbook's zip may hold. The menu's has eleven."""
PIECE = 65_536
"""How much of a part is unzipped at once while it is weighed."""
PACKED_AS = (zipfile.ZIP_STORED, zipfile.ZIP_DEFLATED)
"""The two ways a spreadsheet program packs a part, and the two that can be unzipped a piece at a time. The
others Python reads (bzip2, LZMA) unfold whatever is handed to them in one go."""

TOO_LARGE = {"error": "too_large", "most": WORKBOOK_MOST, "message": "That file is too big to be a menu workbook."}
DAMAGED = {
    "error": "bad_workbook",
    "message": "That file is damaged, or it is not a workbook: a part of it is not what the file says it is.",
}


def _weighed(data: bytes) -> bytes:
    """Refuses (413) a workbook that would be too much once unzipped, and hands back the workbook to open:
    the same parts, packed again here from what was read of each.

    A zip file's own list says how much each part unzips to, and that is not to be believed. Whoever reads a
    part whole (the workbook's reader does) unzips all that is packed there and only then cuts it to the
    size the list said: a part "of ten bytes" can cost gigabytes. So the list is weighed first, then each
    part is unzipped here a piece at a time, never more than the list said of it, counted, and written into
    a zip of this hub's own making. That one's list is true, and it is the one the reader gets.

    A part whose checksum does not fit what was read (the size said was not the size packed), one packed in
    a way no spreadsheet program packs, and a name that is there twice are 422 `bad_workbook`. What is no
    zip file at all is left to the reader, which says so as it always did."""
    try:
        packed = zipfile.ZipFile(io.BytesIO(data))
    except zipfile.BadZipFile:
        return data
    with packed:
        parts = packed.infolist()
        if len(parts) > PARTS_MOST or sum(part.file_size for part in parts) > UNPACKED_MOST:
            raise HTTPException(413, TOO_LARGE)
        if len({part.filename for part in parts}) < len(parts) or any(p.compress_type not in PACKED_AS for p in parts):
            raise HTTPException(422, DAMAGED)
        again, unzipped = io.BytesIO(), 0
        try:
            with zipfile.ZipFile(again, "w", zipfile.ZIP_STORED) as true:
                for part in parts:
                    with packed.open(part) as folded, true.open(part.filename, "w") as plain:
                        while piece := folded.read(PIECE):
                            unzipped += len(piece)
                            if unzipped > UNPACKED_MOST:
                                raise HTTPException(413, TOO_LARGE)
                            plain.write(piece)
        except HTTPException:
            raise
        except Exception as err:  # noqa: BLE001 - zipfile raises many kinds for a part that is not what the list says
            raise HTTPException(422, DAMAGED) from err
    return again.getvalue()


def _checked(defs: Definitions) -> dict[str, Any]:
    errors, warnings = admin.problems(defs)
    return {
        "errors": [admin.problem_out(p) for p in errors],
        "warnings": [admin.problem_out(p) for p in warnings],
    }


class Needs(Allowing, Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    menu: MenuService
    staff: Directory
    tokens: Tokens


def add_menu_admin(app: FastAPI) -> None:
    hub: Needs = app.state
    hub.tokens = getattr(hub, "tokens", None) or Tokens()

    def save(menu: MenuService, defs: Definitions, grant: Grant, revision: int | None) -> dict[str, Any]:
        checked = _checked(defs)
        if checked["errors"]:
            raise HTTPException(422, {"error": "menu_problems", **checked})
        try:
            saved = menu.save(defs, actor=f"{grant.name} ({grant.staff_id})", expect=revision)
        except StaleMenu as err:
            raise HTTPException(409, {"error": "stale", "revision": err.current}) from err
        except ReadOnlyError as err:  # a standby hub: the menu is saved through the hub in charge
            raise HTTPException(503, {"error": "read_only"}) from err
        except ValueError as err:  # a reference the database refused, which the checks above missed
            raise HTTPException(
                422, {"error": "menu_problems", "errors": [{"code": "store", "message": str(err)}]}
            ) from err
        return {**saved, **checked}

    @app.post("/admin/session", responses=gives(BackOfficeSession))
    def start_session(body: SessionIn, request: Request) -> dict[str, Any]:
        """A PIN for a token the back office sends with each call. Lasts an hour. A manager's or an owner's
        always; anyone else's when their role holds `power` at this location (`GET /settings/powers`), or,
        with no `power` named, anything the back office is for. The answer says which `powers` they hold, so
        a screen shows them only what they may open. Each call weighs the token against the table again."""
        directory: Directory = hub.staff
        try:
            found = directory.by_pin(body.pin, device=body.device, address=address_of(request))
        except Locked as err:
            raise HTTPException(423, {"error": "locked", "seconds": round(err.seconds_left)}) from err
        if found is None:
            raise HTTPException(401, {"error": "unknown_credential"})
        powers = powers_of(hub)
        allowed = opens_back_office(powers, found.role) if body.power is None else holds(powers, found.role, body.power)
        if not allowed:
            raise HTTPException(403, {"error": "not_allowed", "role": found.role, "power": body.power})
        token, grant = hub.tokens.issue(found.staff_id, found.name, found.role)
        return {
            "token": token,
            "staff_id": grant.staff_id,
            "name": grant.name,
            "role": grant.role,
            "expires": grant.expires,
            "powers": held(powers, grant.role),
        }

    @app.get("/admin/menu", dependencies=[Depends(holder("menu"))], responses=gives(MenuRead))
    def read_catalog() -> dict[str, Any]:
        """Every definition by kind, the revision to send back with a save, and what `menu check` finds."""
        menu: MenuService = hub.menu
        menu.refresh(force=True)
        return {"revision": menu.revision, "catalog": admin.catalog(menu.defs), **_checked(menu.defs)}

    @app.post("/admin/menu/changes", responses=gives(MenuSaved))
    def change_menu(grant: Annotated[Grant, Depends(holder("menu"))], body: ChangesIn) -> dict[str, Any]:
        """Apply a list of changes. `dry_run` reports what `menu check` would say without saving."""
        menu: MenuService = hub.menu
        menu.refresh(force=True)
        try:
            new = admin.apply(menu.defs, body.changes)
        except admin.ChangeError as err:
            raise HTTPException(422, {"error": "bad_change", "message": str(err)}) from err
        if body.revision is not None and body.revision != menu.revision:
            raise HTTPException(409, {"error": "stale", "revision": menu.revision})
        if body.dry_run:
            return {"revision": menu.revision, "dry_run": True, **_checked(new)}
        return save(menu, new, grant, body.revision)

    @app.get("/admin/menu/audit", dependencies=[Depends(holder("menu"))], responses=gives(MenuAudit))
    def read_audit(limit: int = Query(100, ge=1, le=1000)) -> dict[str, Any]:
        """Who changed what, newest first, with each row before and after as the tables have it: for an app from
        before `/admin/menu/history`, which says it in words."""
        menu: MenuService = hub.menu
        return {"changes": menu.store.audit(limit) if menu.store is not None else []}

    @app.get("/admin/menu/history", dependencies=[Depends(holder("menu"))], responses=gives(MenuHistory))
    def read_history(saves: int = Query(30, ge=1, le=100), before: int | None = Query(None, ge=1)) -> dict[str, Any]:
        """The saves of the menu, newest first: when, by whom, and in words what each changed (docs/
        menu-editor-look.md). `before` is the number of a save (`save`): the ones before it, for a list that goes
        on where it ended."""
        menu: MenuService = hub.menu
        return menu.history(saves, before)

    @app.get("/admin/menu/workbook", dependencies=[Depends(holder("menu"))])
    def download_workbook() -> Response:
        """Items, sizes and menu entries as a spreadsheet, for bulk price changes."""
        menu: MenuService = hub.menu
        menu.refresh(force=True)
        with tempfile.TemporaryDirectory() as tmp:
            data = export_workbook(menu.defs, Path(tmp) / "menu.xlsx").read_bytes()
        return Response(
            data,
            media_type=XLSX,
            headers={
                "Content-Disposition": 'attachment; filename="menu.xlsx"',
                "X-Menu-Revision": str(menu.revision),
            },
        )

    @app.post("/admin/menu/workbook", responses=gives(WorkbookRead))
    async def upload_workbook(
        request: Request,
        grant: Annotated[Grant, Depends(holder("menu"))],
        dry_run: bool = True,
        revision: int | None = None,
    ) -> dict[str, Any]:
        """An edited spreadsheet. By default a dry run that lists every change; `dry_run=false` saves it. Who
        may change the menu is in the location's table of powers, a setting: the dependency reads it on a
        thread, off the server's loop, as every dependency that is no coroutine runs."""
        # Weighed as it comes, then as it would unzip, and only then opened (docs/security.md, "How much the
        # hub takes").
        said = request.headers.get("content-length", "")
        if said.isdigit() and int(said) > WORKBOOK_MOST:
            raise HTTPException(413, TOO_LARGE)
        came = bytearray()
        async for piece in request.stream():
            came += piece
            if len(came) > WORKBOOK_MOST:
                raise HTTPException(413, TOO_LARGE)
        data = await run_in_threadpool(_weighed, bytes(came))
        return await run_in_threadpool(_import, data, dry_run, revision, grant)

    def _import(data: bytes, dry_run: bool, revision: int | None, grant: Grant) -> dict[str, Any]:
        menu: MenuService = hub.menu
        menu.refresh(force=True)
        if revision is not None and revision != menu.revision:
            raise HTTPException(409, {"error": "stale", "revision": menu.revision})
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "menu.xlsx"
            path.write_bytes(data)
            try:
                report, new = import_workbook(menu.defs, path, dry_run=False)
            except Exception as err:  # openpyxl raises many kinds for a file that is not a workbook
                raise HTTPException(422, {"error": "bad_workbook", "message": str(err)}) from err
        out: dict[str, Any] = {"changes": report.changes, "summary": report.summary(), "revision": menu.revision}
        if not report.ok:
            raise HTTPException(422, {"error": "bad_workbook", "errors": report.errors, **out})
        if dry_run or not report.changes:
            return {**out, "dry_run": dry_run, **_checked(new)}
        return {**out, **save(menu, new, grant, revision)}
