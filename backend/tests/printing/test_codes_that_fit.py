"""A 2D barcode says all of its data or is not printed (the audit of 2026-12-10, fourth pass).

Each kind was given so much to hold, and its encoder cut what was past that: a QR code took the first 270
bytes, a PDF417 the first 240, a Data Matrix the first 140 and of those what 144 codewords say, which is 24
Chinese characters. The code of a limit and the code of that limit with a hundred letters more were the same
code, so `{maps_url}` with a long address led somewhere else. Data that does not fit is no code now: the
paper prints without it and its caption, the log says so with the sizes alone, and the check refuses a
layout whose typed data is by itself too long."""

from __future__ import annotations

import copy
import logging

import pytest

from pos.printing import barcodes
from pos.printing.escpos import Builder, play_steps
from pos.printing.layouts import clean_element
from pos.printing.layouts import render as layout_render
from pos.printing.script import ScriptBuilder

from ..conftest import office
from .test_other_stations import CHICKEN, kitchen, send

MOST = {"qr": 270, "pdf417": 240, "datamatrix": 140}
LEFT_OFF = "printing: a 2D barcode was left off a paper: its data is "


@pytest.fixture(autouse=True)
def _nothing_said_yet(monkeypatch):
    monkeypatch.setattr(layout_render, "_LEFT_OFF_SAID", {}, raising=False)


@pytest.mark.parametrize("sym", sorted(MOST))
def test_a_kind_holds_what_it_is_given_and_makes_no_code_of_more(sym):
    most = MOST[sym]
    whole = "a" * most
    assert barcodes.too_much(sym, whole) is None
    assert barcodes.encode_2d(sym, whole) is not None
    assert barcodes.encode_2d(sym, whole) != barcodes.encode_2d(sym, whole[:-1] + "b")  # its last letter is in it
    for more in (1, 100):
        assert barcodes.too_much(sym, whole + "a" * more) == f"{most + more} bytes, and a {sym} holds {most}"
        assert barcodes.encode_2d(sym, whole + "a" * more) is None  # was the code of `whole`
    assert barcodes.too_much(sym, f"  {whole}\n") is None  # the blanks around it are no part of it


def test_a_data_matrix_counts_what_its_letters_take():
    """A letter outside ASCII takes two codewords for each of its bytes, and two digits take one."""
    assert barcodes.encode_2d("datamatrix", "左" * 24) is not None  # 72 bytes, 144 codewords: the last that fit
    said = "75 bytes that take 150 of its codewords, and a datamatrix holds 144"
    assert barcodes.too_much("datamatrix", "左" * 25) == said
    assert barcodes.encode_2d("datamatrix", "左" * 25) is None  # was the code of 24 of them
    assert barcodes.encode_2d("datamatrix", "12" * 70) is not None
    assert barcodes.encode_2d("qr", "左" * 90) is not None  # 270 bytes
    assert barcodes.too_much("qr", "左" * 91) == "273 bytes, and a qr holds 270"
    assert barcodes.too_much("a kind there is not", "x" * 271) == "271 bytes, and a qr holds 270"  # drawn as a QR


@pytest.mark.parametrize("sym", sorted(MOST))
def test_neither_builder_draws_a_code_of_a_part(sym):
    long = "a" * (MOST[sym] + 1)
    written = ScriptBuilder().barcode_2d(long, symbology=sym)
    assert written.steps == ScriptBuilder().steps
    assert bytes(Builder().barcode_2d(long, symbology=sym)) == bytes(Builder())
    assert len(bytes(Builder().barcode_2d(long[:-1], symbology=sym))) > len(bytes(Builder())) + 100
    # a step that names its data and holds no dots is drawn from the data: not from the start of it either
    played = Builder()
    play_steps([{"k": "barcode", "sym": sym, "data": long}], played)
    assert bytes(played) == bytes(Builder())


def layouts_with(c, mgr, element: dict) -> None:
    profiles = copy.deepcopy(c.get("/settings/print_layouts").json()["profiles"])
    next(p for p in profiles if p["id"] == "ticket-delivery")["elements"].append(element)
    saved = c.put("/settings/print_layouts", json={"profiles": profiles, "logos": []}, headers=mgr)
    assert saved.status_code == 200, saved.text


def delivery_ticket(c, mgr, order: str, address: str) -> list[dict]:
    send(c, order, CHICKEN, order_type="takeout", channel="phone", handover="delivery", address=address, order_no=88)
    prints = c.get("/print/log", headers=mgr).json()["prints"]
    ticket = next(e for e in prints if e["order_id"] == order and e["sort"] == "ticket")
    return c.get(f"/print/log/paper?job={ticket['job_id']}", headers=mgr).json()["pages"][0]


