"""`hubctl update` and `hubctl rollback`: a backup first, the source fetched as whoever owns the clone, the
version that ran kept to go back to, and an update that leaves the API down undone by itself
(docs/hub-operations.md, "Updating", "Going back")."""

from __future__ import annotations

import re

from .rig import REPO

OLD, NEW = "1111111111111111111111111111111111111111", "2222222222222222222222222222222222222222"
OLDER = "0000000000000000000000000000000000000000"
HEALTH = r"127\.0\.0\.1:8000/health"


def an_update_waits(hub, *, built: bool = True, fetched: bool = True) -> None:
    """A hub on OLD whose clone is one pull behind: the pull brings NEW, and the build makes another image.
    `built=False`: what came changes nothing the image is built from (the hub's own scripts, the settings of
    its services), so the build makes the image the hub has. `fetched=False`: the pull brings nothing."""
    hub.rule("git", has=["rev-parse", "HEAD"], out=(NEW if fetched else OLD) + "\n")
    hub.rule("git", has=["rev-parse", "HEAD"], out=OLD + "\n", times=1)
    now = "sha256:new\n" if built else "sha256:old\n"
    hub.rule("docker", has=["image", "inspect"], like="pos-backend:local", out=now)
    hub.rule("docker", has=["image", "inspect"], like="pos-backend:local", out="sha256:old\n", times=1)


def at(lines: list[str], *words: str) -> int:
    return next(i for i, line in enumerate(lines) if all(word in line for word in words))


def test_an_update_backs_up_fetches_builds_starts_and_waits_for_the_api(hub):
    an_update_waits(hub)
    done = hub.hubctl("update")
    assert done.returncode == 0, done.stderr + done.stdout
    order = hub.asked()
    steps = [
        at(order, "docker", "pg_dump"),
        at(order, "git", "pull --ff-only"),
        at(order, "docker build"),
        at(order, "docker", "up -d --remove-orphans"),
        at(order, "curl", "127.0.0.1:8000/health"),
    ]
    assert steps == sorted(steps)
    assert len(hub.backup_files()) == 1
    assert (hub.root / "usr/local/bin/hubctl").read_text() == (REPO / "infra/hub/hubctl").read_text()
    assert "hubctl rollback" in done.stdout


def test_the_backup_made_first_must_be_whole_or_nothing_is_updated(hub):
    an_update_waits(hub)
    hub.rule("docker", has=["exec", "pg_dump"], code=1)
    done = hub.hubctl("update")
    assert done.returncode != 0 and "Nothing was updated" in done.stderr and "--no-backup" in done.stderr
    assert hub.asked("git", "pull") == [] and hub.asked("docker", "build") == []


def test_with_the_database_down_on_purpose_an_update_can_go_without_the_backup(hub):
    an_update_waits(hub)
    hub.rule("docker", has=["exec", "pg_dump"], code=1)
    done = hub.hubctl("update", "--no-backup")
    assert done.returncode == 0, done.stderr
    assert hub.asked("docker", "pg_dump") == [] and len(hub.asked("docker", "build")) == 1


def test_the_source_is_fetched_as_whoever_owns_the_clone(hub):
    """Before, `sudo hubctl update` pulled as root: with root's own keys for GitHub or none, and leaving files
    in the owner's clone that the owner could no longer write."""
    an_update_waits(hub)
    hub.rule("stat", has=["-c", "%U"], out="mike\n")
    hub.rule("getent", has=["passwd", "mike"], out="mike:x:1000:1000:Mike:/home/mike:/bin/bash\n")
    assert hub.hubctl("update").returncode == 0
    (pull,) = hub.asked("runuser", "pull")
    assert pull == f"runuser -u mike -- env HOME=/home/mike git -C {REPO} pull --ff-only"
    (as_git,) = hub.calls("git", "pull")
    assert as_git["umask"] == 0o022  # a clone's files are made as a clone's files are, not as the hub's secrets
    # what earlier updates left in the clone as root's is the owner's again, before the owner pulls
    order = hub.asked()
    assert at(order, "chown -R -h --from=root mike:", str(REPO)) < at(order, "runuser", "pull")


