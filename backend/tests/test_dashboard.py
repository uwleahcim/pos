"""The web dashboard (docs/web-dashboard.md): the page a browser opens at the hub's own address, and its files.

What is held here is the hub's side: the page and its files are served, with what a browser is told about
them; they come whatever the location asks of its screens, while every call the page makes meets the gate;
the files name no other server and run nothing written into the page; and every call the page's scripts
make is a call the hub has, so that a call renamed on the hub fails here and not in a manager's browser.

Every call here goes out as written (`as_sent`): what matters is which headers a call carries."""

from __future__ import annotations

import re
from datetime import datetime
from pathlib import Path

import httpx
import pytest
from fastapi.routing import APIRoute
from fastapi.testclient import TestClient

from pos import localtime
from pos.api.app import create_app
from pos.api.dashboard import HOME, KINDS, PAGE, POLICY, files
from pos.api.screens import ENROLL, SCREEN, TLS
from pos.online.door import Door
from pos.printing.jobs import JobStore
from pos.printing.log import PrintLog
from pos.printing.printers import Printer
from pos.printing.service import PrintService
from pos.printing.ticket import DEMO
from pos.settings import SettingStore
from pos.sync.oplog import OpStore

from .conftest import T0, office
from .hub.rig import REPO
from .test_plain_http import TlsHub
from .test_screens import Hub, key

pytestmark = pytest.mark.as_sent

SCRIPTS = sorted(name for name in files() if name.endswith(".js"))
OTHERS = sorted(name for name in files() if name != PAGE)


def hub() -> TestClient:
    return TestClient(create_app(OpStore(), settings=SettingStore()))


def text(name: str) -> str:
    return files()[name].body.decode()


# --- the page and its files -----------------------------------------------------------------------------------


def test_the_page_is_served_at_the_hub_s_own_address_with_what_a_browser_is_told():
    answer = hub().get("/dashboard")
    assert answer.status_code == 200
    assert answer.headers["content-type"] == "text/html; charset=utf-8"
    assert answer.content == (HOME / PAGE).read_bytes()
    assert answer.headers["content-security-policy"] == POLICY
    assert answer.headers["x-frame-options"] == "DENY"
    assert answer.headers["x-content-type-options"] == "nosniff"
    assert answer.headers["referrer-policy"] == "no-referrer"
    assert answer.headers["cache-control"] == "no-cache"
    assert answer.headers["etag"]


def test_the_page_may_load_and_call_the_hub_alone():
    told = dict(part.split(" ", 1) for part in POLICY.split("; "))
    assert told["default-src"] == "'none'"
    assert told["script-src"] == "'self'" and told["style-src"] == "'self'" and told["connect-src"] == "'self'"
    assert told["frame-ancestors"] == "'none'" and told["base-uri"] == "'none'" and told["form-action"] == "'none'"
    assert "unsafe" not in POLICY and "*" not in POLICY and "http" not in POLICY


@pytest.mark.parametrize("name", OTHERS)
def test_each_file_is_served_by_its_name_as_the_kind_it_is(name: str):
    answer = hub().get(f"/dashboard/{name}")
    assert answer.status_code == 200
    assert answer.headers["content-type"] == KINDS[Path(name).suffix]
    assert answer.content == (HOME / name).read_bytes()
    assert answer.headers["content-security-policy"] == POLICY and answer.headers["cache-control"] == "no-cache"


@pytest.mark.parametrize(
    "path",
    [
        "/dashboard/index.html",  # the page has one address
        "/dashboard/nothing.js",
        "/dashboard/Dashboard.css",
        "/dashboard/..%2Fdashboard.py",
        "/dashboard/%2e%2e%2fapi%2fdashboard.py",
        "/dashboard/app.js/more",
        "/dashboard/.env",
    ],
)
def test_a_name_that_is_no_file_of_the_dashboard_is_not_found(path: str):
    assert hub().get(path).status_code == 404


def test_the_address_typed_with_a_stroke_after_it_leads_to_the_page():
    answer = hub().get("/dashboard/", follow_redirects=False)
    assert answer.status_code == 307 and answer.headers["location"].endswith("/dashboard")


