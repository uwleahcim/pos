"""What the menu's store asks its database for "the prices that changed" (docs/price-changes.md): the prices
that are another before and after in a row of the log of saves, and the saves among them that began a
stretch of days whose end still waits. `pos.menu.store.MenuStore` runs them (`price_rows`, `ahead_ends`);
they stand here so that the store's file holds the store.
"""

from __future__ import annotations

PRICES = """
WITH changed AS (
  SELECT a.id, a.at, a.actor, 'size' AS kind, i.code AS owner, a.after->>'code' AS code,
         a.after->'names' AS names,
         (a.before->>'base_price')::numeric AS was, (a.after->>'base_price')::numeric AS now,
         NULL AS mode, NULL AS menu, NULL AS entry
    FROM audit_log a LEFT JOIN item i ON i.id::text = a.after->>'item_id'
   WHERE a.table_name = 'item_variant' AND a.action = 'update'
     AND (a.before->>'base_price')::numeric <> (a.after->>'base_price')::numeric
  UNION ALL
  SELECT a.id, a.at, a.actor, 'option', g.code, a.after->>'code', a.after->'names',
         (a.before->>'price')::numeric, (a.after->>'price')::numeric,
         a.after->>'price_mode', NULL, NULL
    FROM audit_log a LEFT JOIN modifier_group g ON g.id::text = a.after->>'group_id'
   WHERE a.table_name = 'modifier_option' AND a.action = 'update'
     AND a.after->>'price_mode' IN ('delta', 'absolute')
     AND a.before->>'price_mode' = a.after->>'price_mode'
     AND (a.before->>'price')::numeric <> (a.after->>'price')::numeric
  UNION ALL
  SELECT a.id, a.at, a.actor, 'menu', i.code, v.code, v.names,
         had.price::numeric, has.price::numeric,
         NULL, m.code, a.after->>'code'
    FROM audit_log a
         CROSS JOIN LATERAL jsonb_each_text(a.before->'price_overrides') AS had(size, price)
         JOIN LATERAL jsonb_each_text(a.after->'price_overrides') AS has(size, price) ON has.size = had.size
         LEFT JOIN item i ON i.id::text = a.after->>'item_id'
         LEFT JOIN item_variant v ON v.id::text = has.size
         LEFT JOIN menu m ON m.id::text = a.after->>'menu_id'
   WHERE a.table_name = 'menu_entry' AND a.action = 'update'
     AND had.price::numeric <> has.price::numeric
)
SELECT * FROM changed
 WHERE at IN (SELECT DISTINCT at FROM changed ORDER BY at DESC LIMIT %s)
 ORDER BY at DESC, id, code
"""
"""The rows of the newest saves that changed a price, as `MenuStore.price_rows` says them. `mode` is the
way an option was priced in that save (`delta` or `absolute`; None for a size): a price is put back only
to an option that is still priced that way (`pos.menu.put_back`).

A dish's place on a menu holds every price that menu has of its own for the dish, by the size's row, so one
row of the log can be several prices here (`kind` "menu"), one for each size whose price is another in it.
`menu` is that menu's code and `entry` what the menu engine calls the dish's place on it; both are None for
the other two. A price a menu had not before, or has no more, is not one: there is nothing to hold it
against, and the size went from its usual price or back to it."""

ENDS = """
SELECT began.started_save, ends.starts_on
  FROM prices_ahead ends JOIN prices_ahead began ON began.id = ends.back_of
 WHERE ends.started_at IS NULL AND ends.back_at IS NULL AND began.started_save IS NOT NULL
"""
"""The saves that began a stretch of days whose end still waits, each with the day the prices from before
come back: `MenuStore.ahead_ends`."""