def test_where_the_owner_cannot_fetch_root_does_as_before(hub):
    """A hub set up with root's own key for GitHub goes on updating."""
    an_update_waits(hub)
    hub.rule("stat", has=["-c", "%U"], out="mike\n")
    hub.rule("getent", has=["passwd", "mike"], out="mike:x:1000:1000:Mike:/home/mike:/bin/bash\n")
    hub.rule("git", has=["pull"], code=128, err="git@github.com: Permission denied (publickey).\n", times=1)
    done = hub.hubctl("update")
    assert done.returncode == 0, done.stderr
    pulls = hub.asked("git", "pull")
    assert len(pulls) == 2 and f"-c safe.directory={REPO}" in pulls[1]
    assert "as root" in done.stdout + done.stderr
    assert len(hub.asked("chown", "--from=root")) == 2  # and what root's pull left is given back again


def test_a_clone_of_roots_is_fetched_by_root(hub):
    an_update_waits(hub)
    hub.rule("stat", has=["-c", "%U"], out="root\n")
    assert hub.hubctl("update").returncode == 0
    assert hub.asked("runuser") == [] and len(hub.asked("git", "pull")) == 1


def test_a_source_that_cannot_be_fetched_changes_nothing(hub):
    an_update_waits(hub)
    hub.rule("git", has=["pull"], code=1, err="fatal: Not possible to fast-forward, aborting.\n")
    done = hub.hubctl("update")
    assert done.returncode != 0 and "Nothing was updated" in done.stderr
    assert hub.asked("docker", "build") == [] and hub.asked("docker", "up") == []
    assert not (hub.root / "usr/local/bin/hubctl").exists()


def test_the_version_that_ran_is_kept_to_go_back_to(hub):
    an_update_waits(hub)
    assert hub.hubctl("update").returncode == 0
    assert hub.asked("docker", "tag") == ["docker tag sha256:old pos-backend:previous"]
    assert (hub.home / "previous-commit").read_text().strip() == OLD
    order = hub.asked()
    assert at(order, "docker build") < at(order, "docker tag") < at(order, "docker", "up -d")


def test_an_update_that_brought_nothing_keeps_the_way_back_it_had(hub):
    """`hubctl update` twice in a row: the second must not make "the version before" the one that runs."""
    an_update_waits(hub, built=False, fetched=False)
    (hub.home / "previous-commit").write_text("0000000\n")
    done = hub.hubctl("update")
    assert done.returncode == 0 and "Nothing new" in done.stdout
    assert hub.asked("docker", "tag") == []
    assert (hub.home / "previous-commit").read_text() == "0000000\n"


def test_new_scripts_with_the_same_image_are_an_update_to_go_back_from_too(hub):
    """An update that brings a new compose file or hubctl and nothing the image is built from. Before, it kept
    nothing: `hubctl rollback` then went to the version before the one before, with the newer scripts left
    in place, or said there was nothing to go back to."""
    an_update_waits(hub, built=False)
    (hub.home / "previous-commit").write_text(OLDER + "\n")
    done = hub.hubctl("update")
    assert done.returncode == 0, done.stderr
    assert hub.asked("docker", "tag") == ["docker tag sha256:old pos-backend:previous"]
    assert (hub.home / "previous-commit").read_text().strip() == OLD
    assert f"Updated ({OLD[:7]} to {NEW[:7]})" in done.stdout and "hubctl rollback" in done.stdout


def test_new_scripts_that_leave_the_api_down_are_undone_like_a_new_image(hub):
    """Before: "this update changed nothing that could be undone", and the hub stayed down on a compose file
    its API does not start under."""
    an_update_waits(hub, built=False)
    hub.rule("curl", like=HEALTH, code=7, times=3)  # down under the new settings, up under the old
    done = hub.hubctl("update", POS_HEALTH_WAIT="3")
    assert done.returncode != 0 and "went back" in done.stderr
    assert hub.asked("git", "reset") == [f"git -C {REPO} reset --keep {OLD}"]
    assert len(hub.asked("docker", "up", "--remove-orphans")) == 2
    order = hub.asked()
    ups = [i for i, line in enumerate(order) if "up -d --remove-orphans" in line]
    assert ups[0] < at(order, "git", "reset --keep") < ups[1]  # started again on the source put back


