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
acts on as bare strings. Nothing said which words there are, and nothing would have said that one side had
spelled a word another way: the screen would have shown the wrong sentence, and no test would have failed.
So the words are listed, as the answers are ([What the hub answers, written down](answers.md)) and the
operations ([What an operation carries, written down](operations.md)).

## What there is

- **One list**, in `backend/src/pos/api/refusals.py`, in three parts for the three places a word is said:

  | The list | Where the word is | How many |
  | --- | --- | --- |
  | `REFUSALS` | under `detail.error`, in an answer of 400 or more from any route | 136 words, each with every status it comes with |
  | `REFUSED_OPERATIONS` | under `error` of an entry of `refused`, in what `POST /orders/{id}/ops` answers (202) when it takes a batch and not all of it | 13 words |
  | `AT_THE_DOOR` | under `error` at the top of the answer, between the hub and the door the website's orders come through (`pos.online.door`, `POST /online/push`) | 9 words, each with its status |

  Most words come with one status. Six come with two (`busy` is 409 where the hub is busy opening other
  files and 503 where too many screens are listening), and the list says both.
- **Nothing is checked while the hub runs.** A refusal is still a dict written where it is raised.
- **Every test holds it.** The tests' client reads each answer it is handed (`backend/tests/refusals.py`,
  on for every test from `tests/conftest.py`): a refusal that says a word says a listed one, with a status
  the list gives for it. The test that was refused fails at the line that asked, whatever it is about, and
  says which word. A run of the suite reads about 3,600 refusals.
- **The source is read too** (`backend/tests/contract/test_refusals.py`). A word written beside `"error":`
  anywhere under `pos/` is listed, so a refusal no test happens to meet is listed all the same. Where the
  source says the status beside the word, it is a status the list gives. And every listed word is written
  somewhere in the source, so the list names no word the hub cannot say.

About one word in three is not written beside `"error":` at all: it is handed there by what found the
fault (`{"error": err.code}`, for the time clock, the waitlist, bookings, notes, waste and the staff list).
Those are held by the tests that meet them, 53 words when this was written.

## Changing a refusal

A new refusal: write its word in the list, with its status. Until then the first test that meets it fails,
and so does the reading of the source if the word is written beside `"error":`.

A word that goes away: take it off the list, or `test_every_listed_word_is_written_somewhere` fails.

A word renamed, or one that starts to come with another status, is a change a screen may have to follow.
The app matches some words by name (see below), and a tablet may run an older app than the hub. Keep the
old word, or change both sides and say so.

## What this does not do yet

- **The app's side.** The app matches words as bare strings in about sixteen places (`clock_drift`,
  `read_only`, `unknown_order`, `unknown_staff`, `demo_pin` and others). The list is not yet written out
  for the app, and nothing holds the words the app matches to it. That is the next step.
- **Refusals that say no word.** Twelve places answer a line of text and no word: `"no such order"`,
  `"no such job"`, `"no such item"`, `"no such photo"`, and an operation sent to another order's address.
  A screen can only go by the status there. What FastAPI answers by itself says no word either: a call it
  could not read (422, a list of what was wrong) and a path nothing serves (404).
- **The codes inside a refused operation.** Each entry of `refused` says more under `problems`, by `code`
  (`bad_qty`, `needs_approval`, `unreadable`). Those codes are not listed.
- **The hub does not build its refusals from the list.** A word is still typed where it is raised, and the
  tests are what say it is a listed one.
