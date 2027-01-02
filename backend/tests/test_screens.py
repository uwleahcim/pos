"""Each screen's own key (docs/screens.md): a manager enrolls a screen, the screen sends its key with every
call, a revoked key is turned away, and once the location says so a screen without a key is turned away too.

Every call here goes out as written (`as_sent`): what matters is which headers a call carries."""

from __future__ import annotations

import pytest
from fastapi.testclient import TestClient

from pos.api.app import create_app
from pos.api.screens import ENROLL, RENEWED, SCREEN
from pos.devices import DEVICE, DevicesSeen
from pos.identity.screens import (
    NAME,
    RENEW_FROM,
    SCREEN_TTL,
    TERMINAL_TTL,
    EnrolledScreens,
    PgEnrolledScreens,
    ScreenKeys,
    clean_screens,
)
from pos.settings import SettingStore
from pos.sync.oplog import OpStore

from . import both
from .conftest import T0, office

pytestmark = pytest.mark.as_sent

kept_in = both.versions("enrolled_screen")

T = 1_800_000_000.0  # the wall clock, in seconds


class Clock:
    def __init__(self, now: float = T) -> None:
        self.now = now

    def __call__(self) -> float:
        return self.now


class Hub:
    """A hub with the screens' list and keys in the test's hands, and a clock it moves."""

    def __init__(self, *, secret: str | None = None) -> None:
        self.clock = Clock()
        self.screens = both.store(
            lambda: EnrolledScreens(clock=self.clock),
            lambda dsn: PgEnrolledScreens(dsn, clock=self.clock),
            lent=True,
        )
        self.keys = ScreenKeys(secret, clock=self.clock)
        self.settings = SettingStore()
        self.devices = DevicesSeen(clock=self.clock)
        self.app = create_app(
            OpStore(physical=lambda: T0 + 100),
            settings=self.settings,
            screens=self.screens,
            screen_keys=self.keys,
            devices=self.devices,
        )
        self.c = TestClient(self.app)
        self.manager = office(self.c)

    def enroll(self, device: str = "ipad1", *, headers: dict[str, str] | None = None) -> dict:
        answer = self.c.post("/screens/enroll", json={"device": device}, headers={**self.manager, **(headers or {})})
        assert answer.status_code == 200, answer.text
        return answer.json()

    def rule(self, on: bool, *, headers: dict[str, str]) -> None:
        answer = self.c.put("/screens/rule", json={"enrolled_only": on}, headers={**self.manager, **headers})
        assert answer.status_code == 200, answer.text


def key(enrolled: dict) -> dict[str, str]:
    return {SCREEN: enrolled["token"]}


def refusal(answer) -> tuple[int, str, str | None]:
    return answer.status_code, answer.json()["detail"]["error"], answer.headers.get(ENROLL)


# --- enrolling ------------------------------------------------------------------------------------------------


def test_a_manager_enrolls_this_screen_and_it_is_handed_a_key_of_its_own():
    hub = Hub()
    made = hub.enroll("ipad1")
    assert made["name"] == "ipad1" and made["enrolled_by"] == "Mike" and made["enrolled_ms"] == int(T * 1000)
    assert made["screen_id"].startswith("s") and len(made["screen_id"]) == 11
    assert made["expires"] == T + SCREEN_TTL and made["revoked_ms"] is None
    grant = hub.keys.read(made["token"])
    assert grant is not None and (grant.screen_id, grant.name, grant.terminal) == (made["screen_id"], "ipad1", False)
    me = hub.c.get("/screens/me", headers=key(made)).json()
    assert me == {
        "enrolled": True,
        "key": "ok",
        "enrolled_only": False,
        "encrypted_only": False,
        "tls": None,
        "encrypted": False,
        "screen_id": made["screen_id"],
        "name": "ipad1",
        "expires": T + SCREEN_TTL,
        "listed": True,
    }


def test_enrolling_takes_a_manager_s_session_and_nobody_else_s():
    hub = Hub()
    assert hub.c.post("/screens/enroll", json={"device": "ipad1"}).status_code == 401
    # Amy, a server: the back office is not hers, and her sign-in at the screen is no session
    assert hub.c.post("/admin/session", json={"device": "ipad1", "pin": "1111"}).status_code == 403
    signed_in = hub.c.post("/signin", json={"device": "ipad1", "pin": "1111"}).json()
    server = {"authorization": f"Bearer {signed_in['token']}"}
    assert hub.c.post("/screens/enroll", json={"device": "ipad1"}, headers=server).status_code == 401
    assert hub.c.get("/screens", headers=server).status_code == 401
    assert hub.c.put("/screens/rule", json={"enrolled_only": False}, headers=server).status_code == 401
    assert hub.screens.all() == []


