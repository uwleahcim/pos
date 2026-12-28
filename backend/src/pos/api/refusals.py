"""Every word the hub refuses with, in one list (docs/refusals.md).

A call the hub turns away is answered with a status of 400 or more and, under `detail`, an object whose
`error` is one word: `{"detail": {"error": "unknown_order", ...}}`. A screen tells one refusal from another
by that word, and the app matches some of them by name. The words were written where each refusal is
raised and nowhere else: nothing said which words there are, and nothing would have said that one side had
spelled a word another way.

So the words are listed here, each with every status it is answered with. Nothing reads the list while the
hub runs. The tests hold it (`tests/refusals.py`, on for every test from `tests/conftest.py`): a refusal
any test is given carries a word that is listed, with its status, and the test that got another fails. And
`tests/contract/test_refusals.py` reads the source: a word written beside `"error":` anywhere under
`pos/` is listed, so is every word a part of the hub raises a refusal of its own with
(`Refused("last_manager", ...)`, handed on by its route as it came), and a listed word is written somewhere.

There are three lists, for the three places a word is said:

- `REFUSALS`: under `detail.error` of an answer of 400 or more, from any route of the API;
- `REFUSED_OPERATIONS`: under `error` of an entry of `refused`, in what `POST /orders/{id}/ops` answers
  with 202 when it takes a batch and not all of it (docs/order-log-integrity.md; each entry says more under
  `problems`, by `code`, and those codes are not listed);
- `AT_THE_DOOR`: under `error` at the top of an answer, between the hub and the door the website's orders
  come through (`pos.online.door`, `POST /online/push`), where a refusal is one word and nothing of why.

A new refusal: write its word here, with its status, or the first test that meets it fails. A word renamed
or taken away is a change the app may have to follow: `apps/pos_app` matches some by name
(`lib/api/refusals.dart`), and its tests hold those names, and the refusals its pretend hub gives, to this list
as `tests/contract/test_refusals.py` writes it out for them.
"""

from __future__ import annotations

