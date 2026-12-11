# The words the hub refuses with, in one list

A call the hub turns away is answered with a status of 400 or more and, under `detail`, an object whose
`error` is one word:

```json
{"detail": {"error": "unknown_order", "message": "No check has that id."}}
```

A screen tells one refusal from another by that word. The status is not enough: a 404 is "this hub does
not know that check", "this hub does not know who is signed in" and "this hub is older than the feature"
by turns, and the app says something different for each.

Each word was written where its refusal is raised, 284 places in 50 files, and the app matched the ones it
acts on as bare text. Nothing said which words there are, and nothing would have said that one side had
spelled a word another way: the screen would have shown the wrong sentence, and no test would have failed.
So the words are listed, as the answers are ([What the hub answers, written down](answers.md)) and the
operations ([What an operation carries, written down](operations.md)).

## What there is

- **One list**, in `backend/src/pos/api/refusals.py`, in three parts for the three places a word is said:

  | The list | Where the word is | How many |
  | --- | --- | --- |
  | `REFUSALS` | under `detail.error`, in an answer of 400 or more from any route | 145 words, each with every status it comes with |
  | `REFUSED_OPERATIONS` | under `error` of an entry of `refused`, in what `POST /orders/{id}/ops` answers (202) when it takes a batch and not all of it | 14 words |
  | `AT_THE_DOOR` | under `error` at the top of the answer, between the hub and the door the website's orders come through (`pos.online.door`, `POST /online/push`) | 9 words, each with its status |

  Most words come with one status. Six come with more (`busy` is 409 where the hub is busy opening other
  files and 503 where too many screens are listening), and the list says each.
- **Nothing is checked while the hub runs.** A refusal is still a dict written where it is raised.
- **Every test holds it.** The tests' client reads each answer it is handed (`backend/tests/refusals.py`,
  on for every test from `tests/conftest.py`): a refusal that says a word says a listed one, with a status
  the list gives for it. The test that was refused fails at the line that asked, whatever it is about, and
  says which word. A run of the suite reads about 3,600 refusals.
- **The source is read too** (`backend/tests/contract/test_refusals.py`). A word written beside `"error":`
  anywhere under `pos/` is listed, so a refusal no test happens to meet is listed all the same. Where the
  source says the status beside the word, it is a status the list gives. And every listed word is written
  somewhere in the source, so the list names no word the hub cannot say.
- **The app has the list** (`apps/pos_app/test/refusals.json`). The hub's tests write it out and fail when
  it is not what the list says. What the app holds to it is below.

About one word in three is not written beside `"error":` at all, 60 of them when this was written. The
time clock, the waitlist, bookings, notes, waste, texts and the staff list each raise a refusal of their
own with its word (`Refused("last_manager", ...)`), and their routes hand the word on as it came
(`{"error": err.code}`). The source is read for those as well: every word such a refusal is raised with is
listed. A test that meets one holds its status too.

Seven of them are met by no test of a route: `bad_id`, `bad_text`, `changed`, `day_over`, `full`,
`last_manager` and `needs_out`. The list as it was first written missed all seven, because it was made
from what the tests met and what stands beside `"error":`. The app's tests found it: the app's pretend hub
refuses with `last_manager`, as the hub does. Their statuses are as the routes' code reads, and no test
has seen them.

## The app's side

Most refusals the app shows in the hub's own words. For 28 words it does something of its own: other words
on the screen, another call, or nothing at all (`clock_drift` stamps the operations again, `read_only`
moves to the other hub, `unknown_staff` at a 404 means the hub is not an older one, and `table_taken`, the
one word of a refused operation among them, opens the check the table has:
[one-tap-one-check.md](one-tap-one-check.md)).

- **The words the app tells apart have names**, in `apps/pos_app/lib/api/refusals.dart`
  (`Refusal.unknownStaff`). A screen reads the word as `err.word` (`ApiException.word`) and matches it by
  name. The bare text is gone from the fifteen files that matched it.
- **The names are held to the list** (`apps/pos_app/test/refusals_test.dart`). Every name is a word the
  hub lists, of a refused call or of a refused operation, and each is matched somewhere. Where a line says a status beside a name
  (`err.status == 404 && err.word == Refusal.noGuest`), it is a status the hub gives the word with. And
  the app's source is read for a word matched as bare text: a comparison of `err.word`, `err.message` or
  `['error']` with text, and text in a pattern of a `switch` on one of them.
- **The pretend hub refuses as a hub does.** The screen tests talk to a pretend hub
  (`apps/pos_app/test/hub.dart`, 178 of the 254 test files). Every answer it gives is read
  (`apps/pos_app/test/refusals.dart`): a refusal that says a word says a listed one with its status, and
  a refused operation says a listed one too. The test that was answered fails when it ends. A test about a
  word no hub of ours says calls `anyRefusal()` first.
- **A refusal written out in a test** (`'detail': {'error': '...'}`, 133 places) carries a listed word,
  whichever test file it is in.

The first run of the app's tests with the reading on found six pretend refusals that no hub gives:
`sign_in` with 500 and with 409, a made-up `broken` with 500, an operation refused with `invalid_op`, and,
by reading the tests' source, `forbidden` and `refused` in answers no test asks for. Each now says what
the hub says there: the hub's word where it has one, and a line of text where it has none.

## Changing a refusal

A new refusal: write its word in the list, with its status. Until then the first test that meets it fails,
and so does the reading of the source.

A word that goes away: take it off the list, or `test_every_listed_word_is_written_somewhere` fails.

A word renamed, or one that starts to come with another status, is a change a screen may have to follow.
Change the list, then write the app's copy again:

```sh
cd backend && POS_ROUTES_WRITE=1 pytest tests/contract/test_refusals.py
```

The app's tests then say what follows: the name in `lib/api/refusals.dart` that stands for a word the hub no
longer says, the line that matches it with the old status, and each pretend refusal that still says it.
A tablet may run an older app than the hub, and the other way round. Keep the old word beside the new one
for as long as both are in use, or change both sides and say so.

## What this does not do yet

- **Refusals that say no word.** Twelve places answer a line of text and no word: `"no such order"`,
  `"no such job"`, `"no such item"`, `"no such photo"`, and an operation sent to another order's address.
  A screen can only go by the status there. What FastAPI answers by itself says no word either: a call it
  could not read (422, a list of what was wrong) and a path nothing serves (404).
- **The codes inside a refused operation.** Each entry of `refused` says more under `problems`, by `code`
  (`bad_qty`, `needs_approval`, `unreadable`). Those codes are not listed.
- **The hub does not build its refusals from the list.** A word is still typed where it is raised, and the
  tests are what say it is a listed one.
- **The reading of the app's source goes by shape.** It finds a comparison and a `switch`. A word matched
  another way (looked up in a map, handed to a function as text) is not found. A status written on another
  line than the name is not read either: the transport looks for 503 on one line and `read_only` on
  another.
- **A test that builds an answer by hand.** The pretend hub's answers are read with their statuses. In the
  76 test files that do not use it, a refusal written out is read for its word and not for its status.
