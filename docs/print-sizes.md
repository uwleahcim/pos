# How big a line prints

Every piece of a ticket, a bill, a pack sheet or a bag label has a size. There are **ten sizes**, from
small to four times a normal letter, and any of them can be made **Tall**, **Wide** or both.

(The owner, 2026-12-04: "For the ticket and bill layouts. Allow more sizes on a slider along with tall and
wide modifier".)

## Picking one

**Location settings › Ticket and bill layouts**, then open a piece (Table, Dishes, a custom text, the tip
guide).

- **Size** is a slider with ten stops, numbered 1 to 10 under it. The size it stands at is named at the
  right of the word Size: Small, Normal, Size 3, Medium, Size 5, Large, Size 7, Extra large, Size 9,
  Size 10.
- **Tall** and **Wide** are two buttons under the slider. They stretch whichever size the slider stands
  at: Tall makes the letters higher and no wider, Wide makes them twice as wide and no higher. Both
  together is both. Going to another size keeps them.
- Half as many wide letters fit on a line, so a long line goes on below sooner. Tall takes no room across.
- The paper beside the editor (Preview on a phone) shows the line at once, as with every other change.
- A row of the editor says its size in words: "Large", "Size 7 · Wide", "Large · Tall · Wide"; a normal
  letter that is stretched says just "Tall" or "Wide".
- **Dishes** has a second slider, **Choices & notes size**, for what prints under a dish. It works the
  same way.
- Logos and 2D barcodes keep their own four sizes (Small, Medium, Large, Full width).

Nothing moves as a size is picked: the slider, its numbers and the buttons under it stay where they are.

## What there was before

Six sizes, as six buttons: Small, Normal, Medium, Tall, Large, Extra large.

- **Five of them are five of the ten stops**, at the same size on paper: Small is 1, Normal 2, Medium 4,
  Large 6, Extra large 8. The stops between (3, 5, 7, 9) and the last (10) are new.
- **Tall was a size of its own**: a normal letter made tall. It is now the Tall button, which works on
  every size. A layout that was saved with Tall opens with the slider at Normal and Tall on.
- **A saved layout prints what it printed.** No size changed, and nothing has to be saved again.

## What the printers do with a size

The two kinds of printer in the restaurant print letters differently, and it shows in the stops between.

- **An Epson** (TM-T88, TM-m30, TM-T70) has letters of its own in two sizes, and can print either from
  one to eight times as wide and as high, each way by itself. Small, Normal, Large, Extra large and
  Size 10 are those letters as they are, doubled, tripled and quadrupled. Tall and Wide double them one
  way, which is what the printer was built to do, so they come out sharp. The stops between (Size 3,
  Medium, Size 5, Size 7, Size 9) have no letters of the printer's own: the hub draws them, as it always
  drew Medium, so their letters look a little different from the printer's. A line with Chinese in it is
  always drawn, at every size.
- **A Star** (mC-Print3) prints a whole ticket as one picture, so the hub draws every line of it, at any
  of the ten sizes. Tall is drawn two thirds higher (what Tall always was on a Star) and Wide twice as
  wide.

The biggest there is, Size 10 made tall and wide, is eight times a normal letter each way on an Epson: six
letters to a line of 80 mm paper.

## For developers

A size is **one word** wherever it is kept (a layout's element `size`, a field's `mod_size`, a step of a
paper's script): the step's name, then `-tall` and `-wide` where they are on. `large-tall`, `size7-wide`,
`xlarge-tall-wide`. A normal letter leaves its step out: `tall`, `wide`, `tall-wide`. So the six words
there were (`small`, `normal`, `medium`, `tall`, `large`, `xlarge`) are still words of it and mean what
they meant. Because it is one word, nothing between the editor and the printer had to learn anything: the
renderers pass a size along as they did.

- Hub: `pos/printing/sizes.py` is the whole of it: `STEPS` (name, how high it is drawn in dots, how many
  letters fit a line, the Epson's letters and how many times), `parse`, `clean` (the one word a size is
  kept as: `normal-tall` is kept as `tall`), `of(size, big=)`. `escpos.py` asks it for the columns
  (`_cols_for`), whether to draw (`drawn`), the byte of `GS !` (`epson()`), and stretches a drawn strip
  (`_across`, `_stretched`). `layouts/clean.py` cleans a layout's sizes with it (`_text_size`); an unknown word
  is refused as before. `GET /settings/print_layouts` lists `text_scale` (the ten names in order) and
  `text_stretches` (`tall`, `wide`) in its catalog; `text_sizes` is still the six, for an app from before.
- A script step says a new word in `size` and also `big` from large upwards, so a reader that does not
  know the word shows the line large or normal, whichever is nearer. The six old words are written
  exactly as they were.
- App: `lib/print_sizes.dart` (`textSteps`, `TextSize.parse`, `.word`, `.label`, `textSizeLabel`);
  `PaperStep.textSize`; `lib/screens/text_size_picker.dart` (`TextSizePicker`: the slider, its numbers and
  the two buttons; keys `size-slider:<id>`, `size-says:<id>`, `size-mark:<id>:<n>`, `size-tall:<id>`,
  `size-wide:<id>`, and the same with `mod-size`). The slider stops at the steps the hub lists
  (`LayoutCatalog.textPlaces`). **On a hub from before this** the catalog lists no scale and the editor
  shows the six buttons it always had, so nothing can be picked that such a hub would refuse.
- The paper on a screen (`paper_view.dart`): a stretched line is a `PaperStretch`, which lays its line out
  in as much less room as it is stretched to fill and takes the room it fills. (A tall line used to be a
  `Transform` with a fixed gap above and below, which was right for one normal line only.)
- A new step goes into `STEPS` and `textSteps` at its place; the old words keep their names. A step's
  name is never reused for another size: saved layouts and the print log say them.
- Tests: `backend/tests/printing/test_sizes.py`, `apps/pos_app/test/text_sizes_test.dart`;
  `test/text_size.dart` has `pickSize`, which taps a stop of a slider.
