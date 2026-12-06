"""`hubctl screens` and the terminal's own key (docs/screens.md): the list, a key taken back and the rule go
to the API's own program inside its container, and every call hubctl makes to the API carries the key that
program mints, so hubctl keeps working once the location takes calls from enrolled screens only."""

from __future__ import annotations

SCREENCTL = ["exec", "-T", "api", "python", "-m", "pos.identity.screenctl"]


def screenctl_calls(hub) -> list[list[str]]:
    """What hubctl asked of the screens' program, each call as the words after the program's name."""
    asked = hub.calls("docker", "pos.identity.screenctl")
    return [c["argv"][c["argv"].index("pos.identity.screenctl") + 1 :] for c in asked]


def test_the_list_a_revoke_and_the_rule_go_to_the_api_s_own_program(hub):
    assert hub.hubctl("screens").returncode == 0
    assert hub.hubctl("screens", "list").returncode == 0
    assert hub.hubctl("screens", "revoke", "ipad1").returncode == 0
    assert hub.hubctl("screens", "rule", "on").returncode == 0
    assert hub.hubctl("screens", "rule", "off").returncode == 0
    assert screenctl_calls(hub) == [["list"], ["list"], ["revoke", "ipad1"], ["rule", "on"], ["rule", "off"]]
    (first,) = [c for c in hub.calls("docker", "pos.identity.screenctl") if c["argv"][-1] == "ipad1"]
    at = first["argv"].index("exec")
    assert first["argv"][at : at + len(SCREENCTL)] == SCREENCTL  # `docker compose ... exec -T api python -m ...`


def test_a_screen_s_name_goes_to_the_program_as_one_word_whatever_is_in_it(hub):
    """What is typed is an argument of the program's and nothing else: not a word of the shell's."""
    done = hub.hubctl("screens", "revoke", "ipad1; rm -rf /")
    assert done.returncode == 0
    assert screenctl_calls(hub) == [["revoke", "ipad1; rm -rf /"]]


def test_anything_else_is_usage_and_asks_nothing_of_the_hub(hub):
    for words in (("screens", "revoke"), ("screens", "rule"), ("screens", "rule", "maybe"), ("screens", "forget", "x")):
        done = hub.hubctl(*words)
        assert done.returncode == 2 and "usage: hubctl screens" in done.stderr, words
    assert hub.asked("docker") == []


def test_hubctl_s_calls_to_the_api_carry_the_terminal_s_key_when_the_hub_mints_one(hub):
    hub.rule("docker", has=["exec", "pos.identity.screenctl", "token"], out="eyJ0.sig\n")
    hub.rule("curl", like="/push/status", out='{"configured": false}')
    assert hub.hubctl("push", "status").returncode == 0
    (status,) = [c for c in hub.calls("curl") if any("/push/status" in word for word in c["argv"])]
    assert status["argv"][:2] == ["-H", "x-pos-screen: eyJ0.sig"]
    assert screenctl_calls(hub) == [["token"]]


def test_a_hub_that_mints_no_key_is_called_as_it_always_was(hub):
    """An older hub, or an API that is down: the program answers nothing, and the call goes out bare."""
    hub.rule("curl", like="/push/status", out='{"configured": false}')
    assert hub.hubctl("push", "status").returncode == 0
    (status,) = [c for c in hub.calls("curl") if any("/push/status" in word for word in c["argv"])]
    assert "-H" not in status["argv"]
    # and nothing that is not a key is sent as one
    hub.forget()
    hub.rule("docker", has=["exec", "pos.identity.screenctl", "token"], out="Error: no such service\n")
    assert hub.hubctl("push", "status").returncode == 0
    (status,) = [c for c in hub.calls("curl") if any("/push/status" in word for word in c["argv"])]
    assert "-H" not in status["argv"]


def test_the_hub_s_own_health_is_asked_without_a_key(hub):
    """`/health` is open to everybody, and is asked before the API is up, when nothing could mint a key."""
    hub.rule("docker", has=["exec", "pos.identity.screenctl", "token"], out="eyJ0.sig\n")
    assert hub.hubctl("status").returncode == 0
    for call in hub.calls("curl"):
        if any("/health" in word for word in call["argv"]):
            assert "-H" not in call["argv"]


def test_status_says_when_the_line_that_trusts_screens_about_who_is_signed_in_is_in(hub):
    """docs/security.md, "Changing over": the line holds a week, and status says it is there until it is taken out."""
    assert "POS_UNSIGNED_SCREENS" not in hub.hubctl("status").stdout
    hub.env_file.write_text(hub.env_file.read_text() + "POS_UNSIGNED_SCREENS=1\n")
    said = hub.hubctl("status").stdout
    assert "screens: POS_UNSIGNED_SCREENS is in" in said
    assert "7 days" in said and "take the line out" in said