def test_an_update_undone_by_itself_leaves_the_version_before_as_it_was(hub):
    """Going back swaps the two versions, so that `hubctl rollback` a second time goes forward again. After
    an update that did not start, forward was the build that did not start: the next `hubctl rollback` took
    the hub down again. The version kept before the update is the one kept after it."""
    an_update_waits(hub)
    hub.rule("docker", has=["image", "inspect"], like="pos-backend:previous", out="sha256:older\n")
    (hub.home / "previous-commit").write_text(OLDER + "\n")
    hub.rule("curl", like=HEALTH, code=7, times=3)
    done = hub.hubctl("update", POS_HEALTH_WAIT="3")
    assert done.returncode != 0 and "went back" in done.stderr
    tags = hub.asked("docker", "tag")
    assert "docker tag pos-backend:previous pos-backend:local" in tags
    assert "docker tag sha256:new pos-backend:previous" not in tags
    assert tags[-1] == "docker tag sha256:older pos-backend:previous"
    assert (hub.home / "previous-commit").read_text().strip() == OLDER
    assert f"reset --keep {OLD}" in " ".join(hub.asked("git", "reset"))  # the source is the one that ran


def test_a_first_update_undone_by_itself_keeps_no_version_to_go_to(hub):
    """With nothing kept before the update, nothing is kept after it: `hubctl rollback` says so, where it
    would have started the build that did not come up."""
    an_update_waits(hub)
    hub.rule("docker", has=["image", "inspect"], like="pos-backend:previous", code=1, err="No such image\n")
    hub.rule("curl", like=HEALTH, code=7, times=3)
    done = hub.hubctl("update", POS_HEALTH_WAIT="3")
    assert done.returncode != 0 and "went back" in done.stderr
    assert "docker tag sha256:new pos-backend:previous" not in hub.asked("docker", "tag")
    assert hub.asked("docker", "rmi") == ["docker rmi --no-prune pos-backend:previous"]
    assert not (hub.home / "previous-commit").exists()


def test_a_build_that_fails_leaves_the_hub_as_it_was(hub):
    an_update_waits(hub)
    hub.rule("docker", has=["build"], code=1, err="ERROR: failed to solve\n")
    done = hub.hubctl("update")
    assert done.returncode != 0 and "Nothing was updated" in done.stderr
    assert hub.asked("docker", "up") == [] and hub.asked("docker", "tag") == []
    assert hub.asked("git", "reset") == [f"git -C {REPO} reset --keep {OLD}"]  # the source is back where it was


def test_an_api_that_does_not_come_up_is_put_back_to_the_version_before(hub):
    an_update_waits(hub)
    hub.rule("curl", like=r"127\.0\.0\.1:8000/health", code=7, times=3)  # down for the new one, up for the old
    done = hub.hubctl("update", POS_HEALTH_WAIT="3")
    assert done.returncode != 0
    assert "went back" in done.stderr
    order = hub.asked()
    back = at(order, "docker tag pos-backend:previous pos-backend:local")
    assert at(order, "docker tag sha256:old pos-backend:previous") < back
    assert at(order, "git", f"reset --keep {OLD}") > back
    assert len(hub.asked("docker", "up", "--remove-orphans")) == 2
    assert "hubctl logs api" in done.stderr


