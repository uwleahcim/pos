import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/print_sizes.dart';

/// Picks a step on a size slider of the layout editor (`size-slider:<id>`, `mod-size-slider:<id>`) with a
/// tap where that step is on its track, as a finger would. The slider must be on the screen, and stop at
/// every step of the scale.
Future<void> pickSize(WidgetTester tester, String slider, String step) async {
  final found = find.byKey(ValueKey(slider));
  final stops = tester.widget<Slider>(found).divisions!;
  expect(stops, textSteps.length - 1, reason: 'the slider stops at every step');
  final box = tester.getRect(found);
  const side = 16.0; // the room the slider keeps at each end of its track
  final place = textSteps.indexWhere((one) => one.name == step);
  await tester.tapAt(Offset(box.left + side + (box.width - 2 * side) * place / stops, box.center.dy));
  await tester.pumpAndSettle();
}