@pytest.mark.parametrize("name", ["", "   ", "front desk", "ipad-1", "x" * 41, "<script>"])
def test_a_screen_s_name_is_letters_and_digits_as_the_app_sends_it(name: str):
    hub = Hub()
    answer = hub.c.post("/screens/enroll", json={"device": name}, headers=hub.manager)
    assert answer.status_code == 422, answer.text
    assert answer.json()["detail"]["error"] == "bad_value"


def test_enrolling_a_name_again_is_the_same_screen_enrolled_afresh_and_its_old_key_is_taken_back():
    hub = Hub()
    first = hub.enroll("ipad1")
    hub.clock.now += 60
    second = hub.enroll("IPAD1")  # the app spells it as it likes; the hub reads the name regardless of case
    assert second["screen_id"] != first["screen_id"]
    rows = {row["screen_id"]: row for row in hub.c.get("/screens", headers=hub.manager).json()["screens"]}
    assert rows[first["screen_id"]]["revoked_ms"] == int((T + 60) * 1000)
    assert rows[first["screen_id"]]["revoked_by"] == "Mike"
    assert rows[second["screen_id"]]["revoked_ms"] is None
    assert refusal(hub.c.get("/devices", headers=key(first))) == (401, "screen_revoked", "revoked")
    assert hub.c.get("/devices", headers=key(second)).status_code == 200


# --- the list -------------------------------------------------------------------------------------------------


def test_the_list_says_which_line_is_this_screen_and_which_names_are_heard_without_a_key():
    hub = Hub()
    a, b = hub.enroll("ipad1"), hub.enroll("mac1")
    hub.devices.heard("ipad1")  # enrolled, and heard from
    hub.devices.heard("laptop")  # heard from, never enrolled
    seen = hub.c.get("/screens", headers={**hub.manager, **key(a)}).json()
    assert seen["enrolled_only"] is False and seen["kept"] is False  # the tests' hub has no secret
    assert [(row["name"], row["this"]) for row in seen["screens"]] == [("ipad1", True), ("mac1", False)]
    assert seen["unenrolled"] == [{"device": "laptop", "seen_ms": int(T * 1000)}]
    assert b["screen_id"] in {row["screen_id"] for row in seen["screens"]}


def test_a_screen_that_calls_with_its_key_is_heard_from():
    hub = Hub()
    made = hub.enroll("ipad1")
    assert hub.screens.get(made["screen_id"]).seen_ms is None
    hub.clock.now += 5
    hub.c.get("/devices", headers=key(made))
    assert hub.screens.get(made["screen_id"]).seen_ms == int((T + 5) * 1000)


# --- revoking -------------------------------------------------------------------------------------------------


def test_a_revoked_key_is_turned_away_from_its_next_call_on_rule_or_no_rule():
    hub = Hub()
    made = hub.enroll("ipad1")
    assert hub.c.get("/devices", headers=key(made)).status_code == 200
    hub.clock.now += 10
    gone = hub.c.post(f"/screens/{made['screen_id']}/revoke", headers=hub.manager)
    assert gone.status_code == 200, gone.text
    assert (gone.json()["revoked_ms"], gone.json()["revoked_by"]) == (int((T + 10) * 1000), "Mike")
    assert refusal(hub.c.get("/devices", headers=key(made))) == (401, "screen_revoked", "revoked")
    assert refusal(hub.c.get("/menu", headers=key(made))) == (401, "screen_revoked", "revoked")
    # a manager's session on that screen opens nothing either: the gate stands before every route
    assert refusal(hub.c.get("/screens", headers={**hub.manager, **key(made)})) == (401, "screen_revoked", "revoked")
    # and the screen may ask what became of it, and get the PIN typed again
    me = hub.c.get("/screens/me", headers=key(made)).json()
    assert (me["enrolled"], me["key"]) == (False, "revoked")
    assert hub.c.post("/admin/session", json={"device": "ipad1", "pin": "9999"}, headers=key(made)).status_code == 200
    again = hub.enroll("ipad1", headers=key(made))
    assert hub.c.get("/devices", headers=key(again)).status_code == 200
    # revoking it a second time changes nothing
    assert hub.c.post(f"/screens/{made['screen_id']}/revoke", headers=hub.manager).json()["revoked_ms"] == int(
        (T + 10) * 1000
    )


