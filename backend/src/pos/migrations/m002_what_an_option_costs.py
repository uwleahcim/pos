"""Migration 2: what one portion of an option costs to make.

`modifier_option.cost` (docs/cost-per-dish.md, "What an option costs"): money, empty where nobody typed one,
which is every option there is when this is applied. No row is rewritten: the column is added empty, as
`item_variant.cost` was for the sizes.

It says `IF NOT EXISTS`, though a hub applies it once, to a database at the step before. The suite's tests
make room by dropping a store's tables together with `schema_migrations` (docs/migrations.md, "Tests"), and
every step then runs again on a database whose other tables are as they were, this column among them.

This file is as hubs have applied it: it is not edited any more. A change to a table is a new migration.
"""

SQL = """
-- What one portion of the option adds to what a dish costs to make (2026-12, docs/cost-per-dish.md).
-- NULL: nobody typed one, and the option adds nothing to the cost of a dish.
ALTER TABLE modifier_option ADD COLUMN IF NOT EXISTS cost numeric(10,2);
"""