def test_a_kept_version_docker_no_longer_has_does_not_stop_the_going_back(hub):
    an_update_waits(hub)
    hub.rule("docker", has=["image", "inspect"], like="pos-backend:previous", out="sha256:older\n")
    hub.rule("docker", has=["tag", "sha256:older"], code=1, err="Error response from daemon: No such image\n")
    (hub.home / "previous-commit").write_text(OLDER + "\n")
    hub.rule("curl", like=HEALTH, code=7, times=3)
    done = hub.hubctl("update", POS_HEALTH_WAIT="3")
    assert "went back" in done.stderr and len(hub.asked("docker", "up", "--remove-orphans")) == 2
    assert hub.asked("docker", "rmi") == ["docker rmi --no-prune pos-backend:previous"]
    assert not (hub.home / "previous-commit").exists()


def test_an_api_that_stays_down_after_going_back_is_said_plainly(hub):
    an_update_waits(hub)
    hub.rule("curl", like=r"127\.0\.0\.1:8000/health", code=7)
    done = hub.hubctl("update", POS_HEALTH_WAIT="2")
    assert done.returncode != 0 and "NOT up" in done.stderr


def test_rollback_goes_back_and_again_goes_forward(hub):
    hub.rule("git", has=["rev-parse", "HEAD"], out=NEW + "\n")
    hub.rule("docker", has=["image", "inspect"], like="pos-backend:local", out="sha256:new\n")
    hub.rule("docker", has=["image", "inspect"], like="pos-backend:previous", out="sha256:old\n")
    (hub.home / "previous-commit").write_text(OLD + "\n")
    done = hub.hubctl("rollback")
    assert done.returncode == 0, done.stderr
    assert hub.asked("docker", "tag") == [
        "docker tag pos-backend:previous pos-backend:local",
        "docker tag sha256:new pos-backend:previous",
    ]
    assert hub.asked("git", "reset") == [f"git -C {REPO} reset --keep {OLD}"]
    assert (hub.home / "previous-commit").read_text().strip() == NEW  # so that a second rollback goes forward
    assert len(hub.asked("docker", "up", "--remove-orphans")) == 1
    assert "database" in done.stdout  # says that the database stays as it is, and where the backup is


OWN = "-A POS-API -i br-0a1b2c3d4e5f -j RETURN"  # the rule for an interface of the hub's own services


def a_firewall(hub) -> None:
    """The owner named the networks that reach the API (`hubctl firewall on`)."""
    hub.env_file.write_text(hub.env_file.read_text() + "POS_API_FROM=172.19.1.0/24\n")


def test_an_update_puts_the_firewalls_rule_in_place_again_once_the_services_are_up(hub):
    """An update may make the services' networks anew, on interfaces the rule has not heard of."""
    an_update_waits(hub)
    a_firewall(hub)
    assert hub.hubctl("update").returncode == 0
    order = hub.asked()
    assert at(order, "docker", "up -d --remove-orphans") < at(order, "iptables", OWN)
    named = "-A POS-API -p tcp -s 172.19.1.0/24 -m conntrack --ctorigdstport 8000 --ctdir ORIGINAL -j RETURN"
    assert f"iptables -w {named}" in order


def test_going_back_puts_it_in_place_again_too(hub):
    hub.rule("docker", has=["image", "inspect"], like="pos-backend:previous", out="sha256:old\n")
    (hub.home / "previous-commit").write_text(OLD + "\n")
    a_firewall(hub)
    assert hub.hubctl("rollback").returncode == 0
    order = hub.asked()
    assert at(order, "docker", "up -d --remove-orphans") < at(order, "iptables", OWN)


def test_a_hub_with_no_firewall_of_ours_gets_none_at_an_update(hub):
    an_update_waits(hub)
    assert hub.hubctl("update").returncode == 0
    assert hub.asked("iptables") == []


def test_a_rule_that_cannot_be_put_back_is_said_and_the_update_stands(hub):
    an_update_waits(hub)
    a_firewall(hub)
    hub.rule("iptables", has=["-n", "-L", "DOCKER-USER"], code=1)
    done = hub.hubctl("update")
    assert done.returncode == 0 and "hubctl firewall apply" in done.stderr