def test_only_what_the_folder_holds_of_the_known_kinds_is_a_file(tmp_path: Path):
    for name in ("index.html", "app.js", "notes.md", "secret.env", "Loud.JS", "x.py"):
        (tmp_path / name).write_text("x")
    (tmp_path / "folder.js").mkdir()
    assert sorted(files(tmp_path)) == ["app.js", "index.html"]
    assert files(tmp_path / "missing") == {}


def test_a_copy_the_browser_has_is_not_sent_again():
    c = hub()
    first = c.get("/dashboard")
    again = c.get("/dashboard", headers={"if-none-match": first.headers["etag"]})
    assert again.status_code == 304 and again.content == b""
    assert again.headers["etag"] == first.headers["etag"] and again.headers["content-security-policy"] == POLICY
    assert c.get("/dashboard", headers={"if-none-match": '"another"'}).status_code == 200
    script = c.get("/dashboard/app.js")
    assert script.headers["etag"] != first.headers["etag"]
    assert c.get("/dashboard/app.js", headers={"if-none-match": script.headers["etag"]}).status_code == 304


def test_the_hub_s_image_takes_the_files_with_the_code():
    """They are beside the code (`pos/api/web`), which is what the wheel and the image copy."""
    assert HOME.is_dir() and HOME.parent.name == "api" and HOME.parent.parent.name == "pos" and (HOME / PAGE).is_file()
    assert {"app.js", "dashboard.css", "icon.svg"} <= set(files())


# --- under the location's two rules ---------------------------------------------------------------------------


def test_the_page_comes_to_a_browser_the_hub_does_not_know_but_nothing_else_does():
    h = Hub()
    mine = key(h.enroll("ipad1"))
    h.rule(True, headers=mine)
    assert h.c.get("/dashboard").status_code == 200
    for name in OTHERS:
        assert h.c.get(f"/dashboard/{name}").status_code == 200, name
    # what the page then asks is turned away as for any screen without a key: a manager's PIN alone opens
    # nothing, and the page is told how a key is had
    for path in ("/reports/today", "/settings/quotes", "/print/printers", "/screens"):
        answer = h.c.get(path, headers=h.manager)
        assert answer.status_code == 401 and answer.json()["detail"]["error"] == "not_enrolled", path
        assert answer.headers.get(ENROLL), path
    # the two calls that make a browser a screen are open to it, as to the app
    signed = h.c.post("/admin/session", json={"device": "dashboardAB12", "pin": "9999", "power": "settings"})
    assert signed.status_code == 200
    manager = {"authorization": f"Bearer {signed.json()['token']}"}
    made = h.c.post("/screens/enroll", json={"device": "dashboardAB12"}, headers=manager)
    assert made.status_code == 200 and made.json()["name"] == "dashboardAB12"
    assert h.c.get("/reports/today", headers={**manager, SCREEN: made.json()["token"]}).status_code == 200


def test_the_page_comes_in_plain_http_where_only_https_is_answered(tmp_path: Path):
    h = TlsHub(tmp_path)
    assert h.encrypted(True).status_code == 200
    assert h.c.get("/dashboard").status_code == 200
    for name in OTHERS:
        assert h.c.get(f"/dashboard/{name}").status_code == 200, name
    # so that it can say where to go: what the hub makes of this browser names the encrypted port
    me = h.c.get("/screens/me").json()
    assert me["encrypted_only"] is True and me["encrypted"] is False and me["tls"]["port"] == 8443
    # and no PIN is taken in the clear, the dashboard's as little as a screen's
    refused = h.c.post("/admin/session", json={"device": "dashboardAB12", "pin": "9999", "power": "settings"})
    assert refused.status_code == 403 and refused.json()["detail"]["error"] == "use_https"
    assert refused.headers.get(TLS) == "required"
    assert h.s.get("/dashboard").status_code == 200
    assert office(h.s)


def test_the_way_in_from_the_internet_does_not_lead_to_the_dashboard():
    """The owner's choice: the restaurant's network only. The one thing on the hub that the internet reaches
    is the push door (`pos.online.door`), and it passes nothing of the dashboard on, with or without the key
    of the pushes, although the hub behind it would answer."""
    inside = create_app(OpStore(), settings=SettingStore())
    assert TestClient(inside).get("/dashboard").status_code == 200
    key = "a-key-for-pushes-0123456789abcdef"
    behind = httpx.AsyncClient(transport=httpx.ASGITransport(app=inside))
    door = TestClient(Door(to="http://api:8000", key=key, client=behind))
    for path in ("/dashboard", "/dashboard/", "/dashboard/app.js", "/dashboard/index.html"):
        for headers in ({}, {"Authorization": key}):
            assert door.get(path, headers=headers).status_code == 404, path
            assert door.post(path, content="{}", headers=headers).status_code == 404, path


