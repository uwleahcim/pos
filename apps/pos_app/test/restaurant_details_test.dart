import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/print_layouts.dart';
import 'package:pos_app/print_log.dart';
import 'package:pos_app/restaurant.dart';
import 'package:pos_app/screens/location_settings_screen.dart';
import 'package:pos_app/screens/paper_view.dart';
import 'package:pos_app/screens/print_layouts_screen.dart';
import 'package:pos_app/screens/restaurant_details_screen.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/setting_search.dart';
import 'package:pos_app/words.dart' show together;

import 'hub.dart';
import 'location_rows.dart';

/// The restaurant's own details (the owner, 2026-12-04: "split restaurant address and restaurant phone
/// number to be separate elements" and "provide some where to specify these values (restaurant name,
/// address, number, fax, email, hours, etc)"). A row of Location settings opens a page with a box for each;
/// a bill's layout has a piece for each, and the sample in the layout editor says what was typed. Read
/// docs/restaurant-details.md.

final _light = PosTheme.light(); // (one for every pump: a new theme is itself an animation)
final _dark = PosTheme.dark();

const phone = Size(390, 844);
const smallPhone = Size(320, 568);

Finder key(String name) => find.byKey(ValueKey(name));

const sky = {
  'name': 'China Sky',
  'address': ['1 Main Street', 'Winchester, MA 01890'],
  'phone': '(781) 555-0100',
  'fax': '(781) 555-0101',
  'email': 'hello@chinasky.example',
  'website': 'chinasky.example',
  'hours': ['Mon-Sat 11:30 AM - 9:30 PM', 'Sun 12:00 PM - 9:00 PM'],
};

/// Location settings as a manager's PIN opens it, with the printers' card on the screen.
Future<Terminal> pumpLocation(
  WidgetTester tester, {
  Size size = phone,
  bool dark = false,
  double scale = 1,
  void Function(Hub hub)? arrange,
}) async {
  final t = await terminal(tester);
  arrange?.call(t.hub);
  tester.view.physicalSize = size;
  await tester.pumpWidget(
    MaterialApp(
      theme: dark ? _dark : _light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: LocationSettingsScreen(api: t.api, token: 'tok-admin', device: 't1'),
    ),
  );
  await tester.pumpAndSettle();
  return t;
}

Future<void> openDetails(WidgetTester tester) async {
  await bringUp(tester, 'restaurant-details');
  await tester.tap(key('restaurant-details'));
  await tester.pumpAndSettle();
}

/// The words of every line on the paper the layout editor shows, the ones inside a row of columns too.
List<String> onPaper(WidgetTester tester) {
  List<String> of(List<PaperStep> steps) => [
    for (final step in steps)
      if (step.kind == 'grid')
        for (final cell in step.cells) ...of(cell.steps)
      else if (step.kind == 'box')
        ...of(step.steps)
      else if (step.kind == 'line')
        step.text,
  ];
  return of(tester.widget<PaperView>(key('layout-live-paper')).pages.first);
}

Future<Terminal> pumpLayouts(
  WidgetTester tester, {
  Size size = const Size(1180, 2400),
  void Function(Hub hub)? arrange,
}) async {
  final t = await terminal(tester);
  arrange?.call(t.hub);
  tester.view.physicalSize = size;
  await tester.pumpWidget(
    MaterialApp(
      theme: _light,
      home: PrintLayoutsScreen(api: t.api, token: 'tok-admin', initialDocType: 'bill'),
    ),
  );
  await tester.pumpAndSettle();
  return t;
}

/// Brings a row of the editor up and opens it.
Future<void> openRow(WidgetTester tester, String id) async {
  final row = key('element:$id');
  if (row.evaluate().isEmpty) {
    await tester.scrollUntilVisible(row, 200, scrollable: find.byType(Scrollable).first);
  }
  await tester.ensureVisible(row);
  await tester.pumpAndSettle();
  await tester.tap(find.descendant(of: row, matching: find.byType(InkWell)).first);
  await tester.pumpAndSettle();
}

