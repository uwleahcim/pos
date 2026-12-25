# A dish that goes to its own course

The menu can say which course a dish is served in: the soups with the appetizers, the lo mein with the
entrees, the tea with the drinks. Where it does, a server rings a table's order in the order the guests say
it, and each dish lands in its course by itself. Nobody taps **Appetizers**, then **Entrees**, then back.

Since December 2026 (the Square comparison, row 1). **Nothing changes until a manager names a course in the
menu editor.** Until then the order screen is as it always was.

## On the order screen

On a table's check, once the menu names a course for any dish:

1. The row of courses over the menu starts with **Auto**, and Auto is the one lit. No course is picked.
2. Ring the dishes. Each goes under its own course on the check: the tea under Drinks, the egg roll under
   Appetizers, the General Tso's under Entrees.
3. To put a dish somewhere else (soup as a main course), **tap that course first**, on the row or by its
   heading on the check, as always. It stays picked: every next dish goes there, whatever the menu says.
4. **Tap Auto** to go back to each dish in its own course.

Good to know:

- A dish the menu gives no course goes to the **starred course**, the one the location marked under
  Location › **Course the dishes**. So does a dish whose course was taken off the location's list.
- Holding, firing and the kitchen's tickets are unchanged, and a dish that is on the check is still moved
  to another course by dragging it under that heading.
- A dish that asks its size or a choice first goes to its course once it is answered, like any other.
- Changing the choices of a dish that is on the check leaves it in the course it is in.
- **Auto** is this screen's own, like the course picked: a check opens with Auto lit each time.
- **A to-go order and a bar tab have no courses**, so they have no Auto, and their dishes carry none
  (`location-settings.md`, "Only a table's check is coursed").
- With coursing turned **off** under Location, no dish goes to a course, whatever the menu names. The
  courses named on the menu are kept for when it is turned on again.
- It works with no hub answering: the screen goes by the menu and the courses it read last.

## Setting it, in the menu editor

A manager: the menu editor, then a category or a dish.

- **On a category:** the box **Its dishes go to course**, beside the station its dishes cook at. Pick one of
  the location's courses. Every dish in the category goes there, and so do the dishes of the categories
  under it, unless one of them says otherwise.
- **On a dish:** the box **Course**, beside its category. It starts at **Category's course (Entrees)**, which
  follows the category whatever that becomes. Pick a course to give the dish its own: the egg drop soup in
  Appetizers though the rest of Soups went to Entrees.
- A box that names no course says where its dishes go meanwhile: **Category's course (…)**, **As the category
  above (…)**, or **The starred course (…)**.
- **Save**, as with any change to the menu.

Most menus need only the categories set: a dozen taps for the whole menu.

Good to know:

- The courses offered are the ones under Location › **Course the dishes**, by the names given there.
  Renaming a course there renames it here, and nothing on the menu has to be set again.
- A course that was **taken off the location's list** after the menu named it shows as **A course no longer
  served**. Its dishes go to the starred course until another is picked. Nothing is refused and nothing
  breaks.
- The boxes are there only while the location courses its dishes (Location › **Course the dishes** is
  on). With coursing off there is nothing to name.
- The spreadsheet of the menu has no column for it: a round trip through the sheet leaves every course as
  it is. So does a menu import (`sudo hubctl menu import --apply`).
- A screen follows a save of the menu within seconds for the dishes' own courses. **Auto appears with the
  second table check a screen opens after the first course was ever named**: a check opens on the coursing
  the screen read last, and asks the hub again for the next one. Until then that screen rings as before.

## What a manager cannot do here

- **Name a new course.** Courses are added, named, ordered and starred under Location › **Course the
  dishes**.
- **Send one dish to two courses**, or to a different course on the lunch menu than at dinner. A dish has
  one course, on every menu it is on.
- **A course for a to-go order or a bar tab.** They have none.

## For developers

- **Stored** in two columns, `category.course` and `item.course` (migration 14, `m014_own_course.py`), each
  the id of one of the location's courses or null. `Definitions.inherited(item, "course")` reads the dish's,
  else that of the nearest category above it, as it does for a station.
- **The menu does not check that the course exists.** The courses are a location setting (`coursing`) that
  a manager changes on another page, at another time, and the menu knows of no order (`module-map.md`). A
  save checks only that the value could be an id (`COURSE_ID` in `pos/cleaning.py`); one that could not is
  among the save's problems as `bad_course`. A course that is not on the list is kept as typed and read as
  none by whoever rings.
- **The hub says it** on each tile of `GET /menu` and on `GET /menu/items/{id}` (`course`, only where the
  dish has one), on each line of `GET /orders/{id}/again`, and in `GET` and `PUT /settings/coursing` as
  `by_dish`: true while coursing is on and a dish that is sold names a course that is listed. `by_dish` is
  worked out from the menu for each answer and never kept; one sent back with a save is dropped.
- **The hub puts no dish in a course.** An `add_line` carries the course its screen chose, as before, and a
  line sent with none has none. So a screen from before this, and anything else that writes a check, behave
  as they did.
- **The app:** `Coursing.byDish`, `Coursing.picked` (what a check opens with: the starred course, or none
  with `byDish`) and `Coursing.goesTo(picked:, own:)`, the one rule for where a dish lands
  (`lib/coursing.dart`). A dish rung in carries its course from its tile (`ChosenLine.course`). The order
  screen's `_course` is null while Auto is lit. `_SeatCourseBar(auto:)` draws the chip.
- **Older hubs and older apps.** An app from before reads no `course` and no `by_dish` and rings as before.
  A hub from before sends neither: `byDish` is false, there is no Auto, and the editor offers no box (its
  rows carry no `course` key, `MenuCatalog.keepsCourses`), because that hub would refuse the field.
- **Tests:** `backend/tests/menu/test_own_course.py`, `backend/tests/migrations/test_m014_own_course.py`,
  `apps/pos_app/test/own_course_test.dart`.