# --- who opens it ---------------------------------------------------------------------------------------------


def test_the_dashboard_s_pin_is_a_manager_s():
    c = hub()
    ask = {"device": "dashboardAB12", "power": "settings"}
    for pin in ("1111", "2222", "3333"):  # a server, a bartender, a host
        answer = c.post("/admin/session", json={**ask, "pin": pin})
        assert answer.status_code == 403 and answer.json()["detail"]["error"] == "not_allowed", pin
    assert c.post("/admin/session", json={**ask, "pin": "0000"}).json()["detail"]["error"] == "unknown_credential"
    signed = c.post("/admin/session", json={**ask, "pin": "9999"})
    assert signed.status_code == 200 and signed.json()["name"] == "Mike"
    manager = {"authorization": f"Bearer {signed.json()['token']}"}
    assert c.get("/reports/today", headers=manager).status_code == 200
    kept = c.put("/settings/kitchen_screens", json={"warn": 12, "late": 25}, headers=manager)
    assert kept.status_code == 200 and kept.json() == {"warn": 12, "late": 25, "marks_ready": False}
    assert c.get("/settings/kitchen_screens").json() == kept.json()
    # and without the session nothing of the night is read or changed
    assert c.get("/reports/today").status_code == 401
    assert c.put("/settings/kitchen_screens", json={"warn": 1, "late": 2}).status_code == 401


def test_the_name_a_browser_gives_itself_is_one_the_hub_takes_for_a_screen():
    from pos.devices import DEVICE

    made = re.search(r"name = `(\w+)\$\{", text("hub.js"))
    assert made, "hub.js no longer makes the browser's name as `dashboardXXXX`"
    assert DEVICE.fullmatch(f"{made.group(1)}4K7Q")
    assert "/^[A-Za-z0-9]{1,40}$/" in text("hub.js"), "the page checks a typed name by the hub's own rule"
    assert DEVICE.pattern == "^[A-Za-z0-9]{1,40}$"


# --- what the files are made of -------------------------------------------------------------------------------

LINK = re.compile(r"""(?:https?:)?//[^\s'"`)<>]+""")
ALLOWED = {"http://www.w3.org/2000/svg"}  # the name of what a drawing is made of, which nothing fetches


@pytest.mark.parametrize("name", sorted(files()))
def test_a_file_names_no_other_server(name: str):
    """The page works on a hub with no internet, and tells nobody that it was opened."""
    body = text(name)
    if name.endswith(".js"):
        body = re.sub(r"^\s*//.*$", "", body, flags=re.MULTILINE)  # a comment is no address
    found = {link for link in LINK.findall(body) if not link.startswith("//")} | set(
        re.findall(r"""(?:src|href)=["'](//[^"']+)""", body)
    )
    # (the one address a script builds is the hub's own, on its encrypted port)
    found = {link for link in found if not link.startswith("https://${")}
    assert found <= ALLOWED, f"{name} names {sorted(found - ALLOWED)}"
    assert "@import" not in body and "url(" not in body.replace("url(data:", "")


def test_the_page_runs_nothing_that_is_written_into_it():
    page = text(PAGE)
    assert not re.search(r"<script(?![^>]*\bsrc=)[^>]*>", page), "a script written into the page"
    assert "<style" not in page and not re.search(r"\sstyle=", page), "a style written into the page"
    assert not re.search(r"\son[a-z]+\s*=", page), "a handler written into the page"
    assert "javascript:" not in page


@pytest.mark.parametrize("name", SCRIPTS)
def test_a_script_puts_what_the_hub_answers_on_the_page_as_text(name: str):
    """A dish, a guest and a screen are named by whoever typed them: none of it is ever read as markup."""
    body = text(name)
    for word in ("innerHTML", "outerHTML", "insertAdjacentHTML", "document.write", "eval(", "new Function", "srcdoc"):
        assert word not in re.sub(r"^\s*(//|\*|/\*).*$", "", body, flags=re.MULTILINE), f"{name} uses {word}"
    assert "setAttribute('style'" not in body and "cssText" not in body


