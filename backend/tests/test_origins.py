"""Which web pages may call the hub from a browser (docs/security.md, "Other websites").

The apps are not web pages: they need no permission of this kind, and get none. Until now the hub told every
browser that any website may call it (`allow_origins=["*"]`), so a page open on a computer in the restaurant
could read the open checks and post to the hub from that computer. Now no website may, unless the hub's own
file names it (`POS_ALLOWED_ORIGINS`)."""

from __future__ import annotations

import pytest
from fastapi.testclient import TestClient

from pos.api.app import allowed_origins, create_app
from pos.sync.oplog import OpStore

PAGE = "https://somewhere.example"
TOOL = "http://localhost:5173"


def hub() -> TestClient:
    return TestClient(create_app(OpStore()))


def asks(c: TestClient, origin: str, method: str = "POST", path: str = "/signin"):
    """What a browser asks before it lets a page from `origin` make that call."""
    return c.options(path, headers={"origin": origin, "access-control-request-method": method})


def test_no_website_may_call_a_hub_that_names_none(monkeypatch):
    monkeypatch.delenv("POS_ALLOWED_ORIGINS", raising=False)
    c = hub()
    asked = asks(c, PAGE)
    assert "access-control-allow-origin" not in asked.headers
    assert asked.status_code >= 400  # the browser stops there
    read = c.get("/orders?status=open", headers={"origin": PAGE})
    assert read.status_code == 200  # the call itself is anybody's, as from an app
    assert "access-control-allow-origin" not in read.headers  # and the browser keeps the answer from the page


def test_the_websites_the_hub_names_may_and_no_other(monkeypatch):
    monkeypatch.setenv("POS_ALLOWED_ORIGINS", f" {TOOL} , https://tools.example ")
    c = hub()
    for origin in (TOOL, "https://tools.example"):
        asked = asks(c, origin)
        assert (asked.status_code, asked.headers["access-control-allow-origin"]) == (200, origin)
        assert c.get("/orders?status=open", headers={"origin": origin}).headers["access-control-allow-origin"] == origin
    for origin in (PAGE, "http://localhost:5174", "https://tools.example.evil.example", "null"):
        assert "access-control-allow-origin" not in asks(c, origin).headers, origin
        listed = c.get("/orders?status=open", headers={"origin": origin})
        assert "access-control-allow-origin" not in listed.headers, origin


@pytest.mark.parametrize(
    ("line", "names"),
    [
        (None, []),
        ("", []),
        (" , ,", []),
        (f"{TOOL},{TOOL}/", [TOOL]),  # the same one twice, once with the slash a browser never sends
        ("HTTPS://Tools.Example", ["https://tools.example"]),
        ("https://tools.example:8443", ["https://tools.example:8443"]),
    ],
)
def test_what_the_line_names(line, names):
    assert allowed_origins({} if line is None else {"POS_ALLOWED_ORIGINS": line}) == names


@pytest.mark.parametrize(
    "entry", ["*", "https://*.example", "tools.example", "ftp://tools.example", "null", "https://a/b"]
)
def test_everybody_and_half_an_address_are_left_out_and_said(entry, caplog):
    with caplog.at_level("WARNING"):
        assert allowed_origins({"POS_ALLOWED_ORIGINS": f"{entry},{TOOL}"}) == [TOOL]
    assert "POS_ALLOWED_ORIGINS" in caplog.text
