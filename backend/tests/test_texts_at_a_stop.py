"""What becomes of the texts that wait in the line when the hub stops (`pos.twilio`, `pos.texts`;
docs/text-inbox.md, "When something does not go").

A text is written down as waiting the moment it is put in the line, and what is owed for its order is
struck out then. The line is in the hub's memory: a hub that stopped dropped what waited in it, and nothing
ever changed the note. The conversation said "Sending" for ever, and nobody knew to send it again.

- A hub that stops tells every text it drops that it did not go, and why.
- A hub that starts finds the texts a hub before it left waiting (it died, or lost its power) and, once
  Twilio has answered what it has, marks the ones Twilio never took as not sent.
- Neither sends one: a text that reaches a guest hours late is worse than one a person sends again.

Twilio is stood in for by a transport (tests/test_text_inbox.py); nothing here reaches the internet, and the
numbers are made up."""

from __future__ import annotations

from pos.messaging import Message
from pos.texts import FAILED, RECEIVED, RESTARTED, WAITING, ReadOnlyError, Text, TextStore
from pos.texts_pg import PgTextStore
from pos.twilio import EXCHANGED

from . import both
from .test_text_inbox import FROM, LEE, NOW_MS, PAT, Bench, FakeTwilio, row

TABLES = ("text_message", "text_thread", "text_picture")
kept_in = both.versions(*TABLES)

READY = "China Sky: order #12 is ready for pickup."


def restarted(before: Bench, twilio: FakeTwilio | None = None) -> Bench:
    """The hub that starts after `before` stopped, on what that one kept: a new line with nothing in it, new
    conversations' rules over the same texts, and the clock where it was."""
    # in memory the same store; in PostgreSQL another hold on the same tables, as a new program takes one
    kept = None if isinstance(before.texts.store, PgTextStore) else before.texts.store
    after = Bench(twilio if twilio is not None else FakeTwilio(), store=kept)
    after.now = before.now
    return after


def texts_of(bench: Bench, phone: str = PAT) -> list[tuple[str, str, str]]:
    """Each text of a conversation: its words, where it stands, and why it did not go."""
    return [(text["body"], text["state"], text["said"]) for text in bench.thread(phone)["texts"]]


# --- a hub that stops ----------------------------------------------------------------------------------------


def test_the_texts_still_in_the_line_when_the_hub_stops_are_told_that_they_did_not_go():
    bench = Bench()
    typed = bench.say("Your table is ready")
    bench.messenger.send(Message("781 555 0177", READY, "en", "o12", "ready", name="Lee"))
    assert bench.messenger.waiting == 2 and typed["state"] == WAITING
    told = bench.told

    bench.messenger.close()

    assert texts_of(bench) == [(typed["body"], FAILED, RESTARTED)]
    assert texts_of(bench, LEE) == [(READY, FAILED, RESTARTED)]
    assert bench.twilio.posts == [], "nothing was sent on the way out"
    assert bench.told > told, "the screens are told"
    assert bench.messenger.waiting == 0
    about = bench.messenger.about()
    assert about["day"]["failed"] == 2 and about["last_failed"]["said"] == RESTARTED
    # and the list of conversations says it of each, as the app reads it ("Not sent: ...")
    assert {thread["last"]["state"] for thread in bench.texts.threads()["threads"]} == {FAILED}


def test_a_text_that_waits_for_its_second_try_when_the_hub_stops_is_told_too():
    bench = Bench()
    bench.twilio.down = True
    typed = bench.say("Your table is ready")
    assert bench.turn() == 1 and bench.messenger.waiting == 1  # tried once, and in the line for another
    bench.messenger.close()
    assert texts_of(bench) == [(typed["body"], FAILED, RESTARTED)]


def test_a_text_twilio_took_stays_sent_when_the_hub_stops():
    """What waits in the line for such a text is only the question of what became of it."""
    bench = Bench()
    typed = bench.say("Your table is ready")
    assert bench.turn() == 1 and bench.messenger.waiting == 1
    bench.messenger.close()
    assert texts_of(bench) == [(typed["body"], "sent", "")]