def test_the_page_says_by_itself_when_the_hour_of_a_pin_is_over():
    """The page's session and the hub's run out in the same second, and a page whose session ran out asks
    the hub nothing more (`refresh` in app.js). So the hub's 401 never comes, and the page has to say it:
    it used to end the reading without a word, and the figures of an hour ago stood there as live, under
    a button that still said Sign out. What is held: a session that ran out leads `refresh` to the state
    the hub's 401 leads to (`over`), which the top bar's line and the button read."""
    app = text("app.js")
    refresh = re.search(r"\nasync function refresh\(\) \{\n(.*?)\n\}\n", app, flags=re.DOTALL)
    assert refresh, "app.js has no refresh() to read"
    body = refresh.group(1)
    silent = re.search(r"if \([^\n]*!session\.read\(\)[^\n]*\) return;", body)
    assert not silent, "a session that ran out ends the reading without a word"
    ran_out = re.search(r"if \(!session\.read\(\)\) \{\n(.*?)\n  \}", body, flags=re.DOTALL)
    assert ran_out and "over();" in ran_out.group(1), "refresh() does not say that the hour is over"
    over = re.search(r"\nfunction over\(\) \{\n(.*?)\n\}\n", app, flags=re.DOTALL)
    assert over and "state.over = true;" in over.group(1) and "line();" in over.group(1)
    assert re.search(r"\bsignedOut: over\b", app), "the hub's 401 and the page's own clock say it differently"


def test_sales_takes_the_day_that_is_running_from_the_hub():
    """The restaurant's day runs from four in the morning to four the next (`pos.localtime`), so at one in
    the morning the day that is running is still last evening's, while a browser's calendar says the next
    day. Sales used to reckon Today, Yesterday and A week ago from the browser's date: between midnight and
    four "Yesterday" showed tonight again under that name and "A week ago" the wrong weekday, which is when
    an owner looks at last night on a phone; and a browser in another time zone was a day out at any hour.
    Held: sales.js makes no day out of a clock (the one date it builds steps a day the hub named), asks for
    the running day without naming one, so that the hub names it, and keeps the day the hub answers as
    `today` with the moment the hub says it ends."""
    sales = re.sub(r"^\s*(//|\*|/\*).*$", "", text("sales.js"), flags=re.MULTILINE)
    built = re.findall(r"new Date\((.*?)\)[;,)]", sales)
    assert built == ["y, m - 1, d + by"], f"sales.js makes a day out of this device's clock: {built}"
    assert "Date.now" not in sales and "getDate" not in sales
    asked = re.search(r"get\((\w+) === null \? '/reports/day' : `/reports/day\?day=\$\{\1\}`\)", sales)
    assert asked, "the running day is no longer asked for without a name"
    kept = re.search(r"if \((\w+)\.today\) running = \{ day: \1\.day, until: \1\.until_ms \};", sales)
    assert kept, "the day the hub calls today is not kept as the running day"
    # Yesterday and A week ago count back from that day, and an arrow steps from the day that is shown
    assert re.search(r"shifted\(running\.day, -days\)", sales)
    assert "chip('Yesterday', () => back(1))" in sales and "chip('A week ago', () => back(7))" in sales
    # and the day the page knows stops being today when the hub's own clock passes the end the hub gave it
    assert re.search(r"hubClock\.now\(\) < running\.until\b", sales)


def test_the_hub_names_the_day_that_is_running_as_sales_reads_it():
    """What Sales goes by (above), at twenty past one in the morning of December 25: asked for no day, the
    hub answers the evening before as the running day, with when that day ends; asked for that day by its
    name it says the same; the day before it is not today, and neither is the calendar's own date."""
    at = datetime(2026, 12, 25, 1, 20, tzinfo=localtime.zone())
    c = TestClient(create_app(OpStore(physical=lambda: int(at.timestamp() * 1000)), settings=SettingStore()))
    manager = office(c)
    running = c.get("/reports/day", headers=manager).json()
    assert running["day"] == "2026-12-24" and running["today"] is True
    assert running["now_ms"] < running["until_ms"] == int(at.replace(hour=4, minute=0).timestamp() * 1000)
    named = c.get("/reports/day?day=2026-12-24", headers=manager).json()
    assert named["today"] is True and named["until_ms"] == running["until_ms"]
    for other in ("2026-12-23", "2026-12-17", "2026-12-25"):
        told = c.get(f"/reports/day?day={other}", headers=manager).json()
        assert told["day"] == other and told["today"] is False, other