def test_a_manager_does_not_revoke_the_screen_they_are_standing_at():
    hub = Hub()
    made = hub.enroll("ipad1")
    answer = hub.c.post(f"/screens/{made['screen_id']}/revoke", headers={**hub.manager, **key(made)})
    assert (answer.status_code, answer.json()["detail"]["error"]) == (409, "this_screen")
    assert hub.screens.get(made["screen_id"]).live


@pytest.mark.parametrize("screen_id", ["s0000000000", "nobody", "a.b", "x" * 41])
def test_revoking_a_screen_that_is_on_no_line_says_so(screen_id: str):
    hub = Hub()
    answer = hub.c.post(f"/screens/{screen_id}/revoke", headers=hub.manager)
    assert (answer.status_code, answer.json()["detail"]["error"]) == (404, "unknown_screen")


# --- the rule -------------------------------------------------------------------------------------------------


def test_with_the_rule_off_a_screen_without_a_key_is_let_through_as_before():
    hub = Hub()
    assert hub.c.get("/devices").status_code == 200
    assert hub.c.get("/menu").status_code == 200
    me = hub.c.get("/screens/me").json()
    assert me == {
        "enrolled": False,
        "key": "none",
        "enrolled_only": False,
        "encrypted_only": False,
        "tls": None,
        "encrypted": False,
    }
    # and so is one with a key this hub did not sign: an older hub's, or another location's
    other = ScreenKeys("another location")
    token, _ = other.issue("s1", "ipad1")
    assert hub.c.get("/devices", headers={SCREEN: token}).status_code == 200
    assert hub.c.get("/screens/me", headers={SCREEN: token}).json()["key"] == "unknown"
    assert hub.c.get("/screens/me", headers={SCREEN: "not.a.key"}).json()["key"] == "unknown"


def test_the_rule_is_turned_on_from_an_enrolled_screen_or_not_at_all():
    hub = Hub()
    answer = hub.c.put("/screens/rule", json={"enrolled_only": True}, headers=hub.manager)
    assert (answer.status_code, answer.json()["detail"]["error"]) == (409, "this_screen_first")
    assert hub.settings.get("screens") == {"enrolled_only": False, "encrypted_only": False}
    made = hub.enroll("ipad1")
    hub.rule(True, headers=key(made))
    assert hub.settings.get("screens") == {"enrolled_only": True, "encrypted_only": False}
    assert hub.c.get("/screens/rule", headers=hub.manager).status_code == 401  # a manager's session, no key
    assert hub.c.get("/screens/rule", headers={**hub.manager, **key(made)}).json() == {
        "enrolled_only": True,
        "encrypted_only": False,
    }
    # off again from anywhere a manager's session reaches: the screen that asks is turned away without a key,
    # so the session has to come from an enrolled screen, or from the terminal
    hub.rule(False, headers=key(made))
    assert hub.c.get("/screens/rule", headers=hub.manager).json() == {"enrolled_only": False, "encrypted_only": False}


def test_with_the_rule_on_a_screen_without_a_key_is_turned_away_and_told_why():
    hub = Hub()
    made = hub.enroll("ipad1")
    hub.rule(True, headers=key(made))
    assert refusal(hub.c.get("/devices")) == (401, "not_enrolled", "none")
    assert refusal(hub.c.get("/menu")) == (401, "not_enrolled", "none")
    assert refusal(hub.c.post("/signin", json={"device": "t1", "pin": "1111"})) == (401, "not_enrolled", "none")
    other, _ = ScreenKeys("another location").issue("s1", "ipad1")
    assert refusal(hub.c.get("/devices", headers={SCREEN: other})) == (401, "not_enrolled", "unknown")
    assert refusal(hub.c.get("/devices", headers={SCREEN: "garbage"})) == (401, "not_enrolled", "unknown")
    # a manager's session alone opens nothing
    assert refusal(hub.c.get("/screens", headers=hub.manager)) == (401, "not_enrolled", "none")
    # the enrolled screen goes on as before
    assert hub.c.get("/devices", headers=key(made)).status_code == 200
    assert hub.c.post("/signin", json={"device": "ipad1", "pin": "1111"}, headers=key(made)).status_code == 200


