"""`hubctl backup`: the hub's database into a file that is root's alone, and never half a one under a backup's
name (docs/hub-operations.md, "Backups")."""

from __future__ import annotations

import re

from .rig import DUMP, mode, read_gz


def test_a_backup_is_the_whole_database_and_roots_alone(hub):
    done = hub.hubctl("backup")
    assert done.returncode == 0, done.stderr
    (file,) = hub.backup_files()
    assert done.stdout.strip() == str(file)
    assert re.fullmatch(r"pos-\d{8}-\d{6}\.sql\.gz", file.name)
    assert read_gz(file) == DUMP
    assert (mode(hub.backups), mode(file)) == ("0o700", "0o600")
    assert hub.asked("docker", "pg_dump")[0].endswith("exec -T db pg_dump -U pos pos")


def test_a_folder_an_older_hubctl_left_open_is_closed(hub):
    """Before, the folder was made as any folder is (0755) and the files in it could be read by every user
    of the hub: every customer's name, phone and address."""
    old = hub.a_backup("pos-20261101-033000.sql.gz")
    hub.backups.chmod(0o755)
    old.chmod(0o644)
    assert hub.hubctl("backup").returncode == 0
    assert mode(hub.backups) == "0o700" and mode(old) == "0o600"


def test_a_dump_that_fails_leaves_nothing_under_a_backups_name(hub):
    """Before, `pg_dump | gzip > file` left whatever had come out so far as the night's backup."""
    kept = hub.a_backup("pos-20261129-033000.sql.gz")
    hub.rule("docker", has=["exec", "pg_dump"], out="--\n-- PostgreSQL database dump\n--\nCREATE TABLE", code=1)
    done = hub.hubctl("backup")
    assert done.returncode != 0
    assert "no backup was made" in done.stderr
    assert hub.backup_files() == [kept] and read_gz(kept) == DUMP
    assert done.stdout.strip() == ""


def test_a_dump_cut_short_is_no_backup_even_when_nothing_said_it_failed(hub):
    cut = "--\n-- PostgreSQL database dump\n--\nCREATE TABLE ops (id bigint);\n"
    hub.rule("docker", has=["exec", "pg_dump"], out=cut)
    done = hub.hubctl("backup")
    assert done.returncode != 0 and "no backup was made" in done.stderr
    assert hub.backup_files() == []


def test_backups_older_than_the_days_kept_go_but_never_the_newest_ones(hub):
    """A backup goes when it is both older than the days kept and not among that many newest: a hub whose
    nightly backup stood still for a month keeps what it has."""
    old = [hub.a_backup(f"pos-202610{day:02d}-033000.sql.gz", days_old=60 - day) for day in range(1, 21)]
    hub.env_file.write_text(hub.env_file.read_text() + "POS_BACKUPS_KEEP=5\n")
    assert hub.hubctl("backup").returncode == 0
    left = [f.name for f in hub.backup_files()]
    assert len(left) == 5 and left[:4] == [f.name for f in old[-4:]]


def test_a_recent_backup_is_kept_however_many_there_are(hub):
    """Ten updates in a day make ten backups; none of them pushes out a night of the days kept."""
    for n in range(10):
        hub.a_backup(f"pos-20261130-1{n}0000.sql.gz", days_old=0.1)
    week = hub.a_backup("pos-20261125-033000.sql.gz", days_old=3)
    hub.env_file.write_text(hub.env_file.read_text() + "POS_BACKUPS_KEEP=5\n")
    assert hub.hubctl("backup").returncode == 0
    assert week in hub.backup_files() and len(hub.backup_files()) == 12


def test_what_is_not_a_backup_of_the_hubs_is_left_alone(hub):
    other = hub.a_backup("before-the-move.sql.gz", days_old=400)
    notes = hub.backups / "README"
    notes.write_text("kept by hand")
    for day in range(1, 20):
        hub.a_backup(f"pos-202609{day:02d}-033000.sql.gz", days_old=90 - day)
    assert hub.hubctl("backup").returncode == 0
    assert other.exists() and notes.exists()


def test_half_a_file_an_interrupted_backup_left_is_swept_the_next_day(hub):
    stale = hub.a_backup("pos-20261128-033000.sql.gz.tmp", days_old=2)
    fresh = hub.a_backup("pos-20261130-033000.sql.gz.tmp", days_old=0.001)  # another backup, running right now
    assert hub.hubctl("backup").returncode == 0
    assert not stale.exists() and fresh.exists()


def test_the_list_of_backups_says_when_and_how_big(hub):
    hub.a_backup("pos-20261129-033000.sql.gz")
    hub.a_backup("pos-20261130-033000.sql.gz")
    done = hub.hubctl("backup", "list")
    assert done.returncode == 0
    lines = done.stdout.strip().splitlines()
    assert [line.split()[0] for line in lines] == ["pos-20261130-033000.sql.gz", "pos-20261129-033000.sql.gz"]
    assert hub.asked("docker") == []  # only looks


def test_a_hub_with_no_backup_says_so(hub):
    done = hub.hubctl("backup", "list")
    assert done.returncode == 0 and "no backup" in done.stdout


def test_two_backups_in_one_second_are_two_backups(hub):
    """The name is the moment, to the second. A restore backs up what is there first, and when that fell
    into the second of the backup being put back, it was written over it: the hub was "put back" to now."""
    hub.rule("date", like=r"^\+%Y%m%d-%H%M%S$", out="20261130-202020\n")
    first = hub.hubctl("backup").stdout.strip()
    hub.rule("docker", has=["exec", "pg_dump"], out="-- later\n" + DUMP)
    second = hub.hubctl("backup").stdout.strip()
    third = hub.hubctl("backup").stdout.strip()
    assert len({first, second, third}) == 3
    files = hub.backup_files()
    assert [str(f) for f in files] == sorted([first, second, third]) and read_gz(files[0]) == DUMP
    assert hub.hubctl("backup", "list").stdout.split()[0] == files[-1].name  # the newest is listed first