def test_a_row_of_boxes_gives_way_on_a_phone():
    """`.pair` is the row of number boxes beside a setting's words; Quote times has five in one row. A row
    that never shrinks (`flex: 0 0 auto`) is as wide as its boxes whatever the screen: 418 px in the 340 px
    a phone leaves it. The page was then wider than the phone, a phone lays such a page out larger than its
    screen, and the Save bar and the bottom bar, which hold to the foot of the page, were under the edge:
    a quote time changed on a phone could not be saved without a pinch. Held: the row may shrink, and its
    boxes wrap."""
    css = text("dashboard.css")
    declared = ";".join(re.findall(r"^\.pair \{([^}]*)\}", css, flags=re.MULTILINE))
    assert "flex-wrap: wrap" in declared
    assert "min-width: 0" in declared, "the row is never narrower than its boxes"
    assert not re.search(r"\bflex: \d+ 0 ", declared), "the row does not shrink"


# --- what the page says ---------------------------------------------------------------------------------------


def test_a_printer_s_trouble_is_said_in_the_app_s_words():
    """The hub keeps what the network said of a printer ("[Errno 111] Connection refused"), and Now and System
    put that on the owner's page as it came. The app says it in a restaurant's words (`printerTrouble`,
    apps/pos_app/lib/print_log.dart): "the printer refused the connection". Held: the page has the app's
    words for each trouble the app has words for, and nothing a paper or a job says went wrong reaches the
    page any other way."""
    app = (REPO / "apps" / "pos_app" / "lib" / "print_log.dart").read_text()
    theirs = re.search(r"\nString printerTrouble\(String error\) \{\n(.*?)\n\}\n", app, flags=re.DOTALL)
    ours = re.search(r"\nexport function printerTrouble\(error\) \{\n(.*?)\n\}\n", text("words.js"), flags=re.DOTALL)
    assert theirs, "the app no longer says a printer's trouble in `printerTrouble` (lib/print_log.dart)"
    assert ours, "words.js has no printerTrouble()"

    def said(body: str, looks: str) -> list[tuple[list[str], str]]:
        """Each trouble: the words looked for in what the hub kept, and what is said for them."""
        rows = re.findall(r"if \((.*?)\) return '((?:[^'\\]|\\.)*)';", body)
        return [
            (re.findall(rf"said\.{looks}\('([^']+)'\)", when), says.replace("\\'", "'").replace("’", "'"))
            for when, says in rows
        ]

    assert len(said(theirs.group(1), "contains")) >= 5
    assert said(ours.group(1), "includes") == said(theirs.group(1), "contains")
    seen = {  # read to tell whether anything went wrong, or whether a card is to be drawn again: not shown
        "papers.find((paper) => paper.error)",
        "mine.find((job) => job.last_error || job.attempts > 0)",
        "[paper.job_id, paper.status, paper.error, paper.printed_ms]",
    }
    for name in ("now.js", "system.js"):
        body = text(name)
        assert "printerTrouble(" in body, f"{name} says a printer's trouble as the hub kept it"
        rest = re.sub(r"printerTrouble\([^()]*\)", "", body)
        for known in seen:
            rest = rest.replace(known, "")
        raw = re.findall(r"[^\n]*\b\w+\.(?:error|last_error)\b[^\n]*", rest)
        assert not raw, f"{name} puts what the hub kept of a printer's trouble on the page: {raw}"


