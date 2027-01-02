"""The menu editor's calls (`pos.api.menu_admin`, docs/menus.md): the whole menu as the hub keeps it, what
a save or a spreadsheet came to, and who changed what.

The catalog is every definition of `pos.menu.defs` by kind, written out as it is kept (`pos.menu.admin.encode`):
a number is words, so a price never passes through a float, a set of names is a thing keyed by locale, and
each definition says the `key` a change names it by. The parts of a definition that are free-form in the
menu itself (a dish's `attrs`, a menu's `schedule`, what an attachment overrides) are free-form here."""

from __future__ import annotations

from typing import Any, NotRequired, TypedDict

from . import Money, Number
from .printing import PrinterNamed


class MenuProblem(TypedDict):
    code: str
    message: str


class DefUnit(TypedDict):
    key: str
    code: str
    dimension: str  # mass | volume | count
    to_base: Number


class DefAllergen(TypedDict):
    key: str
    code: str
    names: dict[str, str]
    is_major: bool
    sort: int


class DefStation(TypedDict):
    key: str
    code: str
    names: dict[str, str]
    printers: list[str]
    cross_contact: list[str]


class DefCategory(TypedDict):
    key: str
    code: str
    names: dict[str, str]
    parent: str | None
    tax_class: str | None
    station: str | None
    prep_minutes: int | None
    sort: int
    active: bool
    course: str | None  # the id of the course its dishes are served in; null: nobody said


class DefItem(TypedDict):
    key: str
    code: str
    category: str
    names: dict[str, str]
    kind: str  # standard | combo
    aliases: list[str]
    description: dict[str, Any]
    tax_class: str | None
    station: str | None
    prep_minutes: int | None
    tags: list[str]
    attrs: dict[str, Any]
    active: bool
    sort: int
    course: str | None  # its own course, where it is not its category's; null: its category's


class DefComponentOverride(TypedDict):
    role: str
    ingredient: str
    qty: Number
    unit: str


class DefVariant(TypedDict):
    key: str
    id: str
    item: str
    code: str
    names: dict[str, str]
    base_price: Number
    recipe_scale: Number
    component_overrides: list[DefComponentOverride]
    plu: str | None
    sort: int
    active: bool
    cost: Number | None


class DefEffect(TypedDict):
    op: str  # add | remove | substitute | scale | note
    ingredient: str | None
    role: str | None
    qty: Number | None
    unit: str | None
    factor: Number | None


class DefOption(TypedDict):
    key: str
    id: str
    group: str
    code: str
    names: dict[str, str]
    kitchen_label: str | None
    price_mode: str  # delta | absolute | free | linked
    price: Number
    is_default: bool
    max_qty: int | None
    effects: list[DefEffect]
    linked_variant: str | None
    child_groups: list[str]
    station: str | None
    routes_to: str | None
    sort: int
    active: bool
    cost: Number | None


class DefWord(TypedDict):
    key: str
    code: str  # extra | side | light
    factor: Number


class DefGroup(TypedDict):
    key: str
    code: str
    names: dict[str, str]
    min_select: int
    max_select: int | None
    free_count: int
    allow_quantity: bool
    allow_duplicates: bool
    display: str
    sort: int
    source_category: str | None
    hidden_at: list[str] | None
    word_factors: dict[str, Number] | None


class DefAttachment(TypedDict):
    key: str
    owner_kind: str  # item | category
    owner: str
    group: str
    overrides: dict[str, Any]
    excluded: bool
    sort: int


class DefMenu(TypedDict):
    key: str
    code: str
    names: dict[str, str]
    channels: list[str]
    schedule: dict[str, Any]
    priority: int
    active: bool


class DefSection(TypedDict):
    key: str
    id: str
    menu: str
    names: dict[str, str]
    parent: str | None
    display: dict[str, Any]
    sort: int


class DefEntry(TypedDict):
    key: str
    id: str
    menu: str
    section: str
    item: str
    number: str | None
    variants: list[str] | None  # null: every size on sale
    price_overrides: dict[str, Number]
    availability: dict[str, Any]
    visible: bool
    featured: bool
    display: dict[str, Any]
    sort: int


class DefAllergenDecl(TypedDict):
    allergen: str
    level: str  # contains | may_contain
    verified: bool
    source: str | None


