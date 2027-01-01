"""`hubctl update` and `hubctl rollback`: a backup first, the source fetched as whoever owns the clone, the
version that ran kept to go back to, and an update that leaves the API down undone by itself
(docs/hub-operations.md, "Updating", "Going back")."""

from __future__ import annotations

import re

from .rig import REPO

OLD, NEW = "1111111111111111111111111111111111111111", "2222222222222222222222222222222222222222"
OLDER = "0000000000000000000000000000000000000000"
HEALTH = r"127\.0\.0\.1:8000/health"
# the names an image keeps while its own goes to another one (hubctl, `aside`)
RAN, KEPT, LEAVING = "pos-backend:before-update", "pos-backend:previous-kept", "pos-backend:leaving"


def an_update_waits(hub, *, built: bool = True, fetched: bool = True) -> None:
    """A hub on OLD whose clone is one pull behind: the pull brings NEW, and the build makes another image.
    `built=False`: what came changes nothing the image is built from (the hub's own scripts, the settings of
    its services), so the build makes the image the hub has. `fetched=False`: the pull brings nothing."""
    hub.rule("git", has=["rev-parse", "HEAD"], out=(NEW if fetched else OLD) + "\n")
    hub.rule("git", has=["rev-parse", "HEAD"], out=OLD + "\n", times=1)
    now = "sha256:new\n" if built else "sha256:old\n"
    hub.rule("docker", has=["image", "inspect"], like="pos-backend:local", out=now)
    # asked twice before the build: which image runs, and what it is made of
    hub.rule("docker", has=["image", "inspect"], like="pos-backend:local", out="sha256:old\n", times=2)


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
    assert hub.asked("docker", "tag") == [
        f"docker tag pos-backend:local {RAN}",  # while the name still is the version that ran
        f"docker tag pos-backend:previous {KEPT}",
        f"docker tag {RAN} pos-backend:previous",
    ]
    assert (hub.home / "previous-commit").read_text().strip() == OLD
    order = hub.asked()
    kept = at(order, f"docker tag {RAN} pos-backend:previous")
    assert at(order, f"docker tag pos-backend:local {RAN}") < at(order, "docker build") < kept
    assert kept < at(order, "docker", "up -d")
    # the names of the meantime are taken off again, and only the names
    assert hub.asked("docker", "rmi") == [f"docker rmi --no-prune {RAN}", f"docker rmi --no-prune {KEPT}"]


def test_an_update_that_brought_nothing_keeps_the_way_back_it_had(hub):
    """`hubctl update` twice in a row: the second must not make "the version before" the one that runs."""
    an_update_waits(hub, built=False, fetched=False)
    (hub.home / "previous-commit").write_text("0000000\n")
    done = hub.hubctl("update")
    assert done.returncode == 0 and "Nothing new" in done.stdout
    # nothing onto "previous"; and the image that runs has its name back from the build that made the same
    assert hub.asked("docker", "tag") == [f"docker tag pos-backend:local {RAN}", f"docker tag {RAN} pos-backend:local"]
    assert hub.asked("docker", "rmi") == [f"docker rmi --no-prune {RAN}"]
    assert (hub.home / "previous-commit").read_text() == "0000000\n"


def test_new_scripts_with_the_same_image_are_an_update_to_go_back_from_too(hub):
    """An update that brings a new compose file or hubctl and nothing the image is built from. Before, it kept
    nothing: `hubctl rollback` then went to the version before the one before, with the newer scripts left
    in place, or said there was nothing to go back to."""
    an_update_waits(hub, built=False)
    (hub.home / "previous-commit").write_text(OLDER + "\n")
    done = hub.hubctl("update")
    assert done.returncode == 0, done.stderr
    assert hub.asked("docker", "tag")[-1] == f"docker tag {RAN} pos-backend:previous"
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
    assert "docker tag pos-backend:local pos-backend:previous" not in tags  # never the build that did not start
    assert tags[-1] == f"docker tag {KEPT} pos-backend:previous"
    assert (hub.home / "previous-commit").read_text().strip() == OLDER
    assert f"reset --keep {OLD}" in " ".join(hub.asked("git", "reset"))  # the source is the one that ran


def test_a_first_update_undone_by_itself_keeps_no_version_to_go_to(hub):
    """With nothing kept before the update, nothing is kept after it: `hubctl rollback` says so, where it
    would have started the build that did not come up."""
    an_update_waits(hub)
    hub.rule("docker", has=["tag", "pos-backend:previous", KEPT], code=1, err="No such image\n")
    hub.rule("curl", like=HEALTH, code=7, times=3)
    done = hub.hubctl("update", POS_HEALTH_WAIT="3")
    assert done.returncode != 0 and "went back" in done.stderr
    assert "docker tag pos-backend:local pos-backend:previous" not in hub.asked("docker", "tag")
    assert hub.asked("docker", "rmi") == [f"docker rmi --no-prune {RAN}", "docker rmi --no-prune pos-backend:previous"]
    assert not (hub.home / "previous-commit").exists()


