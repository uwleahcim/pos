import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/expressive.dart';
import 'package:pos_app/screens/location_settings_screen.dart';

import 'hub.dart';
import 'location_rows.dart';
import 'reading_nothing_failed_test.dart' show Slow, slowTerminal;

/// How the Location page asks for what it shows, and what a row says meanwhile (docs/location-settings.md,
/// "How the page is read"). It asked for its forty settings one after another and drew each as it came: for
/// three seconds on a quick network and seven on a slow one, rows said "The hub has not answered about …
/// (an older hub: update it)" of a hub that had not been asked yet, and moved as their answers came in.

/// Without these there is no page: they are asked for before all the others.
const _first = {'/settings/coursing', '/settings/quotes', '/settings/desk_phones'};

/// Each row of the page with what it says under its name.
Map<String, String?> _lines(WidgetTester tester) => {
  for (final row in tester.widgetList<ListTile>(find.byType(ListTile)))
    if (row.key case ValueKey(:final String value))
      value: switch (row.subtitle) {
        Text(:final data) => data,
        _ => null,
      },
};

/// How far down each of those rows stands.
Map<String, double> _tops(WidgetTester tester) => {
  for (final row in _lines(tester).keys) row: tester.getTopLeft(find.byKey(ValueKey(row))).dy,
};

/// The page opened on a hub that keeps back its answers to what [held] picks. [holds] is what the PIN that
/// opened it may do (null: everything).
Future<(Terminal, Slow)> _open(
  WidgetTester tester,
  bool Function(Uri url) held, {
  http.Response? Function(Uri url)? refuse,
  Set<String>? holds,
}) async {
  final (t, slow) = await slowTerminal(tester, held);
  if (refuse != null) slow.refuse = refuse;
  slow.hold();
  tester.view.physicalSize = wholeLocation;
  await tester.pumpWidget(
    MaterialApp(
      home: LocationSettingsScreen(api: t.api, token: 'tok-admin', staffId: 's3', device: 't1', holds: holds),
    ),
  );
  return (t, slow);
}

/// Lets [time] go by in small steps, for a page that shows a moving mark meanwhile.
Future<void> _wait(WidgetTester tester, Duration time) async {
  for (var gone = Duration.zero; gone < time; gone += const Duration(milliseconds: 20)) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

void main() {
  testWidgets('the page comes up whole, and no row moves or changes after that', (tester) async {
    final (_, slow) = await _open(tester, (url) => !_first.contains(url.path));
    await _wait(tester, const Duration(milliseconds: 300));
    expect(find.byType(ExpressiveLoadingIndicator), findsOneWidget);
    expect(find.byType(ListTile), findsNothing);
    slow.answer();
    while (find.byType(ListTile).evaluate().isEmpty) {
      await tester.pump(const Duration(milliseconds: 1));
    }
    final (lines, tops) = (_lines(tester), _tops(tester));
    await tester.pumpAndSettle();
    expect(_lines(tester), lines);
    expect(_tops(tester), tops);
    expect(lines.length, greaterThan(30));
  });

  testWidgets('a hub slow with one answer: the page comes up, and that row says that the hub is asked', (tester) async {
    final (_, slow) = await _open(tester, (url) => url.path == '/settings/waste');
    // (longer than the page waits, and not yet as long as a question to the hub may take)
    await _wait(tester, const Duration(milliseconds: 1500));
    final meanwhile = _lines(tester);
    expect(meanwhile['waste-reasons'], 'Asking the hub…');
    slow.answer();
    await tester.pumpAndSettle();
    final then = _lines(tester);
    expect(then['waste-reasons'], startsWith('Why food is written into the waste log: '));
    // and no other row waited for it
    expect(meanwhile..remove('waste-reasons'), then..remove('waste-reasons'));
  });

  testWidgets('a hub that knows none of the settings is said to be older by every row', (tester) async {
    await _open(
      tester,
      (url) => false,
      refuse: (url) => _first.contains(url.path) ? null : http.Response('{"detail":"Not Found"}', 404),
    );
    await tester.pumpAndSettle();
    expect(find.text('Asking the hub…'), findsNothing);
    expect(_lines(tester)['voids'], 'The hub has not answered about voids (an older hub: update it)');
    expect(find.textContaining('The hub has not answered about ').evaluate().length, greaterThan(20));
  });

  testWidgets('a hub that does not answer in time is not taken for an old one', (tester) async {
    final (_, slow) = await _open(tester, (url) => !_first.contains(url.path));
    await _wait(tester, const Duration(milliseconds: 1500));
    expect(_lines(tester)['voids'], 'Asking the hub…');
    // (past the time a question to the hub may take)
    await _wait(tester, const Duration(seconds: 20));
    expect(_lines(tester)['voids'], 'The hub did not answer. Go back and open this screen again.');
    expect(find.textContaining('older hub'), findsNothing);
    slow.answer();
  });

  testWidgets('somebody handed the reports alone waits for nothing their page does not show', (tester) async {
    final (t, _) = await _open(tester, (url) => false, holds: {'reports'});
    await tester.pumpAndSettle();
    expect(_lines(tester).keys, containsAll(['board', 'online-orders', 'contests']));
    final asked = {for (final request in t.hub.requests) request.split('?').first};
    expect(asked, containsAll(['GET /menu/86', 'GET /online/status', 'GET /settings/contests']));
    expect(asked.intersection({'GET /settings/voids', 'GET /settings/printers', 'GET /faces/status'}), isEmpty);
  });
}
