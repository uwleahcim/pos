# How a report looks

The owner, 2026-12-04, of the reports and four other parts of the app: "Modernize them too to be something
that would shown at an Apple keynote or Google IO event. Implement the very best of Material Design 3."

Until then each report but Today was one long list 640 wide, its parts under a thin rule, the same on a
phone and on a tablet, where nearly half of the screen stood empty. Every figure was a line of the list,
so the figure a report is about was as large as any other.

Every report is now built of the same few pieces, in `lib/screens/report_cards.dart`. No figure changed,
no route, and nothing of the hub: this is the app's layout only.

## A report is a page of cards

Each part of a report (Sales, By day, Money taken) is on a card, `ReportCard`: the card Today has had from
the start, on a tinted ground, with no rule between parts. Its first line is its heading, `ReportHeading`:
the name of the part with what it came to at its right, both large, and where it helps a quieter note
before the total ("2 dishes"). A heading with nothing to add up has no figure and keeps no room for one.

`ReportPage` lays the cards out:

- **On a phone** one column, in the order the report was always read.
- **From 840 across** two columns, the same 840 the lists of checks go to two at (`how-much-fits.md`).
  What heads the report runs across both, and so does the note that closes it.
- **A page is never wider than its words read**: one column stops at 640, two at 1,316, in the middle of
  a wider screen. The buttons that pick the days stand over the page's own edges (`ReportTop`), not at the
  screen's. A report whose days can leave its second column empty says `columns: true` and keeps two columns'
  width all the same: until 2026-12-27 the page shrank into the middle of a wide screen on a day with nothing
  in it (Waste, Kitchen times, Suggestions taken), away from the buttons over it.

**The report says which card stands in which column.** It is never worked out from how tall the cards
are, so a figure that changes moves no card to the other side, and a card is where it was yesterday
(`nothing-shifts.md`). A page may say another order for its one column (`single`): on Today the hours
stand under the sales on a tablet and close the page on a phone, as before.

| Report | First column | Second column |
| --- | --- | --- |
| Today | the sales so far, hour by hour | open checks, came off the checks, food cost, on the clock, sold out, kitchen |
| The day | still open, sales, money taken | by category with the kinds of order, who rang it in and the hours; came off the checks; tax exempt; also |
| Sales | sales, after cost, by day, by hour | by category and kind of order, by server, money taken, comps and discounts |
| Kitchen times | until it went out, by station, slowest dishes | by hour, by day, longest tickets |
| Suggestions taken | who added them | with which dish, sold with nothing added |
| Voids and comps | voids, taken off before sending | typed prices, comps and discounts |
| Waste, the totals | by reason, by dish | by day; of a single day, by dish |
| Hours | on the clock now, hours | each shift |

**Dishes sold and Guests stay lists.** They are one long list of rows, laid out a screenful at a time
(Guests can hold 19,000), and a row unfolds under its line; cards in columns are for parts, not for rows.
They take the tiles over the list, the bar, and the width of one column.

## The figures a report opens with are tiles

A report about a figure opens with it: `FigureTiles`, each figure on a `FigureTile` of its own with what
it is, the figure large, how far it is from the days before as a tag, and that figure before in quieter
words. **The figure the report is about is the headline tile**: larger, on the theme's colour. One on a
report, the first.

| Report | Headline | The others |
| --- | --- | --- |
| The day | net sales | checks, money taken, still owed |
| Sales | net sales | checks, guests, average check, average per guest, a table's time, hours worked, net sales per hour worked |
| Kitchen times | average ticket | half were made within, longest, took 20 min or more, tickets timed |
| Dishes sold | dishes sold | their money, and where costs are typed what they cost and what that leaves |
| Guests | guests | what they spent, points |
| Suggestions taken | suggested dishes added | what they were sold for |
| Waste | how many were wasted | at menu prices |

- **Two across on a phone, up to four on a wide screen**, every tile of a row as tall as its tallest.
- **Rows are filled evenly.** Five tiles where four fit are three and two, not four and one, and the tiles
  of a last row that is not full share its width.
- **Narrow tiles are set closer**, with a smaller figure, so the eight figures of Sales still stand on a
  phone's first screen (`how-much-fits.md`).
- **A long figure is written smaller, never cut**, on a tile and in a heading.
- **A heading keeps its name whole.** What a card came to stands beside the name while the name has two lines there
  with no word broken. Where it would not ("Comps and discounts" beside "$1,234.56" on a small phone, "Cooked, voided
  after" with a note), the figure goes under the name, at the card's right end where the other figures are.
- **Money to act on is in the colour of trouble**: "Still owed" on The day, when there is any.

**Voids and comps and Hours have no tiles.** Their four and three parts are what they are about, and each
part's heading already carries its total; tiles would say every figure twice. Today keeps its own first
card, which says the pace in a sentence.

## How far a figure moved is a tag

`ChangeTag`: "up 12%" on green, "down 2%" on red, with an arrow each way. Where less is the better figure
(a food cost) it is the other way round, and a kitchen's minutes are "2 min quicker" on green and "3 min
slower" on red. A figure that is neither better nor worse for being more (the hours worked, a table's time,
how many tickets) is on a plain ground whichever way it went, and so is "the same" and "nothing before".

