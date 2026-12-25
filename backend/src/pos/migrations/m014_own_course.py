"""Migration 14: the course a category's dishes, or one dish, are served in (docs/own-course.md).

A table's dishes go to the kitchen in courses, and until now every dish rung in went to the one course the
location starred, or to the one whoever rang it had picked first. The menu may now say where a dish belongs:
a category names a course for its dishes, a dish may name its own, and the order screen puts each dish
there by itself.

Two columns, empty on every row there is:

- `category.course`: the id of one of the location's courses (the `coursing` setting, `pos.orders.coursed`),
  which the category's dishes and those of the categories under it are served in. Null: nobody said.
- `item.course`: the same for one dish, where it is not its category's. Null: the dish goes where its
  category goes.

Neither refers to a table. The courses are a setting of the location, renamed, added and taken off under
Location, and a course taken off the list is still named by the dishes that were sent to it: such a dish
goes where a dish with no course goes, and is read as it stands when the course comes back.

No row is rewritten: a menu on which nobody named a course is the menu it was, and every screen rings a dish
in as it did.

A hub of the version before neither reads nor writes the columns. A database the step has not reached (a
standby whose primary has not been updated yet) has no such columns, and the menu's store then reads that no
category and no dish names a course (`pos.menu.store._definitions`).

The statements look first (`IF NOT EXISTS`), as every step does (docs/migrations.md).
"""

SQL = """
-- The course a category's dishes are served in, and a dish's own (2026-12, docs/own-course.md).
-- NULL: nobody said. The id of a course of the location's `coursing` setting; no table holds the courses.
ALTER TABLE category ADD COLUMN IF NOT EXISTS course text;
ALTER TABLE item ADD COLUMN IF NOT EXISTS course text;
"""
