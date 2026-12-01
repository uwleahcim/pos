"""`hubctl restore`: a backup put back. The backup is loaded into a database beside the one in use, and takes
its place only once it is in whole; what was there is kept beside it, and `hubctl restore undo` puts it back
(docs/hub-operations.md, "Putting a backup back")."""

from __future__ import annotations

import gzip
import re

from .rig import DUMP


def sql(hub) -> list[str]:
    """What the database was told, in order: each statement given with -c, and whole files as "<file>"."""
    told = []
    for call in hub.calls("docker", "psql"):
        argv = call["argv"]
        if "-c" in argv:
            told.append(argv[argv.index("-c") + 1])
        else:
            told.append(f"<file into {argv[argv.index('-d') + 1]}>")
    return told


def test_a_backup_is_loaded_beside_the_database_and_then_takes_its_place(hub):
    file = hub.a_backup("pos-20261129-034100.sql.gz")
    hub.rule("docker", has=["exec", "psql", "pos_restore"], stdin=True)
    done = hub.hubctl("restore", str(file), "--yes")
    assert done.returncode == 0, done.stderr + done.stdout
    told = sql(hub)
    loaded = told.index("<file into pos_restore>")
    assert 'DROP DATABASE IF EXISTS "pos_restore"' in told[:loaded][-2]
    assert 'CREATE DATABASE "pos_restore" OWNER pos' in told[:loaded][-1]
    after = " ; ".join(told[loaded + 1 :])
    assert after.index('ALTER DATABASE "pos" RENAME TO "pos_before_restore"') < after.index(
        'ALTER DATABASE "pos_restore" RENAME TO "pos"'
    )
    # the file went in as it is, and a statement that fails stops the load
    (load,) = [c for c in hub.calls("docker", "psql") if "pos_restore" in c["argv"] and "-c" not in c["argv"]]
    assert load["stdin"] == DUMP and "ON_ERROR_STOP=1" in load["argv"] and "--single-transaction" in load["argv"]
    # the API is stopped only for the exchange, and started again
    order = hub.asked("docker")
    stop = next(i for i, line in enumerate(order) if line.endswith("stop api"))
    swap = next(i for i, line in enumerate(order) if "RENAME TO" in line)
    start = next(i for i, line in enumerate(order) if line.endswith("up -d api"))
    load_at = next(i for i, line in enumerate(order) if "--single-transaction" in line)
    assert load_at < stop < swap < start
    assert "pos_before_restore" in done.stdout and "hubctl restore undo" in done.stdout


def test_what_is_there_now_is_backed_up_first(hub):
    file = hub.a_backup("pos-20261129-034100.sql.gz")
    assert hub.hubctl("restore", str(file), "--yes").returncode == 0
    assert len(hub.backup_files()) == 2
    order = hub.asked("docker")
    assert next(i for i, x in enumerate(order) if "pg_dump" in x) < next(i for i, x in enumerate(order) if "psql" in x)


def test_latest_is_the_newest_backup(hub):
    hub.a_backup("pos-20261128-034100.sql.gz", "-- older\n" + DUMP)
    hub.a_backup("pos-20261129-034100.sql.gz", "-- newer\n" + DUMP)
    hub.rule("docker", has=["exec", "psql", "pos_restore"], stdin=True)
    assert hub.hubctl("restore", "latest", "--yes").returncode == 0
    (load,) = [c for c in hub.calls("docker", "psql") if "--single-transaction" in c["argv"]]
    assert load["stdin"].startswith("-- newer")


def test_a_file_that_is_not_a_whole_backup_is_turned_away_and_nothing_is_touched(hub):
    cut = hub.a_backup("pos-20261129-034100.sql.gz", "--\n-- PostgreSQL database dump\n--\nCREATE TABLE")
    torn = hub.backups / "pos-20261128-034100.sql.gz"
    torn.write_bytes(gzip.compress(DUMP.encode())[:40])
    for file in (cut, torn, hub.backups / "no-such-file.sql.gz"):
        done = hub.hubctl("restore", str(file), "--yes")
        assert done.returncode != 0 and "Nothing was changed" in done.stderr, file
    assert hub.asked("docker") == []


def test_it_asks_first_and_no_is_no(hub):
    file = hub.a_backup("pos-20261129-034100.sql.gz")
    done = hub.hubctl("restore", str(file), input="n\n")
    assert done.returncode != 0 and "Nothing was changed" in done.stderr
    assert hub.asked("docker") == []
    done = hub.hubctl("restore", str(file), input="\n")  # Enter alone, or nobody there to answer: no
    assert done.returncode != 0 and hub.asked("docker") == []
    assert hub.hubctl("restore", str(file), input="yes\n").returncode == 0


def test_a_backup_that_does_not_load_changes_nothing(hub):
    file = hub.a_backup("pos-20261129-034100.sql.gz")
    hub.rule("docker", has=["exec", "psql", "--single-transaction"], code=3, err="ERROR:  syntax error\n")
    done = hub.hubctl("restore", str(file), "--yes")
    assert done.returncode != 0 and "Nothing was changed" in done.stderr
    told = sql(hub)
    assert not any("RENAME" in line for line in told)
    assert 'DROP DATABASE IF EXISTS "pos_restore"' in told[-1]  # the half-loaded one is taken away again
    assert not any(line.endswith("stop api") for line in hub.asked("docker"))  # the API never stopped


