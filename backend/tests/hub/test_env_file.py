"""What hubctl writes into /opt/pos/.env reaches the hub's services as it was typed, whatever is in it.

Docker Compose reads that file and takes a `$`, a quote, a `#` for its own: a secret written there as it was
typed ("pa$word") reached the API with a piece missing ("pa"), and the PBX turned the hub away."""

from __future__ import annotations

import pytest

from .rig import REAL_DOCKER, mode

needs_compose = pytest.mark.skipif(REAL_DOCKER is None, reason="Docker Compose reads the file, and is not here")

SECRETS = [
    "plain-Secret_123",
    "pa$word",
    "$HOME and ${HOME}",
    "two$$dollars",
    "it's",
    'say "hi"',
    "'quoted'",
    "back\\slash",
    "two\\\\backslashes",
    "ends in one\\",
    "not a line end \\n nor a tab \\t",
    "a#b",
    "a #b and more",
    "`tick` !bang %p a=b",
    "x;y|z&(w)<v>*?[u]{t}~",
    "\\$ and \\\" and \\'",
    "é ü 中文",
    "-starts-with-a-dash",
    # the spaces around it are part of it: before, the prompt itself dropped them, and the PBX turned the hub away
    " a space before, and one after ",
    "two words",
]


def link(hub, secret: str, *more: str):
    return hub.hubctl("pbx", "link", "root@pbx.example.org", *more, input=secret + "\n")


@needs_compose
@pytest.mark.parametrize("secret", SECRETS)
def test_a_secret_reaches_the_api_as_it_was_typed(hub, secret):
    hub.a_pbx()
    done = link(hub, secret)
    assert done.returncode == 0, done.stderr + done.stdout
    assert hub.as_compose_reads("api", "POS_AMI_SECRET") == secret
    assert secret not in done.stdout + done.stderr  # and it is never shown


@needs_compose
@pytest.mark.parametrize("secret", ["pa$word", 'it\'s "quoted" \\ and $more'])
def test_enter_keeps_the_saved_secret_as_it_is_however_often(hub, secret):
    hub.a_pbx()
    assert link(hub, secret).returncode == 0
    for _ in range(3):
        assert link(hub, "").returncode == 0  # Enter alone
    assert hub.as_compose_reads("api", "POS_AMI_SECRET") == secret
    assert hub.env_file.read_text().count("POS_AMI_SECRET=") == 1


@needs_compose
def test_a_secret_an_older_hubctl_wrote_as_it_was_typed_is_kept_as_typed(hub):
    """On a hub linked before, the line is the secret bare. Enter keeps what was typed, now written so that
    it arrives whole."""
    hub.a_pbx()
    hub.env_file.write_text(hub.env_file.read_text() + "POS_AMI_SECRET=pa$word\n")
    assert link(hub, "").returncode == 0
    assert hub.as_compose_reads("api", "POS_AMI_SECRET") == "pa$word"


@needs_compose
def test_the_other_lines_of_the_file_stay_as_they_are(hub):
    hub.a_pbx()
    more = "POS_LOCATION=winchester\nPOS_PRINTERS=kitchen=10.27.1.5/escpos\n"
    hub.env_file.write_text(hub.env_file.read_text() + more)
    assert link(hub, "pa$word", "pos-ami").returncode == 0
    env = hub.env()
    assert (env["POS_LOCATION"], env["POS_PRINTERS"], env["POSTGRES_PASSWORD"]) == (
        "winchester",
        "kitchen=10.27.1.5/escpos",
        "0123abcd",
    )
    assert (env["POS_PBX_SSH"], env["POS_AMI_HOST"], env["POS_AMI_USER"]) == ("root@pbx.example.org", "pbx", "pos-ami")
    assert env["COMPOSE_PROFILES"] == "pbx"
    assert mode(hub.env_file) == "0o600"


def test_a_value_that_needs_no_quotes_is_written_bare_as_before(hub):
    assert hub.hubctl("printers", "kitchen=10.27.1.5/escpos,bar=10.27.1.6:9100/star").returncode == 0
    assert hub.env()["POS_PRINTERS"] == "kitchen=10.27.1.5/escpos,bar=10.27.1.6:9100/star"


def test_the_file_of_secrets_is_written_as_roots_alone(hub):
    """Whatever hubctl asks of another program while it writes, it asks with nothing left open to others."""
    assert hub.hubctl("printers", "kitchen=10.27.1.5").returncode == 0
    assert mode(hub.env_file) == "0o600"
    assert {call["umask"] for call in hub.calls("docker")} == {0o077}
