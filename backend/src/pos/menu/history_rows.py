"""What the menu's store asks its database for the menu's history (`pos.menu.history`): the rows of the newest saves
in the audit log, and what each thing they are of is called. `pos.menu.store.MenuStore.history` runs it; it stands
here so that the store's file holds the store.
"""

from __future__ import annotations

from collections.abc import Mapping
from typing import Any

from .history import named_row, points_at

SAVED = """
SELECT id, at, actor, table_name, row_id, action, before, after FROM audit_log
 WHERE at IN (SELECT at FROM audit_log GROUP BY at
              HAVING %(before)s::bigint IS NULL OR MAX(id) < %(before)s
              ORDER BY MAX(id) DESC LIMIT %(saves)s)
 ORDER BY id
"""
"""Every row of the newest `saves` saves, or of the newest before the one of that number. Every row of one save has
one `at`: a save is one transaction."""

NAMED = """
SELECT 'station' AS table_name, id::text AS id, code, names, NULL AS owner, NULL AS dish, 0 AS sort FROM station
UNION ALL SELECT 'category', id::text, code, names, parent_id::text, NULL, sort FROM category
UNION ALL SELECT 'item', id::text, code, names, category_id::text, NULL, sort FROM item
UNION ALL SELECT 'item_variant', id::text, code, names, item_id::text, NULL, sort FROM item_variant
UNION ALL SELECT 'modifier_group', id::text, code, names, NULL, NULL, sort FROM modifier_group
UNION ALL SELECT 'modifier_option', id::text, code, names, group_id::text, linked_variant_id::text, sort
            FROM modifier_option
UNION ALL SELECT 'menu', id::text, code, names, NULL, NULL, 0 FROM menu
UNION ALL SELECT 'menu_section', id::text, code, names, menu_id::text, NULL, sort FROM menu_section
UNION ALL SELECT 'ingredient', id::text, code, names, NULL, NULL, 0 FROM ingredient
UNION ALL SELECT 'recipe', id::text, NULL, '{}'::jsonb, owner_id::text, NULL, 0 FROM recipe
"""
"""What everything on the menu is called now, whose it is, and which dish an option is, as `history.named_row` has
it. The whole menu: a dish is said to have one size or several by those it has."""

GONE = """
SELECT DISTINCT ON (row_id) row_id, table_name, before AS row FROM audit_log
 WHERE row_id = ANY(%s) AND action = 'delete' ORDER BY row_id, id DESC
"""
"""What has left the menu, as the save that took it off had it last."""


def read(conn: Any, saves: int, before: int | None) -> tuple[list[dict[str, Any]], dict[str, Mapping[str, Any]]]:
    """The rows `history.told` says, and what they are called, on one connection."""
    rows: list[dict[str, Any]] = conn.execute(SAVED, {"saves": saves, "before": before}).fetchall()
    named: dict[str, Mapping[str, Any]] = {
        row["id"]: {**row, "table": row["table_name"], "gone": False} for row in conn.execute(NAMED).fetchall()
    }
    asked = {row["row_id"] for row in rows} | {
        one for row in rows for side in (row["before"], row["after"]) for one in points_at(side or {})
    }
    # what is gone may be a part of something gone: an option that was a dish at a size of a dish
    while asked := {one for one in asked if one not in named}:
        gone = conn.execute(GONE, (sorted(asked),)).fetchall()
        named |= {row["row_id"]: named_row(row["table_name"], row["row"], gone=True) for row in gone}
        asked = {one for row in gone for one in points_at(row["row"])}
    return rows, named
