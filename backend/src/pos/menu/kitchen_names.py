"""What a kitchen ticket calls a dish, in English and in Chinese (docs/kitchen-names.md).

A dish has two names for its ticket, each typed in the menu editor and each allowed to be empty:
`names["kitchen"]` (English: `SHMP CASHEW r`) and `names["kitchen_zh"]` (Chinese: `腰果蝦`). Before there
were two there was one box holding both (`腰果蝦 SHMP CASHEW r`), and a stored menu may still hold a dish
that way: `apart` reads such a name as the two it is.

A ticket prints both, the Chinese first, unless its layout says one language (`pos.printing.layouts`,
the Dishes field). So the menu engine says every kitchen word three ways: whole, and in each language
alone. `Said` is how: a `str` that is the whole words and carries the other two with it, so everything
that already reads a kitchen label as text reads what it always read. `said` puts words together and
keeps the three in step; words put together any other way are only the whole ones, which then print
whatever the layout says: nothing a cook needs is ever left off for it.
"""

from __future__ import annotations

from collections.abc import Iterable, Mapping
from typing import Final

KITCHEN: Final = "kitchen"
"""The key of a dish's English name for its ticket in `names`; a size's short word too (`Qt`)."""

KITCHEN_ZH: Final = "kitchen_zh"
"""The key of a dish's Chinese name for its ticket in `names`."""

KITCHEN_KEYS: Final = (KITCHEN, KITCHEN_ZH)
"""The keys of `names` that are no language of the menu: what the kitchen reads."""

ENGLISH: Final = "en"
CHINESE: Final = "zh"
LANGUAGES: Final = (ENGLISH, CHINESE)
"""The languages a ticket can say a dish in alone, as a layout and an order line's snapshot name them."""

ALONE: Final = "alone"
"""Where a kitchen line of an order line's snapshot (`priced["kitchen"]`) keeps what a ticket in one
language prints: by language, the `label`, `labels` and `header` that are not the line's own. Not there
for a dish with no Chinese name on it, and on every line rung before there were two names."""


def is_kitchen(key: str) -> bool:
    """Whether a key of `names` is one of the kitchen's, and so no name a screen or a bill shows."""
    return key in KITCHEN_KEYS


def _is_chinese(char: str) -> bool:
    """A character of Chinese writing (or of Japanese or Korean, which a sushi bar's names may hold), with
    the punctuation and the full-width forms written among them."""
    code = ord(char)
    return (
        0x2E80 <= code <= 0x9FFF  # radicals, punctuation, kana, the ideographs
        or 0xAC00 <= code <= 0xD7AF  # hangul
        or 0xF900 <= code <= 0xFAFF  # compatibility ideographs
        or 0xFE30 <= code <= 0xFE4F  # compatibility forms
        or 0xFF00 <= code <= 0xFFEF  # full-width forms
        or 0x20000 <= code <= 0x3FFFF  # the ideographs beyond the first plane
    )


def has_chinese(text: str) -> bool:
    return any(_is_chinese(char) for char in text)


def split(text: str) -> tuple[str, str]:
    """One box's worth of kitchen name as (English, Chinese): each word that holds a Chinese character is
    Chinese, the rest is English, both in the order they were typed. `L甜酸雞 L SW&S CHK r` is
    (`L SW&S CHK r`, `L甜酸雞`): the L written against the Chinese name stays with it."""
    english: list[str] = []
    chinese: list[str] = []
    for word in text.split():
        (chinese if has_chinese(word) else english).append(word)
    return " ".join(english), " ".join(chinese)


def apart(names: Mapping[str, str]) -> Mapping[str, str]:
    """A dish's names with its ticket name in two: `names` itself unless it still holds both languages in
    the one box there was (`kitchen` with Chinese in it and no `kitchen_zh`). What a manager types into the
    two boxes is never touched once the Chinese one holds anything."""
    whole = names.get(KITCHEN)
    if not whole or names.get(KITCHEN_ZH) or not has_chinese(whole):
        return names
    english, chinese = split(whole)
    out = {key: value for key, value in names.items() if key != KITCHEN}
    if english:
        out[KITCHEN] = english
    out[KITCHEN_ZH] = chinese
    return out


def together(names: Mapping[str, str]) -> str:
    """Both ticket names on one line as a ticket prints them, the Chinese first; empty when the dish has
    neither."""
    return " ".join(part for part in (names.get(KITCHEN_ZH), names.get(KITCHEN)) if part)


class Said(str):
    """Kitchen words that also know themselves in each language alone: the text itself is the whole of
    them (`腰果蝦 SHMP CASHEW r`), `en` and `zh` what a ticket in one language prints. Made by `said` and
    `Localizer.kitchen`, and only where a language differs from the whole."""

    en: str
    zh: str

    def __new__(cls, whole: str, *, en: str, zh: str) -> Said:
        self = super().__new__(cls, whole)
        self.en = en
        self.zh = zh
        return self

    def __getnewargs_ex__(self) -> tuple[tuple[str], dict[str, str]]:
        # copied and pickled with what it carries (`dataclasses.asdict` copies what it is handed)
        return (str(self),), {"en": self.en, "zh": self.zh}


def alone(text: object, language: str) -> str:
    """Kitchen words in one language (`ENGLISH`, `CHINESE`): what they carry for it, and all of them where
    they carry nothing (a dish with no Chinese name is said in English on a Chinese ticket too)."""
    if isinstance(text, Said):
        return text.en if language == ENGLISH else text.zh
    return str(text)


def _of(whole: str, english: str, chinese: str) -> str:
    return Said(whole, en=english, zh=chinese) if (english != whole or chinese != whole) else whole


def said(pattern: str, *parts: object) -> str:
    """`pattern.format(*parts)`, in each language as well where a part knows itself in one: the way kitchen
    words are put together (`said("{} ({})", name, size)`)."""
    return _of(
        pattern.format(*parts),
        pattern.format(*(alone(part, ENGLISH) for part in parts)),
        pattern.format(*(alone(part, CHINESE) for part in parts)),
    )


def joined(between: str, parts: Iterable[object]) -> str:
    """`between.join(parts)`, in each language as well (`said`)."""
    listed = list(parts)
    return _of(
        between.join(str(part) for part in listed),
        between.join(alone(part, ENGLISH) for part in listed),
        between.join(alone(part, CHINESE) for part in listed),
    )


def with_choices(text: str, choices: str) -> str:
    """Kitchen words with a dish's choices after them (`1 腰果蝦 SHMP CASHEW r · White Rice`), each language
    in step (`said`); the words as they are where it has none."""
    return said("{} · {}", text, choices) if choices else text


def of_dish(names: Mapping[str, str], name: str) -> str:
    """What a ticket calls a dish with these names, `name` being what the menu calls it: both ticket names,
    the Chinese first, and the menu's name where it has neither. Alone, the English is its English ticket
    name, else the menu's name; the Chinese its Chinese ticket name, and where it has none the English."""
    english, chinese = names.get(KITCHEN) or "", names.get(KITCHEN_ZH) or ""
    if not chinese:
        return english or name
    return _of(together(names), english or name, chinese)