**The words say which way.** The colour and the arrow only repeat them, so the tag reads the same to
somebody who cannot tell its green from its red, and in the dark. The rows inside a card keep their own
small coloured words, as they were (`ReportLine` in `lib/screens/span_report.dart`).

## A chart's bar is one bar

`MeterBar` (`lib/screens/grow_in.dart`): thick, round at both ends, from the front, as long as its share of
the room. The bars by day and by hour of Sales and hour by hour of Today (with the days before as the thin
one under it), the hours of The day, the bars of Kitchen times and the one under each dish of Dishes sold
are this bar.

- **In Kitchen times a bar is red where the average is late**, as before; the others are in the theme's
  colour, like every other chart.
- **They grow in once, as the page opens**, together, in half a second (`motion.md`, "A length grows in
  once"). A figure that is another one later is simply that length. On a device set to reduce motion they
  are whole from the first frame.
- A bar is drawn, not laid out: its box is as wide and as tall before it has grown as after.
- **What stands beside a bar is whole**: the names before the bars all have the room of the widest, the sums after
  them too, so the bars begin and end under each other. The bar is what gives way, down to 24; with letters so large
  that this is not enough (a small phone, twice their usual size) the name goes on in a second line, and a sum never.

## Good to know

- **Nothing moves by itself.** The cards, the tiles and the columns are where they are from the first
  frame. The one thing that moves is the bars as a page opens, and the open was asked for.
- **On a phone the tiles take more of the first screen** than the lines they replace. On Sales the eight
  figures are all still on it, and the Sales card under them starts five lines further down.
- **A report is still read top to bottom on a phone in the order it had.** On a tablet the second column
  holds what used to be further down, so less is scrolled for.
- **On paper nothing changed.** The day's printed report and the accountant's table are as they were.

## Not done

- Tiles that can be tapped (to the day or the list behind a figure). They say figures; the buttons under
  the cards open what they opened.
- A chart of more than bars (a line over the weeks, a ring of the kinds of order).
- Three columns on a very wide screen: a line of figures further than 640 from its words is not read with
  them.
- Contests, the notes for the shift, the manager's log, online orders and the sold-out board, which are
  lists to work in and not reports of figures.

## For developers

- `lib/screens/report_cards.dart`: `ReportCard` (`head`, `foot`), `ReportHeading` (`total`, `note`),
  `ReportPage` (`lead`, `first`, `second`, `single`, `foot`, `listKey`, `controller`; `wideFrom`,
  `columnAtMost`, `isWide`, `widthIn`), `ReportTop`, `ChangeTag` (`judged`, `lessIsBetter`), `FigureTile`
  (`headline`, `warn`, `before`, `change`), `FigureTiles` (`across`, `inARow`).
- `MeterBar` is beside `GrowIn` and `MeterFill` in `lib/screens/grow_in.dart`; `ReportPage` is the
  `GrowIn` its bars ask. `pairedBars` (`lib/screens/span_report.dart`) draws a bar with the thin one of the
  days before under it. A name, a bar and its figures in one row are a `BarRow` (same file), its names as wide as
  `barNamesWide` says.
- A new report is a `ReportPage` of `ReportCard`s with a `ReportHeading` each, and says its columns. It
  makes no card, heading, tile, tag or bar of its own (`one-look.md`).
- A screen's own keys are as they were, so a test finds a figure where it did: a tile carries the key its
  line had (`sales-net`, `kitchen-times-made-avg`, `dishes-total`), and the texts under it read in the
  order what it is, the figure, the tag, the figure before.
- The test font is as wide as it is tall, so tiles are much taller in a test than on a device. After
  `scrollUntilVisible` or `ensureVisible`, pump once before a tap is aimed.

## What is tested

`apps/pos_app/test/report_cards_test.dart`: how wide a page is at each width; one column in order on a
phone and two on a tablet, the tops level, with the lead and the foot across both; a card that grows moves
none of the other column; another order for one column; a page of one column in the middle of a wide
screen; two columns stopping at two columns' width; what stands over a page on the page's own edges at four
sizes; the bars of a page growing in once. A heading with and without a total, its note, a total that leaves the
name no room for its words and goes under it, one that is wider than a small phone and is written smaller there, and a
name of two words that takes its second line before its total goes under it. The rows with bars on sixteen widths, from
where the name needs two lines to where all of it is whole beside the bar. The tag's ground and words each way,
where less is better, where nothing is judged, with no arrow for words that are not "up" or "down", readable on its
ground in the light and in the dark, and in a box too narrow for it. How many tiles stand across and in each row; two
across on a phone with rows of one height; three and two on a tablet; the closer set; the headline's and the
trouble's colours in light and dark; the order a tile is read in; a long figure on a small phone with large type.

`grow_in_test.dart` holds the bar: its length, both heights, growing in its own box, a device set to reduce
motion, nothing, more than the whole, a sliver, and from the right. A report's own test reads its figures
from the tiles, the colour of a change from its tag and a bar's length from `MeterBar`
(`sales_report_test.dart`, `kitchen_times_test.dart`, `dishes_report_test.dart`, `cost_per_dish_test.dart`,
`waste_test.dart`); the others find their figures by the keys they had.
