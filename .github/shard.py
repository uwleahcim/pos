"""Which files of tests one machine runs, of the few they are dealt out over (.github/workflows/ci.yml).

    python3 .github/shard.py 2 4 tests 'test_*.py'      the second machine of four

The largest file goes to the machine that has the least so far, then the next: a file's size says well enough
how long it takes. Not of every one, so the few it is far off for are written down here.
"""

from __future__ import annotations

import pathlib
import sys

SLOWER = {
    "tests/contract/test_old_logs.py": 10,
    "tests/orders/test_a_year_of_history.py": 9,
    "tests/hub/test_copies.py": 5,
    "test/every_box_test.dart": 96,
    "test/every_look_test.dart": 25,
    "test/boxes_open_test.dart": 22,
    "test/opens_test.dart": 12,
    "test/one_answer_lost_test.dart": 8,
    "test/words_whole_test.dart": 7,
    "test/location_search_test.dart": 6,
    "test/location_opens_test.dart": 4,
    "test/print_layouts_test.dart": 4,
}
"""How many times longer a file takes than one of its size does. Three of the hub's 350 files have a fifth of all its
tests' time, and nine of the app's 380 a seventh of the app's: most of those draw every screen of a list that stands
in another file (December 2026: `pytest -n 4 --junitxml`, `flutter test --file-reporter json:FILE`)."""


def main(mine: int, machines: int, folder: str, tests: str) -> None:
    weights = {str(path): path.stat().st_size for path in pathlib.Path(folder).rglob(tests)}
    weights = {file: size * SLOWER.get(file, 1) for file, size in weights.items()}
    dealt: list[list[str]] = [[] for _ in range(machines)]
    loads = [0] * machines
    for file in sorted(weights, key=lambda file: (-weights[file], file)):
        least = min(range(machines), key=loads.__getitem__)
        dealt[least].append(file)
        loads[least] += weights[file]
    if not 1 <= mine <= machines or not dealt[mine - 1]:
        sys.exit(f"machine {mine} of {machines} has none of the {len(weights)} files {tests} in {folder}")
    print("\n".join(sorted(dealt[mine - 1])))


if __name__ == "__main__":
    main(int(sys.argv[1]), int(sys.argv[2]), sys.argv[3], sys.argv[4])
