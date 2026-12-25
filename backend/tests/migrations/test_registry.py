"""The rules the migrations live by, held to here because nothing else would notice them broken until a hub did.

- A table, a column, an index or a type is made by a migration and nowhere else: no store, no script and
  no command of the hub's carries a `CREATE TABLE` or an `ALTER TABLE` of its own any more.
- Every migration file is in the list (`MIGRATIONS`), under its own number, once.
- A migration that may have been applied on a hub is never edited: what has to change is the next one.
- A test that drops a table drops `schema_migrations` with it. (The database then looks like one from
  before the migrations, and the store the test makes next brings the table back. With the step still
  written down, nothing would.)

docs/migrations.md says the same to whoever writes the next migration."""

from __future__ import annotations

import ast
import hashlib
import importlib
import inspect
import re
from pathlib import Path

from pos import migrations
from pos.migrations import MIGRATIONS

PACKAGE = Path(migrations.__file__).parent
SOURCE = PACKAGE.parent  # backend/src/pos
BACKEND = SOURCE.parent.parent
REPO = BACKEND.parent

MAKES = re.compile(
    r"""\b(
        CREATE \s+ (?: (?:GLOBAL\s+|LOCAL\s+)? (?:TEMP|TEMPORARY|UNLOGGED) \s+ )? TABLE
      | CREATE \s+ (?:UNIQUE\s+)? INDEX
      | CREATE \s+ (?:OR\s+REPLACE\s+)? (?:TYPE|SEQUENCE|VIEW|MATERIALIZED\s+VIEW|FUNCTION|TRIGGER|EXTENSION|SCHEMA)
      | ALTER \s+ (?:TABLE|TYPE|INDEX|SEQUENCE)
      | DROP \s+ (?:TABLE|INDEX|TYPE|SEQUENCE|COLUMN|VIEW)
      | ADD \s+ COLUMN
      | TRUNCATE
    )\b""",
    re.IGNORECASE | re.VERBOSE,
)
"""A statement that changes what the database is made of."""

RELEASED = {
    1: "f3433d524e11055e050d117bc8669ca56d1ceb51d74ff3320d69211f1ef42a12",
    2: "2f47eb85ba5e6f61e6b92be0b8c82019233c3f01b731a05183cc4884da557809",
    3: "a3bc442333dec14fa7de623dee7a153f262cc2fc9e1d032d34aaf96f97c4c1fd",
    4: "7109e958589f4a7d0ea1b640d0f454e293139d4317969e8516ac0b33f54f5ca4",
    5: "d63e60bdc1f41a7c4ad0bf563fadfcb856be1c0fdf19f655ce0e9de93a88046c",
    6: "aef20abceb9bdf6767e0b2e4da6df691764909cdb0b9c32997b18fbb9d3b53a7",
    7: "2cf0e90967e9b77aa7b3e2904f6bfecaafe2986766400ab058b2a2220e47c185",
    8: "c8827f35e806917122c3fb30b9f7461c999d61246670c9e74a005c21331aa33a",
    9: "0c38340c95e337bc2c9045559429e60aa0605ee7d6eddb14deeaeb80cfd53a77",
    10: "2bb120ed219ccc22fe27a2cb41d694e1ead6f3fb3459eef51f5367bc9cc93d7c",
    11: "b4d683a89d24864cbd973aa6ee224e9a463483f54d3cf5099a8f6e57f65c46f2",
    12: "ee35a56a879b20645807bdd3682904b560f4ecdf43382f88646252745474b9cf",
    13: "8d5ee3145aae7506341b3f23104813b371905dd49efd5649c00e9522aa9d5995",
    14: "a2d0ba2703a70b1c0aae90a48b669196b708d390552d87b3cc2f38a03f9926f3",
}
"""Each migration that is out, by the SHA-256 of what it does. A new migration is added here with its own; a
number that is here already keeps the one it has, for good."""


