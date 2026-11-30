"""Review of PR #234, point 9: the map services while their keys are changed, and once they are closed.

`Lookups.use()` put the first two services in place and then added the others to the same list, so
somebody who asked for the names just then was told the first two alone. `Lookups.traffic` looked at its
list twice, and could find it exchanged for an empty one in between. And a service whose connection was
closed (the hub is stopping, or its key was replaced twice while an asking was on its way) raised httpx's
`RuntimeError`, where everybody who asks a service expects `LookupFailed`."""

from __future__ import annotations

import threading

import pytest

from pos.addresses import Azure, Mapbox, Places
from pos.maps import Geocodio, Google, LookupFailed, Lookups
from pos.roads import AzureRoads, MapboxRoads

from .test_map_services_held import ELM, HOME, Atlas


def named(name: str) -> Atlas:
    service = Atlas()
    service.name = name
    return service


def test_nobody_is_told_the_first_services_without_the_others_while_the_keys_are_changed():
    first, second = named("geocodio"), named("google")
    lookups = Lookups(first)
    # so that this very thread is let in as a reader while the keys are being changed: what it is told
    # then is what a reader on another thread is told
    lookups._lock = threading.RLock()
    told: list[list[str]] = []

    class Third(Atlas):
        """One whose name is looked at as the services are put in place, and that asks for the names
        just then."""

        looking = False

        @property
        def name(self) -> str:
            if not Third.looking:
                Third.looking = True
                try:
                    told.append(lookups.names)
                finally:
                    Third.looking = False
            return "mapbox"

    lookups.use(first, second, Third())
    during = list(told)
    assert during
    assert [names for names in during if names not in (["geocodio"], ["geocodio", "google", "mapbox"])] == []
    assert lookups.names == ["geocodio", "google", "mapbox"]
    assert lookups.traffics == ["geocodio", "google", "mapbox"]
    lookups.close()


def test_who_knows_the_roads_is_said_whole_while_the_keys_are_taken_away():
    lookups = Lookups(Atlas())

    class TakenAway(list):
        """The list as somebody holds it who asks who knows the roads: between their two looks at it, the
        keys are removed."""

        def __bool__(self) -> bool:
            lookups.use(None)
            return len(self) > 0

    lookups._traffics = TakenAway(lookups._traffics)
    assert lookups.traffic == "atlas"  # as it stood when it was asked; it raised IndexError
    assert lookups.traffic is None
    assert (lookups.ready, lookups.names, lookups.traffics) == (False, [], [])
    lookups.close()


CLOSED = [
    ("geocodio's drive", Geocodio, lambda service: service.trip(HOME, ELM)),
    ("where geocodio says an address stands", Geocodio, lambda service: service.locate(ELM)),
    ("google's drive", Google, lambda service: service.trip(HOME, ELM)),
    ("google's drive right now", Google, lambda service: service.drive_now(HOME, ELM)),
    ("google's list", Places, lambda service: service.suggest("12 Elm")),
    ("where google says an address stands", Places, lambda service: service.locate(ELM)),
    ("mapbox's list", Mapbox, lambda service: service.suggest("12 Elm")),
    ("azure's list", Azure, lambda service: service.suggest("12 Elm")),
    ("mapbox's drive", MapboxRoads, lambda service: service.trip(HOME, ELM)),
    ("azure's drive right now", AzureRoads, lambda service: service.drive_now(HOME, ELM)),
]


@pytest.mark.parametrize(("kind", "ask"), [case[1:] for case in CLOSED], ids=[case[0] for case in CLOSED])
def test_a_service_whose_connection_was_closed_gives_no_answer_like_any_that_cannot_be_reached(kind, ask):
    service = kind("a-key")
    service.close()
    with pytest.raises(LookupFailed) as failed:
        ask(service)
    assert failed.value.reason == "unreachable"
