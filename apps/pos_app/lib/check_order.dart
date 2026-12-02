/// The check as the order screen lays it out: a header per course and the lines under each, in rank order,
/// and where lines land when one is held and let go on another row (with any picked up to go along).
library;

import 'api.dart';
import 'coursing.dart';
import 'takeout.dart' show clockTime;

/// A row of the check: a course's header, or a line under one.
sealed class CheckRow {
  const CheckRow();

  /// Tells the rows apart: `course:<id>` for a header, `line:<line id>` for a line.
  String get rowId;
}

class CourseRow extends CheckRow {
  const CourseRow({required this.id, required this.name, required this.state, this.sentMs, this.bag});

  @override
  String get rowId => bag == null ? 'course:$id' : 'bag:$bag';

  /// The course id; empty for lines with no course (or the one group while coursing is off). On a to-go
  /// order that leaves in bags (bags.dart) the headers are its bags, and this is the bag's number in
  /// words, empty for the dishes in no bag.
  final String id;
  final String name;

  /// The bag this header is for, on a to-go order that leaves in bags: its number, 0 for the dishes in no
  /// bag. Null for a course's header.
  final int? bag;

  /// held, fired, "N to fire", or empty when nothing is under it.
  final String state;

  /// When the course went to the kitchen: the first of its dishes to be sent ([sentOf]). Null while none
  /// was, and from a hub that does not say when.
  final int? sentMs;
}

class LineRow extends CheckRow {
  const LineRow(this.line, {required this.course, required this.courseState, this.sentMs});

  @override
  String get rowId => 'line:${line.lineId}';

  final Line line;

  /// The course it is listed under (empty for none) and that course's state.
  final String course;
  final String courseState;

  /// When this dish was sent, for a dish that says so itself: one that went a minute or more after its
  /// course's header says ([sentApart]). Null for a dish that went when the header says, and one not sent.
  final int? sentMs;
}

/// The rows of a check in service order. With coursing on, every course the location serves is listed,
/// empty or not, so a line can be dragged into any of them; a course no longer on the list follows, by its
/// id, then the lines with no course. With coursing off the check is one group, "Items". Under each header
/// the lines come by rank: the order they were added, until a drag moves one.
///
/// A check that is not coursed (`Order.isCoursed`: a to-go order, a bar tab) is one group, "Items",
/// whatever the location serves its tables and whatever a dish of it still carries from before that rule.
/// [coursed] says it for a screen that knows better than the order it holds (one whose read is on its way).
List<CheckRow> checkRows(Order order, Coursing coursing, {bool? coursed}) {
  final shown = order.shownLines..sort(_byRank);
  if (!(coursed ?? order.isCoursed)) return shown.isEmpty ? const [] : _group('', 'Items', shown);
  final known = [for (final c in coursing.courses) c.id];
  final ids = [if (coursing.enabled) ...known];
  for (final line in shown) {
    final id = line.course ?? '';
    if (!ids.contains(id)) ids.add(id);
  }
  int place(String id) {
    final i = known.indexOf(id);
    return i < 0 ? known.length : i;
  }

  final ordered = [...ids]..sort((a, b) => place(a).compareTo(place(b))); // a stable sort: unknown ids keep their order
  return [
    for (final id in ordered)
      ..._group(id, id.isEmpty ? (coursing.enabled ? 'No course' : 'Items') : coursing.nameOf(id), [
        for (final l in shown)
          if ((l.course ?? '') == id) l,
      ]),
  ];
}

/// One header and the lines under it.
List<CheckRow> _group(String id, String name, List<Line> lines) {
  final state = courseState(lines);
  final sent = sentOf(lines);
  return [
    CourseRow(id: id, name: name, state: state, sentMs: sent),
    for (final l in lines)
      LineRow(l, course: id, courseState: state, sentMs: l.isActive && sentApart(l.sentMs, sent) ? l.sentMs : null),
  ];
}

int _byRank(Line a, Line b) {
  final byRank = a.rank.compareTo(b.rank);
  return byRank != 0 ? byRank : a.lineId.compareTo(b.lineId);
}

/// What a header says of the dishes under it: held, fired, "N to fire", or nothing with none under it.
String courseState(List<Line> lines) {
  if (lines.isEmpty) return '';
  final active = lines.where((l) => l.isActive);
  final waiting = active.where((l) => !l.fired).length;
  if (waiting == 0) return 'fired';
  return waiting == active.length ? 'held' : '$waiting to fire';
}

/// When the dishes under one header went to the kitchen: the first of them to be sent, which is the wait
/// a guest asks about. The dishes still on the check count; a header with only voids under it says when
/// the first of those went. Null while nothing was sent, and from a hub that does not say when.
int? sentOf(List<Line> lines) {
  int? first(Iterable<Line> of) {
    int? at;
    for (final line in of) {
      final sent = line.sentMs;
      if (sent != null && (at == null || sent < at)) at = sent;
    }
    return at;
  }

  return first(lines.where((l) => l.isActive)) ?? first(lines);
}

