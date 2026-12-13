# A dish's two names for its kitchen ticket

A dish has **two names for its kitchen ticket**: one in English and one in Chinese. Each is typed in the
menu editor, and each ticket layout says which of them it prints.

(The owner, 2026-12-13: "Right now the "on the kitchen ticket" includes both Chinese English in one field.
Split up the field to "on the kitchen ticket english" and "on the kitchen ticket chinese" (leave blank if
there is no Chinese). Have those options in the menu editor and as parameters for the ticket layout for the
printers.")

## In the menu editor

Open a dish. Under its English and Chinese names there are two boxes where there was one:

- **On the kitchen ticket, English**: `SHMP CASHEW r`. Left empty, a ticket in English calls the dish what
  the menu calls it.
- **On the kitchen ticket, Chinese**: `腰果蝦`. Left empty, the dish has no Chinese name on its ticket.

Only a dish has them. A size keeps its one short word (`Qt`), and an option keeps its one kitchen label.

## In a ticket layout

**Location settings › Ticket and bill layouts**, a ticket or a pack sheet, then open **Dishes**. Two
buttons stand with its other switches:

- **Show English names** and **Show Chinese names**, both on as a layout starts.
- **Both on** prints both names on one line, the Chinese first: `1 x 腰果蝦 SHMP CASHEW r (Qt)`. This is
  the line a ticket always printed.
- **One on** prints that name alone: `1 x SHMP CASHEW r (Qt)` or `1 x 腰果蝦 (Qt)`.
- **They are never both off.** Turning off the only one that is on turns the other on, so the tap changes
  the paper from one language to the other. The hub keeps no layout with neither (it reads that as both).
- The paper beside the editor shows the change at once, as with every other switch.

A layout is for a station or a kind of order, as before, so the wok's ticket can be in Chinese and the
sushi bar's in English.

## What a ticket prints, case by case

| The dish has | Both on | English alone | Chinese alone |
| --- | --- | --- | --- |
| both names | `腰果蝦 SHMP CASHEW r` | `SHMP CASHEW r` | `腰果蝦` |
| a Chinese name alone | `蛋卷` | its name on the menu, `Egg roll` | `蛋卷` |
| an English name alone | `sr:KAPPA MAKI` | `sr:KAPPA MAKI` | `sr:KAPPA MAKI` |
| neither | its name on the menu | its name on the menu | its name on the menu |

- **No dish is ever left without a name.** A dish nobody gave a Chinese name prints in English on a
  Chinese ticket.
- **A dish that is a choice of another dish** (the soup of a lunch special, a side picked from a category)
  is said in the ticket's language too, both under the dish it comes with and on its own station's ticket,
  where the line "with ..." that names the dish it belongs to follows as well.
- **An option that is no dish** (Extra spicy, Brown rice) has the one kitchen label it always had, in
  whatever language it was typed, on every ticket.
- **A dish rung in before the hub was updated** keeps the one line it was rung with, and prints that line
  whatever the layout says. Nothing already sent to the kitchen changes.
- **A ticket nobody changed the layout of** prints exactly what it printed, by the same renderer.

On an Epson a line with Chinese in it is drawn by the hub, and a line of plain letters is printed in the
printer's own letters. So the dishes of a ticket in English alone print in the printer's own letters. A
Star draws every line either way.

## What stays as it was

- **The kitchen screens, the prep list and the search** show both names together, as before.
- **Bills, receipts and bag labels** name a dish as the menu does. They have neither switch.
- **The check, the reports and the prices** do not read a ticket name at all.

## The menu that was already there

There is nothing to convert and nothing to run.

- A dish kept from before holds both names in the one box there was. The hub **reads it as the two**: every
  word with a Chinese character in it is the Chinese name, the rest is the English one, each in the order
  it was typed. `L甜酸雞 L SW&S CHK r` is `L甜酸雞` and `L SW&S CHK r`.
- Both names on a line are the Chinese first. A name that was typed with the English before the Chinese
  in the one box therefore prints the other way round from now on; every name the import wrote was the
  Chinese first already.
- The row itself is rewritten the first time that dish is saved in the editor. Until then it stays as it
  was kept, and saving some other dish does not touch it or fill the menu's history with it.
- Once the Chinese box of a dish holds anything, what is typed in the two boxes is kept exactly as typed.
- **The menu import** (`sudo hubctl menu import --apply`) fills the two names from the original POS's file:
  its Chinese name as the Chinese one, its printed label as the English one. It fills them only for a dish
  whose ticket has no name at all, so it never puts the two back into one box and never undoes what was
  typed.
- **The menu spreadsheet** has a column for each (`kitchen`, and `kitchen_zh` after the others). A sheet
  from before the second column is read with both names in the one, like the stored menu.
- **A screen that was not rebuilt yet** still shows one box, holding the English name. Saving from it keeps
  the Chinese one.

## Where it is

- Hub: `backend/src/pos/menu/kitchen_names.py` (the two keys of a dish's `names`, `apart` that reads one box
  as two, and `Said`, the kitchen words that know themselves in each language). The engine puts kitchen
  words together with `said` and `joined`, so each language stays in step with the whole line. An order
  line's snapshot keeps the words of one language under `alone`, only where they differ.
- Hub, printing: `TicketLine.english` and `.chinese` (`printing/ticket.py`), read from the order by
  `printing/reading.py`; the options `show_english` and `show_chinese` of Dishes in
  `printing/layouts/catalog.py`, picked in `render.py`, cleaned and given to saved layouts in `clean.py`.
- App: the two boxes in `apps/pos_app/lib/screens/menu_editor/blocks.dart`; the two buttons in
  `lib/screens/print_layouts/inspector.dart`; the sample the editor draws by itself in
  `lib/print_layouts/preview.dart`.
- Tests: `backend/tests/menu/test_kitchen_names.py`, `backend/tests/printing/test_dish_languages.py`,
  `apps/pos_app/test/kitchen_names_test.dart`, `apps/pos_app/test/dish_languages_test.dart`, and the sample
  papers both sides are held to (`backend/tests/contract/golden_layouts.json`).

## Not built

- **A size for each language** (the Chinese larger than the English on the same ticket). Both names are one
  line in one size, as before.
- **A Chinese kitchen label for an option** beside its English one. An option has one.
- **A language for the kitchen screens.** They show both.