def test_what_the_gate_never_turns_away():
    """How a screen without a key gets one, the hub's own checks, and what comes in through the door."""
    hub = Hub()
    made = hub.enroll("ipad1")
    hub.rule(True, headers=key(made))
    assert hub.c.get("/health").status_code == 200
    assert hub.c.get("/screens/me").json() == {
        "enrolled": False,
        "key": "none",
        "enrolled_only": True,
        "encrypted_only": False,
        "tls": None,
        "encrypted": False,
    }
    session = office(hub.c)  # the PIN, typed on the screen that is not enrolled
    assert hub.enroll("ipad2", headers=session)["name"] == "ipad2"  # `enroll` sends the manager's header
    # GloriaFood's pushes and Twilio's calls come from the door with keys of their own: whatever each of
    # these answers, it is not the gate that answers it
    for method, path in (("POST", "/online/push"), ("POST", "/twilio/word/text"), ("GET", "/twilio/w/media/t/1/2/m")):
        answer = hub.c.request(method, path)
        assert ENROLL not in answer.headers, (method, path, answer.status_code)
    # a browser asks before it sends anything
    assert ENROLL not in hub.c.options("/menu").headers


# --- keys that run out, and are made again where the list is ---------------------------------------------------


DAY = 24 * 3600.0


def renewed(answer) -> str | None:
    return answer.headers.get(RENEWED)


def test_a_key_runs_two_weeks_and_is_made_again_on_the_way_through_in_its_last_week():
    hub = Hub()
    made = hub.enroll("ipad1")
    hub.rule(True, headers=key(made))
    assert SCREEN_TTL == 14 * DAY and RENEW_FROM == 7 * DAY
    # the first week: the key is good, and nothing is made again
    hub.clock.now += 6 * DAY
    answer = hub.c.get("/devices", headers=key(made))
    assert answer.status_code == 200 and renewed(answer) is None
    # the last week: let through, and the answer carries a new key, this screen's, good for two weeks from now
    hub.clock.now += 1 * DAY + 1
    answer = hub.c.get("/devices", headers=key(made))
    assert answer.status_code == 200
    fresh = renewed(answer)
    assert fresh is not None and fresh != made["token"]
    grant = hub.keys.read(fresh)
    assert grant is not None and (grant.screen_id, grant.name, grant.terminal) == (made["screen_id"], "ipad1", False)
    assert grant.expires == hub.clock.now + SCREEN_TTL
    # the new key is this screen: the list has one line, heard from, and the old key still gets through too
    me = hub.c.get("/screens/me", headers={SCREEN: fresh}).json()
    assert (me["enrolled"], me["key"], me["screen_id"], me["listed"]) == (True, "ok", made["screen_id"], True)
    listed = hub.c.get("/screens", headers={**hub.manager, SCREEN: fresh}).json()["screens"]
    assert [(row["screen_id"], row["this"]) for row in listed] == [(made["screen_id"], True)]
    assert renewed(hub.c.get("/devices", headers={SCREEN: fresh})) is None  # two weeks left: nothing to do


def test_a_key_that_ran_out_is_made_again_too_where_the_list_has_the_screen_live(caplog):
    """A screen switched off for a month comes back to its own hub, and nobody has to enroll it again."""
    hub = Hub()
    made = hub.enroll("ipad1")
    hub.rule(True, headers=key(made))
    hub.clock.now += 30 * DAY
    with caplog.at_level("INFO", logger="pos.api.screens"):
        answer = hub.c.get("/devices", headers=key(made))
    assert answer.status_code == 200
    fresh = renewed(answer)
    assert fresh is not None and hub.keys.read(fresh).expires == hub.clock.now + SCREEN_TTL
    assert hub.keys.read(made["token"]) is None and hub.keys.read(made["token"], run_out=True) is not None
    said = [r.getMessage() for r in caplog.records if "made again" in r.getMessage()]
    assert len(said) == 1 and "ipad1" in said[0] and "-16.0 days left" in said[0]
    # and said once: the next call with the old key is made again again, quietly
    with caplog.at_level("INFO", logger="pos.api.screens"):
        assert renewed(hub.c.get("/devices", headers=key(made))) is not None
    assert len([r for r in caplog.records if "made again" in r.getMessage()]) == 1


def test_a_key_from_before_keys_ran_out_is_made_again_on_the_screen_s_first_call():
    """A screen enrolled when a key ran three years sends that key until it is rebuilt; the rebuilt screen
    keeps the key the hub makes again, and from then on the cloud takes this screen for two weeks at most."""
    hub = Hub()
    made = hub.enroll("ipad1")
    old, _ = hub.keys.issue(made["screen_id"], "ipad1", ttl=3 * 365 * DAY)
    answer = hub.c.get("/devices", headers={SCREEN: old})
    assert answer.status_code == 200
    fresh = renewed(answer)
    assert fresh is not None and hub.keys.read(fresh).expires == hub.clock.now + SCREEN_TTL


