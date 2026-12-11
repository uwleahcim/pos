"""What the hub says of a print: the printers as they stand and the stations they serve, the jobs a relay
carries, the papers an order or a day puts out, and the print log with each paper as it came out
(`pos.api.printing`, `pos.api.bills`, `pos.api.prep`, `pos.api.day`, `pos.api.prints`,
`pos.api.print_layouts`; docs/printing.md).

The printing's settings are `pos.api.answers.printing`, and the layouts of the papers
`pos.api.answers.layouts`."""

from __future__ import annotations

from typing import Annotated, Literal, NotRequired, TypedDict

from pydantic import Field

from .printing import PrinterNamed


class PrinterStanding(TypedDict):
    """A printer as it stands: `name` and `station` are the station it prints for (the first of `stations`),
    `dialect` the language its tickets are in, found out where the setting says `auto`."""

    id: str
    name: str
    station: str
    stations: list[str]
    address: str  # where a relay prints to
    dialect: str  # escpos | star
    fallbacks: list[str]  # ids of the printers that print for it when it does not answer


class PrintersStanding(TypedDict):
    """`GET /print/printers`. `direct`: the hub prints its own jobs, and a relay claims only what is left."""

    printers: list[PrinterStanding]
    direct: bool


class StationPrinting(TypedDict):
    """A station the menu knows, or one only a printer or a dish names (`known` false, `name` its code)."""

    code: str
    name: str
    known: bool
    dishes: int  # how many dishes print there, by their own station or their category's
    choices: int  # how many choices send a dish there as well
    printer: str | None  # the id of the printer that serves it
    takeout: bool  # to-go orders print there


class StationsPrinting(TypedDict):
    """`GET /print/stations`. `missing`: the stations with something to print and no printer."""

    stations: list[StationPrinting]
    takeout_station: str | None
    missing: list[str]


class PrinterIdentity(TypedDict):
    """`POST /print/identify`, and each printer `POST /print/discover` found
    (`pos.printing.discover.Identity`)."""

    address: str
    reachable: bool
    dialect: str | None  # escpos | star; null when it could not be told
    model: str | None
    maker: str | None
    kind: str | None  # receipt | other (it has a name and is no receipt printer); null: unknown
    guessed: bool  # the language comes from its name, not from an answer on its port
    heard: list[str]  # what was asked and what came back


class PrintersFound(TypedDict):
    """`POST /print/discover`: the subnets that were searched and what answered on a printer's port."""

    subnets: list[str]
    found: list[PrinterIdentity]


class PrintJobNow(TypedDict):
    """A print job as the hub says it (`pos.api.printing.job_out`): `POST /print/jobs/{job_id}/done` and
    `/failed` answer the job as it stands after."""

    job_id: str
    printer: str  # the address it goes to
    status: str  # queued | leased | done | failed
    attempts: int
    bytes: int  # how big its paper is, or was once it printed
    leased_to: str | None  # the relay that carries it
    done_by: str | None
    last_error: str | None
    due_in: int  # seconds until a future order's ticket may print; 0 for the rest
    fallbacks: list[str]  # the addresses it moves to when its own does not answer
    moved: int  # how many times it moved to one


class JobHeld(TypedDict):
    """An order sent ahead of its time whose tickets are not made yet."""

    order_id: str
    starts_ms: int  # when they print
    lines: int  # how many dishes wait


class PrintJobs(TypedDict):
    """`GET /print/jobs`: the newest 200 jobs, and the orders whose tickets wait for their time."""

    jobs: list[PrintJobNow]
    held: list[JobHeld]


class JobToCarry(PrintJobNow):
    """A job as a relay is handed it: with its bytes."""

    data_b64: str


class JobClaimed(TypedDict):
    """`POST /print/jobs/claim`: one job for a printer the relay can reach, or null when none waits."""

    job: JobToCarry | None


class DemoPrinted(PrintJobNow):
    """`POST /print/test`: the first job of the demo ticket, and how many tickets were made (a printer that
    prints one for each station prints the demo once for each)."""

    tickets: int


class SamplePrinted(PrintJobNow):
    """`POST /print/bill-sample` and `POST /print/layouts/sample`: the job, and the printer that took it."""

    printed_at: PrinterNamed


class BillPrinted(SamplePrinted):
    """`POST /orders/{order_id}/bill`: the first bill's job, with every one under `jobs` (a table that pays
    on several checks gets a bill for each, `bills` of them)."""

    jobs: list[PrintJobNow]
    bills: int


class DayPaperPrinted(TypedDict):
    """`POST /orders/ahead/prep/print` and `POST /reports/day/print`: a paper of one day of service."""

    job_id: str
    day: str  # YYYY-MM-DD
    printed_at: PrinterNamed


class PackSheetPrinted(TypedDict):
    """`POST /orders/{order_id}/pack-sheet`."""

    job_id: str
    printed_at: PrinterNamed


class BagLabelsPrinted(TypedDict):
    """`POST /orders/{order_id}/bag-labels`: one job with a label for each of the `bags`."""

    job_id: str
    bags: int
    printed_at: PrinterNamed


# A paper, step by step (`pos.printing.script`) --------------------------------------------------------------


class PaperWidth(TypedDict):
    """How many letters a line of this paper holds, said only where that is not 48."""

    k: Literal["paper"]
    cols: int


class PaperLine(TypedDict):
    k: Literal["line"]
    text: str
    bold: NotRequired[bool]  # each of the four is there only when true
    big: NotRequired[bool]
    center: NotRequired[bool]
    invert: NotRequired[bool]
    size: NotRequired[str]  # a size other than normal and large, by its word
    align: NotRequired[str]  # right, where it is
    re: NotRequired[bool]  # a reprint put this line on the paper, or the printer that printed for another


