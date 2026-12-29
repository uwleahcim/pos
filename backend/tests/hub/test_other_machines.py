"""What holds on the machine a script was written on and not on every hub.

The umask. A secret of the hub's is its owner's alone because its mode is said, not because of the umask: on a
machine whose folders carry a default ACL (a `setfacl -d` on /opt, as some images and some administrators have
it) a new file is made as the ACL says and the umask counts for nothing. The first hub laid out on a machine of
CI's (2026-11-30) had the PBX tunnel's key readable by everybody, and ssh in the tunnel refused it as too open
(`infra/hub/ci/hub-check.sh` says at its start what the machine it runs on makes of the umask).

GNU's `install`. Ubuntu has another one from 25.10 on (uutils), which copies what it is handed on a pipe only
until the file is there: `install -m 0644 /dev/stdin file << TEXT` a second time says "No such file or
directory", and the script stops half way (`hubctl firewall on` with the rule put in and no unit to put it back).
The same day's CI, which runs these tests on Ubuntu 26.04, found it."""

from __future__ import annotations

import re

import pytest

from .rig import DUMP, HUB, mode
from .test_bootstrap import a_machine
from .test_copies import TO, Copies


@pytest.mark.parametrize("script", ["hubctl", "bootstrap.sh", "pbx/pos-recordings", "pbx/pos-stereo"])
def test_no_script_has_install_copy_what_it_is_handed_on_a_pipe(script):
    """A script writes such a file with `put`: a temporary file beside it, its mode said, renamed into place.
    (What `put` does where the file is there already is tried in the tests of each command that writes one,
    which CI runs with Ubuntu's own install.)"""
    text = (HUB / script).read_text()
    assert not re.search(r"^[^#\n]*\binstall\b[^\n]*/dev/stdin", text, re.MULTILINE)


def test_the_tunnels_key_is_its_own_alone_where_the_umask_counts_for_nothing(hub):
    hub.open_by_default()
    hub.a_pbx()
    assert hub.hubctl("pbx", "key").returncode == 0
    key = hub.home / "pbx" / "id_ed25519"
    assert mode(key) == "0o600"  # ssh uses no key that others may read
    assert mode(key.parent) == "0o700"


def test_a_key_that_was_left_open_is_closed_by_linking_again(hub):
    """What `hubctl pbx status` tells whoever reads "the PBX refuses the hub's key" to do."""
    hub.a_pbx()
    assert hub.hubctl("pbx", "key").returncode == 0
    key = hub.home / "pbx" / "id_ed25519"
    key.chmod(0o644)
    hub.hubctl("pbx", "link", "root@pbx.example.org", input="s3cret\n")
    assert mode(key) == "0o600"


def test_a_new_hubs_file_of_secrets_is_roots_alone_where_the_umask_counts_for_nothing(hub):
    a_machine(hub, new=True)
    hub.open_by_default()
    hub.rule("ufw", has=["status"], out="Status: inactive\n")
    done = hub.run("bootstrap.sh", "--name", "pos-hub2", "--lan", "172.19.1.179/24", "--admin", "nobody-here")
    assert done.returncode == 0, done.stderr
    assert mode(hub.env_file) == "0o600"


def test_the_file_of_secrets_is_closed_whenever_hubctl_writes_it(hub):
    """A hub laid out on such a machine before this: its file was readable by every user of the hub."""
    hub.env_file.chmod(0o644)
    hub.rule("iptables", has=["-C", "DOCKER-USER"], code=1)
    assert hub.hubctl("firewall", "on", "172.19.1.0/24").returncode == 0
    assert hub.env()["POS_API_FROM"] == "172.19.1.0/24" and mode(hub.env_file) == "0o600"
    hub.env_file.chmod(0o644)
    assert hub.hubctl("firewall", "off").returncode == 0
    assert "POS_API_FROM" not in hub.env() and mode(hub.env_file) == "0o600"


def test_a_backup_is_roots_alone_where_the_umask_counts_for_nothing(hub):
    hub.open_by_default()
    hub.rule("docker", has=["exec", "pg_dump"], out=DUMP)
    done = hub.hubctl("backup")
    assert done.returncode == 0, done.stderr
    (file,) = hub.backup_files()
    assert (mode(hub.backups), mode(file)) == ("0o700", "0o600")


def test_the_keys_of_the_copies_are_roots_alone_where_the_umask_counts_for_nothing(hub):
    """The hub's key for the Macs, which ssh does not use while others may read it (CI's machine found it,
    2026-12-28: ssh-keygen leaves the mode to the umask), and the recovery key."""
    copies = Copies(hub)
    hub.open_by_default()
    copies.set_up()
    assert len(copies.there()) == 1
    assert (mode(copies.state / "id_ed25519"), mode(copies.state / "key")) == ("0o600", "0o600")
    assert mode(copies.state) == "0o700"


def test_a_key_of_the_copies_that_was_left_open_is_closed_by_setting_them_up_again(hub):
    """What `hubctl copies` says to do when the Mac does not take the hub's key."""
    copies = Copies(hub)
    copies.set_up()
    (copies.state / "id_ed25519").chmod(0o644)
    copies.another_day()  # (a copy made in the same second is the one the Mac has: nothing would be sent)
    assert hub.hubctl("copies", "now").returncode == 1
    assert "hubctl copies to it once more" in hub.hubctl("copies").stdout
    copies.set_up()
    assert mode(copies.state / "id_ed25519") == "0o600"


def test_a_computer_that_takes_copies_lets_the_hub_in_where_its_umask_counts_for_nothing(hub):
    """Nor does sshd go by a list of keys, or a folder of it, that others may write. The program that the hub's key
    runs, and the copies, are that person's alone too."""
    copies = Copies(hub)
    there = copies.macs / TO
    hub.open_by_default(there)
    copies.set_up()
    assert (mode(there / ".ssh"), mode(there / ".ssh" / "authorized_keys")) == ("0o700", "0o600")
    assert (mode(there / ".pos-copies"), mode(there / "POS copies")) == ("0o700", "0o700")
