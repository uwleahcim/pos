"""Every refusal the hub gives in a test carries a word it lists (`pos/api/refusals.py`).

Nothing reads the list while the hub runs: a refusal is a dict written where it is raised. So this is where
the list is kept true. `watch()` (called once, from `conftest.py`) has the tests' client look at each answer
it is handed:

- an answer of 400 or more that says a word under `detail.error` says one of `REFUSALS`, with a status
  the list gives for it;
- one that says a word under `error` at its top, and has no `detail`, says one of `AT_THE_DOOR`, with a
  status listed for it;
- and each entry of `refused`, in an answer that went well, says one of `REFUSED_OPERATIONS`.

The test that got the answer fails, at the line that asked, whatever the test is about. An answer that says
no word is not read: what FastAPI answers by itself (a call it could not read, a path nothing serves), a
line of text ("no such order"), a page that is not JSON. docs/refusals.md lists those.
"""

from __future__ import annotations

from typing import Any

from starlette.testclient import TestClient

from pos.api.refusals import AT_THE_DOOR, REFUSALS, REFUSED_OPERATIONS

READ: dict[str, int] = {}
"""How many times each word was read in this process."""

WHAT_TO_DO = (
    "\nIf the refusal is right, list its word in pos/api/refusals.py (docs/refusals.md): a word the hub starts "
    "to say, or stops saying, is one the app may have to follow."
)


def wrong(status: int, body: Any) -> list[str]:
    """What an answer with `status` and the JSON `body` says that the lists do not; none when all is listed."""
    if not isinstance(body, dict):
        return []
    if status < 400:
        said = body.get("refused")
        entries = [entry for entry in said if isinstance(entry, dict)] if isinstance(said, list) else []
        words = [entry["error"] for entry in entries if isinstance(entry.get("error"), str)]
        for word in words:
            if word in REFUSED_OPERATIONS:
                READ[word] = READ.get(word, 0) + 1
        return [
            f"an operation was refused with {word!r}, which REFUSED_OPERATIONS does not list"
            for word in words
            if word not in REFUSED_OPERATIONS
        ]
    detail = body.get("detail")
    if isinstance(detail, dict) and isinstance(detail.get("error"), str):
        word, listed, name = detail["error"], REFUSALS, "REFUSALS"
    elif "detail" not in body and isinstance(body.get("error"), str):
        word, listed, name = body["error"], AT_THE_DOOR, "AT_THE_DOOR"
    else:
        return []
    if word not in listed:
        return [f"{status} {word!r}: {name} does not list the word"]
    if status not in listed[word]:
        return [f"{status} {word!r}: {name} lists the word with {', '.join(map(str, listed[word]))} and not {status}"]
    READ[word] = READ.get(word, 0) + 1
    return []


def judged(method: str, response: Any) -> str | None:
    """What is wrong with `response` as a refusal, in words; None when nothing is, and when it is none."""
    if not response.headers.get("content-type", "").startswith("application/json"):
        return None
    problems = wrong(response.status_code, response.json())
    if not problems:
        return None
    path = response.request.url.path
    return (
        f"{method.upper()} {path} refused with a word the hub does not list:\n  " + "\n  ".join(problems) + WHAT_TO_DO
    )


def watch() -> None:
    """Has every `TestClient` read the refusals it is handed against the lists. Once for a process."""
    if getattr(TestClient.request, "_reads_refusals", False):
        return
    plain = TestClient.request

    def request(self: TestClient, method: str, url: Any, *args: Any, **kwargs: Any) -> Any:
        response = plain(self, method, url, *args, **kwargs)
        problem = judged(method, response)
        if problem is not None:
            raise AssertionError(problem)
        return response

    request._reads_refusals = True  # type: ignore[attr-defined]
    # the answers' own reading stays on beneath this one, and is not put on twice (tests/answers.py)
    request._reads_answers = getattr(plain, "_reads_answers", False)  # type: ignore[attr-defined]
    TestClient.request = request  # type: ignore[method-assign]
