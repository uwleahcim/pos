"""`hubctl customers`: the sheet of the customers the restaurant had before this POS goes to the API's own
program on its standard input (docs/customer-list.md). What the program does with it is tested where it is
(tests/orders/test_customers_before.py); here, what the terminal's command hands it and what it refuses."""

from __future__ import annotations

import pytest

# (made-up people; the real sheet is never in the repository)
SHEET = "phone,name,note\n(555) 010-2030,Linda Novak,No peanuts\n555-010-4050,Omar Haddad,\n"
PROGRAM = ["exec", "-T", "api", "python", "-m", "pos.customers_before"]


@pytest.fixture
def sheet(tmp_path):
    file = tmp_path / "customers combined.csv"  # a name with a space in it, as a download has
    file.write_text(SHEET)
    return file


def asked_of_the_program(hub) -> list[dict]:
    return hub.calls("docker", *PROGRAM)


def test_a_sheet_is_looked_at_before_it_is_loaded(hub, sheet):
    hub.rule("docker", has=PROGRAM, stdin=True, out="Would add 2\n")
    done = hub.hubctl("customers", "import", str(sheet))
    assert done.returncode == 0, done.stderr
    assert done.stdout == "Would add 2\n"  # the program's own words, as they are
    (call,) = asked_of_the_program(hub)
    assert call["argv"][-len(PROGRAM) - 1 :] == [*PROGRAM, "import"]  # no --apply: nothing is changed
    assert call["stdin"] == SHEET


@pytest.mark.parametrize("words", [("{sheet}", "--apply"), ("--apply", "{sheet}")])
def test_apply_loads_it_wherever_the_word_stands(hub, sheet, words):
    hub.rule("docker", has=PROGRAM, stdin=True)
    done = hub.hubctl("customers", "import", *(word.format(sheet=sheet) for word in words))
    assert done.returncode == 0, done.stderr
    (call,) = asked_of_the_program(hub)
    assert call["argv"][-2:] == ["import", "--apply"] and call["stdin"] == SHEET


def test_nobody_of_the_sheet_is_on_a_command_line(hub, sheet):
    """A command line is read by every user of the machine (`ps`), and Docker writes its own down."""
    hub.rule("docker", has=PROGRAM, stdin=True)
    hub.hubctl("customers", "import", str(sheet), "--apply")
    for call in hub.calls():
        said = " ".join(call["argv"])
        assert "Novak" not in said and "010-2030" not in said and "peanuts" not in said
    assert str(sheet) not in " ".join(hub.asked("docker"))  # nor where the sheet lies: the container has no such file


def test_a_file_that_is_not_there_changes_nothing(hub, tmp_path):
    done = hub.hubctl("customers", "import", str(tmp_path / "nowhere.csv"), "--apply")
    assert done.returncode == 1 and "Nothing was changed" in done.stderr
    assert "docs/customer-list.md" in done.stderr
    assert hub.asked("docker") == []


def test_a_folder_is_not_a_sheet(hub, tmp_path):
    done = hub.hubctl("customers", "import", str(tmp_path))
    assert done.returncode == 1 and hub.asked("docker") == []


@pytest.mark.parametrize(
    "words",
    [
        ("import",),
        ("import", "--apply"),
        ("import", "a.csv", "b.csv"),
        ("import", "a.csv", "--everything"),
        ("import", "-rf"),
        ("status", "now"),
        ("forget", "--yes", "--yes"),
        ("forget", "everybody"),
        ("export",),
    ],
)
def test_anything_else_is_told_how_it_is_said(hub, tmp_path, words):
    (tmp_path / "a.csv").write_text(SHEET)
    (tmp_path / "b.csv").write_text(SHEET)
    done = hub.hubctl("customers", *(str(tmp_path / w) if w.endswith(".csv") else w for w in words))
    assert done.returncode == 2 and "usage: hubctl customers import <file> [--apply]" in done.stderr
    assert hub.asked("docker") == []


def test_what_the_program_refuses_is_what_hubctl_ends_with(hub, sheet):
    """An empty sheet, a sheet with no phone column, the standby: the program says why and ends with 1."""
    hub.rule("docker", has=PROGRAM, err="The sheet has no row with a phone number. Nothing was changed.\n", code=1)
    done = hub.hubctl("customers", "import", str(sheet), "--apply")
    assert done.returncode == 1 and "Nothing was changed" in done.stderr


@pytest.mark.parametrize("words", [("customers",), ("customers", "status")])
def test_how_many_are_on_the_hub(hub, words):
    hub.rule("docker", has=PROGRAM, out="18,861 customers from before this POS are on this hub.\n")
    done = hub.hubctl(*words)
    assert done.returncode == 0 and done.stdout.startswith("18,861 customers")
    (call,) = asked_of_the_program(hub)
    assert call["argv"][-1] == "status"


@pytest.mark.parametrize("answer", ["", "\n", "n\n", "no\n", "later\n"])
def test_the_list_is_taken_off_only_on_a_typed_yes(hub, answer):
    done = hub.hubctl("customers", "forget", input=answer)
    assert done.returncode == 1 and "Nothing was changed" in done.stderr
    assert hub.asked("docker") == []


@pytest.mark.parametrize(("words", "answer"), [(("forget",), "y\n"), (("forget",), "Yes\n"), (("forget", "--yes"), "")])
def test_a_yes_takes_the_list_off(hub, words, answer):
    done = hub.hubctl("customers", *words, input=answer)
    assert done.returncode == 0, done.stderr
    (call,) = asked_of_the_program(hub)
    assert call["argv"][-1] == "forget"


def test_the_usage_of_hubctl_names_the_command(hub):
    done = hub.hubctl("nothing-of-the-kind")
    assert done.returncode == 2 and "customers import <file> [--apply]|status|forget" in done.stderr
