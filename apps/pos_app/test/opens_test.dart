import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/dish_names.dart';
import 'package:pos_app/screens/theme.dart';

import 'every_look.dart';
import 'hub.dart';

/// How every screen opens (docs/nothing-shifts.md, "How a screen opens").
///
/// The other tests answer a screen at once, before its first frame, so none of them saw what a finger meets on
/// the restaurant's network: a screen that stands there for a moment as it is before the hub has said anything,
/// and then steps into place. Here an answer takes 10 ms, every screen of `every_look.dart` is opened on a phone
/// and on a tablet on its side, and every frame is looked at until the last answer is there. Nothing that stands
/// there may stand elsewhere a moment later, and no words may be said that turn out not to be so.

/// Words that stand for the time a screen reads and go with its answers, alone in the middle of the page or in
/// the place of what is asked for: they say that something is on its way, and nothing about the restaurant.
const whileReading = {
  'Check', // (a phone's tab of the check: its sum follows, in the room it has from the start)
};

/// Words that are so all along, and give their line to what an answer has to say, which takes no more room: what a
/// name is made of, until the hub has a screen of that name; what a report is about, until its number is there;
/// that this device is being asked, on the one page that is there before anybody has answered.
const givesWay = {
  'Letters and digits, unique per terminal, e.g. bar1 or ipad3',
  'What is sold out, and what has a number left',
  'Asking this device how its brightness is set…',
};

/// What moves as it comes, on purpose: the screens nobody works at. The guest display fades from its welcome to
/// an order (`pos-look-and-feel`, round 6: a watched screen may move).
const watched = {'the guest display', 'the guest display with an order'};

/// What stands on the screen: every line of words, and where each piece is that has words or a key of its own
/// (one that stands there twice has no place to compare).
({Set<String> words, Map<String, Rect> places}) standing(WidgetTester tester) =>
    standingOn(tester.binding.rootElement!);

/// [standing], of all that is drawn under [root].
({Set<String> words, Map<String, Rect> places}) standingOn(Element root) {
  final words = <String>{};
  final places = <String, Rect>{};
  final twice = <String>{};
  void add(String id, RenderObject? at) {
    if (at is! RenderBox || !at.attached || !at.hasSize) return;
    if (places.containsKey(id)) {
      twice.add(id);
      return;
    }
    places[id] = MatrixUtils.transformRect(at.getTransformTo(null), Offset.zero & at.size);
  }

  void visit(Element element) {
    final widget = element.widget;
    if (!_drawn(element)) return;
    if (widget is RichText) {
      final line = widget.text.toPlainText();
      final icon = line.runes.length == 1 && line.runes.first >= 0xe000;
      if (line.trim().isEmpty || icon) return;
      words.add(line);
      return add('"$line"', element.renderObject);
    }
    if (widget.key case ValueKey<String>(:final value)) add('#$value', element.renderObject);
    element.debugVisitOnstageChildren(visit);
  }

  root.debugVisitOnstageChildren(visit);
  places.removeWhere((id, _) => twice.contains(id));
  return (words: words, places: places);
}

/// Whether anybody sees [element]: not what is laid out and left undrawn, and not yet what is still growing out
/// of nothing (a floating button, or a message at the foot, that comes in is motion, not a step aside).
bool _drawn(Element element) {
  if (element.widget case ScaleTransition(:final scale) when scale.value != 1) return false;
  if (element.widget case SnackBar(:final animation?) when !animation.isCompleted) return false;
  if (element is! RenderObjectElement) return true;
  final drawn = element.renderObject;
  if (drawn is RenderOpacity) return drawn.opacity > 0;
  if (drawn is RenderAnimatedOpacity) return drawn.opacity.value > 0;
  return element.widget is! Visibility;
}

/// What this terminal holds by the time somebody opens a screen on it: it is on its hub, and the home screen
/// under every other one has read what it is drawn by, the checks and how the location takes an order. (What it
/// is like before that is home_opens_test.dart's.)
Future<void> homeHasRead(Terminal t) => Future.wait([
  t.api.health(),
  t.api.listOrders(status: 'open'),
  t.api.coursing(),
  t.api.seats(),
  t.api.quotes(),
  t.api.allergens(),
  t.api.waitlist(),
  t.api.reservations(),
  t.api.shipday(),
  t.api.onlineStatus(),
  t.api.staff(),
]);

/// Time goes by, a hundredth of a second at a time, until [read] is done.
Future<void> until(WidgetTester tester, Future<void> read) async {
  var done = false;
  unawaited(read.then((_) => done = true));
  while (!done) {
    await tester.pump(const Duration(milliseconds: 10));
  }
}

/// Opens [scene] at [look] and gives back what moved and what was said for a moment only, each as one line.
/// [before] is what the terminal has read by then.
Future<List<String>> opened(
  WidgetTester tester,
  Scene scene,
  Look look, {
  Future<void> Function(Terminal t) before = homeHasRead,
}) async {
  const frame = Duration(milliseconds: 10);
  final near = Near()..took = (_) => frame;
  final t = await terminal(tester, near: near);
  tester.view.physicalSize = look.size;
  tester.platformDispatcher.textScaleFactorTestValue = look.type;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  scene.fill?.call(t.hub);
  final page = scene.screen(t); // (made first: some of them say which key this device holds, and a hub may ask for it)
  await until(tester, before(t));
  await tester.pumpWidget(
    MaterialApp(
      key: ValueKey('${scene.name} ${look.name}'),
      theme: PosTheme.light(),
      builder: (context, child) => DishLanguage(chinese: scene.chinese, child: child!),
      home: page,
    ),
  );
  final moved = <String, String>{};
  final said = <String, (int, int)>{}; // the first and the last moment each line of words stood there
  var had = <String, Rect>{};
  final screen = Offset.zero & look.size;
  var at = 0;
  for (; at <= 1000 && (at == 0 || near.out > 0 || tester.binding.hasScheduledFrame); at += 10) {
    if (at > 0) await tester.pump(frame);
    final now = standing(tester);
    for (final words in now.words) {
      said[words] = (said[words]?.$1 ?? at, at);
    }
    for (final MapEntry(key: id, value: here) in now.places.entries) {
      final before = had[id];
      if (before == null || (!before.overlaps(screen) && !here.overlaps(screen))) continue;
      final by = here.topLeft - before.topLeft;
      if (by.dx.abs() < 0.6 && by.dy.abs() < 0.6) continue;
      moved['$id, after $at ms'] = 'from ${_where(before)} to ${_where(here)}';
    }
    had = now.places;
  }
  final last = at - 10;
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 3));
  return [
    for (final MapEntry(key: what, value: how) in moved.entries) '$what: $how',
    for (final MapEntry(key: words, value: (first, end)) in said.entries)
      if (end < last && !whileReading.contains(words) && !givesWay.contains(words))
        '"$words" is said for a moment, from $first to $end ms',
  ];
}

String _where(Rect at) => '${at.left.round()},${at.top.round()}';

void main() {
  for (final look in [phone, tabletSide]) {
    testWidgets('nothing on a screen steps aside as it opens: ${look.name}', (tester) async {
      final found = <String, List<String>>{};
      for (final scene in scenes) {
        if (watched.contains(scene.name)) continue;
        final off = await opened(tester, scene, look);
        if (off.isNotEmpty) found[scene.name] = off;
      }
      keep('opens, ${look.name}', found);
      expect(found, isEmpty, reason: listed(found));
    });
  }
}