class DefIngredient(TypedDict):
    key: str
    code: str
    names: dict[str, str]
    kind: str  # stock | prep
    base_unit: str
    category: str | None
    each_grams: Number | None
    grams_per_ml: Number | None
    yield_pct: Number
    cost_per_base_unit: Number
    dietary_tags: list[str]
    allergens: list[DefAllergenDecl]
    allergens_reviewed_at: str | None
    track_stock: bool
    critical: bool
    active: bool


class DefAllergenOverride(TypedDict):
    key: str
    owner_kind: str  # item | variant
    owner: str
    allergen: str
    level: str  # contains | may_contain | free
    reason: str
    set_by: str | None


class DefComponent(TypedDict):
    id: str
    kind: str  # ingredient | variant
    ref: str
    qty: Number
    unit: str
    role: str | None
    optional: bool
    scales: bool
    sort: int
    defaults: dict[str, str]
    locked: bool


class DefRecipe(TypedDict):
    key: str
    id: str
    owner_kind: str  # item | variant | ingredient
    owner: str
    version: int
    components: list[DefComponent]
    yield_qty: Number
    yield_unit: str | None
    notes: str | None
    is_current: bool


class MenuCatalog(TypedDict):
    """Every definition by kind, in the order the editor shows the kinds (`pos.menu.admin.KINDS`)."""

    unit: list[DefUnit]
    allergen: list[DefAllergen]
    station: list[DefStation]
    category: list[DefCategory]
    item: list[DefItem]
    variant: list[DefVariant]
    group: list[DefGroup]
    word: list[DefWord]
    option: list[DefOption]
    attachment: list[DefAttachment]
    menu: list[DefMenu]
    section: list[DefSection]
    entry: list[DefEntry]
    ingredient: list[DefIngredient]
    override: list[DefAllergenOverride]
    recipe: list[DefRecipe]


class MenuRead(TypedDict):
    revision: int  # to send back with a save
    catalog: MenuCatalog
    errors: list[MenuProblem]
    warnings: list[MenuProblem]


class MenuSaved(TypedDict):
    """What a list of changes came to. A dry run says so and counts nothing; a save into a database counts
    the rows it wrote."""

    revision: int
    errors: list[MenuProblem]
    warnings: list[MenuProblem]
    dry_run: NotRequired[bool]
    inserted: NotRequired[int]
    updated: NotRequired[int]
    deleted: NotRequired[int]


class WorkbookRead(MenuSaved):
    """What an edited spreadsheet would change, or did: each change in words."""

    changes: list[str]
    summary: str


class MenuAuditRow(TypedDict):
    """One row of the audit log as the database keeps it, the changed row before and after as it stood
    there."""

    id: int
    at: str
    actor: str
    table_name: str
    row_id: str
    action: str  # insert | update | delete
    before: dict[str, Any] | None
    after: dict[str, Any] | None


class MenuAudit(TypedDict):
    changes: list[MenuAuditRow]


class SaveHead(TypedDict):
    """What every list of saves says of one: when it was and whose (`pos.menu.price_changes.headed`)."""

    save: int  # its number: what one is printed or put back by, and what the ones before it are asked by
    at: str  # when it was saved, ISO 8601 with its offset
    # When its prices were kept, for a save nobody pressed Save for that day: the start of prices kept for a
    # day (`pos.menu.ahead`), by whoever kept them (`by`). None for a save somebody made then and there.
    ahead: str | None
    # Where somebody changed those prices while they waited: when they last did (ISO 8601) and who. Both
    # None for prices nobody changed, and for a save that was no start.
    ahead_changed: str | None
    ahead_changed_by: str | None
    # For a save that put prices back after a stretch of days: the day that stretch began ("2026-12-31").
    # None for every other save.
    ahead_back_from: str | None
    # Where that was somebody's press, before the stretch's last day: the save is theirs (`by`).
    ahead_early: bool
    # What the prices that started were called, where whoever kept them gave them a name ("New Year's
    # Eve"): on the start of a stretch and on the save that ended it. None for every other save.
    ahead_name: str | None
    by: str  # "Mike", "an import of the menu", "nobody named"