def test_an_update_goes_through_on_a_docker_that_forgets_an_image_with_no_name(hub):
    """The owner's hub, 2026-12-01. Its Docker keeps images in containerd's store, where the build that takes
    `pos-backend:local` leaves the image that ran with no name, and so with no id that names it. `docker tag
    <that id> pos-backend:previous` answered "No such image", and under `set -e` the update ended there: the
    new version built, never started, and not a word said. Every update had ended so for a day."""
    an_update_waits(hub)
    hub.a_docker_that_forgets(local="sha256:ran", previous="sha256:older")
    (hub.home / "previous-commit").write_text(OLDER + "\n")
    done = hub.hubctl("update")
    assert done.returncode == 0, done.stderr + done.stdout
    assert f"Updated ({OLD[:7]} to {NEW[:7]}), and the API is up" in done.stdout
    assert len(hub.asked("docker", "up", "--remove-orphans")) == 1
    # the version that ran is the one to go back to, and no name of the meantime is left
    assert hub.images() == {"pos-backend:local": "sha256:built1", "pos-backend:previous": "sha256:ran"}
    assert (hub.home / "previous-commit").read_text().strip() == OLD
    assert not [call for call in hub.asked("docker", "tag") if "sha256:" in call]  # by a name, never by an id


def test_an_update_that_brought_nothing_starts_nothing_again_on_such_a_docker(hub):
    """There, a build of nothing new is a new id every time (it is signed with the moment it was made). Told
    by the id, an update that brought nothing was "another image": the API was started again, in the middle
    of a service, and "the version before" became the very one that runs. An image is the same when it is
    made of the same things, and then the one that runs keeps its name."""
    an_update_waits(hub, built=False, fetched=False)
    hub.a_docker_that_forgets(local="sha256:ran", previous="sha256:older")
    hub.the_build_makes("sha256:ran")
    (hub.home / "previous-commit").write_text(OLDER + "\n")
    done = hub.hubctl("update")
    assert done.returncode == 0 and "Nothing new to build; the API is up." in done.stdout
    assert hub.images() == {"pos-backend:local": "sha256:ran", "pos-backend:previous": "sha256:older"}
    assert (hub.home / "previous-commit").read_text().strip() == OLDER


def test_new_scripts_with_the_same_image_are_kept_to_go_back_from_on_such_a_docker(hub):
    an_update_waits(hub, built=False)
    hub.a_docker_that_forgets(local="sha256:ran", previous="sha256:older")
    hub.the_build_makes("sha256:ran")
    done = hub.hubctl("update")
    assert done.returncode == 0 and f"Updated ({OLD[:7]} to {NEW[:7]})" in done.stdout
    assert hub.images() == {"pos-backend:local": "sha256:ran", "pos-backend:previous": "sha256:ran"}
    assert (hub.home / "previous-commit").read_text().strip() == OLD


def test_an_update_undone_on_such_a_docker_leaves_both_versions_as_they_were(hub):
    an_update_waits(hub)
    hub.a_docker_that_forgets(local="sha256:ran", previous="sha256:older")
    (hub.home / "previous-commit").write_text(OLDER + "\n")
    hub.rule("curl", like=HEALTH, code=7, times=3)  # down for the new one, up for the one that ran
    done = hub.hubctl("update", POS_HEALTH_WAIT="3")
    assert done.returncode != 0 and "went back" in done.stderr
    assert hub.images() == {"pos-backend:local": "sha256:ran", "pos-backend:previous": "sha256:older"}
    assert (hub.home / "previous-commit").read_text().strip() == OLDER
    assert len(hub.asked("docker", "up", "--remove-orphans")) == 2
    assert not [call for call in hub.asked("docker", "tag") if "sha256:" in call]


def test_a_first_update_undone_on_such_a_docker_keeps_no_version_to_go_to(hub):
    an_update_waits(hub)
    hub.a_docker_that_forgets(local="sha256:ran")
    hub.rule("curl", like=HEALTH, code=7, times=3)
    done = hub.hubctl("update", POS_HEALTH_WAIT="3")
    assert done.returncode != 0 and "went back" in done.stderr
    assert hub.images() == {"pos-backend:local": "sha256:ran"}
    assert not (hub.home / "previous-commit").exists()


