"""Migration 4: the customers the restaurant had before this POS (docs/customer-list.md).

One table, `customer_before`: a row a phone number, as the owner's list has it (`pos.customers_before`). The
number is its digits, as every number is compared (`pos.sync.oplog.phone_digits`). `orders` is how often they
ordered before this POS, `first_day` and `last_day` the days of the first and the latest of those orders,
where the list knows them. `loaded_ms` is the wall clock when the row was last written by a load of the list.

No order and no note is here: a customer's orders on this POS are in the order log, and their note is in
`customer_note`, wherever it came from.

The statement looks first (`IF NOT EXISTS`). A step runs once on a hub; a test that makes room for its store
drops `schema_migrations` with its own tables, and the steps then run again on a database that still has this
one.
"""

SQL = """
CREATE TABLE IF NOT EXISTS customer_before (
    phone     TEXT PRIMARY KEY,
    name      TEXT NOT NULL DEFAULT '',
    email     TEXT NOT NULL DEFAULT '',
    address   TEXT NOT NULL DEFAULT '',
    orders    INTEGER NOT NULL DEFAULT 0,
    first_day DATE,
    last_day  DATE,
    loaded_ms BIGINT NOT NULL
);
"""