def test_a_revoked_screen_s_key_is_never_made_again():
    hub = Hub()
    made = hub.enroll("ipad1")
    other = hub.enroll("ipad2")
    assert hub.c.post(f"/screens/{made['screen_id']}/revoke", headers={**hub.manager, **key(other)}).status_code == 200
    hub.clock.now += 8 * DAY
    answer = hub.c.get("/devices", headers=key(made))
    assert refusal(answer) == (401, "screen_revoked", "revoked") and renewed(answer) is None
    hub.clock.now += 30 * DAY
    answer = hub.c.get("/devices", headers=key(made))
    assert refusal(answer) == (401, "screen_revoked", "revoked") and renewed(answer) is None


def test_where_the_list_is_not_a_key_is_good_for_its_days_and_no_longer():
    """The cloud, or a hub restored from before the screen was enrolled: no line, so the key's days say.
    A revoked screen is kept out of there within two weeks, instead of the years a key once ran."""
    hub = Hub(secret="shared")
    other = ScreenKeys("shared", clock=hub.clock)
    token, _ = other.issue("s_elsewhere", "ipad9")  # enrolled on a hub whose list this one never saw
    hub.rule(True, headers={SCREEN: hub.keys.terminal()})
    hub.clock.now += 13 * DAY
    answer = hub.c.get("/devices", headers={SCREEN: token})
    assert answer.status_code == 200 and renewed(answer) is None  # taken on its signature, and not made again
    me = hub.c.get("/screens/me", headers={SCREEN: token}).json()
    assert (me["enrolled"], me["key"], me["listed"]) == (True, "ok", False)
    hub.clock.now += 1 * DAY + 1
    answer = hub.c.get("/devices", headers={SCREEN: token})
    assert refusal(answer) == (401, "screen_expired", "expired") and renewed(answer) is None
    assert "no list to make it again from" in answer.json()["detail"]["message"]
    me = hub.c.get("/screens/me", headers={SCREEN: token}).json()
    assert me == {
        "enrolled": False,
        "key": "expired",
        "enrolled_only": True,
        "encrypted_only": False,
        "tls": None,
        "encrypted": False,
    }
    # with the rule off, a key that ran out is a key the hub does not go by, as none is
    hub.rule(False, headers={SCREEN: hub.keys.terminal()})
    assert hub.c.get("/devices", headers={SCREEN: token}).status_code == 200
    assert hub.c.get("/screens/me", headers={SCREEN: token}).json()["key"] == "expired"


def test_the_terminal_s_key_runs_out_and_is_not_made_again():
    hub = Hub()
    made = hub.enroll("ipad1")
    hub.rule(True, headers=key(made))
    terminal = hub.keys.terminal()
    assert renewed(hub.c.get("/devices", headers={SCREEN: terminal})) is None
    hub.clock.now += TERMINAL_TTL + 1
    assert refusal(hub.c.get("/devices", headers={SCREEN: terminal})) == (401, "not_enrolled", "unknown")


# --- the terminal ----------------------------------------------------------------------------------------------


def test_the_terminal_s_key_passes_the_gate_and_is_no_screen():
    hub = Hub()
    terminal = {SCREEN: hub.keys.terminal()}
    hub.rule(True, headers=terminal)  # the terminal turns the rule on with nothing enrolled yet
    assert hub.settings.get("screens") == {"enrolled_only": True, "encrypted_only": False}
    assert hub.c.get("/devices", headers=terminal).status_code == 200
    me = hub.c.get("/screens/me", headers=terminal).json()
    assert (me["enrolled"], me["key"], me["screen_id"], me["expires"]) == (False, "ok", "terminal", T + TERMINAL_TTL)
    assert hub.screens.all() == []  # heard from nobody: the terminal is on no line
    hub.clock.now += TERMINAL_TTL + 1
    assert refusal(hub.c.get("/devices", headers=terminal)) == (401, "not_enrolled", "unknown")


# --- the keys themselves ---------------------------------------------------------------------------------------


