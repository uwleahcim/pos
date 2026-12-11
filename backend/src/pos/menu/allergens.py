"""What a configured line contains, may contain, is free of, or cannot say: declared once on ingredients and
derived here for everything else (docs/menu-engine-design.md, "Allergens and dietary attributes").

The order of the steps is the design's. Since the audit of 2026-12-10 (fourth pass, finding 3) two things
count after a dish's overrides: what a guest's choice puts into the dish, and the dishes inside it. An
override is written about the dish as the kitchen makes it ("the chef guarantees a dedicated pan"). It used
to take an allergen off whatever had put it there: General Tso's with an override that says free of
shellfish read free of shellfish with Add shrimp too, and the allergy note on an order is held against
that reading."""

from __future__ import annotations

from collections.abc import Iterable

from .defs import Definitions, Item, Variant
from .resolved import AllergenProfile, ResolvedLine

LEVELS = ("contains", "may_contain", "free")
"""What an override can say of an allergen. A menu with an override that says anything else is refused when
it is saved (`pos.menu.admin`), and such an override is not applied here: the line reads as its ingredients
say."""


def profile_of(
    defs: Definitions,
    ingredients: set[str],
    added: set[str],
    stations: set[str],
    item: Item,
    variant: Variant,
    children: tuple[ResolvedLine, ...],
) -> AllergenProfile:
    """The line's allergens. `ingredients` is every stock ingredient it uses after its choices; `added` is
    those of them a choice put in (an option that adds or substitutes); `stations` is every station it
    touches; `children` are the dishes inside it, each with the profile it was given by itself.

    1. What the ingredients declare, and the cross-contact of the stations.
    2. The overrides, the item's and then the variant's.
    3. What a choice put in declares again, where an override spoke of that allergen: no override on the
       dish says anything of what a guest adds to it.
    4. The dishes inside it, each as its own profile says.
    5. Every other tracked allergen is free where every ingredient was reviewed, and unknown otherwise."""
    tracked = set(defs.allergens)
    contains: set[str] = set()
    may: set[str] = set()
    forced_free: set[str] = set()
    sources: dict[str, list[str]] = {}

    def declared(codes: Iterable[str], only: set[str] | None = None) -> None:
        for code in sorted(codes):
            for decl in defs.ingredients[code].allergens:
                if only is None or decl.allergen in only:
                    (contains if decl.level == "contains" else may).add(decl.allergen)
                    sources.setdefault(decl.allergen, []).append(f"{code}:{decl.level}")

    reviewed = all(defs.ingredients[code].allergens_reviewed_at is not None for code in ingredients)
    declared(ingredients)
    for code in sorted(stations):
        station = defs.stations.get(code)
        for allergen in sorted(station.cross_contact) if station else ():
            may.add(allergen)
            sources.setdefault(allergen, []).append(f"station:{code}")
    overrides = [o for o in defs.overrides if o.owner_kind == "item" and o.owner == item.code]
    overrides += [o for o in defs.overrides if o.owner_kind == "variant" and o.owner == variant.id]
    spoken: set[str] = set()
    for ov in overrides:
        if ov.level not in LEVELS:
            continue
        contains.discard(ov.allergen)
        may.discard(ov.allergen)
        forced_free.discard(ov.allergen)
        {"contains": contains, "may_contain": may, "free": forced_free}[ov.level].add(ov.allergen)
        sources[ov.allergen] = [f"override:{ov.owner_kind}:{ov.reason}"]
        spoken.add(ov.allergen)
    declared(added, spoken)
    for child in children:
        contains |= child.allergens.contains
        may |= child.allergens.may_contain
        if child.allergens.unknown:
            reviewed = False
        for allergen, src in child.allergens.sources.items():
            sources.setdefault(allergen, []).extend(f"{child.variant_id}/{s}" for s in src)
    may -= contains
    rest = (tracked - contains - may) if tracked else set()
    free = (rest if reviewed else set()) | (forced_free - contains - may)
    unknown = rest - free
    return AllergenProfile(
        frozenset(contains),
        frozenset(may),
        frozenset(free),
        frozenset(unknown),
        {k: tuple(v) for k, v in sources.items()},
    )