REFUSALS: dict[str, tuple[int, ...]] = {
    "already_in": (409,),
    "already_sent": (409,),
    "already_waits": (409,),
    "bad_action": (422,),
    "bad_base64": (422,),
    "bad_breaks": (422,),
    "bad_change": (422,),
    "bad_count": (422,),
    "bad_day": (422,),
    "bad_file": (422,),
    "bad_id": (422,),
    "bad_lasts": (422,),
    "bad_name": (422,),
    "bad_phone": (422,),
    "bad_picture": (422,),
    "bad_preference": (422,),
    "bad_price": (422,),
    "bad_punch": (422,),
    "bad_qty": (422,),
    "bad_quote": (422,),
    "bad_reason": (422,),
    "bad_size": (422,),
    "bad_stamp": (422,),
    "bad_subject": (422,),
    "bad_tag": (422,),
    "bad_text": (422,),
    "bad_time": (422,),
    "bad_url": (422,),
    "bad_value": (422,),
    "bad_why": (422,),
    "bad_window": (422,),
    "bad_workbook": (422,),
    "busy": (409, 503),
    "cannot_start": (409,),
    "changed": (409,),
    "clock_drift": (422,),
    "comes_back": (409,),
    "day_over": (409,),
    "demo_pin": (401,),
    "encrypted_first": (409,),
    "ended": (409,),
    "ends_by_itself": (409,),
    "first_account": (409,),
    "forgotten": (410,),
    "full": (409,),
    "gone": (404,),
    "in_the_future": (409,),
    "last_manager": (409,),
    "locked": (423,),
    "long_text": (422,),
    "lookup_failed": (424,),
    "menu_problems": (422,),
    "name_taken": (409,),
    "needs_approval": (403,),
    "needs_out": (409,),
    "newer_op": (409,),
    "no_change": (409,),
    "no_check": (404,),
    "no_credential": (422,),
    "no_database": (503,),
    "no_guest": (404,),
    "no_key": (409,),
    "no_lookup": (409,),
    "no_name": (422,),
    "no_number": (409, 422),
    "no_printer": (409,),
    "no_service": (409,),
    "no_such_check": (409,),
    "no_such_order": (404,),
    "no_such_print": (404,),
    "no_such_printer": (404,),
    "no_such_save": (404,),
    "no_such_set": (404,),
    "no_table": (422,),
    "no_tables": (422,),
    "no_taps": (409,),
    "no_text": (422,),
    "no_tls": (404, 409),
    "no_tool": (409,),
    "no_way": (409,),
    "not_a_printer": (422,),
    "not_allowed": (403,),
    "not_booked": (409,),
    "not_enrolled": (401,),
    "not_fetched": (502,),
    "not_in": (409,),
    "not_jpeg": (422,),
    "not_kept": (503,),
    "not_offered": (409,),
    "not_on_break": (409,),
    "not_open": (409,),
    "not_read": (422,),
    "not_running": (409,),
    "not_showing": (409,),
    "not_to_go": (409,),
    "not_today": (409,),
    "not_waiting": (409,),
    "not_written": (503,),
    "not_yours": (403, 409),
    "nothing_new": (422,),
    "nothing_on_check": (409,),
    "nothing_on_order": (409,),
    "nothing_to_prep": (409,),
    "off": (409,),
    "on_break": (409,),
    "out_before_in": (409,),
    "overlaps": (409,),
    "owner_only": (403,),
    "paid": (409,),
    "past": (409,),
    "past_day": (422,),
    "pbx_failed": (424,),
    "pbx_unreachable": (424,),
    "photos_unavailable": (409,),
    "pin_taken": (409,),
    "points_off": (409,),
    "read_only": (503,),
    "reason_needed": (409,),
    "screen_expired": (401,),
    "screen_revoked": (401,),
    "sign_in": (401,),
    "signed_out": (401,),
    "stale": (409,),
    "started": (409,),
    "stopped": (409,),
    "table_booked": (409,),
    "table_busy": (409,),
    "tag_taken": (409,),
    "this_screen": (409,),
    "this_screen_first": (409,),
    "too_big": (422,),
    "too_far": (422,),
    "too_large": (413,),
    "too_long": (409, 422),
    "too_many": (409, 413, 422),
    "too_many_breaks": (409,),
    "unknown_account": (404,),
    "unknown_booking": (404,),
    "unknown_call": (404,),
    "unknown_category": (422,),
    "unknown_contest": (404,),
    "unknown_credential": (401,),
    "unknown_dish": (422,),
    "unknown_entry": (404,),
    "unknown_guest": (404,),
    "unknown_id": (404,),
    "unknown_key": (404,),
    "unknown_kind": (422,),
    "unknown_link": (404,),
    "unknown_note": (404,),
    "unknown_order": (404,),
    "unknown_party": (404,),
    "unknown_picture": (404,),
    "unknown_screen": (404,),
    "unknown_shift": (404,),
    "unknown_staff": (404,),
    "unknown_table": (404,),
    "unknown_thread": (404,),
    "use_https": (403,),
    "yourself": (409,),
}
"""Each word an answer of 400 or more may carry under `detail.error`, and every status it comes with."""

REFUSED_OPERATIONS: frozenset[str] = frozenset(
    {
        "invalid_adjustment",
        "invalid_bag",
        "invalid_bag_names",
        "invalid_close",
        "invalid_delivery_fee",
        "invalid_exemption",
        "invalid_line",
        "invalid_move",
        "invalid_operation",
        "invalid_payment",
        "invalid_reopen",
        "invalid_void",
        "none_left",
        "order_voided",
        "table_taken",
    }
)
"""Each word an operation is refused with, in `refused` of what `POST /orders/{id}/ops` answers (202)."""

AT_THE_DOOR: dict[str, tuple[int, ...]] = {
    "down": (502,),
    "late": (504,),
    "not_found": (404,),
    "not_written": (503,),
    "refused": (401,),
    "standby": (503,),
    "too_big": (413,),
    "trouble": (502,),
    "unreadable": (422,),
}
"""Each word the website's door and the hub's `POST /online/push` refuse with, at the top of the answer."""