def test_rollback_with_nothing_to_go_back_to_says_so(hub):
    hub.rule("docker", has=["image", "inspect"], like="pos-backend:previous", code=1, err="No such image\n")
    done = hub.hubctl("rollback")
    assert done.returncode != 0 and "nothing to go back to" in done.stderr
    assert hub.asked("docker", "tag") == [] and hub.asked("docker", "up") == []


def test_a_hub_whose_folders_docker_made_gets_them_as_the_apis_own(hub):
    """A folder the compose file mounts and nobody made is made by Docker, as root's and open to read."""
    an_update_waits(hub)
    assert hub.hubctl("update").returncode == 0
    made = hub.asked("install", "-d")
    for folder in ("apns", "pbx", "pbx-recordings", "photos"):
        assert f"install -d -m 0700 -o 10001 -g 10001 {hub.home}/{folder}" in made


def test_the_photos_folder_is_the_apis_own_before_the_services_start_on_the_update_that_brings_it(hub):
    """The update that brings the event photos' folder (audit of 2026-11-29, workstream 7) mounts
    /opt/pos/photos into the API. Made by Docker it would be root's, and no picture could be written: it is
    made as the API's own first, by the hubctl that came with the source, in this same update."""
    an_update_waits(hub)
    assert hub.hubctl("update").returncode == 0
    asked = hub.asked()
    made = asked.index(f"install -d -m 0700 -o 10001 -g 10001 {hub.home}/photos")
    started = next(n for n, call in enumerate(asked) if call.startswith("docker compose") and " up -d" in call)
    assert made < started


def test_status_says_how_the_event_photos_folder_stands(hub):
    said = hub.hubctl("status").stdout
    assert "photos: no folder yet (hubctl update makes it)" in said.splitlines()
    folder = hub.home / "photos"
    (folder / "ab").mkdir(parents=True)
    (folder / "ab" / f"ab{'0' * 30}.jpg").write_bytes(b"\xff\xd8" * 2000)
    (folder / "cd").mkdir()
    (folder / "cd" / f"cd{'1' * 30}.jpg").write_bytes(b"\xff\xd8" * 2000)
    (folder / "cd" / f".cd{'1' * 30}.jpg.x1y2.new").write_bytes(b"half a picture")
    hub.rule("stat", has=["-c", "%u"], out="0\n")  # as Docker makes a folder that nobody made: root's
    said = hub.hubctl("status").stdout
    assert (
        f"photos: {folder} is not the API's own, so no photo is kept (hubctl update puts that right)"
        in said.splitlines()
    )
    hub.rule("stat", has=["-c", "%u"], out="10001\n")
    done = hub.hubctl("status")
    assert done.returncode == 0, done.stderr
    assert re.search(rf"^photos: 2 kept in {re.escape(str(folder))} \(\S+\)$", done.stdout, re.MULTILINE)
    assert "disk:" in done.stdout and "backup:" in done.stdout  # and the status goes on to its end


def test_an_update_never_starts_with_a_hubctl_that_does_not_read(hub, tmp_path):
    """The hubctl that comes with the source takes over half way; one that bash cannot read must not."""
    an_update_waits(hub)
    clone = tmp_path / "clone"
    (clone / "infra/hub").mkdir(parents=True)
    (clone / "infra/hub/hubctl").write_text("#!/usr/bin/env bash\nif then fi (\n")
    (hub.home / "src").unlink()
    (hub.home / "src").symlink_to(clone)
    done = hub.hubctl("update")
    assert done.returncode != 0 and "Nothing was updated" in done.stderr
    assert hub.asked("docker", "build") == [] and not (hub.root / "usr/local/bin/hubctl").exists()


def a_linked_pbx(hub, *, known: bool) -> None:
    hub.env_file.write_text(hub.env_file.read_text() + "COMPOSE_PROFILES=pbx\nPOS_PBX_SSH=root@pbx.example.org\n")
    (hub.home / "pbx").mkdir()
    (hub.home / "pbx" / "id_ed25519").write_text("PRIVATE\n")
    if known:
        (hub.home / "pbx" / "known_hosts").write_text("pbx.example.org ssh-ed25519 AAAA\n")


