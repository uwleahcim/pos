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
}
"""How many times longer a file takes than one of its size does: a fifth of all the hub's tests, in three of 350
files (December 2026: `pytest -n 4 --junitxml`)."""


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