def test_a_long_address_prints_its_ticket_without_the_code_and_the_log_says_so(caplog):
    c = kitchen("wok1", "bar", "takeout")
    mgr = office(c)
    code = {"id": "way", "kind": "barcode_2d", "symbology": "datamatrix", "data": "{maps_url}", "caption": "Way there"}
    layouts_with(c, mgr, code)

    short = delivery_ticket(c, mgr, "order-near", "74 Elm Street, Winchester, MA 01890")
    assert [s["data"] for s in short if s.get("k") == "barcode"] == [
        "https://maps.google.com/?q=74+Elm+Street%2C+Winchester%2C+MA+01890"
    ]
    assert any(s.get("text") == "Way there" for s in short)
    assert LEFT_OFF not in caplog.text

    far = "1200 Massachusetts Avenue, Building C, Floor 4, Suite 4120, behind the loading dock, Cambridge, MA 02138"
    with caplog.at_level(logging.WARNING):
        long = delivery_ticket(c, mgr, "order-far", far)
    assert not any(s.get("k") == "barcode" for s in long)  # was a code of the first 140 bytes of the link
    assert not any(s.get("text") == "Way there" for s in long)  # a caption with nothing over it says nothing
    assert len(long) == len(short) - 2  # everything else of the ticket is on it
    said = [r.getMessage() for r in caplog.records if r.getMessage().startswith(LEFT_OFF)]
    assert said == [f"{LEFT_OFF}{len(far) + 27 + far.count(',') * 2} bytes, and a datamatrix holds 140"]
    assert "Massachusetts" not in caplog.text and "maps.google" not in caplog.text


def test_the_log_says_it_once_a_minute_for_a_kind(caplog, monkeypatch):
    now = [1000.0]
    monkeypatch.setattr(layout_render.time, "monotonic", lambda: now[0])
    with caplog.at_level(logging.WARNING):
        for _ in range(5):
            assert layout_render._fits("qr", "a" * 300) is False
        assert layout_render._fits("pdf417", "a" * 300) is False  # another kind is news
        assert layout_render._fits("qr", "a" * 270) is True
        now[0] += 59
        assert layout_render._fits("qr", "a" * 301) is False
        now[0] += 1
        assert layout_render._fits("qr", "a" * 302) is False
    assert [r.getMessage().removeprefix(LEFT_OFF) for r in caplog.records] == [
        "300 bytes, and a qr holds 270",
        "300 bytes, and a pdf417 holds 240",
        "302 bytes, and a qr holds 270",
    ]


@pytest.mark.parametrize("sym", sorted(MOST))
def test_a_layout_whose_typed_data_is_too_long_by_itself_is_not_saved(sym):
    most = MOST[sym]
    element = {"id": "code", "kind": "barcode_2d", "symbology": sym}
    said = f"barcode element: the data without its placeholders is {most + 1} bytes, and a {sym} holds {most}"
    with pytest.raises(ValueError, match=said):
        clean_element(element | {"data": "a" * (most + 1)}, "ticket", set(), set())
    with pytest.raises(ValueError, match=said):  # what a placeholder becomes only adds to it
        clean_element(element | {"data": "{order_no}" + "a" * (most + 1) + "{maps_url}"}, "ticket", set(), set())
    kept = clean_element(element | {"data": "a" * most + "{order_no}"}, "ticket", set(), set())
    assert kept["data"] == "a" * most + "{order_no}"  # it fits where the order has no number: the paper decides


def test_the_editor_is_told_in_words():
    c = kitchen("wok1", "bar", "takeout")
    mgr = office(c)
    profiles = copy.deepcopy(c.get("/settings/print_layouts").json()["profiles"])
    code = {"id": "site", "kind": "barcode_2d", "symbology": "datamatrix", "data": "https://example.com/" + "左" * 21}
    next(p for p in profiles if p["id"] == "ticket-delivery")["elements"].append(code)
    r = c.put("/settings/print_layouts", json={"profiles": profiles, "logos": []}, headers=mgr)
    assert r.status_code == 422, r.text
    assert r.json()["detail"] == {
        "error": "bad_value",
        "message": "barcode element: the data without its placeholders is 83 bytes that take 146 of its codewords,"
        " and a datamatrix holds 144",
    }