def test_rollback_on_such_a_docker_goes_back_and_again_goes_forward(hub):
    hub.rule("git", has=["rev-parse", "HEAD"], out=NEW + "\n")
    hub.a_docker_that_forgets(local="sha256:new", previous="sha256:old")
    (hub.home / "previous-commit").write_text(OLD + "\n")
    done = hub.hubctl("rollback")
    assert done.returncode == 0, done.stderr
    assert hub.images() == {"pos-backend:local": "sha256:old", "pos-backend:previous": "sha256:new"}
    done = hub.hubctl("rollback")
    assert done.returncode == 0, done.stderr
    assert hub.images() == {"pos-backend:local": "sha256:new", "pos-backend:previous": "sha256:old"}
    assert not [call for call in hub.asked("docker", "tag") if "sha256:" in call]


def test_an_update_that_stops_short_says_that_the_hub_runs_on_as_it_was(hub):
    """Whatever ends an update between the build and the start, where it does not mean to end: the owner is
    told that the new version was not started. Before, the last line was the failing step's own, and the
    hub ran the old version with nobody the wiser."""
    an_update_waits(hub)
    hub.rule("docker", has=["tag", RAN, "pos-backend:previous"], code=1, err="Error response from daemon: busy\n")
    done = hub.hubctl("update")
    assert done.returncode != 0
    assert "STOPPED before the new version was started" in done.stderr and "The hub runs on as" in done.stderr
    assert done.stderr.index("daemon: busy") < done.stderr.index("STOPPED")  # under what stopped it
    assert hub.asked("docker", "up") == []


def test_an_update_that_ends_as_it_means_to_says_nothing_of_stopping(hub):
    an_update_waits(hub)
    done = hub.hubctl("update")
    assert done.returncode == 0 and "STOPPED" not in done.stderr + done.stdout
    hub.rule("curl", like=HEALTH, code=7)  # and one that went back, with the API down either way, says that
    done = hub.hubctl("update", POS_HEALTH_WAIT="2")
    assert done.returncode != 0 and "NOT up" in done.stderr and "STOPPED" not in done.stderr


def test_a_version_docker_has_no_more_does_not_keep_the_new_one_from_starting(hub):
    """The image that ran cannot be given a name to be kept by (Docker has it no more). The new version is
    started all the same, and the owner is told that this update has no way back of its own."""
    an_update_waits(hub)
    hub.rule("docker", has=["tag", "pos-backend:local", RAN], code=1, err="No such image\n")
    (hub.home / "previous-commit").write_text(OLDER + "\n")
    done = hub.hubctl("update")
    assert done.returncode == 0, done.stderr
    assert "could NOT be kept" in done.stdout and "The version before is kept" not in done.stdout
    assert len(hub.asked("docker", "up", "--remove-orphans")) == 1
    assert [call for call in hub.asked("docker", "tag") if call.endswith(" pos-backend:previous")] == []
    assert (hub.home / "previous-commit").read_text().strip() == OLDER  # what was kept earlier still is


def test_and_one_that_then_does_not_come_up_is_not_put_back_to_some_other_version(hub):
    an_update_waits(hub)
    hub.rule("docker", has=["tag", "pos-backend:local", RAN], code=1, err="No such image\n")
    (hub.home / "previous-commit").write_text(OLDER + "\n")
    hub.rule("curl", like=HEALTH, code=7)
    done = hub.hubctl("update", POS_HEALTH_WAIT="2")
    assert done.returncode != 0
    assert "could not be kept" in done.stderr and "hubctl rollback" in done.stderr and "STOPPED" not in done.stderr
    assert "docker tag pos-backend:previous pos-backend:local" not in hub.asked("docker", "tag")
    assert len(hub.asked("docker", "up", "--remove-orphans")) == 1 and hub.asked("git", "reset") == []


def test_the_old_version_answering_is_not_taken_for_the_new_one(hub):
    """`compose up` waits for the database before it comes to the API. Where that wait ends badly the container
    of before runs on, answers, and "Updated, and the API is up" would be said of a version nobody started."""
    an_update_waits(hub)
    hub.rule("docker", has=["ps", "-aq", "api"], out="0ld\n")
    done = hub.hubctl("update")
    assert done.returncode == 1 and "the hub still runs the one before" in done.stderr
    assert "Updated" not in done.stdout and "went back to the version before" in done.stderr


def test_a_second_try_that_starts_the_new_version_is_an_update(hub):
    an_update_waits(hub)
    hub.rule("docker", has=["ps", "-aq", "api"], out="n3w\n")
    hub.rule("docker", has=["ps", "-aq", "api"], out="0ld\n", times=2)
    done = hub.hubctl("update")
    assert done.returncode == 0 and "Updated" in done.stdout, done.stderr
    assert len([line for line in hub.asked("docker") if line.endswith("up -d --remove-orphans")]) == 2


def test_an_update_that_made_the_same_image_may_leave_the_container_as_it_is(hub):
    an_update_waits(hub, built=False)
    hub.rule("docker", has=["ps", "-aq", "api"], out="0ld\n")
    done = hub.hubctl("update")
    assert done.returncode == 0 and "the API is up" in done.stdout, done.stderr


