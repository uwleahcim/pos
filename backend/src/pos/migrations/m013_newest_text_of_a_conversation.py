"""Migration 13: the newest text of each conversation, kept on the conversation (docs/text-inbox.md, "The
newest text of a conversation").

The list of conversations shows the newest text of each and is sorted by it, and says how many conversations
hold something unread. Until now nothing kept either: every time a screen read the list the database looked
the newest text of every conversation up, all of them ever, to hand back a hundred, and went through every
text a customer ever sent for the count. A conversation is made for every text an order sends and is never
taken away, so both grew with every order.

Three columns on `text_thread`, empty on a conversation with no such text in it:

- `last_at_ms`: when its newest text was sent or came (the text's `at_ms`);
- `last_seq`: which text that is (the text's `seq`). Of two texts of one millisecond the one the hub wrote
  down later is the newer, as the list always had it;
- `last_in_seq`: the last of the customer's own texts the hub wrote down (its `seq`). A conversation holds
  something unread when that is past the text it was read up to (`read_seq`), so the count of unread
  conversations is read off the conversations and asks no text.

The step fills them in for every conversation there is, from the texts themselves, and writes no row that
is right already: run again over its own work it changes nothing. From then on the store that writes a text
keeps them, in the transaction that writes the text (`pos.texts_pg.PgTextStore`).

Two indexes:

- `text_message_inbound`: the customer's texts of a conversation by the order they were written down in:
  the last of them (above), and how many came after the one a conversation was read up to;
- `text_thread_last`: the conversations by their newest text, so the list reads its hundred off the top.

A hub of the version before neither reads nor writes the columns: after `hubctl rollback` the texts it
writes leave them behind, and the hub that starts next puts every conversation right before it reads one
(`PgTextStore`). A database the step has not reached (a standby whose primary has not been updated yet) has
no such columns, and the store then reads the list and the count by the questions of before.

Every statement looks first (`IF NOT EXISTS`, and the one that fills in passes over what is right), as every
step does (docs/migrations.md).
"""

SQL = """
-- The newest text of each conversation, kept on the conversation (2026-12, docs/text-inbox.md).
ALTER TABLE text_thread ADD COLUMN IF NOT EXISTS last_at_ms BIGINT;
ALTER TABLE text_thread ADD COLUMN IF NOT EXISTS last_seq BIGINT;
ALTER TABLE text_thread ADD COLUMN IF NOT EXISTS last_in_seq BIGINT;
CREATE INDEX IF NOT EXISTS text_message_inbound ON text_message (phone, seq) WHERE inbound;
UPDATE text_thread t SET last_at_ms = l.at_ms, last_seq = l.seq, last_in_seq = i.seq
FROM text_thread k
LEFT JOIN LATERAL (
    SELECT m.at_ms, m.seq FROM text_message m WHERE m.phone = k.phone ORDER BY m.at_ms DESC, m.seq DESC LIMIT 1
) l ON TRUE
LEFT JOIN LATERAL (
    SELECT max(m.seq) AS seq FROM text_message m WHERE m.phone = k.phone AND m.inbound
) i ON TRUE
WHERE k.phone = t.phone
  AND (t.last_at_ms, t.last_seq, t.last_in_seq) IS DISTINCT FROM (l.at_ms, l.seq, i.seq);
CREATE INDEX IF NOT EXISTS text_thread_last ON text_thread (last_at_ms DESC, last_seq DESC);
"""