class MenuSaveLine(TypedDict):
    """One thing a save touched: a dish, a category, an option group, a menu."""

    what: str  # what it is called: "General Tso's Chicken", "Option group: Rice", "New dish: Crab Rangoon"
    did: str  # added | removed | changed
    says: list[str]  # what was changed of it, a sentence each: "Quart: $24.95 to $25.95"; may be none


class MenuSave(SaveHead):
    """One save of the menu, in words (`pos.menu.history`)."""

    lines: list[MenuSaveLine]
    more: int  # how many things it touched beyond those


class MenuHistory(TypedDict):
    """`GET /admin/menu/history`: the newest first."""

    saves: list[MenuSave]
    older: bool  # whether there are saves before these


class PriceOfSize(TypedDict):
    """What one size sells for, before a save and after it, named as the menu names it now. A price a menu has
    of its own for a size is one too, after those of the sizes: it says that menu."""

    category: str | None  # None with `dish`: the dish is gone from the menu since; "On Lunch" with `menu`
    # Only on a price a menu has of its own: the menu, "Lunch" (or that it is gone, and then no `category`).
    menu: NotRequired[str]
    dish: str | None
    size: str | None  # None for a dish with one size; of a dish that is gone, the name the size had
    was: Money
    now: Money


class PriceOfOption(TypedDict):
    """What one option adds (or what it sets the price to), before a save and after it."""

    group: str | None  # None: the group is gone from the menu since
    option: str
    was: Money
    now: Money


class PriceOfSizeSaved(PriceOfSize):
    """The same of a save in the list, with how the menu stands to it now (`pos.menu.put_back`)."""

    # The size as the menu engine names it now, "WINGS:6pc", and a menu's own price "lunch:WINGS@WINGS:6pc";
    # None: it is gone from the menu, or that menu has no price of its own for it any more.
    id: str | None
    has: Money | None  # what the menu has for it now; None with `id`
    # What putting the save back would make it: `was`, where the menu still has `now`. None where the price
    # stays as it is: a later save priced it again, or it is gone.
    back: Money | None


class PriceOfOptionSaved(PriceOfOption):
    """The same of an option. `id` and `has` are None too for one that is free now, or priced another way
    than in that save."""

    id: str | None  # "addons:shrimp"
    has: Money | None
    back: Money | None


class PriceSave(SaveHead):
    """One save of the menu that changed a price, and every price it changed (`pos.menu.price_changes`)."""

    # For the save that began a stretch of days whose end still waits: the day the prices from before come
    # back ("2027-01-02"). Such a save is ended, not put back. None for every other save.
    ends: str | None
    up: int  # how many prices it took up,
    down: int  # and how many down
    sizes: list[PriceOfSizeSaved]  # in menu order: category, dish, size
    options: list[PriceOfOptionSaved]  # by group, in the group's order


class PriceChanges(TypedDict):
    """`GET /admin/menu/price-changes`: the last saves that changed a price, newest first."""

    saves: list[PriceSave]
    revision: int  # the menu's, as the lines were reckoned against it: sent along where a save is put back


class PricesPutBack(PriceChanges):
    """`POST /admin/menu/price-changes/{save}/back`: the old prices of a save are on the menu again, and
    the read as it answers afterwards (the save that put them back is the newest of `saves`)."""

    put_back: int  # the save whose prices went back
    prices: int  # how many went back


class PricePaperPrinted(TypedDict):
    """`POST /admin/menu/price-changes/print`: the paper of one save."""

    job_id: str
    save: int
    printed_at: PrinterNamed


class PriceOfSizeAhead(PriceOfSize):
    """What one size sells for now and from the day of a set that waits."""

    # The size as the menu engine names it, "WINGS:6pc", and a menu's own price "lunch:WINGS@WINGS:6pc": what a
    # change of this price is asked by, as a "size" and, where it says a `menu`, as a "menu".
    id: str


class PriceOfOptionAhead(PriceOfOption):
    """What one option adds now and from the day of a set that waits."""

    id: str  # the option as the menu engine names it, "addons:shrimp"