def test_the_board_is_said_in_the_app_s_words_and_a_choice_comes_back_wherever_it_was_out():
    """A choice that is out in three groups is one line of the 86 board: its `target_id` is the first of them
    and `also` the others (docs/eighty-six.md). Held: Bring back on the page brings them all back, and the page
    says how each line stands in the words of the app's own list."""
    app = (REPO / "apps" / "pos_app" / "lib" / "eighty_six.dart").read_text()
    theirs = re.search(r"\n  String get said \{\n(.*?)\n  \}\n", app, flags=re.DOTALL)
    buttons = dict(re.findall(r"^  (\w+)\(('[^']+')\)[,;]$", app, flags=re.MULTILINE))  # those of `Standing`
    ours = re.search(r"\nexport function boardSays\(item\) \{\n(.*?)\n\}\n", text("words.js"), flags=re.DOTALL)
    assert theirs, "the app no longer says how a line of the board stands in `BoardRow.said` (lib/eighty_six.dart)"
    assert ours, "words.js has no boardSays()"
    assert ".label" in theirs.group(1), "the app's list no longer says it in the words of the buttons (`Standing`)"
    which = f"= item.until ? {buttons['today']} : {buttons['stays']};"
    assert which in ours.group(1), f"the page no longer says it in the words of the app's buttons: {which}"
    for words in (" sold", "in ${", " left", "' · '"):
        assert words in theirs.group(1) and words in ours.group(1), f"one of the two no longer says {words!r}"
    now = text("now.js")
    assert "boardSays(item)" in now and "'Sold out'" not in re.sub(r"card\('Sold out'", "", now)
    assert "{ target_id: item.target_id, also: item.also || [], status: 'available' }" in now


def test_now_does_not_say_a_part_of_the_papers_as_all_of_them():
    """Now asks the hub for the newest papers to look at, fifty of them, and said how many it got as how
    many had not come out: "50 papers have not come out" when 70 had not, and when 200 had not. The hub says
    when its log holds more than it handed over (`next`). Held: asked Now's own question with one paper more
    waiting than Now asks for, the hub hands over as many as were asked for and says that there are more; and
    Now then says "or more", and no longer calls the oldest paper it was handed the oldest."""
    asked = re.search(r"prints: '(/print/log\?only=trouble&limit=(\d+))',", text("now.js"))
    assert asked, "now.js no longer asks for the papers to look at as it did"
    path, most = asked.group(1), int(asked.group(2))

    def refuse(address: str, data: bytes) -> None:
        raise OSError("[Errno 111] Connection refused")

    printing = PrintService([Printer("wok", "10.0.0.1", id="wok")], now=lambda: T0, log=PrintLog(), send=refuse)
    printing._start = lambda job: None  # nothing is written to a printer as it is queued: `retry_pending` does it
    c = TestClient(create_app(OpStore(physical=lambda: T0 + 100), settings=SettingStore(), printing=printing))
    for n in range(most + 1):
        printing.queue(DEMO, printing.printers[0], job_id=f"t{n}")
    printing.retry_pending()
    read = c.get(path, headers=office(c)).json()
    assert len(read["prints"]) == most and read["next"] is not None
    assert {(paper["status"], paper["error"]) for paper in read["prints"]} == {
        ("waiting", "[Errno 111] Connection refused")
    }
    now = text("now.js")
    assert "const cut = Boolean(read.prints?.next);" in now, "Now does not read whether the hub has more papers"
    assert re.search(r"cut \? `\$\{whole\(papers\.length\)\} or more papers have` : count\(papers\.length, ", now)
    assert re.search(r"cut \? 'One of them was sent' : 'The oldest was sent'", now)


