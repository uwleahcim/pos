import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/dish_names.dart';
import 'package:pos_app/screens/theme.dart';

import 'every_box.dart';
import 'every_look.dart';
import 'hub.dart';
import 'opens_test.dart' show standingOn, until;

/// What a tap opens comes in one go (docs/nothing-shifts.md, "What a tap opens").
///
/// Every box and question of `every_box.dart`, and every scene of `every_look.dart` that is opened by a tap, is
/// opened the way a finger does it, on a hub that takes a tenth of a second for each answer, and every frame is looked
/// at. What the tap itself moves was asked for. What stands there then may not stand elsewhere once the hub has
/// answered: the finger is on its way to it.

/// Time goes by a hundredth of a second at a time while a call is out, and just after a tap; every frame that is drawn
/// is looked at while [near] is there.
class EveryFrame extends AutomatedTestWidgetsFlutterBinding {
  EveryFrame._() {
    addPersistentFrameCallback((_) => _drawn = true);
  }
  static final it = EveryFrame._();

  static const step = Duration(milliseconds: 10);

  /// How long what a tap moves may take. The device is set to reduce motion, which leaves a twentieth of it.
  static const _asked = 40;

  Near? near;
  int _sinceTap = 0;
  bool _drawn = false;
  bool scrolled = false;
  Map<String, Rect> _had = {};

  /// In how many pictures something stood elsewhere.
  int times = 0;

  /// What stood somewhere else a moment later with nobody having touched anything, each as one line.
  final moved = <String, String>{};

  void watch(Near hub) {
    near = hub;
    _sinceTap = _asked + 1;
    _had = {};
    times = 0;
    moved.clear();
  }

  @override
  void handlePointerEventForSource(
    PointerEvent event, {
    TestBindingEventSource source = TestBindingEventSource.device,
  }) {
    _sinceTap = 0;
    super.handlePointerEventForSource(event, source: source);
  }

  @override
  Future<void> pump([Duration? duration, EnginePhase newPhase = EnginePhase.sendSemanticsUpdate]) async {
    var left = duration ?? Duration.zero;
    if (near == null) return super.pump(left, newPhase);
    while (left > step && (near!.out > 0 || _sinceTap <= _asked)) {
      await super.pump(step, newPhase);
      _look(step);
      left -= step;
    }
    await super.pump(left, newPhase);
    _look(left);
  }

  void _look(Duration since) {
    _sinceTap += since.inMilliseconds;
    if (!_drawn) return;
    _drawn = false;
    final now = standingOn(rootElement!).places;
    final asked = scrolled || _sinceTap <= _asked;
    scrolled = false;
    if (!asked) {
      final screen = Offset.zero & platformDispatcher.views.first.physicalSize;
      var any = false;
      for (final MapEntry(key: id, value: here) in now.entries) {
        final before = _had[id];
        if (before == null || (!before.overlaps(screen) && !here.overlaps(screen))) continue;
        final by = here.topLeft - before.topLeft;
        if (by.dx.abs() < 0.6 && by.dy.abs() < 0.6) continue;
        any = true;
        moved[id] =
            'from ${before.left.round()},${before.top.round()} to ${here.left.round()},${here.top.round()}, '
            '$_sinceTap ms after the tap';
      }
      if (any) times++;
    }
    _had = now;
  }
}

/// What is typed, and moves what is under the box a line further down as a second line is begun, or puts what was found
/// in the place of the rest: no tap, and asked for.
const _typed = {'Settings, a line that is no address', 'leaving what was not saved', 'the menu, a dish looked for'};

/// A dish that asks for its size or for what is in it: its tray stands under the menu, which makes room for it. The tap
/// asked for that; it comes in one picture, with every question in it, and nothing moves again.
const _makesRoom = {'the menu, a dish that asks for its size', 'the menu, a dish that asks what is in it'};

/// Opens [scene] at [look], as a finger does, and gives back what moved once its last tap was through.
Future<List<String>> openedByATap(WidgetTester tester, Scene scene, Look look) async {
  final near = Near()..took = (_) => Duration.zero;
  final t = await terminal(tester, near: near);
  tester.view.physicalSize = look.size;
  tester.platformDispatcher
    ..textScaleFactorTestValue = look.type
    ..accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  scene.fill?.call(t.hub);
  await until(tester, t.api.health());
  await tester.pumpWidget(
    MaterialApp(
      key: ValueKey('${scene.name} ${look.name}'),
      theme: PosTheme.light(),
      builder: (context, child) => NotificationListener<ScrollNotification>(
        onNotification: (_) => EveryFrame.it.scrolled = true,
        child: DishLanguage(chinese: scene.chinese, child: child!),
      ),
      home: scene.screen(t),
    ),
  );
  await rest(tester);
  near.took = (_) => const Duration(milliseconds: 100);
  EveryFrame.it.watch(near);
  await scene.then!(tester);
  EveryFrame.it.near = null;
  final shown = scene.shows == null || find.textContaining(scene.shows!).evaluate().isNotEmpty;
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 3));
  final once = _makesRoom.contains(scene.name) && EveryFrame.it.times == 1;
  return [
    if (!shown) 'does not show "${scene.shows}"',
    if (!once)
      for (final MapEntry(key: what, value: how) in EveryFrame.it.moved.entries) '$what: $how',
  ];
}

void main() {
  EveryFrame.it;
  for (final look in [phone, tabletSide]) {
    testWidgets('what a tap opens comes in one go: ${look.name}', (tester) async {
      final found = <String, List<String>>{};
      // (the questions on the phone alone: most of them ask the hub for nothing)
      for (final scene in [...scenes, ...boxes, if (look == phone) ...questions]) {
        if (scene.then == null || _typed.contains(scene.name)) continue;
        final off = await openedByATap(tester, scene, look);
        if (off.isNotEmpty) found[scene.name] = off;
      }
      keep('boxes open, ${look.name}', found);
      expect(found, isEmpty, reason: listed(found));
    });
  }
}