def test_what_earlier_updates_left_on_the_disk_goes_once_the_new_version_is_up(hub):
    """Every update left the images of the one before last on the disk, some hundred megabytes each time."""
    an_update_waits(hub)
    assert hub.hubctl("update").returncode == 0
    order = hub.asked()
    gone = at(order, "docker image prune -f")
    assert at(order, "127.0.0.1:8000/health") < gone < at(order, "docker builder prune -f --filter until=336h")
    # what no name carries, and never more: the version before is there to go back to
    assert not any(" -a" in line or "--all" in line for line in order if "prune" in line)


def test_a_version_that_does_not_come_up_clears_nothing_away(hub):
    an_update_waits(hub)
    hub.rule("curl", like=HEALTH, code=7)
    assert hub.hubctl("update", POS_HEALTH_WAIT="1").returncode == 1
    assert not any(" prune " in line for line in hub.asked("docker"))


def test_an_update_has_the_hub_watched_from_then_on(hub):
    (hub.root / "run/systemd/system").mkdir(parents=True)
    hub.rule("systemd-run", code=1)  # (in the terminal: how it runs beside it is test_on_its_own.py's)
    hub.rule("systemctl", has=["is-active", "pos-hubctl.service"], code=3)
    units = hub.root / "etc/systemd/system"
    assert hub.hubctl("update").returncode == 0
    assert "systemctl enable --now pos-watch.timer" in hub.asked("systemctl") and (units / "pos-watch.timer").exists()
    # the night's backup is told anew as this version has it
    assert "POS_BACKUP_TRY_DAYS=7" in (units / "pos-backup.service").read_text()
    # and one that its owner turned off stays off
    hub.hubctl("watch", "off")
    hub.rule("systemctl", has=["is-enabled"], code=1)
    (units / "pos-backup.service").unlink()
    assert hub.hubctl("update").returncode == 0
    assert not (units / "pos-watch.timer").exists() and not (units / "pos-backup.service").exists()


def test_a_build_that_fails_leaves_the_hub_as_it_was(hub):
    an_update_waits(hub)
    hub.rule("docker", has=["build"], code=1, err="ERROR: failed to solve\n")
    done = hub.hubctl("update")
    assert done.returncode != 0 and "Nothing was updated" in done.stderr
    assert hub.asked("docker", "up") == []
    assert hub.asked("docker", "tag") == [f"docker tag pos-backend:local {RAN}"]  # nothing onto "previous"
    assert hub.asked("docker", "rmi") == [f"docker rmi --no-prune {RAN}"]
    assert hub.asked("git", "reset") == [f"git -C {REPO} reset --keep {OLD}"]  # the source is back where it was
    assert "STOPPED" not in done.stderr  # it said what happened itself


def test_an_api_that_does_not_come_up_is_put_back_to_the_version_before(hub):
    an_update_waits(hub)
    hub.rule("curl", like=r"127\.0\.0\.1:8000/health", code=7, times=3)  # down for the new one, up for the old
    done = hub.hubctl("update", POS_HEALTH_WAIT="3")
    assert done.returncode != 0
    assert "went back" in done.stderr
    order = hub.asked()
    back = at(order, "docker tag pos-backend:previous pos-backend:local")
    assert at(order, f"docker tag {RAN} pos-backend:previous") < back
    assert at(order, "git", f"reset --keep {OLD}") > back
    assert len(hub.asked("docker", "up", "--remove-orphans")) == 2
    assert "hubctl logs api" in done.stderr


def test_a_kept_version_docker_no_longer_has_does_not_stop_the_going_back(hub):
    an_update_waits(hub)
    hub.rule("docker", has=["tag", KEPT, "pos-backend:previous"], code=1, err="No such image\n")
    (hub.home / "previous-commit").write_text(OLDER + "\n")
    hub.rule("curl", like=HEALTH, code=7, times=3)
    done = hub.hubctl("update", POS_HEALTH_WAIT="3")
    assert "went back" in done.stderr and len(hub.asked("docker", "up", "--remove-orphans")) == 2
    assert "docker rmi --no-prune pos-backend:previous" in hub.asked("docker", "rmi")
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
        f"docker tag pos-backend:local {LEAVING}",  # what runs keeps a name while "local" goes to the other
        "docker tag pos-backend:previous pos-backend:local",
        f"docker tag {LEAVING} pos-backend:previous",
    ]
    assert hub.asked("docker", "rmi") == [f"docker rmi --no-prune {LEAVING}"]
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
    assert "backup: the newest is pos-20261129-034100.sql.gz, 0 hours old; one every night" in said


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
    assert "; unknown (chronyc" in done.stdout and "disk:" in done.stdout and "backup:" in done.stdout
