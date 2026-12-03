"""Migration 5: what a manager typed about a guest in the guest list (docs/guest-list.md, "A guest's name,
e-mail and address").

One table, `guest_detail`: a row for each thing typed about a phone number (`pos.guest_details`). The number
is its digits, as every number is compared (`pos.sync.oplog.phone_digits`). `what` says which thing it is
("name", "email", "address"), `said` is what was typed, `updated_by` who typed it and `updated_ms` when, by
the clock the orders go by. An empty `said` is kept too: somebody emptied the box, and what the hub knew of
that thing until then is not said any more.

No order is here and no note: a guest's orders are in the order log, their note is in `customer_note` and
their tags are in `guest_tag`.

The statement looks first (`IF NOT EXISTS`). A step runs once on a hub; a test that makes room for its store
drops `schema_migrations` with its own tables, and the steps then run again on a database that still has this
one.
"""

SQL = """
CREATE TABLE IF NOT EXISTS guest_detail (
    phone      TEXT NOT NULL,
    what       TEXT NOT NULL,
    said       TEXT NOT NULL DEFAULT '',
    updated_by TEXT NOT NULL DEFAULT '',
    updated_ms BIGINT NOT NULL,
    PRIMARY KEY (phone, what)
);
"""
