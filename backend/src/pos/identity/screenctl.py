"""The screens from the hub's terminal: what `hubctl screens` runs inside the API's container.

    python -m pos.identity.screenctl list
    python -m pos.identity.screenctl revoke <id or name>
    python -m pos.identity.screenctl rule on|off
    python -m pos.identity.screenctl encrypted on|off
    python -m pos.identity.screenctl token

The screens are enrolled and revoked in the app (Location, Screens; docs/screens.md), by a manager. This is
the way in from the hub's terminal, which is root on the hub: the list, a key taken back, the rule turned on
or off, the rule on plain http turned on or off (`encrypted`, docs/tls.md), and a key for the terminal
itself (`token`), which `hubctl` sends with its own calls to the API once the rule is on. It reads and
writes the same list and the same setting the API does, so the API sees the change within seconds, with no
restart. A terminal key runs ten minutes and names no screen.
"""

from __future__ import annotations

import sys
from collections.abc import Sequence
from datetime import UTC, datetime
from typing import TextIO

from ..settings import SettingStore, default_settings
from .screens import Enrolled, EnrolledScreens, ScreenKeys, clean_screens, default_enrolled_screens

USAGE = "usage: screenctl list | revoke <id or name> | rule on|off | encrypted on|off | token"


def find(rows: Sequence[Enrolled], who: str) -> Enrolled:
    """The live screen an id or a name means. ValueError for none, and for a name two live screens have."""
    by_id = [row for row in rows if row.screen_id == who]
    if by_id:
        return by_id[0]
    named = [row for row in rows if row.live and row.name.casefold() == who.strip().casefold()]
    if len(named) == 1:
        return named[0]
    if named:
        raise ValueError(f"{len(named)} live screens are named {who!r}: say which, by its id (screenctl list)")
    raise ValueError(f"no screen is called {who!r} and none has that id (screenctl list)")


def _when(ms: int | None) -> str:
    if ms is None:
        return "never"
    return datetime.fromtimestamp(ms / 1000, UTC).strftime("%Y-%m-%d %H:%M UTC")


def listed(rows: Sequence[Enrolled], enrolled_only: bool, kept: bool, encrypted_only: bool = False) -> str:
    lines = [f"rule: {'enrolled screens only' if enrolled_only else 'every screen (enrolled_only off)'}"]
    lines.append(
        "plain http: "
        + ("turned away but for the screens' first questions (encrypted_only)" if encrypted_only else "let through")
    )
    if not kept:
        lines.append("keys: this hub has no secret and keeps no key past a restart (POS_SECRET, or the keys volume)")
    if not rows:
        lines.append("no screen is enrolled")
    for row in rows:
        state = f"REVOKED {_when(row.revoked_ms)} by {row.revoked_by or 'nobody'}" if not row.live else "live"
        lines.append(
            f"{row.screen_id:<12} {row.name:<20} {state:<40} enrolled {_when(row.enrolled_ms)} by"
            f" {row.enrolled_by or 'nobody'}; heard {_when(row.seen_ms)}"
        )
    return "\n".join(lines) + "\n"


def main(
    argv: Sequence[str],
    *,
    screens: EnrolledScreens | None = None,
    settings: SettingStore | None = None,
    keys: ScreenKeys | None = None,
    out: TextIO = sys.stdout,
    err: TextIO = sys.stderr,
) -> int:
    if not argv or argv[0] not in ("list", "revoke", "rule", "encrypted", "token"):
        print(USAGE, file=err)
        return 2
    screens = screens if screens is not None else default_enrolled_screens()
    settings = settings if settings is not None else default_settings()
    keys = keys if keys is not None else ScreenKeys()
    command = argv[0]
    if command == "list":
        if len(argv) != 1:
            print(USAGE, file=err)
            return 2
        rule = settings.get("screens")
        out.write(listed(screens.all(), bool(rule["enrolled_only"]), keys.kept, bool(rule.get("encrypted_only"))))
        return 0
    if command == "revoke":
        if len(argv) != 2:
            print(USAGE, file=err)
            return 2
        try:
            row = find(screens.all(), argv[1])
        except ValueError as refused:
            print(str(refused), file=err)
            return 1
        if not row.live:
            out.write(f"{row.name} ({row.screen_id}) was revoked already, {_when(row.revoked_ms)}\n")
            return 0
        screens.revoke(row.screen_id, "terminal")
        out.write(f"{row.name} ({row.screen_id}) revoked: it is turned away from its next call on\n")
        return 0
    if command == "rule":
        if len(argv) != 2 or argv[1] not in ("on", "off"):
            print(USAGE, file=err)
            return 2
        on = argv[1] == "on"
        settings.put("screens", clean_screens({**settings.get("screens"), "enrolled_only": on}))
        out.write(
            "rule: enrolled screens only. A screen without a key is turned away; hubctl sends the terminal's.\n"
            if on
            else "rule: every screen. A screen without a key is let through, as before.\n"
        )
        return 0
    if command == "encrypted":
        if len(argv) != 2 or argv[1] not in ("on", "off"):
            print(USAGE, file=err)
            return 2
        on = argv[1] == "on"
        settings.put("screens", clean_screens({**settings.get("screens"), "encrypted_only": on}))
        out.write(
            "plain http: turned away. A screen reaches this hub over https only (its app rebuilt, and the hub's"
            " authority taken once).\n"
            if on
            else "plain http: let through, as before.\n"
        )
        return 0
    # token
    if len(argv) != 1:
        print(USAGE, file=err)
        return 2
    out.write(keys.terminal() + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