def test_a_text_handed_to_a_line_that_is_closed_is_told_at_once_and_with_the_reason_it_was_closed_for():
    """A manager types another Twilio account while a text is being written down: the line it is handed to
    was closed a moment before. It used to be dropped without a word, and said "Sending" for ever."""
    bench = Bench()
    waits = bench.say("Your table is ready")
    bench.messenger.close(said=EXCHANGED)
    assert texts_of(bench) == [(waits["body"], FAILED, EXCHANGED)]
    late = bench.say("Are you still coming?")
    assert texts_of(bench)[-1] == (late["body"], FAILED, EXCHANGED)
    bench.messenger.send(Message("781 555 0177", READY, "en", "o12", "ready"))
    assert texts_of(bench, LEE) == [(READY, FAILED, EXCHANGED)]
    assert bench.twilio.posts == [] and bench.messenger.waiting == 0


def test_stopping_twice_tells_nothing_twice():
    bench = Bench()
    bench.say("Your table is ready")
    bench.messenger.close()
    told = bench.told
    bench.messenger.close()
    assert bench.told == told


# --- the hub that starts next --------------------------------------------------------------------------------


def test_a_text_a_hub_left_waiting_is_marked_not_sent_once_twilio_was_asked():
    """The hub died with a text in its line (no stop, no word). The one that starts asks Twilio what it has;
    what Twilio never took did not go."""
    before = Bench()
    typed = before.say("Your table is ready")
    before.messenger.send(Message("781 555 0177", READY, "en", "o12", "ready", name="Lee"))
    after = restarted(before)
    assert texts_of(after) == [(typed["body"], WAITING, "")], "nothing is said before Twilio was asked"

    assert after.ask(5) == 2 and after.told == 1

    assert texts_of(after) == [(typed["body"], FAILED, RESTARTED)]
    assert texts_of(after, LEE) == [(READY, FAILED, RESTARTED)]
    assert after.twilio.posts == [], "and the hub does not send it now: a person does, if it still matters"
    assert after.turn(120) == 0 and after.twilio.posts == []
    # asked again, nothing more happens
    assert after.ask(5) == 0 and after.told == 1


def test_a_text_twilio_did_take_before_the_hub_died_is_found_there_and_not_marked():
    """The hub died between Twilio's taking the text and its own note of that. Twilio lists the text: it is
    that one, where it stands now, and it is in the conversation once."""
    before = Bench()
    typed = before.say("Your table is ready")
    went = row(7, typed["body"], inbound=False, status="delivered", ago=0)
    after = restarted(before, FakeTwilio(went))
    assert after.ask(5) == 1
    assert texts_of(after) == [(typed["body"], "delivered", "")]


def test_while_twilio_does_not_answer_nothing_is_marked():
    before = Bench()
    typed = before.say("Your table is ready")
    after = restarted(before)
    after.twilio.down = True
    assert after.ask(5) == 0 and texts_of(after) == [(typed["body"], WAITING, "")]
    after.twilio.down = False
    assert after.ask(5) == 1 and texts_of(after) == [(typed["body"], FAILED, RESTARTED)]


def test_a_text_of_this_start_that_waits_in_the_line_is_never_marked():
    """Only what a hub before this one left: a text this hub put in its own line a moment ago goes."""
    before = Bench()
    old = before.say("Your table is ready")
    after = restarted(before)
    after.messenger.send(Message("781 555 0177", READY, "en", "o12", "ready"))
    fresh = after.say("Are you still coming?")
    assert after.ask(0) == 1
    assert texts_of(after) == [(old["body"], FAILED, RESTARTED), (fresh["body"], WAITING, "")]
    assert texts_of(after, LEE) == [(READY, WAITING, "")]
    assert after.turn() == 2
    assert [state for _, state, _ in texts_of(after)] == [FAILED, "sent"]
    assert [state for _, state, _ in texts_of(after, LEE)] == ["sent"]


def test_a_typed_text_of_this_start_is_never_marked_either():
    before = Bench()
    old = before.say("Your table is ready")
    after = restarted(before)
    fresh = after.say("Are you still coming?")
    assert after.ask(0) == 1
    assert texts_of(after) == [(old["body"], FAILED, RESTARTED), (fresh["body"], WAITING, "")]