def said(path: Path) -> list[tuple[int, str]]:
    """Every piece of text the program at `path` carries, with its line; not what it says about itself (its
    docstrings) and not its comments, which make nothing. An f-string is one text, with `{}` where a value
    goes in."""
    tree = ast.parse(path.read_text(), filename=str(path))
    passed_over = set()
    found = []
    for node in ast.walk(tree):
        # a text standing by itself is a description: of the module, class or function it opens, or (the
        # house style) of the name above it
        if isinstance(node, ast.Expr) and isinstance(node.value, ast.Constant) and isinstance(node.value.value, str):
            passed_over.add(id(node.value))
        if isinstance(node, ast.JoinedStr):
            parts = [part.value if isinstance(part, ast.Constant) else "{}" for part in node.values]
            found.append((node.lineno, "".join(str(part) for part in parts)))
            passed_over.update(id(part) for part in node.values)
    found += [
        (node.lineno, node.value)
        for node in ast.walk(tree)
        if isinstance(node, ast.Constant) and isinstance(node.value, str) and id(node) not in passed_over
    ]
    return sorted(found)


def what_it_does(step: migrations.Migration) -> str:
    return step.change if isinstance(step.change, str) else inspect.getsource(step.change)


def sha(step: migrations.Migration) -> str:
    return hashlib.sha256(what_it_does(step).encode()).hexdigest()


def test_the_search_itself_finds_what_it_looks_for():
    for made in (
        "CREATE TABLE IF NOT EXISTS x (a int)",
        "create table x (a int)",
        "CREATE UNLOGGED TABLE x (a int)",
        "CREATE TEMP TABLE x AS SELECT 1",
        "ALTER TABLE x ADD COLUMN IF NOT EXISTS b int",
        "alter  table x\n  add column b int",
        "CREATE UNIQUE INDEX IF NOT EXISTS x_a ON x (a)",
        "CREATE INDEX x_a ON x (a)",
        "DO $$ BEGIN CREATE TYPE mood AS ENUM ('ok'); END $$",
        "DROP TABLE x",
        "ALTER TABLE x DROP COLUMN a",
        "TRUNCATE x",
    ):
        assert MAKES.search(made), made
    for left_alone in (
        "INSERT INTO x (a) VALUES (1) ON CONFLICT (a) DO UPDATE SET a = EXCLUDED.a",
        "SELECT created_at, altered FROM x",
        "DELETE FROM x WHERE a = 1",
        "UPDATE x SET dropped = TRUE",
        "the table was created before",
    ):
        assert not MAKES.search(left_alone), left_alone


def test_the_search_reads_a_program_s_statements_and_not_what_it_says_about_itself(tmp_path: Path):
    program = tmp_path / "store.py"
    program.write_text(
        '''"""A store. It used to say CREATE TABLE IF NOT EXISTS itself."""

SCHEMA = """
CREATE TABLE IF NOT EXISTS thing (a int);
"""
"""`thing` once had an ALTER TABLE of its own."""


class Store:
    """Makes no table: DROP TABLE is not for a store."""

    def start(self, conn, table):
        # CREATE INDEX in a comment
        conn.execute(f"ALTER TABLE {table} ADD COLUMN IF NOT EXISTS b int")
        conn.execute("SELECT 1 FROM " + table)
'''
    )
    assert [(line, MAKES.search(text).group(0)) for line, text in said(program) if MAKES.search(text)] == [
        (3, "CREATE TABLE"),
        (14, "ALTER TABLE"),
    ]
    assert (14, "ALTER TABLE {} ADD COLUMN IF NOT EXISTS b int") in said(program)


def test_no_program_of_the_hub_makes_a_table_of_its_own():
    """Every `.py` the hub is made of, outside the migrations: none carries a statement that makes, changes
    or drops a table, a column, an index or a type."""
    programs = sorted(path for path in SOURCE.rglob("*.py") if PACKAGE not in path.parents)
    assert len(programs) > 100  # it did look
    strays = [
        f"{path.relative_to(BACKEND)}:{line}: {MAKES.search(text).group(0)}"
        for path in programs
        for line, text in said(path)
        if MAKES.search(text)
    ]
    assert strays == [], "a table is made by a migration (docs/migrations.md), not here:\n" + "\n".join(strays)


