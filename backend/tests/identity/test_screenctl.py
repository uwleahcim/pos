"""`hubctl screens`: the screens' list, a key taken back, the rule and the terminal's own key, from the hub's
terminal (`pos.identity.screenctl`)."""

from __future__ import annotations

import io

from pos.identity.screenctl import main
from pos.identity.screens import EnrolledScreens, PgEnrolledScreens, ScreenKeys
from pos.settings import SettingStore

from .. import both

T = 1_800_000_000.0

kept_in = both.versions("enrolled_screen")


class Terminal:
    def __init__(self) -> None:
        self.now = T
        self.screens = both.store(
            lambda: EnrolledScreens(clock=lambda: self.now),
            lambda dsn: PgEnrolledScreens(dsn, clock=lambda: self.now),
        )
        self.settings = SettingStore()
        self.keys = ScreenKeys("secret", clock=lambda: self.now)

    def run(self, *argv: str) -> tuple[int, str, str]:
        out, err = io.StringIO(), io.StringIO()
        code = main(argv, screens=self.screens, settings=self.settings, keys=self.keys, out=out, err=err)
        return code, out.getvalue(), err.getvalue()


def test_the_list_names_every_screen_live_or_revoked_and_the_rule():
    t = Terminal()
    code, said, _ = t.run("list")
    assert code == 0 and "every screen (enrolled_only off)" in said and "no screen is enrolled" in said
    t.screens.enroll("s1", "ipad1", "Mike")
    t.now += 90
    t.screens.heard("s1")
    t.screens.enroll("s2", "mac1", "Mike")
    t.screens.revoke("s2", "Mike")
    t.settings.put("screens", {"enrolled_only": True})
    code, said, _ = t.run("list")
    assert code == 0
    lines = said.splitlines()
    assert lines[0] == "rule: enrolled screens only"
    assert lines[1] == "plain http: let through"  # the rule on plain http (docs/tls.md)
    assert lines[2].startswith("s1           ipad1                live")
    assert "heard 2027-01-15 08:01 UTC" in lines[2] and "enrolled 2027-01-15 08:00 UTC by Mike" in lines[2]
    assert lines[3].startswith("s2           mac1                 REVOKED 2027-01-15 08:01 UTC by Mike")
    assert "heard never" in lines[3]


def test_a_hub_without_a_secret_is_told_its_keys_do_not_outlast_a_restart():
    t = Terminal()
    t.keys = ScreenKeys()
    _, said, _ = t.run("list")
    assert "keeps no key past a restart" in said


def test_revoke_takes_an_id_or_a_live_name_and_says_what_it_did():
    t = Terminal()
    t.screens.enroll("s1", "ipad1", "Mike")
    t.screens.enroll("s2", "mac1", "Mike")
    code, said, _ = t.run("revoke", "IPAD1")
    assert code == 0 and said == "ipad1 (s1) revoked: it is turned away from its next call on\n"
    assert t.screens.revoked("s1") and t.screens.get("s1").revoked_by == "terminal"
    code, said, _ = t.run("revoke", "s1")
    assert code == 0 and said.startswith("ipad1 (s1) was revoked already")
    code, said, _ = t.run("revoke", "s2")
    assert code == 0 and said.startswith("mac1 (s2) revoked")
    code, _, err = t.run("revoke", "nobody")
    assert code == 1 and "no screen is called 'nobody'" in err
    # a revoked line's name is free: a name that is on no live line is nobody
    code, _, err = t.run("revoke", "mac1")
    assert code == 1 and "mac1" in err


def test_the_rule_is_turned_on_and_off_from_the_terminal():
    t = Terminal()
    code, said, _ = t.run("rule", "on")
    assert code == 0 and said.startswith("rule: enrolled screens only")
    assert t.settings.get("screens") == {"enrolled_only": True, "encrypted_only": False}
    code, said, _ = t.run("rule", "off")
    assert code == 0 and said.startswith("rule: every screen")
    assert t.settings.get("screens") == {"enrolled_only": False, "encrypted_only": False}
    code, _, err = t.run("rule", "maybe")
    assert code == 2 and err.startswith("usage:")


def test_the_rule_on_plain_http_is_turned_on_and_off_from_the_terminal_and_leaves_the_other():
    t = Terminal()
    t.run("rule", "on")
    code, said, _ = t.run("encrypted", "on")
    assert code == 0 and said.startswith("plain http: turned away")
    assert t.settings.get("screens") == {"enrolled_only": True, "encrypted_only": True}
    _, listed, _ = t.run("list")
    assert listed.splitlines()[1].startswith("plain http: turned away")
    t.run("rule", "off")
    assert t.settings.get("screens") == {"enrolled_only": False, "encrypted_only": True}
    code, said, _ = t.run("encrypted", "off")
    assert code == 0 and said.startswith("plain http: let through")
    assert t.settings.get("screens") == {"enrolled_only": False, "encrypted_only": False}
    code, _, err = t.run("encrypted")
    assert code == 2 and err.startswith("usage:")


def test_token_prints_the_terminal_s_key_and_nothing_else():
    t = Terminal()
    code, said, err = t.run("token")
    assert code == 0 and err == ""
    grant = t.keys.read(said.strip())
    assert grant is not None and grant.terminal and grant.screen_id == "terminal"
    assert grant.expires == T + 600


def test_usage_for_anything_else():
    t = Terminal()
    for argv in ((), ("help",), ("list", "more"), ("revoke",), ("rule",), ("token", "x")):
        code, _, err = t.run(*argv)
        assert code == 2 and err.startswith("usage:"), argv
