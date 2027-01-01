import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/sheet.dart';
import 'package:pos_app/screens/theme.dart';

/// A sheet from the foot of the screen (docs/one-look.md): one width, one way to open it, and something of the
/// screen left over it to close it on.
void main() {
  /// Opens a sheet in a window of [size] and gives back the paper it is drawn on.
  Future<Rect> opened(WidgetTester tester, Size size, Widget child, {double? width}) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SizedBox()); // (the one before is closed with its screen)
    await tester.pumpWidget(
      MaterialApp(
        theme: PosTheme.light(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => unawaited(
                width == null
                    ? showSheet<void>(context, builder: (_) => child)
                    : showSheet<void>(context, width: width, builder: (_) => child),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    return tester.getRect(find.descendant(of: find.byType(BottomSheet), matching: find.byType(Material)).first);
  }

  const words = Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [Text('A8')],
  );

  testWidgets('is as wide as a phone, and 640 on a tablet and a Mac, however short its words', (tester) async {
    for (final (size, width) in const [
      (Size(320, 568), 320.0),
      (Size(390, 844), 390.0),
      (Size(844, 390), 640.0),
      (Size(820, 1180), 640.0),
      (Size(1440, 900), 640.0),
    ]) {
      final paper = await opened(tester, size, words);
      expect((paper.width, paper.bottom), (width, size.height), reason: '$size');
      expect(paper.center.dx, size.width / 2, reason: '$size');
      expect(tester.getTopLeft(find.text('A8')).dx, paper.left, reason: '$size');
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('one that says how wide it is has that width, and a phone all of its own', (tester) async {
    expect((await opened(tester, const Size(1440, 900), words, width: 440)).width, 440);
    expect((await opened(tester, const Size(390, 844), words, width: 440)).width, 390);
  });

  testWidgets('is as tall as what is in it, and leaves a strip over a long one, where a tap closes it', (tester) async {
    final short = await opened(tester, const Size(390, 844), words);
    expect(short.height, lessThan(100));

    final rows = SingleChildScrollView(
      child: Column(children: [for (var n = 1; n <= 40; n++) SizedBox(height: 48, child: Text('Row $n'))]),
    );
    for (final size in const [Size(390, 844), Size(844, 390), Size(320, 568)]) {
      final long = await opened(tester, size, rows);
      expect(long.top, overSheet, reason: '$size');
      // the last row is reached
      await tester.ensureVisible(find.text('Row 40'));
      await tester.pumpAndSettle();
      expect(find.text('Row 40').hitTestable(), findsOneWidget, reason: '$size');
      expect(tester.takeException(), isNull);
      await tester.tapAt(Offset(size.width / 2, long.top / 2));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing, reason: '$size');
    }
  });

  test('every sheet of the app is opened by showSheet', () {
    final others = [
      for (final file in Directory('lib').listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.dart') && !file.path.endsWith('/sheet.dart'))
          if (RegExp(r'\bshow(Modal)?BottomSheet\b').hasMatch(file.readAsStringSync())) file.path,
    ];
    expect(others, isEmpty);
  });
}