def test_no_command_of_the_hub_makes_a_table_either():
    """`hubctl`, the installer and what the image is built from talk to the database too (a backup, a
    restore, a key forgotten): none of them makes or changes a table."""
    hub = REPO / "infra" / "hub"
    scripts = [hub / "hubctl", hub / "bootstrap.sh", hub / "docker-compose.yml", BACKEND / "Dockerfile"]
    scripts += sorted(path for path in hub.glob("*.sh") if path not in scripts)
    for path in scripts:
        assert path.is_file(), path
        strays = [
            f"{path.relative_to(REPO)}:{number}: {line.strip()[:100]}"
            for number, line in enumerate(path.read_text().splitlines(), start=1)
            if MAKES.search(line.split("#", 1)[0])
        ]
        assert strays == [], "\n".join(strays)


def test_every_migration_file_is_in_the_list_under_its_own_number():
    files = sorted(path.stem for path in PACKAGE.glob("m[0-9]*.py"))
    assert files, "no migration files found"
    assert len(files) == len(MIGRATIONS), (files, [step.label for step in MIGRATIONS])
    assert migrations.checked(MIGRATIONS) == MIGRATIONS
    for step, stem in zip(MIGRATIONS, files, strict=True):
        # m001_baseline.py is migration 1, "baseline"; m002_tips_by_shift.py would be 2, "tips by shift"
        number, _, words = stem.partition("_")
        assert number == f"m{step.version:03d}", (stem, step.label)
        assert words.replace("_", " ") == step.name, (stem, step.label)
        module = importlib.import_module(f"pos.migrations.{stem}")
        theirs = getattr(module, "SQL", None) or getattr(module, "change", None)
        assert theirs is not None and step.change is theirs, f"{stem} says what it does as SQL or as change(conn)"
    assert len({step.name for step in MIGRATIONS}) == len(MIGRATIONS)
    named = re.compile(r"m\d{3}_\w+\.py$|__\w+__\.py$")
    other = sorted(path.name for path in PACKAGE.glob("*.py") if not named.match(path.name))
    assert other == [], "a migration is a file named mNNN_what_it_does.py"


def test_a_migration_that_is_out_is_never_edited():
    """A hub that applied a migration does not apply it again: an edit reaches the hubs installed after it
    and none of the ones before, and the two kinds then differ for good. What has to change is written as
    the next migration. (A new migration is added to `RELEASED` with the line this test prints.)"""
    for step in MIGRATIONS:
        assert step.version in RELEASED, f"new migration: add to RELEASED  {step.version}: {sha(step)!r},"
        assert sha(step) == RELEASED[step.version], (
            f"migration {step.label} is not what it was when it went out. Hubs have applied it as it was: "
            "put it back, and write the change as the next migration (docs/migrations.md)"
        )
    assert sorted(RELEASED) == [step.version for step in MIGRATIONS], "a migration that is out is never taken out"


def test_a_test_that_drops_a_table_drops_the_record_of_the_migrations_with_it():
    """The suite's own habit, from before the migrations: a test makes room by dropping its store's tables
    and lets the store make them again. The store makes none now; the hold it takes brings what is missing,
    and only on a database that does not say it has it all. So `schema_migrations` goes in the same breath."""
    tests = BACKEND / "tests"
    forgetful = []
    for path in sorted(tests.rglob("*.py")):
        if tests / "migrations" in path.parents:
            continue  # these build their own databases, in every state there is
        texts = said(path)
        if any(re.search(r"\bDROP\s+COLUMN\b", text, re.IGNORECASE) for _, text in texts):
            if not any("schema_migrations" in text for _, text in texts):
                forgetful.append(f"{path.relative_to(BACKEND)}: drops a column and never drops schema_migrations")
        for line, text in texts:
            if re.search(r"\bDROP\s+TABLE\b", text, re.IGNORECASE) and "schema_migrations" not in text:
                forgetful.append(f"{path.relative_to(BACKEND)}:{line}: {text.strip()[:80]}")
    assert forgetful == [], (
        "add `, schema_migrations` to the tables dropped (docs/migrations.md, 'Tests'):\n" + "\n".join(forgetful)
    )