def test_system_counts_the_papers_that_wait_and_not_the_newest_of_all():
    """System says how each printer stands from the hub's print jobs. It asked for the jobs of any kind, of
    which the hub lists the newest two hundred: on a busy night those are papers that printed, and a printer
    whose three papers had waited since before them read "Ready" while Now said that three had not come out
    there. Held: with two hundred papers printed after three that wait, the jobs of any kind hold none of
    the three, and the jobs System now asks for (what waits, and what is being handed over) hold all three;
    and where the hub's list is full System says "or more", by the same number the hub cuts its list at."""
    at = [1000.0]

    def wire(address: str, data: bytes) -> None:
        if address == "10.0.0.2":
            raise OSError("[Errno 111] Connection refused")

    printers = [Printer("wok", "10.0.0.1", id="wok"), Printer("sushi", "10.0.0.2", id="sushi")]
    printing = PrintService(printers, store=JobStore(clock=lambda: at[0]), now=lambda: T0, log=PrintLog(), send=wire)
    printing._start = lambda job: None  # nothing is written to a printer as it is queued: `retry_pending` does it
    c = TestClient(create_app(OpStore(physical=lambda: T0 + 100), settings=SettingStore(), printing=printing))
    manager = office(c)
    system = text("system.js")
    listed = re.search(r"^const LISTED = (\d+);", system, flags=re.MULTILINE)
    assert listed, "system.js no longer says how many jobs the hub lists at most"
    most = int(listed.group(1))
    assert f"jobs[:{most}]" in (HOME.parent / "printing.py").read_text(), "the hub cuts its list of jobs elsewhere"
    for n in range(3 + most):
        at[0] += 1
        printing.queue(DEMO, printers[1 if n < 3 else 0], job_id=f"t{n}")
    printing.retry_pending()
    any_kind = c.get("/print/jobs", headers=manager).json()["jobs"]
    assert len(any_kind) == most and {job["status"] for job in any_kind} == {"done"}
    asked = re.findall(r"(\w+): '(/print/jobs\?status=(\w+))',", system)
    assert sorted(kind for _, _, kind in asked) == ["leased", "queued"], "System asks for the jobs of any kind"
    waits = [job for _, path, _ in asked for job in c.get(path, headers=manager).json()["jobs"]]
    assert sorted(job["job_id"] for job in waits) == ["t0", "t1", "t2"]
    assert {(job["printer"], job["last_error"]) for job in waits} == {("10.0.0.2", "[Errno 111] Connection refused")}
    assert "'/print/jobs'" not in system
    assert re.search(r"cut \? `\$\{whole\(mine\.length\)\} or more papers wait` : count\(mine\.length, ", system)
    assert re.search(r"\(read\.queued\?\.jobs \|\| \[\]\)\.length >= LISTED", system)


def test_the_top_bar_names_a_time_for_the_figures_only_where_the_part_has_figures():
    """While the hub does not answer the top bar says of when the figures on the page are ("The hub is not
    answering: figures of 4:13 AM"), as the app's Today does. It said so over a part opened after the hub
    went quiet as well, which has no figures at all, only dashes: the time was the part's before. Held:
    opening a part forgets that anything on the page was read, a part's own reading remembers it, and the
    bar names a time only then."""
    app = text("app.js")
    quiet = "`The hub is not answering${state.figures ? `: figures of ${clockTime(state.readMs)}` : ''}`"
    assert quiet in app, "the top bar names a time whatever the part on the page has"
    go = re.search(r"\nasync function go\(\) \{\n(.*?)\n\}\n", app, flags=re.DOTALL)
    assert go, "app.js has no go() to read"
    opened = re.search(
        r"state\.figures = false;.*?state\.open = \{ part, page: part\.module\.open\(", go.group(1), flags=re.DOTALL
    )
    assert opened, "a part is opened without forgetting what the part before had read"
    read = re.search(r"\n  read\(\) \{\n(.*?)\n  \},\n", app, flags=re.DOTALL)
    assert read and "state.figures = true;" in read.group(1)


def test_every_file_the_page_and_its_scripts_name_is_served():
    page = text(PAGE)
    named = set(re.findall(r"""(?:src|href)=["']/dashboard/([^"']+)["']""", page))
    assert named and named <= set(files()), sorted(named - set(files()))
    assert not re.findall(r"""(?:src|href)=["'](?!/dashboard/|#)([^"']+)["']""", page), "a file by another address"
    reached, todo = set(), sorted(name for name in named if name.endswith(".js"))
    while todo:
        name = todo.pop()
        if name in reached:
            continue
        reached.add(name)
        imports = re.findall(r"""from\s+'([^']+)'""", text(name))
        for found in imports:
            assert found.startswith("./") and found[2:] in files(), f"{name} imports {found}"
            todo.append(found[2:])
        for found in re.findall(r"""['"`]/dashboard/([a-z0-9_.-]+)['"`]""", text(name)):
            assert found in files(), f"{name} names /dashboard/{found}"
    assert reached == set(SCRIPTS), f"no page loads {sorted(set(SCRIPTS) - reached)}"


# --- the calls the page makes ---------------------------------------------------------------------------------

CALL = re.compile(r"""\b(get|put|post)\(\s*(['`])(/[^'`]*)\2""")
PATH = re.compile(r"""(['`])(/(?!dashboard\b)[a-z][^'`\s]*)\1""")


def routes() -> dict[str, set[str]]:
    """The hub's calls: the methods of each path, as written (`/print/log/reprint`, `/screens/{screen_id}`)."""
    found: dict[str, set[str]] = {}
    for route in create_app(OpStore(), settings=SettingStore()).routes:
        if isinstance(route, APIRoute):
            found.setdefault(route.path, set()).update(route.methods)
    return found