/// Whether a dish sent at [lineMs] says its own time under a header that says [courseMs]: it went a minute
/// or more later (a dish added after the course was sent), so the header's time is not its own.
bool sentApart(int? lineMs, int? courseMs) =>
    lineMs != null && courseMs != null && lineMs - courseMs >= Duration.millisecondsPerMinute;

/// "sent 18:42" for a dish or a course the kitchen got at [sentMs]. With the time it is now ([nowMs], on
/// an open check) it also says how long ago: "sent 18:42, 23 min ago", "just now" within the first minute,
/// hours past two of them ("2 h 5 min ago"). The times are whole minutes on the clock: 18:42 seen at 19:05
/// is 23 minutes, whatever the seconds, so the words add up with the clock on the screen.
String sentWords(int sentMs, {int? nowMs}) {
  final at = 'sent ${clockTime(sentMs)}';
  if (nowMs == null) return at;
  const minute = Duration.millisecondsPerMinute;
  final ago = nowMs ~/ minute - sentMs ~/ minute;
  if (ago < 1) return '$at, just now';
  if (ago < 120) return '$at, $ago min ago';
  final (hours, minutes) = (ago ~/ 60, ago % 60);
  return minutes == 0 ? '$at, $hours h ago' : '$at, $hours h $minutes min ago';
}

/// Where the lines in hand land: the course they go under, the row the first of them takes, and the lines
/// themselves (the one held, then the ones picked up to go along, as stacked) with a rank each.
class Drop {
  const Drop({
    required this.course,
    required this.at,
    required this.lines,
    required this.ranks,
    this.shifted = const [],
  });

  /// The course they land in; null for none. On a check listed by bag (bags.dart) it is the bag they land
  /// in, its number in words, and null is no bag.
  final String? course;

  /// The row the first of them takes, counted among the rows that stay.
  final int at;

  /// The lines, in the order they are stacked.
  final List<Line> lines;

  /// A rank each, in the same order.
  final List<double> ranks;

  /// The lines that stay and take a new rank to make room, each with the rank it takes: none unless the
  /// two lines around the room left no rank between them ([noRoom]). Never a voided line.
  final List<(Line, double)> shifted;
}

/// Where the line [held] lands, with the lines [picked] up while it was held, when the stack is let go
/// before the [at]-th of the rows that stay (counted among the rows not in hand): the course whose header
/// is above that room, and ranks between the lines around it there. Let go above the first header, they go
/// to the top of the first course. They land as stacked: the held line first, then the others in the order
/// they were picked up.
Drop dropOf(List<CheckRow> rows, {required String held, List<String> picked = const [], required int at}) {
  final byId = {
    for (final row in rows)
      if (row is LineRow) row.line.lineId: row.line,
  };
  final lines = [
    for (final id in [held, ...picked]) ?byId[id],
  ];
  final moving = {for (final line in lines) line.lineId};
  final kept = [
    for (final row in rows)
      if (row is! LineRow || !moving.contains(row.line.lineId)) row,
  ];
  var slot = at.clamp(0, kept.length);
  final ranks = [for (final line in lines) line.rank];
  if (lines.isEmpty) return Drop(course: null, at: slot, lines: lines, ranks: ranks);
  var head = slot - 1;
  while (head >= 0 && kept[head] is! CourseRow) {
    head--;
  }
  if (head < 0) {
    head = kept.indexWhere((r) => r is CourseRow);
    if (head < 0) return Drop(course: lines.first.course, at: slot, lines: lines, ranks: ranks);
    slot = head + 1;
  }
  final course = (kept[head] as CourseRow).id;
  final above = slot - 1 > head ? (kept[slot - 1] as LineRow).line : null;
  final below = slot < kept.length && kept[slot] is LineRow ? (kept[slot] as LineRow).line : null;
  final (placed, shifted) = above != null && below != null && noRoom(above.rank, below.rank)
      ? _makeRoom(
          [
            for (final row in kept)
              if (row is LineRow) row.line,
          ]..sort(_byRank),
          above,
          below,
          lines.length,
        )
      : (ranksBetween(above?.rank, below?.rank, ranks), const <(Line, double)>[]);
  return Drop(course: course.isEmpty ? null : course, at: slot, lines: lines, ranks: placed, shifted: shifted);
}

