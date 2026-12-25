"""What the menu's store asks its database for "the prices that changed" (docs/price-changes.md): the rows
of the log of saves in which a price is another before and after, and the saves among them that began a
stretch of days whose end still waits. `pos.menu.store.MenuStore` runs them (`price_rows`, `ahead_ends`);
they stand here so that the store's file holds the store.
"""

from __future__ import annotations

PRICES = """
WITH changed AS (
  SELECT a.id, a.at, a.actor, 'size' AS kind, i.code AS owner, a.after->>'code' AS code,
         a.after->'names' AS names,
         (a.before->>'base_price')::numeric AS was, (a.after->>'base_price')::numeric AS now,
         NULL AS mode
    FROM audit_log a LEFT JOIN item i ON i.id::text = a.after->>'item_id'
   WHERE a.table_name = 'item_variant' AND a.action = 'update'
     AND (a.before->>'base_price')::numeric <> (a.after->>'base_price')::numeric
  UNION ALL
  SELECT a.id, a.at, a.actor, 'option', g.code, a.after->>'code', a.after->'names',
         (a.before->>'price')::numeric, (a.after->>'price')::numeric,
         a.after->>'price_mode'
    FROM audit_log a LEFT JOIN modifier_group g ON g.id::text = a.after->>'group_id'
   WHERE a.table_name = 'modifier_option' AND a.action = 'update'
     AND a.after->>'price_mode' IN ('delta', 'absolute')
     AND a.before->>'price_mode' = a.after->>'price_mode'
     AND (a.before->>'price')::numeric <> (a.after->>'price')::numeric
)
SELECT * FROM changed
 WHERE at IN (SELECT DISTINCT at FROM changed ORDER BY at DESC LIMIT %s)
 ORDER BY at DESC, id
"""
"""The rows of the newest saves that changed a price, as `MenuStore.price_rows` says them. `mode` is the
way an option was priced in that save (`delta` or `absolute`; None for a size): a price is put back only
to an option that is still priced that way (`pos.menu.put_back`)."""

ENDS = """
SELECT began.started_save, ends.starts_on
  FROM prices_ahead ends JOIN prices_ahead began ON began.id = ends.back_of
 WHERE ends.started_at IS NULL AND ends.back_at IS NULL AND began.started_save IS NOT NULL
"""
"""The saves that began a stretch of days whose end still waits, each with the day the prices from before
come back: `MenuStore.ahead_ends`."""