def served(path: str, known: dict[str, set[str]]) -> set[str]:
    """The methods the hub answers `path` with, where `path` is as a script writes it: a query is dropped,
    and `${...}` stands for one part of the path."""
    bare = path.split("?", 1)[0]
    if bare in known:
        return known[bare]
    parts = bare.split("/")
    for route, methods in known.items():
        theirs = route.split("/")
        if len(theirs) == len(parts) and all(
            mine == other or mine.startswith("${") or (other.startswith("{") and "${" in mine)
            for mine, other in zip(parts, theirs, strict=True)
        ):
            return methods
    return set()


def test_every_call_a_script_makes_is_a_call_of_the_hub():
    known = routes()
    seen = 0
    for name in SCRIPTS:
        body = text(name)
        for verb, _, path in CALL.findall(body):
            assert verb.upper() in served(path, known), f"{name}: {verb.upper()} {path} is no call of the hub"
            seen += 1
        for _, path in PATH.findall(body):
            assert served(path, known), f"{name}: {path} is no path of the hub"
            seen += 1
    assert seen > 30, "the scripts' calls were not found: the patterns here no longer read them"


def test_every_settings_page_is_a_setting_the_hub_reads_and_saves():
    known = routes()
    keys = re.findall(r"^\s*key: '([a-z_]+)',$", text("pages.js"), flags=re.MULTILINE)
    assert len(keys) >= 15 and len(keys) == len(set(keys))
    for one in keys:
        assert {"GET", "PUT"} <= known.get(f"/settings/{one}", set()), f"/settings/{one}"


def test_what_a_settings_page_sends_is_what_the_hub_keeps():
    """Each page sends the setting whole, as the hub answered it: read, sent back, and read the same."""
    c = hub()
    manager = office(c)
    keys = re.findall(r"^\s*key: '([a-z_]+)',$", text("pages.js"), flags=re.MULTILINE)
    extra = {"quotes": {"rush", "delivers", "emails"}, "cent_rounding": {"rules", "standard"}, "waste": {"limits"}}
    extra["restaurant"] = {"saved"}
    for one in keys:
        kept = c.get(f"/settings/{one}", headers=manager).json()
        sent = {name: value for name, value in kept.items() if name not in extra.get(one, set())}
        answer = c.put(f"/settings/{one}", json=sent, headers=manager)
        assert answer.status_code == 200, f"{one}: {answer.text}"
        after = c.get(f"/settings/{one}", headers=manager).json()
        assert {k: v for k, v in after.items() if k != "saved"} == {k: v for k, v in kept.items() if k != "saved"}, one


def test_the_list_of_settings_is_beside_the_page_from_one_width_in_the_script_and_the_style_sheet():
    """Settings (docs/web-dashboard.md, "Settings"): from one width on the list and the page are two panels
    that scroll each by itself, and the script asks that same width whether a pick may scroll the window (a
    phone, where the list is a screen of its own) or must move nothing but the page. Two numbers that drift
    apart bring back a list that jumps when a page is picked."""
    said = re.search(r"const BESIDE = '\(min-width: (\d+)px\)';", text("settings.js"))
    assert said, "settings.js no longer says from which width the list is beside the page"
    wide = int(said.group(1))
    sheet = text("dashboard.css")
    assert f"@media (min-width: {wide}px) {{\n  body.panes " in sheet
    assert f"@media (max-width: {wide - 1}px) {{\n  .settings.on-page .menu " in sheet
    # no panel's place hangs on how far a window was scrolled: nothing of Settings is stuck to the window
    settings = sheet[sheet.index("/* --- settings") : sheet.index("/* --- the Save bar")]
    assert "sticky" not in settings and "100%" in settings
    assert "classList.add('panes')" in text("settings.js") and "classList.remove('panes')" in text("settings.js")


def test_the_dashboard_shows_no_part_of_a_key():
    """Of a key the page says whether it is set. What the hub answers beside that (how a key ends, the key
    as it may be shown) is never read by a script."""
    for name in SCRIPTS:
        body = text(name)
        for word in (".ending", ".shown", "['ending']", "['shown']", "key.value", ".secret"):
            assert word not in body, f"{name} reads {word}"