def test_an_api_that_does_not_come_up_on_the_backup_gets_its_database_back(hub):
    file = hub.a_backup("pos-20261129-034100.sql.gz")
    hub.rule("curl", like=r"127\.0\.0\.1:8000/health", code=7, times=1000)
    done = hub.hubctl("restore", str(file), "--yes", POS_HEALTH_WAIT="3")
    assert done.returncode != 0
    after = " ; ".join(sql(hub))
    back = after.rindex('ALTER DATABASE "pos_before_restore" RENAME TO "pos"')
    assert after.index('ALTER DATABASE "pos_restore" RENAME TO "pos"') < back
    assert 'ALTER DATABASE "pos" RENAME TO "pos_restore_failed"' in after
    assert "put back" in done.stderr


def test_a_database_that_could_not_be_put_back_is_not_said_to_be_back(hub):
    """Before, whatever came of the exchange back, the hub said "the database the hub had was put back"."""
    file = hub.a_backup("pos-20261129-034100.sql.gz")
    hub.rule("curl", like=r"127\.0\.0\.1:8000/health", code=7, times=1000)
    busy = 'ERROR:  database "pos" is being accessed by other users\n'
    hub.rule("docker", has=["exec", "psql"], like="pos_restore_failed", code=3, err=busy)
    done = hub.hubctl("restore", str(file), "--yes", POS_HEALTH_WAIT="3")
    assert done.returncode != 0
    assert "was put back" not in done.stderr and "could NOT be put back" in done.stderr
    # where what the hub had is now, and how to get it back
    assert "pos_before_restore" in done.stderr and "hubctl restore undo" in done.stderr
    assert 'RENAME TO "pos_restore_failed"' not in " ; ".join(sql(hub))  # (it stopped before the renaming)
    assert hub.asked("docker")[-1].endswith("up -d api")  # the API is started all the same


def test_whoever_is_in_the_databases_is_given_time_to_leave_before_they_change_names(hub):
    """`pg_terminate_backend(pid)` tells a connection to go and does not wait until it has: the renaming that
    follows could find it still there, and the restore stopped at "could not be exchanged". With a time,
    PostgreSQL waits that long for it to be gone."""
    file = hub.a_backup("pos-20261129-034100.sql.gz")
    assert hub.hubctl("restore", str(file), "--yes").returncode == 0
    hub.rule("docker", like=r"-c SELECT 1 FROM pg_database WHERE datname = 'pos_before_restore'", out="1\n")
    assert hub.hubctl("restore", "undo", "--yes").returncode == 0
    told = sql(hub)
    put_out = [said for said in told if "pg_terminate_backend" in said]
    assert len(put_out) == 2
    for said in put_out:
        assert re.search(r"pg_terminate_backend\(pid, [1-9][0-9]{3,4}\)", said), said  # milliseconds
        assert "ALTER DATABASE" in told[told.index(said) + 2]  # the DROP of what is set aside, then the renaming


def test_a_database_that_puts_nobody_out_does_not_leave_the_hub_stopped(hub):
    """Before, hubctl ended where the others could not be put out: after it had stopped the API."""
    file = hub.a_backup("pos-20261129-034100.sql.gz")
    closed = "psql: error: the server closed the connection\n"
    hub.rule("docker", has=["exec", "psql"], like="pg_terminate_backend", code=2, err=closed)
    hub.hubctl("restore", str(file), "--yes")
    api = [line for line in hub.asked("docker") if line.endswith(("stop api", "up -d api"))]
    assert len(api) == 2 and api[-1].endswith("up -d api")
    hub.forget()
    hub.rule("docker", like=r"-c SELECT 1 FROM pg_database WHERE datname = 'pos_before_restore'", out="1\n")
    hub.hubctl("restore", "undo", "--yes")
    api = [line for line in hub.asked("docker") if line.endswith(("stop api", "up -d api"))]
    assert len(api) == 2 and api[-1].endswith("up -d api")


def test_undo_puts_back_what_was_there_before_the_restore(hub):
    hub.rule("docker", like=r"-c SELECT 1 FROM pg_database WHERE datname = 'pos_before_restore'", out="1\n")
    done = hub.hubctl("restore", "undo", "--yes")
    assert done.returncode == 0, done.stderr
    after = " ; ".join(sql(hub))
    assert after.index('ALTER DATABASE "pos" RENAME TO "pos_undone"') < after.index(
        'ALTER DATABASE "pos_before_restore" RENAME TO "pos"'
    )


def test_undo_with_nothing_to_put_back_says_so(hub):
    done = hub.hubctl("restore", "undo", "--yes")
    assert done.returncode != 0 and "nothing to put back" in done.stderr
    assert not any("RENAME" in line for line in sql(hub))


def test_an_old_backup_being_put_back_is_not_swept_away_by_the_backup_made_first(hub):
    """The backup made of what is there now lets no old backup go: the one being put back may be the oldest."""
    for day in range(1, 20):
        hub.a_backup(f"pos-202610{day:02d}-034100.sql.gz", days_old=60 - day)
    oldest = hub.backups / "pos-20261001-034100.sql.gz"
    hub.rule("docker", has=["exec", "psql", "pos_restore"], stdin=True)
    assert hub.hubctl("restore", str(oldest), "--yes").returncode == 0
    assert oldest.exists() and len(hub.backup_files()) == 20


def test_the_backup_made_first_never_takes_the_place_of_the_one_being_put_back(hub):
    hub.rule("date", like=r"^\+%Y%m%d-%H%M%S$", out="20261129-034100\n")
    file = hub.a_backup("pos-20261129-034100.sql.gz", "-- the night before\n" + DUMP)
    hub.rule("docker", has=["exec", "psql", "pos_restore"], stdin=True)
    assert hub.hubctl("restore", "latest", "--yes").returncode == 0
    (load,) = [c for c in hub.calls("docker", "psql") if "--single-transaction" in c["argv"]]
    assert load["stdin"].startswith("-- the night before")
    assert len(hub.backup_files()) == 2 and file.exists()