def test_only_texts_of_the_restaurant_s_that_wait_are_marked_and_only_the_ones_before():
    store = both.store(TextStore, PgTextStore)
    made = [
        store.add(Text("in", PAT, True, "Can I order?", NOW_MS, RECEIVED)),
        store.add(Text("sent", PAT, False, "Yes", NOW_MS, "sent")),
        store.add(Text("old", PAT, False, "One moment", NOW_MS, WAITING)),
        store.add(
            Text("failed", PAT, False, "Hello", NOW_MS, FAILED, code=30003, said="the phone could not be reached")
        ),
        store.add(Text("mine", PAT, False, "Ready", NOW_MS, WAITING)),
        store.add(Text("later", LEE, False, "Ready", NOW_MS, WAITING)),
    ]
    mine = made[4]
    assert mine is not None
    assert store.fail_waiting(mine.seq, RESTARTED) == 1
    states = {text.text_id: (text.state, text.code, text.said) for text in store.texts(PAT) + store.texts(LEE)}
    assert states == {
        "in": (RECEIVED, None, ""),
        "sent": ("sent", None, ""),
        "old": (FAILED, None, RESTARTED),
        "failed": (FAILED, 30003, "the phone could not be reached"),
        "mine": (WAITING, None, ""),
        "later": (WAITING, None, ""),
    }
    assert store.fail_waiting(None, RESTARTED) == 2  # with no text of one's own: every one that waits
    assert store.fail_waiting(None, RESTARTED) == 0


@both.only("memory")
def test_a_hub_that_cannot_write_marks_nothing_and_looks_again_when_it_can(kept_in: str):
    """A standby: its database takes no writes. The look back is not spent on it: the first asking after it
    is promoted makes it."""

    class Standby(TextStore):
        refuses = True

        def fail_waiting(self, before_seq: int | None, said: str) -> int:
            if self.refuses:
                raise ReadOnlyError("this database is a standby")
            return super().fail_waiting(before_seq, said)

    store = Standby()
    store.add(Text("old", PAT, False, "One moment", NOW_MS, WAITING))
    bench = Bench(store=store)
    assert bench.ask() == 0 and store.get("old").state == WAITING  # type: ignore[union-attr]
    store.refuses = False
    assert bench.ask(5) == 1 and store.get("old").state == FAILED  # type: ignore[union-attr]


@both.only("memory")
def test_the_look_back_is_made_once_in_a_hub_s_life_and_not_after_an_asking_that_was_cut_short(kept_in: str):
    """Once it is done the texts are not gone through again at every asking, every few seconds. And an
    asking that stopped half way, because the hub could not write a text down, has not heard all Twilio
    has: nothing is marked on it."""

    class Counted(TextStore):
        looks = 0
        refuses = True

        def fail_waiting(self, before_seq: int | None, said: str) -> int:
            self.looks += 1
            return super().fail_waiting(before_seq, said)

        def by_sid(self, sid: str) -> Text | None:
            if self.refuses:
                raise ReadOnlyError("this database is a standby")
            return super().by_sid(sid)

    store = Counted()
    store.add(Text("old", PAT, False, "One moment", NOW_MS, WAITING))
    bench = Bench(FakeTwilio(row(1)), store=store)
    assert bench.ask() == 0 and store.looks == 0 and store.get("old").state == WAITING  # type: ignore[union-attr]
    store.refuses = False
    assert bench.ask(5) == 2 and store.looks == 1  # the customer's text, and the one marked
    assert bench.ask(5) == 0 and bench.ask(5) == 0 and store.looks == 1


def test_the_words_read_as_a_reason_under_not_sent():
    """The app shows them after "Not sent: " under the text, and after "Ready text failed 6:05 PM: " on an
    order's line (apps/pos_app/lib/texts.dart): no capital, no full stop, short, like the other reasons."""
    for said in (RESTARTED, EXCHANGED):
        assert said[0].islower() and not said.endswith(".") and len(said) <= 48, said
    assert RESTARTED != EXCHANGED and FROM.startswith("+1781555")  # a made-up number: nobody is texted here