def test_the_screens_keys_and_the_staff_s_tokens_are_made_with_different_keys_from_one_secret():
    hub = Hub(secret="the location's secret")
    made = hub.enroll("ipad1")
    hub.rule(True, headers=key(made))
    # a staff token is no screen key, and a screen key is no sign-in
    staff, _ = hub.app.state.tokens.issue("s3", "Mike", "manager")
    assert refusal(hub.c.get("/devices", headers={SCREEN: staff})) == (401, "not_enrolled", "unknown")
    answer = hub.c.get("/screens", headers={**key(made), "authorization": f"Bearer {made['token']}"})
    assert (answer.status_code, answer.json()["detail"]["error"]) == (401, "sign_in")
    # the other hub of the location, with the same secret, takes the same key; another location's does not
    assert ScreenKeys("the location's secret", clock=hub.clock).read(made["token"]) is not None
    assert ScreenKeys("another location", clock=hub.clock).read(made["token"]) is None
    assert ScreenKeys("the location's secret").kept is True


def test_a_key_that_is_forged_or_damaged_reads_as_nothing():
    keys = ScreenKeys("s")
    token, _ = keys.issue("s1", "ipad1")
    body, signature = token.split(".")
    assert keys.read(token) is not None
    assert keys.read("") is None
    assert keys.read(body) is None
    assert keys.read(f"{body}.") is None
    assert keys.read(f"{body}x.{signature}") is None
    assert keys.read(f"{body}.{signature[:-1]}") is None
    assert keys.read("e30." + signature) is None  # `{}` with a signature that is not its own
    bare = ScreenKeys("s")._sign("e30")
    assert keys.read(f"e30.{bare}") is None  # a signed body that is not a grant


def test_the_list_knows_nothing_against_a_screen_that_is_on_no_line():
    """Where the list is not (the cloud; a hub restored from before the screen was enrolled), a key is taken
    on its signature alone (see `pos.identity.screens`)."""
    hub = Hub(secret="shared")
    other = ScreenKeys("shared", clock=hub.clock)
    token, _ = other.issue("s_elsewhere", "ipad9")  # enrolled on a hub whose list this one never saw
    hub.rule(True, headers={SCREEN: hub.keys.terminal()})
    assert hub.c.get("/devices", headers={SCREEN: token}).status_code == 200
    assert hub.screens.standing("s_elsewhere") is None and hub.screens.revoked("s_elsewhere") is False


def test_the_setting_takes_true_or_false_and_nothing_else():
    assert clean_screens({}) == {"enrolled_only": False, "encrypted_only": False}
    assert clean_screens({"enrolled_only": True}) == {"enrolled_only": True, "encrypted_only": False}
    with pytest.raises(ValueError):
        clean_screens({"enrolled_only": "yes"})
    with pytest.raises(ValueError):
        clean_screens({"enrolled_only": 1})


def test_a_screen_is_enrolled_under_a_device_name_by_the_one_pattern():
    """A screen enrolls under the device name the app sends everywhere else. Its name was checked against a
    copy of the pattern for one (`pos.identity.screens.NAME`, beside `pos.devices.DEVICE`), which nothing
    kept the same as the first. It is the pattern itself now."""
    assert NAME.pattern == DEVICE.pattern
    assert NAME.fullmatch("ipad3") and not NAME.fullmatch("ipad 3") and not NAME.fullmatch("x" * 41)


# --- the list in the database, at hand or not -----------------------------------------------------------------


@both.only("postgres")
def test_the_list_in_the_database_has_a_screen_at_hand_while_neither_the_list_nor_its_last_word_is_due():
    ticks, wall = Clock(0.0), Clock()
    screens = both.store(
        lambda: EnrolledScreens(),
        lambda dsn: PgEnrolledScreens(dsn, clock=wall, ticking=ticks, refresh=5.0),
        lent=True,
    )
    assert isinstance(screens, PgEnrolledScreens)
    screens.enroll("s1", "ipad1", "office")
    assert not screens.at_hand("s1")  # never read
    assert screens.standing("s1") == "live"
    assert not screens.at_hand("s1")  # read, never heard from
    screens.heard("s1")
    assert screens.at_hand("s1")
    ticks.now += 5
    assert not screens.at_hand("s1")  # the list is read again
    assert screens.standing("s1") == "live"
    assert screens.at_hand("s1")
    ticks.now += 56
    assert screens.standing("s1") == "live"
    assert not screens.at_hand("s1")  # the list is fresh, and the screen's last word is written again
    screens.heard("s1")
    assert screens.at_hand("s1")
    screens.revoke("s1", "office")
    assert not screens.at_hand("s1")  # a revoke here holds at once