def test_a_hub_linked_long_ago_meets_the_pbx_once_so_its_tunnel_knows_it(hub):
    """The tunnel no longer takes whatever host key it is shown as it starts. A hub with none on file gets
    the one the PBX shows now, once, at the update that brings the stricter tunnel."""
    an_update_waits(hub)
    a_linked_pbx(hub, known=False)
    hub.a_pbx()
    assert hub.hubctl("update").returncode == 0
    (met,) = hub.asked("ssh")
    known = hub.home / "pbx" / "known_hosts"
    assert f"UserKnownHostsFile={known}" in met and "StrictHostKeyChecking=accept-new" in met and "BatchMode=yes" in met
    assert met.endswith("root@pbx.example.org true")
    assert known.read_text() != ""
    assert f"chown 10001:10001 {known}" in hub.asked("chown")
    order = hub.asked()
    assert at(order, "ssh", "accept-new") < at(order, "docker", "up -d")


def test_a_hub_that_knows_its_pbx_asks_it_nothing(hub):
    an_update_waits(hub)
    a_linked_pbx(hub, known=True)
    assert hub.hubctl("update").returncode == 0
    assert hub.asked("ssh") == []
    assert (hub.home / "pbx" / "known_hosts").read_text() == "pbx.example.org ssh-ed25519 AAAA\n"


def test_a_hub_with_no_phones_asks_nobody(hub):
    an_update_waits(hub)
    assert hub.hubctl("update").returncode == 0
    assert hub.asked("ssh") == []


def test_status_says_how_the_backups_stand(hub):
    hub.rule("systemctl", has=["is-enabled"], code=1)
    said = hub.hubctl("status").stdout
    assert "backup: none yet (hubctl backup); none by itself (hubctl backup nightly on)" in said
    hub.a_backup("pos-20261129-034100.sql.gz")
    hub.rule("systemctl", has=["is-enabled"], code=0)
    said = hub.hubctl("status").stdout
    assert "backup: the newest is pos-20261129-034100.sql.gz; one every night" in said


def test_status_says_which_migration_the_database_has(hub):
    """Asked of the database itself and not of the API, so that it is said when the API is what is down: the
    newest step written down in `schema_migrations` (docs/migrations.md)."""
    hub.rule("docker", has=["exec", "psql"], like="schema_migrations", out="1 (baseline)\n")
    hub.rule("curl", like=r"127\.0\.0\.1:8000/health", code=7)
    done = hub.hubctl("status")
    assert done.returncode == 0, done.stderr
    assert "schema: 1 (baseline)" in done.stdout.splitlines()
    asked = hub.asked("docker", "psql")
    assert len(asked) == 1 and "exec -T db psql -U pos -d pos " in asked[0]
    assert "SELECT" in asked[0] and not re.search(r"\b(CREATE|ALTER|INSERT|UPDATE|DELETE|DROP)\b", asked[0])


def test_status_goes_on_when_the_database_cannot_say_which_migration_it_has(hub):
    """A database that is down, or one from before the migrations on a hub whose API never came up."""
    hub.rule("docker", has=["exec", "psql"], code=1, err='ERROR:  relation "schema_migrations" does not exist\n')
    done = hub.hubctl("status")
    assert done.returncode == 0, done.stderr
    assert "schema: not known (" in done.stdout and "hubctl logs api" in done.stdout
    assert "disk:" in done.stdout and "backup:" in done.stdout
    assert "does not exist" not in done.stderr  # what psql said is not passed on as if something were wrong


def test_status_goes_on_to_the_end_when_the_clock_does_not_answer(hub):
    """Before, a hub whose clock service was down (or not there) had its status stop at "time:", with
    nothing said about the disk or the backups, the two lines an owner looks for when something is wrong."""
    hub.rule("chronyc", code=1, err="506 Cannot talk to daemon\n")
    done = hub.hubctl("status")
    assert done.returncode == 0, done.stderr
    assert "time: unknown" in done.stdout and "disk:" in done.stdout and "backup:" in done.stdout
