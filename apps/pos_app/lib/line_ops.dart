/// Changing a line on the check, as the operations the backend needs: how many of a dish it holds, and
/// where it sits (its place and its course) after a drag.
///
/// Before the kitchen has a line, it simply changes. After, the kitchen is already cooking it: more of it
/// is a new line of the extra, held like any dish just added until the operator fires it; fewer is a void
/// of the line (a VOID ticket prints) and the rest sent again on the same ticket, in the line's place (a
/// comp on the line follows the rest). A void is the operator's word first: a reason from the location's
/// list and, where the location asks for one, a manager's PIN (voids.dart); [LineChange.voiding] puts them
/// on the void. Its place and its course are the check's business alone: a dish moves freely, sent or not,
/// and keeps its place on the ticket it went out on.
library;

import 'dart:convert';

import 'api.dart';
import 'check_order.dart';
import 'choosing.dart';
import 'menu.dart';
import 'money.dart';
import 'voids.dart' show VoidWord;

typedef Op = (String, Map<String, dynamic>);

class LineChange {
  const LineChange(this.ops, {this.newLineId, this.voidsFired = false});

  final List<Op> ops;

  /// The line this change adds, if it adds one: the screen prices it like the line it copies.
  final String? newLineId;

  /// The kitchen gets a VOID ticket: ask before sending.
  final bool voidsFired;

  bool get isEmpty => ops.isEmpty;

  /// The same change with [word] on its void: the reason picked, who is voiding and the manager's approval.
  LineChange voiding(VoidWord word) => LineChange(
    [
      for (final (kind, data) in ops)
        if (kind == 'void_line') (kind, {...data, ...word.toOp()}) else (kind, data),
    ],
    newLineId: newLineId,
    voidsFired: voidsFired,
  );
}

/// Whether [qty] of [request], with [note], is the dish of [line] as it stands: opened to be changed, looked at, and
/// closed with Update. The kitchen has it already, and would get a VOID and the same dish again. [groups] are the
/// dish's questions, for a line that does not say all of their answers ([fillUnsaid]). [was] is what one of it costs on
/// the check and [now] what it costs today, where they are known: at another price it is a change, as whoever pressed
/// Update has read.
bool isAsItWas(
  Line line,
  LineRequest request, {
  required int qty,
  required String note,
  required List<GroupDetail> groups,
  String? was,
  String? now,
}) {
  final asked = line.request;
  if (asked == null || qty != line.qty || note.trim() != line.note.trim()) return false;
  if (was != null && now != null && cents(was) != cents(now)) return false;
  final before = asked.copy();
  fillUnsaid(groups, before);
  // (in whatever order the choices were tapped)
  String said(LineRequest request) => jsonEncode({
    ...request.toJson(),
    'selections': [for (final one in request.selectionsJson()) jsonEncode(one)]..sort(),
  });
  return said(before) == said(request);
}

/// The operations that make `line` hold `qty`. Zero takes it off (a void once fired). On a check that is
/// not [coursed] (`Order.isCoursed`: a to-go order, a bar tab) the new line carries no course, whatever the
/// old one still does, and what is sent again goes with a fire of everything.
LineChange qtyChange(Line line, int qty, {required String Function() newId, bool coursed = true}) {
  if (!line.isActive || qty == line.qty || qty < 0) return const LineChange([]);
  final id = line.lineId;
  final course = coursed ? line.course : null;
  if (qty == 0) {
    return LineChange([
      ('void_line', {'line_id': id, if (line.fired) 'reason': 'void'}),
    ], voidsFired: line.fired);
  }
  if (!line.fired) {
    return LineChange([
      ('set_line', {'line_id': id, 'qty': qty}),
    ]);
  }
  final copy = newId();
  if (qty > line.qty) {
    return LineChange([('add_line', _copyOf(line, copy, qty - line.qty, course: course, more: true))], newLineId: copy);
  }
  return LineChange(
    [
      ('void_line', {'line_id': id, 'reason': 'fewer'}),
      ('add_line', _copyOf(line, copy, qty, course: course, replaces: true)),
      ('fire', {'course': course ?? '*'}),
    ],
    newLineId: copy,
    voidsFired: true,
  );
}

/// The operations that put `line` under `course` (null: none) at `rank`, after a drag on the check. Within
/// its course a line just takes its place; into another it takes the course with it. Sent to the kitchen or
/// not: a dish the kitchen has keeps its place on the ticket it went out on (nothing is voided or sent
/// again), and one it has not seen goes when its new course fires.
LineChange moveChange(Line line, {required String? course, required double rank}) {
  if (!line.isActive) return const LineChange([]);
  final id = line.lineId;
  if ((line.course ?? '') == (course ?? '')) {
    if (rank == line.rank) return const LineChange([]);
    return LineChange([
      ('set_line', {'line_id': id, 'rank': rank}),
    ]);
  }
  return LineChange([
    ('set_line', {'line_id': id, 'course': course, 'rank': rank}),
  ]);
}

/// The operations that put a to-go order's `line` in `bag` (null: in none) at `rank`, after a drag on a
/// check listed by bag (bags.dart). Within its bag a line just takes its place. Sent to the kitchen or not:
/// nothing is voided or sent again, the cooks make the dish the same, and the hub tells the takeout station
/// which bag it goes in now.
LineChange bagChange(Line line, {required int? bag, required double rank}) {
  if (!line.isActive) return const LineChange([]);
  final id = line.lineId;
  if (line.seat == bag) {
    if (rank == line.rank) return const LineChange([]);
    return LineChange([
      ('set_line', {'line_id': id, 'rank': rank}),
    ]);
  }
  return LineChange([
    ('set_line', {'line_id': id, 'seat': bag, 'rank': rank}),
  ]);
}

/// The operations a drop on the check sends: each line in hand to the course (or, on a check listed by bag,
/// the bag) and the rank it lands at, then, where the lines around them had left no room, each line that
/// moves down to make it ([Drop.shifted]): its rank alone, it stays under its own course and in its own bag.
/// On a check that is not [coursed] (`Order.isCoursed`) and not listed by bag there is one heading and
/// nothing to change but the place: a line takes its rank, and nothing is said of a course.
List<Op> dropOps(Drop drop, {required bool bagged, bool coursed = true}) => [
  for (final (i, line) in drop.lines.indexed)
    if (bagged)
      ...bagChange(line, bag: int.tryParse(drop.course ?? ''), rank: drop.ranks[i]).ops
    else
      ...moveChange(line, course: coursed ? drop.course : line.course, rank: drop.ranks[i]).ops,
  for (final (line, rank) in drop.shifted) ...moveChange(line, course: line.course, rank: rank).ops,
];

/// A new line of `qty` of the dish; [replaces] when it takes the line's place, [more] when it adds to it.
/// The hub is told what it is more of: it counts these when a screen that has not seen them yet says how many
/// there are to be (docs/voids.md, "More of a dish the kitchen has").
Map<String, dynamic> _copyOf(
  Line line,
  String id,
  int qty, {
  required String? course,
  bool replaces = false,
  bool more = false,
}) => {
  'line_id': id,
  'item': line.item,
  'qty': qty,
  'seat': ?line.seat,
  'course': ?course,
  if (replaces) 'replaces': line.lineId,
  if (more) ...{'more_of': line.lineId, 'checks': ?line.checks}, // of a split table: paid where that one is
  if (line.note.isNotEmpty) 'note': line.note,
  if (line.request != null) 'request': line.request!.toJson(),
};