/// Ranks for [n] lines let go between [above] and [below], two lines that leave no room between them
/// ([noRoom]), and the lines that stay but take a new rank to make that room. [staying] is every line that
/// stays, in the check's own order (rank, then id) whatever course or bag each is under, so every line
/// keeps its place among the others wherever the check is listed another way.
///
/// A voided line cannot take a new rank (the hub changes nothing on a void), so it is a wall the others
/// are fitted against, never carried past:
///
/// 1. Down the check. The lines in hand go one apart past [above], and [below] and the lines after it move
///    down, one apart, until a line already stands that far down. Where a voided line stands in the way,
///    the lines in hand and the ones before the void are spread evenly between [above] and it instead.
/// 2. Up the check, where there is no room that way (a voided line right under the gap): [above] and the
///    lines before it move up, one apart, until a line already stands that far up, and the lines in hand go
///    just before [below]; spread evenly after a voided line that stands in the way there.
/// 3. Voided lines both ways with no room between them: the lines go down the check as in 1, past the
///    void. The dishes still on the check are in the right order; the void lists a little early.
(List<double>, List<(Line, double)>) _makeRoom(List<Line> staying, Line above, Line below, int n) {
  final from = staying.indexWhere((l) => l.lineId == below.lineId);
  final down = <Line>[];
  Line? wall;
  for (final line in staying.skip(from)) {
    if (line.rank >= above.rank + n + 1 + down.length) break;
    if (!line.isActive) {
      wall = line;
      break;
    }
    down.add(line);
  }
  if (wall == null) return _oneApart(above.rank, n, down);
  if (_fits(above.rank, wall.rank, n + down.length)) {
    final step = (wall.rank - above.rank) / (n + down.length + 1);
    return (
      [for (var i = 0; i < n; i++) above.rank + step * (i + 1)],
      [for (final (j, line) in down.indexed) (line, above.rank + step * (n + 1 + j))],
    );
  }

  final to = staying.indexWhere((l) => l.lineId == above.lineId);
  final up = <Line>[]; // the nearest first: [above], then the line before it
  Line? ceiling;
  for (final line in staying.take(to + 1).toList().reversed) {
    if (line.rank <= below.rank - n - 1 - up.length) break;
    if (!line.isActive) {
      ceiling = line;
      break;
    }
    up.add(line);
  }
  if (ceiling == null) {
    return (
      [for (var i = 0; i < n; i++) below.rank - n + i],
      [for (final (j, line) in up.indexed) (line, below.rank - n - 1 - j)],
    );
  }
  if (_fits(ceiling.rank, below.rank, n + up.length)) {
    final step = (below.rank - ceiling.rank) / (n + up.length + 1);
    return (
      [for (var i = 0; i < n; i++) ceiling.rank + step * (up.length + 1 + i)],
      [for (final (j, line) in up.indexed) (line, ceiling.rank + step * (up.length - j))],
    );
  }

  // walled in both ways: past the voided lines after all
  final active = <Line>[];
  for (final line in staying.skip(from)) {
    if (line.rank >= above.rank + n + 1 + active.length) break;
    if (line.isActive) active.add(line);
  }
  return _oneApart(above.rank, n, active);
}

/// [n] lines one apart past [rank], then [after], the lines that follow them, one apart again.
(List<double>, List<(Line, double)>) _oneApart(double rank, int n, List<Line> after) =>
    ([for (var i = 0; i < n; i++) rank + 1 + i], [for (final (j, line) in after.indexed) (line, rank + n + 1 + j)]);

/// Whether [count] lines fit between two ranks with room left between every two of them ([noRoom]).
bool _fits(double low, double high, int count) => (high - low) / (count + 1) >= _least;

/// The least two ranks may be apart and still have room between them.
const _least = 1e-9;

/// Where the row at [from] lands, on its own, when it is let go at [to], counted among the other rows.
({String? course, double rank}) placement(List<CheckRow> rows, int from, int to) {
  final drop = dropOf(rows, held: (rows[from] as LineRow).line.lineId, at: to);
  return (course: drop.course, rank: drop.ranks.single);
}

/// Whether two neighbours leave no rank between them to give a line let go there: they are at one rank (two
/// screens each added a dish after the same last one), so close that halving the room again and again has
/// all but used it up, or the wrong way round (the one below ranked before the one above, which no rank
/// lies between). A rank is a `double`, and room that is halved every time a dish is let go in the same
/// place is gone after some fifty times; long before that, lines move to make room ([Drop.shifted]).
bool noRoom(double before, double after) => after - before < _least;

/// Ranks for lines let go between two neighbours, in order: spread evenly between the two, one apart past
/// the only one there is, or, with no neighbour at all, the first line's own rank (from [keep], the lines'
/// ranks now) and the rest one apart after it. Between two that leave no room ([noRoom]) they go one apart
/// past the first as well; [dropOf], which knows the lines around them, says which lines move to make that
/// room and fits them against a voided line where one is in the way.
List<double> ranksBetween(double? before, double? after, List<double> keep) {
  final n = keep.length;
  if (n == 0) return const [];
  if (before == null && after == null) return [for (var i = 0; i < n; i++) keep.first + i];
  if (before == null) return [for (var i = 0; i < n; i++) after! - n + i];
  if (after == null || noRoom(before, after)) return [for (var i = 0; i < n; i++) before + 1 + i];
  return [for (var i = 0; i < n; i++) before + (after - before) * (i + 1) / (n + 1)];
}