class PaperCols(TypedDict):
    """Words at the left edge and words at the right."""

    k: Literal["cols"]
    left: str
    right: str
    bold: NotRequired[bool]
    big: NotRequired[bool]
    invert: NotRequired[bool]
    size: NotRequired[str]
    hang: NotRequired[str]  # what a second line of the left words starts with, where that is not two spaces


class PaperRule(TypedDict):
    k: Literal["rule"]
    style: NotRequired[str]  # where it is not dashed


class PaperFeed(TypedDict):
    k: Literal["feed"]
    n: int


class PaperCut(TypedDict):
    k: Literal["cut"]


class PaperBeep(TypedDict):
    k: Literal["beep"]
    n: int


class PaperDrawer(TypedDict):
    k: Literal["drawer"]
    pin: int


class PaperBarcode(TypedDict):
    k: Literal["barcode"]
    sym: str  # qr | ...
    data: str
    size: str
    align: str
    w: int
    h: int
    bits: str  # the dots, in base64


class PaperBitmap(TypedDict):
    k: Literal["bitmap"]
    w: int
    h: int
    bits: str
    size: str
    align: str


_Plain = PaperLine | PaperCols | PaperRule | PaperFeed | PaperBarcode | PaperBitmap
"""A step that holds no other."""


class _Box(TypedDict):
    k: Literal["box"]
    style: NotRequired[str]  # where it is not solid
    margin: NotRequired[int]
    padding: NotRequired[int]
    invert: NotRequired[bool]


class _Grid(TypedDict):
    k: Literal["grid"]
    border: NotRequired[str]
    valign: NotRequired[str]
    gap: NotRequired[int]
    padding: NotRequired[int]


class _Cell(TypedDict):
    flex: int
    invert: NotRequired[bool]


class PaperBoxInCell(_Box):
    """A box in a column of a grid: it holds no grid and no box."""

    steps: list[Annotated[_Plain, Field(discriminator="k")]]


class PaperCell(_Cell):
    steps: list[Annotated[_Plain | PaperBoxInCell, Field(discriminator="k")]]


class PaperGrid(_Grid):
    """Columns side by side, each with its own steps."""

    cells: list[PaperCell]


class PaperCellInBox(_Cell):
    steps: list[Annotated[_Plain, Field(discriminator="k")]]


class PaperGridInBox(_Grid):
    """Columns in a box: they hold no box."""

    cells: list[PaperCellInBox]


class PaperBox(_Box):
    steps: list[Annotated[_Plain | PaperGridInBox, Field(discriminator="k")]]


PaperStep = Annotated[
    PaperWidth
    | PaperLine
    | PaperCols
    | PaperRule
    | PaperFeed
    | PaperCut
    | PaperBeep
    | PaperDrawer
    | PaperBarcode
    | PaperBitmap
    | PaperGrid
    | PaperBox,
    Field(discriminator="k"),
]
"""One step of a paper, told apart by `k`. A paper is a list of pages and a page a list of these."""


class LayoutPreviewed(TypedDict):
    """`POST /print/layouts/preview`: a paper under the draft profile, for a screen to draw, and how many
    letters a line of it holds."""

    pages: list[list[PaperStep]]
    columns: int


# The print log (`pos.printing.log`) ---------------------------------------------------------------------------


class PrintEvent(TypedDict):
    """Something that happened to a print: when, what (printed, failed, reprinted, ...) and in what words;
    the same thing several times over is said once, with how many `times`."""

    ms: int
    what: str
    text: str
    times: int


class PrintLogged(TypedDict):
    """A print as the log keeps it (`pos.printing.log.Print`), and where it stands now (`status`)."""

    job_id: str
    at_ms: int  # when the hub queued it
    printer: str  # the printer it was made for, as it stood then: its id,
    name: str  # what heads its tickets,
    address: str  # and where it is
    sort: str  # ticket | bill | day | prices | pack | prep | labels
    kind: str  # of a ticket: new | modify | void | allergy | moved | bag | notice; "" for the rest
    title: str  # what it is for: "Table 12", "#45 WU"
    head: str  # the stations a ticket is headed with
    order_id: str
    printed_ms: int | None
    printed_by: str  # hub, or the screen that carried it to the printer
    printed_on: str  # the printer it came out of, when that was not its own
    printed_name: str
    tries: int  # the tries that failed
    error: str  # the last thing that went wrong
    error_ms: int | None
    reprint_of: str  # the first print this one repeats; "" for one that is no reprint
    first_ms: int | None  # when that one came out
    by: str  # who asked for the reprint
    reprints: int  # how many times this one was printed again
    events: list[PrintEvent]
    places: list[str]  # where an order's ticket is made: kitchen, bar, or both
    status: str


class PrintListed(PrintLogged):
    found: NotRequired[str]  # the line of its paper a search found its words on


class PrinterOfLog(TypedDict):
    id: str
    name: str
    address: str


class PrintLogPage(TypedDict):
    """`GET /print/log`: a page of the log, newest first. `next` is what the screen brings back as `before`
    for the page after, or null at the end."""

    prints: list[PrintListed]
    next: str | None
    printers: list[PrinterOfLog]
    keeps_days: int
    types: list[str]


class PrintWithPaper(PrintLogged):
    """`GET /print/log/paper`: one print with its paper as it came out."""

    pages: list[list[PaperStep]]


class Reprinted(TypedDict):
    """`POST /print/log/reprint`: the new print, and the printer it went to."""

    print: PrintLogged
    printed_at: PrinterNamed