class PricesAheadSet(TypedDict):
    """New prices kept for a day (`pos.menu.ahead`): one set, as it stands against the menu of now. A size or
    an option that is gone from the menu since is not in it, nor one the menu has at that price already."""

    id: int  # what names it to the calls that change it, take it back and print it
    day: str  # the day the prices start, "2027-01-01"
    saved_at: str  # when they were kept, ISO 8601 with its offset
    by: str  # who kept them: "Mike"
    changed_at: str | None  # when it was last changed while it waited (ISO 8601); None: nobody changed it
    changed_by: str | None  # and who did: "Holly"
    # The last day its prices are to ring, where it was kept with one ("2027-01-01"): the prices from before
    # come back the day after it. None: they stay until somebody changes them.
    last: str | None
    # For a set of prices that come back after a stretch of days, which the hub kept by itself as that
    # stretch started: the day the stretch began ("2026-12-31"). None for every other set.
    back_from: str | None
    # What whoever kept it called it ("New Year's Eve"), said beside its days; the prices that come back
    # after a stretch say the name of that stretch. None: it was given no name.
    name: str | None
    up: int  # how many prices the day takes up,
    down: int  # and how many down
    sizes: list[PriceOfSizeAhead]  # `was`: what the menu has now; `now`: what it has from the day
    options: list[PriceOfOptionAhead]


class PricesThatRan(PricesAheadSet):
    """Prices that were kept for a stretch of days, and whose days are over: what keeping them again would
    do to the menu as it stands (`was`: what the menu has now; `now`: the price of those days)."""

    of: int  # how many prices it had then: what is gone from the menu since, or at that price now, is not listed


class PricesAhead(TypedDict):
    """`GET /admin/menu/prices-ahead`: the sets that wait for their day, the soonest day first, and the
    sets that ran for a stretch of days, the latest first, to be kept again for new days (the keep call,
    with `revision`)."""

    waiting: list[PricesAheadSet]
    ran: list[PricesThatRan]
    revision: int  # the menu's, as both lists were reckoned against it
    kinds: list[str]  # what a price can be kept of here: "size", "option", and "menu" (a menu's own price)


class PricesKeptAhead(TypedDict):
    """`POST /admin/menu/prices-ahead`: the set that was kept, and the list with it."""

    kept: PricesAheadSet
    waiting: list[PricesAheadSet]


class PricesAheadChanged(TypedDict):
    """`PUT /admin/menu/prices-ahead/{set_id}`: the set as it stands after the change, and the list with
    it."""

    changed: PricesAheadSet
    waiting: list[PricesAheadSet]


class PricesAddedAhead(TypedDict):
    """`POST /admin/menu/prices-ahead/{set_id}/prices`: the set as it stands with the new prices added to
    it, and the list with it."""

    added: PricesAheadSet
    waiting: list[PricesAheadSet]


class PricesAheadNamed(PricesAhead):
    """`PUT /admin/menu/prices-ahead/{set_id}/name`: the set that was named and its name as it is kept (no
    name: None), and both lists as they say it now."""

    named: int
    name: str | None


class PricesEndedNow(PricesAhead):
    """`POST /admin/menu/prices-ahead/{set_id}/now`: the set of prices that came back at that press, and
    both lists as they are afterwards: it waits no longer, and the stretch it ended is among what ran."""

    ended: int


class PricesStartedNow(PricesAhead):
    """`POST /admin/menu/prices-ahead/{set_id}/start`: the set whose prices started at that press, before
    their day, and both lists as they are afterwards: it waits no longer, and where it was kept with a
    last day the prices that come back after it wait."""

    started: int


class PricesTakenBack(TypedDict):
    """`DELETE /admin/menu/prices-ahead/{set_id}`: the set that was taken back, and the list without it."""

    taken_back: int
    waiting: list[PricesAheadSet]


class PricesAheadPrinted(TypedDict):
    """`POST /admin/menu/prices-ahead/print`: the paper of one set."""

    job_id: str
    id: int
    printed_at: PrinterNamed


__all__ = [
    "MenuAudit",
    "MenuHistory",
    "MenuRead",
    "MenuSaved",
    "PriceChanges",
    "PricePaperPrinted",
    "PricesAhead",
    "PricesAheadChanged",
    "PricesAheadNamed",
    "PricesAheadPrinted",
    "PricesEndedNow",
    "PricesKeptAhead",
    "PricesStartedNow",
    "PricesTakenBack",
    "WorkbookRead",
]