/// Brings a box of the page, or a row of the editor, onto the screen: a list lays out only what is near
/// what shows.
Future<void> reach(WidgetTester tester, Finder it) async {
  if (it.evaluate().isEmpty) {
    final page = find.byType(RestaurantDetailsScreen);
    final list = page.evaluate().isEmpty
        ? find.byType(Scrollable).first
        : find.descendant(of: page, matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(it, 120, scrollable: list);
  }
  await tester.ensureVisible(it);
  await tester.pumpAndSettle();
}

/// The page by itself, as a row opens it, on a screen of [size].
Future<Terminal> pumpPage(WidgetTester tester, {Size size = phone, bool dark = false, double scale = 1}) async {
  final t = await terminal(tester);
  tester.view.physicalSize = size;
  await tester.pumpWidget(
    MaterialApp(
      theme: dark ? _dark : _light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: RestaurantDetailsScreen(api: t.api, token: 'tok-admin'),
    ),
  );
  await tester.pumpAndSettle();
  return t;
}

LayoutProfile billProfile() =>
    PrintLayoutsSettings.fromJson(Hub.defaultPrintLayouts()).profiles.firstWhere((p) => p.id == 'bill-default');

List<String> said(List<List<PaperStep>> pages) => [
  for (final step in pages.first)
    if (step.kind == 'line') step.text,
];

void main() {
  group('the details', () {
    test('are read as the hub keeps them and sent back the same', () {
      final details = RestaurantDetails.fromJson({...sky, 'saved': true});
      expect(details.toJson(), sky);
      expect((details.saved, details.madeUp, details.isEmpty), (true, false, false));
      // the number in one piece: it is read, and dialled, in one go
      expect(details.line, 'China Sky · 1 Main Street · ${together('(781) 555-0100')}');
      expect(details.words['restaurant_address'], '1 Main Street, Winchester, MA 01890');
      expect(details.words['restaurant_hours'], 'Mon-Sat 11:30 AM - 9:30 PM\nSun 12:00 PM - 9:00 PM');
      expect(details, RestaurantDetails.fromJson({...sky, 'saved': true}));

      // nothing typed, and a line that says so
      const none = RestaurantDetails();
      const nothing = <String, dynamic>{'address': <String>[], 'hours': <String>[]};
      expect(RestaurantDetails.fromJson(nothing), none);
      expect(none.isEmpty, isTrue);
      expect(none.line, 'Nothing typed yet: the bill has no heading');
      expect(const RestaurantDetails(phone: '555-0100').line, '555-0100');
      expect(
        RestaurantDetails.fromJson(const {...nothing, 'name': 'China Sky', 'saved': false, 'made_up': true}).madeUp,
        isTrue,
      );
    });

    test('a box of several lines is the lines the hub keeps', () {
      expect(restaurantLines('\n 1 Main   Street \n\nWinchester, MA\n\n'), ['1 Main Street', '', 'Winchester, MA']);
      expect(restaurantLines('   '), isEmpty);
    });
  });

  group('the page', () {
    testWidgets('a row of Location opens it, and what is typed is saved and shown on the row', (tester) async {
      final t = await pumpLocation(tester);
      await bringUp(tester, 'restaurant-details');
      final row = tester.widget<ListTile>(key('restaurant-details'));
      expect((row.title! as Text).data, 'Restaurant details');
      expect((row.subtitle! as Text).data, 'Nothing typed yet: the bill has no heading');
      // it stands over the layouts and the bill, which print it
      expect(tester.getTopLeft(key('restaurant-details')).dy, lessThan(tester.getTopLeft(key('print-layouts')).dy));

      await tester.tap(key('restaurant-details'));
      await tester.pumpAndSettle();
      expect(find.byType(RestaurantDetailsScreen), findsOneWidget);
      expect(key('restaurant-carried'), findsNothing);
      expect(key('restaurant-save'), findsNothing, reason: 'nothing to save until something is typed');

      await tester.enterText(key('restaurant-name'), '  China   Sky ');
      await tester.enterText(key('restaurant-address'), '1 Main Street\nWinchester, MA 01890\n');
      await tester.enterText(key('restaurant-phone'), '(781) 555-0100');
      await tester.pumpAndSettle();
      expect(saveWaiting(tester), '3 details not saved');
      await reach(tester, key('restaurant-fax'));
      await tester.enterText(key('restaurant-fax'), '(781) 555-0101');
      await reach(tester, key('restaurant-email'));
      await tester.enterText(key('restaurant-email'), 'hello@chinasky.example');
      await reach(tester, key('restaurant-website'));
      await tester.enterText(key('restaurant-website'), 'chinasky.example');
      await reach(tester, key('restaurant-hours'));
      await tester.enterText(key('restaurant-hours'), 'Mon-Sat 11:30 AM - 9:30 PM\nSun 12:00 PM - 9:00 PM');
      await tester.pumpAndSettle();
      expect(saveWaiting(tester), '7 details not saved');

      await tester.tap(key('restaurant-save'));
      await tester.pumpAndSettle();
      expect(t.hub.restaurantAuth, 'Bearer tok-admin');
      expect(t.hub.restaurantSaves.single, sky);
      // back on Location, which says so and shows what was saved
      expect(find.byType(RestaurantDetailsScreen), findsNothing);
      expect(find.text('Restaurant details saved'), findsOneWidget);
      expect(
        (tester.widget<ListTile>(key('restaurant-details')).subtitle! as Text).data,
        'China Sky · 1 Main Street · ${together('(781) 555-0100')}',
      );

      // opened again, the boxes hold it and nothing waits
      await tester.tap(key('restaurant-details'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(key('restaurant-name')).controller!.text, 'China Sky');
      expect(
        tester.widget<TextField>(key('restaurant-address')).controller!.text,
        '1 Main Street\nWinchester, MA 01890',
      );
      expect(key('restaurant-save'), findsNothing);
      await stop(tester);
    });

    testWidgets('the lines once typed at the top of the bill stand in the boxes, and the page says so', (tester) async {
      final t = await pumpLocation(
        tester,
        arrange: (hub) => hub.restaurant = {
          ...hub.restaurant!,
          'name': 'China Sky',
          'address': ['1 Main Street, Winchester', '(781) 555-0100'],
          'saved': false,
        },
      );
      await openDetails(tester);
      expect(
        tester.widget<Text>(key('restaurant-carried')).data,
        'The name and the address here are the lines that were typed at the top of the bill. '
        'A phone number among them belongs in its own box.',
      );
      expect(tester.widget<TextField>(key('restaurant-name')).controller!.text, 'China Sky');
      expect(
        tester.widget<TextField>(key('restaurant-address')).controller!.text,
        '1 Main Street, Winchester\n(781) 555-0100',
      );
      expect(key('restaurant-save'), findsNothing, reason: 'as they print now: nothing waits to be saved');

      // the phone number goes to its own box
      await tester.enterText(key('restaurant-address'), '1 Main Street, Winchester');
      await tester.enterText(key('restaurant-phone'), '(781) 555-0100');
      await tester.pumpAndSettle();
      expect(saveWaiting(tester), '2 details not saved');
      await tester.tap(key('restaurant-save'));
      await tester.pumpAndSettle();
      expect(t.hub.restaurant!['saved'], isTrue);
      expect(t.hub.restaurant!['address'], ['1 Main Street, Winchester']);
      expect(t.hub.restaurant!['phone'], '(781) 555-0100');

      // saved once, they are the restaurant's own: nothing more is said of the bill
      await tester.tap(key('restaurant-details'));
      await tester.pumpAndSettle();
      expect(key('restaurant-carried'), findsNothing);
      await stop(tester);
    });

    testWidgets('too many lines are said in the bar before anything is sent, and so is what the hub refuses', (
      tester,
    ) async {
      final t = await pumpLocation(tester);
      await openDetails(tester);
      await tester.enterText(key('restaurant-address'), List.filled(maxRestaurantLines + 1, 'x').join('\n'));
      await tester.pumpAndSettle();
      await tester.tap(key('restaurant-save'));
      await tester.pumpAndSettle();
      expect(saveProblem(tester), 'The address takes at most $maxRestaurantLines lines.');
      expect(t.hub.restaurantSaves, isEmpty);

      await tester.enterText(key('restaurant-address'), '1 Main Street');
      await reach(tester, key('restaurant-hours'));
      await tester.enterText(key('restaurant-hours'), 'x' * (maxRestaurantLine + 1));
      await tester.pumpAndSettle();
      await tester.tap(key('restaurant-save'));
      await tester.pumpAndSettle();
      expect(saveProblem(tester), 'A line of the hours is at most $maxRestaurantLine characters.');
      expect(t.hub.restaurantSaves, isEmpty);

      await tester.enterText(key('restaurant-hours'), 'Every day 11 - 9');
      t.hub.refuseRestaurant = "the restaurant's name is text";
      await tester.pumpAndSettle();
      await tester.tap(key('restaurant-save'));
      await tester.pumpAndSettle();
      expect(saveProblem(tester), "the restaurant's name is text");
      expect(find.byType(RestaurantDetailsScreen), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a one-line box takes no more than a line of the paper holds', (tester) async {
      await pumpLocation(tester);
      await openDetails(tester);
      await tester.enterText(key('restaurant-name'), 'x' * (maxRestaurantLine + 20));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(key('restaurant-name')).controller!.text.length, maxRestaurantLine);
      await stop(tester);
    });

    testWidgets('nothing under a box moves while it is typed in', (tester) async {
      await pumpLocation(tester, size: const Size(390, 1400));
      await openDetails(tester);
      Map<String, double> tops() => {
        for (final box in ['address', 'phone', 'fax', 'email', 'website', 'hours'])
          box: tester.getTopLeft(key('restaurant-$box')).dy,
      };
      final before = tops();
      await tester.enterText(key('restaurant-name'), 'China Sky');
      await tester.pump();
      expect(tops(), before);
      await tester.pumpAndSettle(); // the bar has come up: it is the screen's own, under the list
      expect(tops(), before);
      await tester.enterText(key('restaurant-phone'), '(781) 555-0100');
      await tester.pumpAndSettle();
      expect(tops(), before);
      await stop(tester);
    });

    testWidgets('leaving with something typed asks first', (tester) async {
      final t = await pumpLocation(tester);
      await openDetails(tester);
      await tester.enterText(key('restaurant-name'), 'China Sky');
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Leave without saving?'), findsOneWidget);
      expect(find.text("Your changes to the restaurant's details are not saved."), findsOneWidget);
      await tester.tap(key('leave-discard'));
      await tester.pumpAndSettle();
      expect(find.byType(RestaurantDetailsScreen), findsNothing);
      expect(t.hub.restaurantSaves, isEmpty);
      await stop(tester);
    });

    testWidgets('fits a small phone with large type, by day and in the dark', (tester) async {
      for (final dark in [false, true]) {
        await pumpPage(tester, size: smallPhone, scale: 1.5, dark: dark);
        for (final box in ['name', 'address', 'phone', 'fax', 'email', 'website', 'hours']) {
          await reach(tester, key('restaurant-$box'));
          final at = tester.getRect(key('restaurant-$box'));
          expect(at.left, greaterThanOrEqualTo(0));
          expect(at.right, lessThanOrEqualTo(smallPhone.width));
        }
        await tester.enterText(key('restaurant-hours'), 'Mon-Sat 11:30 AM - 9:30 PM');
        await tester.pumpAndSettle();
        expect(key('restaurant-save'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a hub older than the details has no row for them', (tester) async {
      await pumpLocation(tester, arrange: (hub) => hub.restaurant = null);
      await bringUp(tester, 'print-layouts');
      expect(key('restaurant-details'), findsNothing);
      expect(key('bill'), findsOneWidget);
      await stop(tester);
    });

    test('the search of Location finds each detail, and the top of the bill', () {
      List<String> found(String typed) => [
        for (final entry in findSettings(typed, locationSettings)) '${entry.row}: ${entry.title}',
      ];
      expect(found('fax').first, 'restaurant-details: Fax');
      expect(found('opening hours').first, 'restaurant-details: Hours');
      expect(found('top of the bill').first, 'restaurant-details: Restaurant details');
      // (the delivery fee has an address of its own to measure from: both are found)
      expect(
        found('restaurant address'),
        containsAll(['restaurant-details: Address', 'delivery-fee: Restaurant address']),
      );
      expect(found('website'), contains('restaurant-details: Website'));
    });
  });

  group('a bill\'s layout', () {
    test('prints each detail by itself, where the layout turns it on', () {
      final details = RestaurantDetails.fromJson(sky);
      final profile = billProfile();
      // as a bill starts out: the name, the address and the phone number
      expect(said(buildInstantPreview(profile, const [], restaurant: details)).take(4), [
        'China Sky',
        '1 Main Street',
        'Winchester, MA 01890',
        '(781) 555-0100',
      ]);

      var all = profile;
      for (final field in ['fax', 'email', 'website', 'hours']) {
        all = all.updateElementById('field:restaurant_$field', (e) => e.copyWith(enabled: true));
      }
      all = all.updateElementById('field:restaurant_phone', (e) => e.copyWith(options: {'show_label': true}));
      expect(said(buildInstantPreview(all, const [], restaurant: details)).take(9), [
        'China Sky',
        '1 Main Street',
        'Winchester, MA 01890',
        'Phone (781) 555-0100',
        'Fax (781) 555-0101',
        'hello@chinasky.example',
        'chinasky.example',
        'Mon-Sat 11:30 AM - 9:30 PM',
        'Sun 12:00 PM - 9:00 PM',
      ]);

      // the address turned off: the phone number still prints
      final noAddress = all.updateElementById('field:restaurant_address', (e) => e.copyWith(enabled: false));
      expect(said(buildInstantPreview(noAddress, const [], restaurant: details)).take(2), [
        'China Sky',
        'Phone (781) 555-0100',
      ]);

      // a detail nobody typed prints nothing, and a restaurant that says nothing has no rule under its top
      final bare = buildInstantPreview(all, const [], restaurant: const RestaurantDetails(name: 'China Sky'));
      expect(said(bare).first, 'China Sky');
      expect(said(bare), isNot(contains('Fax ')));
      expect(bare.first[1].kind, 'rule');
      final none = buildInstantPreview(all, const [], restaurant: const RestaurantDetails());
      expect(none.first.first.kind, isNot('rule'));

      // a hub older than the details: a made-up restaurant, as before
      expect(said(buildInstantPreview(profile, const [])).first, 'Golden Dragon Kitchen');
    });

    test('a custom text on any paper can say a detail', () {
      final details = RestaurantDetails.fromJson(sky);
      final ticket = PrintLayoutsSettings.fromJson(Hub.defaultPrintLayouts()).profiles
          .firstWhere((p) => p.id == 'ticket-default');
      final withText = ticket.copyWith(
        elements: [
          ...ticket.elements,
          LayoutElement.fromJson(const {
            'id': 'call',
            'kind': 'custom_text',
            'text': '{location}: {restaurant_phone}, {restaurant_address}',
          }),
          LayoutElement.fromJson(const {'id': 'open', 'kind': 'custom_text', 'text': '{restaurant_hours}'}),
        ],
      );
      final lines = said(buildInstantPreview(withText, const [], restaurant: details));
      expect(lines, contains('China Sky: (781) 555-0100, 1 Main Street, Winchester, MA 01890'));
      expect(lines, containsAllInOrder(['Mon-Sat 11:30 AM - 9:30 PM', 'Sun 12:00 PM - 9:00 PM']));
    });

    testWidgets('the address and the phone number are rows of their own, and fax to hours start turned off', (
      tester,
    ) async {
      await pumpLayouts(tester);
      expect(key('element:field:restaurant_details'), findsNothing);
      for (final (field, on) in [
        ('name', true),
        ('address', true),
        ('phone', true),
        ('fax', false),
        ('email', false),
        ('website', false),
        ('hours', false),
      ]) {
        await reach(tester, key('element:field:restaurant_$field'));
        expect(tester.widget<Switch>(key('toggle:field:restaurant_$field')).value, on, reason: field);
      }
      await stop(tester);
    });

    testWidgets('while the restaurant has said nothing the sample is made up, and a field says so', (tester) async {
      await pumpLayouts(tester);
      expect(onPaper(tester).take(4), [
        'Golden Dragon Kitchen',
        '142 Harbor Ave',
        'Winchester, MA 01890',
        '(781) 555-0199',
      ]);
      await openRow(tester, 'field:restaurant_fax');
      expect(
        tester.widget<Text>(key('restaurant-note:field:restaurant_fax')).data,
        'The sample shows a made-up restaurant: yours has no details yet.',
      );
      expect(find.text('Show "Fax" prefix'), findsOneWidget);
      await openRow(tester, 'field:restaurant_phone');
      expect(find.text('Show "Phone" prefix'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a field opens the details over the editor, and the sample then says what was saved', (tester) async {
      final t = await pumpLayouts(tester);
      // something is being laid out: the fax number is turned on, and not saved yet
      await reach(tester, key('toggle:field:restaurant_fax'));
      await tester.tap(key('toggle:field:restaurant_fax'));
      await tester.pumpAndSettle();
      expect(key('layouts-save'), findsOneWidget);
      expect(onPaper(tester), contains('Fax (781) 555-0198'));

      await openRow(tester, 'field:restaurant_fax');
      await reach(tester, key('restaurant-open:field:restaurant_fax'));
      await tester.tap(key('restaurant-open:field:restaurant_fax'));
      await tester.pumpAndSettle();
      expect(find.byType(RestaurantDetailsScreen), findsOneWidget);
      // the page reads the restaurant's own details: nothing made up stands in its boxes
      expect(tester.widget<TextField>(key('restaurant-name')).controller!.text, isEmpty);
      await tester.enterText(key('restaurant-name'), 'China Sky');
      await tester.enterText(key('restaurant-address'), '1 Main Street');
      await tester.enterText(key('restaurant-phone'), '(781) 555-0100');
      await tester.pumpAndSettle();
      await tester.tap(key('restaurant-save'));
      await tester.pumpAndSettle();
      expect(t.hub.restaurant!['name'], 'China Sky');

      // back in the editor: what was being laid out is still there, not saved, and the paper says the
      // restaurant's own details (no fax number was typed, so that line is gone)
      expect(find.byType(RestaurantDetailsScreen), findsNothing);
      expect(key('layouts-save'), findsOneWidget);
      expect(tester.widget<Switch>(key('toggle:field:restaurant_fax')).value, isTrue);
      expect(onPaper(tester).take(3), ['China Sky', '1 Main Street', '(781) 555-0100']);
      expect(onPaper(tester).where((line) => line.startsWith('Fax')), isEmpty);
      expect(
        tester.widget<Text>(key('restaurant-note:field:restaurant_fax')).data,
        'Nothing is typed for it yet, so it prints nothing.',
      );
      await stop(tester);
    });

    testWidgets('a detail that is typed says nothing more under its field', (tester) async {
      await pumpLayouts(tester, arrange: (hub) => hub.restaurant = {...sky, 'saved': true});
      expect(onPaper(tester).take(4), ['China Sky', '1 Main Street', 'Winchester, MA 01890', '(781) 555-0100']);
      await openRow(tester, 'field:restaurant_address');
      expect(key('restaurant-note:field:restaurant_address'), findsNothing);
      expect(key('restaurant-open:field:restaurant_address'), findsOneWidget);
      await stop(tester);
    });
  });
}
