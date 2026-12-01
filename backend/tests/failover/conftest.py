"""What the tests of the stores that moved into PostgreSQL share (audit of 2026-11-29, workstream 7, item 1:
print jobs, event photos, the day's order numbers): the migrations' own scratch databases, each test's own."""

from __future__ import annotations

from ..migrations.conftest import another, scratch  # noqa: F401 - fixtures, found by their names
