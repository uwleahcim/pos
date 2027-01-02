import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/keeps_its_taps.dart';

/// The gray buttons on a row or a card that is tapped itself which would hand a tap on to it, as Flutter does
/// (docs/a-second-tap.md, "A button that is gray"). Each as one line, by what it is called.
List<String> grayOnWhatIsTapped(WidgetTester tester) {
  bool gray(Widget it) => switch (it) {
    ButtonStyleButton(:final onPressed) || FloatingActionButton(:final onPressed) => onPressed == null,
    // (a chip that is no button at all says so; the words of one are the card's)
    RawChip(:final tapEnabled, :final onPressed, :final onSelected) =>
      tapEnabled && onPressed == null && onSelected == null,
    _ => false,
  };
  bool tapped(Widget it) => switch (it) {
    InkResponse(:final onTap) || GestureDetector(:final onTap) => onTap != null,
    _ => false,
  };

  final found = <String>{};
  for (final button in find.byWidgetPredicate(gray).evaluate()) {
    Element? on;
    button.visitAncestorElements((up) {
      if (on == null) {
        if (tapped(up.widget)) on = up;
        return true;
      }
      // (what takes its tap may be what was put there for that)
      if (up.widget is! KeepsItsTaps) found.add(_called(button));
      return false;
    });
  }
  return [for (final name in found) 'gray, "$name" hands its tap on to what it lies on'];
}

/// What a button says, or else its tooltip.
String _called(Element button) {
  String? words, tip;
  void look(Element it) {
    if (it.widget case RichText(:final text)) words ??= text.toPlainText();
    if (it.widget case Tooltip(:final message)) tip ??= message;
    it.visitChildElements(look);
  }

  look(button);
  return tip ?? words ?? '${button.widget.key ?? button.widget.runtimeType}';
}
