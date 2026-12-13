"""`hubctl oldpos` (docs/old-pos-orders.md): the hub's serial port for the cable from the old DOS POS's network
is named and its service started, the old POS's menu is handed to the hub, and the status is asked of the
API's container. Nothing of it reaches the old POS."""

from __future__ import annotations

WATCH = ["exec", "-T", "api", "python", "-m", "pos.oldpos.watch", "/oldpos"]


PORT = "/dev/serial/by-id/usb-FTDI_USB_Serial-if00-port0"


def port(hub) -> str:
    """A serial port on this hub, as far as hubctl can tell: a name under /dev/serial/by-id that leads to a
    character device (here the machine's own null)."""
    name = hub.root / PORT.lstrip("/")
    name.parent.mkdir(parents=True, exist_ok=True)
    if not name.is_symlink():
        name.symlink_to("/dev/null")
    return PORT


def test_on_names_the_port_turns_the_profile_on_and_starts_the_two_services(hub):
    done = hub.hubctl("oldpos", "on", port(hub), "115200")
    assert done.returncode == 0, done.stderr
    env = hub.env()
    assert (env["POS_OLDPOS_PORT"], env["POS_OLDPOS_BAUD"], env["POS_OLDPOS_DIR"]) == (PORT, "115200", "/oldpos")
    assert "oldpos" in env["COMPOSE_PROFILES"].split(",")
    ups = [c["argv"][c["argv"].index("up") :] for c in hub.calls("docker", "up")]
    assert ups == [["up", "-d", "api"], ["up", "-d", "--force-recreate", "oldpos"]]


def test_what_is_not_a_serial_port_or_not_a_speed_starts_nothing(hub):
    there = port(hub)
    assert hub.hubctl("oldpos", "on", "/dev/no-such-port").returncode == 1
    odd = ("oldpos", "on", "/dev/tty$(reboot)"), ("oldpos", "on", "ttyUSB0"), ("oldpos", "on", "/dev/tty USB0")
    for words in (("oldpos", "on"), ("oldpos", "on", there, "1234"), ("oldpos", "on", there, "9600", "x"), *odd):
        done = hub.hubctl(*words)
        assert done.returncode == 2 and "usage: hubctl oldpos on" in done.stderr, words
    assert "POS_OLDPOS_PORT" not in hub.env() and "COMPOSE_PROFILES" not in hub.env()
    assert hub.asked("docker") == []


def test_off_stops_the_cable_and_the_api_looks_at_nothing(hub):
    assert hub.hubctl("oldpos", "on", port(hub)).returncode == 0
    hub.forget()
    assert hub.hubctl("oldpos", "off").returncode == 0
    env = hub.env()
    assert "POS_OLDPOS_DIR" not in env and "oldpos" not in env.get("COMPOSE_PROFILES", "").split(",")
    assert env["POS_OLDPOS_PORT"] == PORT  # what was named stays written; `on` names it again
    asked = [c["argv"] for c in hub.calls("docker")]
    assert asked[-2][-3:] == ["up", "-d", "api"]
    # and then, of the API that no longer looks: forgotten, so the next `on` prints nothing of the day so far
    assert asked[-1][asked[-1].index("exec") :] == [*WATCH, "--forget"]


def test_an_off_that_could_not_forget_says_so(hub):
    assert hub.hubctl("oldpos", "on", port(hub)).returncode == 0
    hub.rule("docker", has=["exec", "--forget"], code=1)
    done = hub.hubctl("oldpos", "off")
    assert done.returncode == 1 and "could not forget" in done.stderr


def test_the_menu_goes_into_the_api_s_folder_as_it_is(hub, tmp_path):
    menu = tmp_path / "MENU.DAT"
    menu.write_bytes(b"\0" * 200 + b"C13\0\0\0BASIL CHICKEN".ljust(200, b"\0"))
    assert hub.hubctl("oldpos", "menu", str(menu)).returncode == 0
    (put,) = [c["argv"] for c in hub.calls("docker", "exec") if "/oldpos/MENU.DAT" in c["argv"][-1]]
    assert put[put.index("exec") :][:5] == ["exec", "-T", "api", "sh", "-c"]
    assert hub.hubctl("oldpos", "menu", str(tmp_path / "none")).returncode == 1
    assert hub.hubctl("oldpos", "menu").returncode == 2


def test_status_and_resume_are_asked_of_the_api_s_container(hub):
    assert hub.hubctl("oldpos").returncode == 0
    assert hub.hubctl("oldpos", "status").returncode == 0
    assert hub.hubctl("oldpos", "resume").returncode == 0
    asked = [c["argv"][c["argv"].index("exec") :] for c in hub.calls("docker", "pos.oldpos.watch")]
    assert asked == [WATCH, WATCH, [*WATCH, "--resume"]]
    done = hub.hubctl("oldpos", "forget")
    assert done.returncode == 2 and "usage: hubctl oldpos" in done.stderr


FOLDER = "/home/pos/pos-multi/pos-cdrive/WELLGIN"


def wellgin(hub) -> str:
    """The old POS's folder on this computer, as its stations keep it: here, with its MENU.DAT."""
    folder = hub.root / FOLDER.lstrip("/")
    folder.mkdir(parents=True, exist_ok=True)
    (folder / "MENU.DAT").write_bytes(b"\0" * 400)
    return FOLDER


def test_on_a_folder_reads_it_read_only_and_prints_nothing_here(hub):
    done = hub.hubctl("oldpos", "on", wellgin(hub) + "/")
    assert done.returncode == 0, done.stderr
    env = hub.env()
    assert (env["POS_OLDPOS_FOLDER"], env["POS_OLDPOS_DIR"], env["POS_OLDPOS_PRINT"]) == (FOLDER, "/oldpos", "off")
    assert env["POS_OLDPOS_GID"].isdigit()
    profiles = env["COMPOSE_PROFILES"].split(",")
    assert "oldpos-folder" in profiles and "oldpos" not in profiles
    ups = [c["argv"][c["argv"].index("up") :] for c in hub.calls("docker", "up")]
    assert ups == [["up", "-d", "api"], ["up", "-d", "--force-recreate", "oldpos-folder"]]


def test_a_folder_that_is_not_the_old_pos_s_starts_nothing(hub, tmp_path):
    (hub.root / "srv/empty").mkdir(parents=True)
    assert hub.hubctl("oldpos", "on", "/srv/empty").returncode == 1
    assert hub.hubctl("oldpos", "on", "/srv/$(reboot)").returncode == 2
    assert hub.hubctl("oldpos", "on", wellgin(hub), "x").returncode == 2
    assert "POS_OLDPOS_FOLDER" not in hub.env()


def test_off_stops_the_folder_s_reader_too(hub):
    assert hub.hubctl("oldpos", "on", wellgin(hub)).returncode == 0
    assert hub.hubctl("oldpos", "off").returncode == 0
    assert "oldpos-folder" not in hub.env().get("COMPOSE_PROFILES", "").split(",")
    assert any("oldpos-folder" in c["argv"] and "stop" in c["argv"] for c in hub.calls("docker"))


def test_print_on_and_off(hub):
    assert hub.hubctl("oldpos", "print", "on").returncode == 0
    assert hub.env()["POS_OLDPOS_PRINT"] == "on"
    assert hub.hubctl("oldpos", "print", "off").returncode == 0
    assert hub.env()["POS_OLDPOS_PRINT"] == "off"
    assert hub.hubctl("oldpos", "print", "maybe").returncode == 2
