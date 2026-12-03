import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/print_layouts.dart';
import 'package:pos_app/screens/location_settings_screen.dart';
import 'package:pos_app/screens/paper_view.dart';
import 'package:pos_app/screens/print_layouts_screen.dart';
import 'package:pos_app/screens/printers_screen.dart';

import 'hub.dart';
import 'ticket_words_test.dart' show show;

Finder byKey(String name) => find.byKey(ValueKey(name));

Future<Terminal> pumpLayouts(
  WidgetTester tester, {
  Size size = const Size(1100, 1400),
  double textScale = 1.0,
  String? initialDocType,
  void Function(Hub hub)? arrange,
}) async {
  final t = await terminal(tester);
  arrange?.call(t.hub);
  tester.view.physicalSize = size;
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: PrintLayoutsScreen(api: t.api, token: 'tok-admin', initialDocType: initialDocType),
    ),
  );
  await tester.pumpAndSettle();
  return t;
}

void main() {
  test('models, emblem generator and 0-ms preview handle fields, sizes, 58mm paper and custom blocks', () {
    final settings = PrintLayoutsSettings.fromJson(Hub.defaultPrintLayouts());
    expect(settings.profiles.length, 6);
    expect(settings.customizedCount, 0);

    final emblem = LayoutLogo.emblem('Golden Dragon', id: 'lg-1', inverted: true);
    expect(emblem.id, 'lg-1');
    expect(emblem.name, 'GOLDEN DRAGON');
    expect(emblem.width, greaterThanOrEqualTo(96));
    expect(emblem.height, 52);
    expect(emblem.bitsB64, isNotEmpty);

    final bill = settings.profiles.firstWhere((p) => p.id == 'bill-default');
    final customBill = bill.copyWith(
      paperWidth: '58mm',
      elements: [
        const LayoutElement(id: 'lg', kind: 'logo', logoId: 'lg-1', size: 'large', align: 'center'),
        ...bill.elements,
        const LayoutElement(
          id: 'tip',
          kind: 'tip_guide',
          percents: [18, 20, 25],
          tipBase: 'before_tax',
          tipLine: true,
          signatureLine: true,
        ),
        const LayoutElement(
          id: 'qr',
          kind: 'barcode_2d',
          symbology: 'qr',
          data: 'https://pay.example/{order_no}?due={due}',
          caption: 'Pay #{order_no} ({due})',
        ),
        const LayoutElement(id: 'txt', kind: 'custom_text', text: 'Table {table} · Server {server}', size: 'small'),
        const LayoutElement(id: 'div', kind: 'divider', style: 'double'),
        const LayoutElement(id: 'sp', kind: 'spacer', lines: 2),
      ],
    );

    final updated = PrintLayoutsSettings(
      profiles: [for (final p in settings.profiles) p.id == bill.id ? customBill : p],
      logos: [emblem],
      defaults: settings.defaults,
    );
    expect(updated.customizedCount, 1);

    final pages = buildInstantPreview(customBill, [emblem], scenario: 'unpaid');
    expect(pages.length, 1);
    final steps = pages.single;
    expect(steps.first.kind, 'paper');
    expect(steps.first.columns, 32);
    expect(steps.any((s) => s.kind == 'bitmap' && s.bits == emblem.bitsB64), isTrue);
    expect(steps.any((s) => s.kind == 'barcode' && s.text == 'https://pay.example/42?due=16.22'), isTrue);
    expect(steps.any((s) => s.kind == 'line' && s.text == 'Pay #42 (16.22)'), isTrue);
    expect(steps.any((s) => s.kind == 'line' && s.text == 'Table 12 · Server Amy'), isTrue);
    expect(steps.any((s) => s.kind == 'cols' && s.text == 'Sign:'), isTrue);
    expect(steps.any((s) => s.kind == 'rule' && s.ruleStyle == 'double'), isTrue);

    final labelProfile = settings.profiles.firstWhere((p) => p.docType == 'labels');
    final labelPages = buildInstantPreview(labelProfile, const []);
    expect(labelPages.length, 2);
  });

  testWidgets('Location settings and Printers screen both open Ticket and bill layouts', (tester) async {
    final t = await terminal(tester);
    tester.view.physicalSize = const Size(1100, 1200);
    await tester.pumpWidget(
      MaterialApp(
        home: LocationSettingsScreen(api: t.api, token: 'tok-admin', device: 't1'),
      ),
    );
    await tester.pumpAndSettle();

    await show(tester, byKey('print-layouts'));
    expect(find.text('Ticket and bill layouts'), findsOneWidget);
    await tester.tap(byKey('print-layouts'));
    await tester.pumpAndSettle();
    expect(find.byType(PrintLayoutsScreen), findsOneWidget);
    expect(find.byKey(const ValueKey('layout-live-paper')), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.pumpWidget(
      MaterialApp(
        home: PrintersScreen(api: t.api, token: 'tok-admin'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(byKey('printers-layouts'));
    await tester.pumpAndSettle();
    expect(find.byType(PrintLayoutsScreen), findsOneWidget);
  });

  testWidgets('enables/disables fields, rearranges order, changes text and paper sizes, and saves', (tester) async {
    final t = await pumpLayouts(tester);

    // Select default Kitchen ticket profile
    await tester.tap(byKey('profile:ticket-default'));
    await tester.pumpAndSettle();

    // Switch roll width to 58 mm (narrow)
    await tester.tap(byKey('paper-width:58mm'));
    await tester.pumpAndSettle();
    expect(find.text('Live paper preview · 58 mm'), findsOneWidget);

    // Disable Server name field
    await show(tester, byKey('toggle:field:server'));
    await tester.tap(byKey('toggle:field:server'));
    await tester.pumpAndSettle();

    // Move station_header down below ticket_meta
    await show(tester, byKey('down:field:station_header'));
    await tester.tap(byKey('down:field:station_header'));
    await tester.pumpAndSettle();

    // Expand Dishes field and set Extra large size, Center align, Inverted, and Large modifier size
    await show(tester, byKey('element:field:dishes'));
    await tester.tap(find.text('Dishes, choices & notes'));
    await tester.pumpAndSettle();

    await show(tester, byKey('size:field:dishes:xlarge'));
    await tester.tap(byKey('size:field:dishes:xlarge'));
    await tester.pumpAndSettle();

    await tester.tap(byKey('align:field:dishes:center'));
    await tester.pumpAndSettle();

    await tester.tap(byKey('invert:field:dishes'));
    await tester.pumpAndSettle();

    await show(tester, byKey('mod-size:field:dishes:large'));
    await tester.tap(byKey('mod-size:field:dishes:large'));
    await tester.pumpAndSettle();

    // Save changes via SaveBarScaffold
    await tester.tap(byKey('layouts-save'));
    await tester.pumpAndSettle();

    expect(t.hub.printLayoutsAuth, 'Bearer tok-admin');
    final savedProfiles = (t.hub.printLayouts!['profiles'] as List).cast<Map<String, dynamic>>();
    final savedKitchen = LayoutProfile.fromJson(savedProfiles.firstWhere((p) => p['id'] == 'ticket-default'));
    expect(savedKitchen.paperWidth, '58mm');
    expect(savedKitchen.elements[0].field, 'ticket_meta');
    expect(savedKitchen.elements[1].field, 'station_header');
    expect(savedKitchen.elements.firstWhere((e) => e.field == 'server').enabled, isFalse);

    final dishes = savedKitchen.elements.firstWhere((e) => e.field == 'dishes');
    expect(dishes.size, 'xlarge');
    expect(dishes.align, 'center');
    expect(dishes.invert, isTrue);
    expect(dishes.options['mod_size'], 'large');
  });

  testWidgets('adds 2D barcodes (QR, PDF417, Data Matrix), logos, custom text, tip guide, divider & spacer', (
    tester,
  ) async {
    final t = await pumpLayouts(tester, size: const Size(1100, 2200), initialDocType: 'bill');

    // Default Guest bill is selected when initialDocType == 'bill'
    expect(find.text('Guest bill'), findsWidgets);

    // 1. Add a 2D barcode and test QR -> PDF417 -> Data Matrix + custom template
    await tester.tap(byKey('layout-element-add'));
    await tester.pumpAndSettle();
    await tester.tap(byKey('add-kind:barcode_2d'));
    await tester.pumpAndSettle();

    final barcodeCard = find.byWidgetPredicate(
      (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('sym:barcode_2d-'),
    );
    expect(barcodeCard, findsWidgets);
    final bcId = (barcodeCard.evaluate().first.widget.key! as ValueKey<String>).value.split(':')[1];

    await tester.tap(byKey('sym:$bcId:pdf417'));
    await tester.pumpAndSettle();
    expect(find.text('PDF417'), findsWidgets);

    await tester.tap(byKey('sym:$bcId:datamatrix'));
    await tester.pumpAndSettle();
    expect(find.text('Data Matrix'), findsWidgets);

    await tester.enterText(byKey('barcode-data:$bcId'), 'https://pay.pos.local/check/{order_no}');
    await tester.enterText(byKey('barcode-caption:$bcId'), 'Scan check #{order_no}');
    await tester.pumpAndSettle();

    // 2. Add a monochrome emblem logo via LogoCreatorDialog
    await tester.tap(byKey('layout-element-add'));
    await tester.pumpAndSettle();
    await tester.tap(byKey('add-kind:logo'));
    await tester.pumpAndSettle();

    expect(find.text('Add monochrome logo'), findsOneWidget);
    await tester.enterText(byKey('logo-emblem-text'), 'DRAGON');
    await tester.pumpAndSettle();
    await tester.tap(byKey('logo-emblem-invert'));
    await tester.pumpAndSettle();
    await tester.tap(byKey('logo-confirm'));
    await tester.pumpAndSettle();
    expect(find.text('Logo · DRAGON'), findsOneWidget);

    // 3. Add suggested tips & signature block
    await tester.tap(byKey('layout-element-add'));
    await tester.pumpAndSettle();
    await tester.tap(byKey('add-kind:tip_guide'));
    await tester.pumpAndSettle();
    expect(find.text('Suggested tips & signature'), findsOneWidget);

    // 4. Add custom text
    await tester.tap(byKey('layout-element-add'));
    await tester.pumpAndSettle();
    await tester.tap(byKey('add-kind:custom_text'));
    await tester.pumpAndSettle();

    // 5. Add double divider and 3-line spacer
    await tester.tap(byKey('layout-element-add'));
    await tester.pumpAndSettle();
    await tester.tap(byKey('add-kind:divider'));
    await tester.pumpAndSettle();
    final divStyle = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('rule-style:divider-') &&
          (w.key! as ValueKey<String>).value.endsWith(':double'),
    );
    await show(tester, divStyle);
    await tester.tap(divStyle);
    await tester.pumpAndSettle();

    await show(tester, byKey('layout-element-add'));
    await tester.tap(byKey('layout-element-add'));
    await tester.pumpAndSettle();
    await tester.tap(byKey('add-kind:spacer'));
    await tester.pumpAndSettle();

    expect(find.byType(PaperView), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Save and verify all custom elements & logo persist on the hub
    await tester.tap(byKey('layouts-save'));
    await tester.pumpAndSettle();

    final savedLogos = (t.hub.printLayouts!['logos'] as List).cast<Map<String, dynamic>>();
    expect(savedLogos.single['name'], 'DRAGON');

    final savedProfiles = (t.hub.printLayouts!['profiles'] as List).cast<Map<String, dynamic>>();
    final savedBill = LayoutProfile.fromJson(savedProfiles.firstWhere((p) => p['id'] == 'bill-default'));
    final kinds = savedBill.elements.map((e) => e.kind).toSet();
    expect(kinds, containsAll(['logo', 'field', 'barcode_2d', 'tip_guide', 'custom_text', 'divider', 'spacer']));

    // Dismiss the save SnackBar, then print a sample of this profile at Bar printer (p2)
    ScaffoldMessenger.of(tester.element(byKey('layout-sample'))).clearSnackBars();
    await tester.pumpAndSettle();
    await tester.tap(byKey('layout-sample'));
    await tester.pumpAndSettle();
    await tester.tap(byKey('sample-printer:p2'));
    await tester.pumpAndSettle();

    expect(t.hub.layoutSamples.length, 1);
    expect(t.hub.layoutSamples.single['printer'], 'p2');
    expect(find.text('Sample "Guest bill" is printing at Bar'), findsOneWidget);
  });

  testWidgets('creates, configures matching rules, duplicates, renames and deletes custom profiles', (tester) async {
    final t = await pumpLayouts(tester, size: const Size(1100, 1600));

    // Create a new custom ticket profile
    await tester.tap(byKey('layout-profile-add'));
    await tester.pumpAndSettle();
    expect(find.text('New paper profile'), findsOneWidget);

    await tester.enterText(byKey('new-profile-name'), 'Sushi rush ticket');
    await tester.tap(byKey('new-profile-save'));
    await tester.pumpAndSettle();

    expect(byKey('profile:sushi-rush-ticket'), findsOneWidget);

    // Configure matching rules: Delivery order type + Bar station
    await tester.tap(byKey('match-order:delivery'));
    await tester.pumpAndSettle();
    await tester.tap(byKey('match-station:bar'));
    await tester.pumpAndSettle();
    expect(find.text('Delivery · At Bar'), findsOneWidget);

    // Rename via profile actions menu
    await tester.tap(byKey('layout-profile-menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rename profile…'));
    await tester.pumpAndSettle();
    await tester.enterText(byKey('rename-profile-input'), 'Bar delivery ticket');
    await tester.tap(byKey('rename-profile-save'));
    await tester.pumpAndSettle();
    expect(find.text('Bar delivery ticket'), findsWidgets);

    // Duplicate profile
    await tester.tap(byKey('layout-profile-menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Duplicate profile'));
    await tester.pumpAndSettle();
    expect(find.text('Bar delivery ticket (copy)'), findsWidgets);

    // Delete the duplicate
    await tester.tap(byKey('layout-profile-menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete profile'));
    await tester.pumpAndSettle();
    expect(find.text('Bar delivery ticket (copy)'), findsNothing);

    // Save and confirm custom profile + matching rules are saved
    await tester.tap(byKey('layouts-save'));
    await tester.pumpAndSettle();
    final saved = (t.hub.printLayouts!['profiles'] as List).cast<Map<String, dynamic>>();
    final custom = LayoutProfile.fromJson(saved.firstWhere((p) => p['id'] == 'sushi-rush-ticket'));
    expect(custom.name, 'Bar delivery ticket');
    expect(custom.match.orderTypes, ['delivery']);
    expect(custom.match.stations, ['bar']);
  });

  testWidgets('renders cleanly on a narrow phone with large text scale in both Edit and Preview modes', (tester) async {
    await pumpLayouts(tester, size: const Size(360, 740), textScale: 1.25);
    expect(tester.takeException(), isNull);

    // Switch to Preview tab on narrow screen
    await tester.tap(find.text('Preview'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('layout-live-paper')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Switch scenario to To-go bag
    await tester.tap(byKey('scenario:takeout'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('QR code offers Delivery address (Maps) option and skips non-delivery previews', (tester) async {
    final t = await pumpLayouts(tester, size: const Size(1100, 1800));
    await tester.tap(byKey('profile:ticket-default'));
    await tester.pumpAndSettle();

    // Add a regular 2D barcode on Kitchen ticket (starts as Order lookup)
    await tester.tap(byKey('layout-element-add'));
    await tester.pumpAndSettle();
    await tester.tap(byKey('add-kind:barcode_2d'));
    await tester.pumpAndSettle();

    final presetFinder = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('barcode-preset:barcode_2d-') &&
          (w.key! as ValueKey<String>).value.endsWith(':delivery_address'),
    );
    expect(presetFinder, findsOneWidget);

    // Switch QR code option to Delivery address (Maps)
    await show(tester, presetFinder);
    await tester.tap(presetFinder);
    await tester.pumpAndSettle();

    expect(find.text('QR code · Delivery address'), findsOneWidget);
    // Preview automatically switches to Delivery and shows the street address under the QR code
    expect(find.text('Directions: 74 Elm Street, Apt 3B, Winchester, MA 01890'), findsOneWidget);

    // Switching preview scenario to Dine-in hides the delivery-only QR code
    await tester.tap(byKey('scenario:dine_in'));
    await tester.pumpAndSettle();
    expect(find.text('Directions: 74 Elm Street, Apt 3B, Winchester, MA 01890'), findsNothing);

    // Save and verify `{maps_url}` + `Directions: {address}` are persisted
    await tester.tap(byKey('layouts-save'));
    await tester.pumpAndSettle();
    final saved = (t.hub.printLayouts!['profiles'] as List).cast<Map<String, dynamic>>();
    final kitchen = LayoutProfile.fromJson(saved.firstWhere((p) => p['id'] == 'ticket-default'));
    final qr = kitchen.elements.firstWhere((e) => e.kind == 'barcode_2d');
    expect(qr.data, '{maps_url}');
    expect(qr.caption, 'Directions: {address}');
    expect(qr.barcodePreset, 'delivery_address');
  });

  testWidgets('dragging fields and added elements by their handles rearranges the print order', (tester) async {
    final t = await pumpLayouts(tester, size: const Size(1100, 1800));
    await tester.tap(byKey('profile:ticket-default'));
    await tester.pumpAndSettle();

    // Initially station_header is above order_banner
    expect(
      tester.getTopLeft(byKey('element:field:station_header')).dy,
      lessThan(tester.getTopLeft(byKey('element:field:order_banner')).dy),
    );

    // Drag order_banner upward above station_header by its handle
    await tester.drag(byKey('drag:field:order_banner'), const Offset(0, -220));
    await tester.pumpAndSettle();

    expect(
      tester.getTopLeft(byKey('element:field:order_banner')).dy,
      lessThan(tester.getTopLeft(byKey('element:field:station_header')).dy),
    );

    // Add a divider element at the bottom, then drag it upward above footer_stamp
    await tester.tap(byKey('layout-element-add'));
    await tester.pumpAndSettle();
    await tester.tap(byKey('add-kind:divider'));
    await tester.pumpAndSettle();

    final divHandle = find.byWidgetPredicate(
      (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('drag:divider-'),
    );
    final divId = (divHandle.evaluate().single.widget.key! as ValueKey<String>).value.substring(5);

    await tester.drag(divHandle, const Offset(0, -180));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(byKey('element:$divId')).dy,
      lessThan(tester.getTopLeft(byKey('element:field:footer_stamp')).dy),
    );

    // Save and verify the dragged order is persisted
    await tester.tap(byKey('layouts-save'));
    await tester.pumpAndSettle();
    final saved = (t.hub.printLayouts!['profiles'] as List).cast<Map<String, dynamic>>();
    final kitchen = LayoutProfile.fromJson(saved.firstWhere((p) => p['id'] == 'ticket-default'));
    expect(kitchen.elements.first.field, 'order_banner');
    expect(
      kitchen.elements.indexWhere((e) => e.id == divId),
      lessThan(kitchen.elements.indexWhere((e) => e.field == 'footer_stamp')),
    );
  });

  testWidgets('previews and sample-prints layouts using an existing ticket from the hub', (tester) async {
    final t = await pumpLayouts(
      tester,
      size: const Size(1100, 1800),
      arrange: (hub) {
        hub.orders.addAll([
          {
            'order_id': 'tbl-15',
            'status': 'open',
            'fields': {'table': '15', 'guests': 3, 'server': 'Noah', 'order_type': 'dine_in'},
            'lines': {
              'L1': {'item': 'Crispy Duck', 'qty': 1, 'station': 'wok1'},
              'L2': {'item': 'Yuzu Spritz', 'qty': 2, 'station': 'bar'},
            },
          },
          {
            'order_id': 'dlv-99',
            'status': 'open',
            'fields': {
              'order_no': 99,
              'customer_name': 'Elena Rostova',
              'order_type': 'takeout',
              'handover': 'delivery',
              'address': '25 Beacon St, Boston, MA 02108',
            },
            'lines': {
              'L1': {'item': 'Spicy Dan Dan Noodles', 'qty': 1, 'station': 'wok1'},
            },
          },
        ]);
      },
    );

    await tester.tap(byKey('profile:ticket-default'));
    await tester.pumpAndSettle();

    // Open Existing ticket dialog and search for Table 15
    await tester.tap(byKey('preview-existing-ticket'));
    await tester.pumpAndSettle();
    expect(find.text('Preview with existing ticket'), findsOneWidget);

    await tester.enterText(byKey('existing-ticket-search'), 'Crispy');
    await tester.pumpAndSettle();
    expect(byKey('existing-ticket:tbl-15'), findsOneWidget);
    expect(byKey('existing-ticket:dlv-99'), findsNothing);

    await tester.tap(byKey('existing-ticket:tbl-15'));
    await tester.pumpAndSettle();

    expect(find.text('Ticket: Table 15 (3 guests)'), findsOneWidget);
    expect(find.text('1 x Crispy Duck'), findsOneWidget);
    expect(find.text('2 x Yuzu Spritz'), findsOneWidget);

    // Filter preview to Bar station only
    await tester.tap(byKey('preview-station:bar'));
    await tester.pumpAndSettle();
    expect(find.text('2 x Yuzu Spritz'), findsOneWidget);
    expect(find.text('1 x Crispy Duck'), findsNothing);

    // Switch to existing delivery ticket #99 Elena Rostova and add Delivery address QR code
    await tester.tap(byKey('preview-existing-ticket'));
    await tester.pumpAndSettle();
    await tester.tap(byKey('existing-ticket:dlv-99'));
    await tester.pumpAndSettle();
    expect(find.text('1 x Spicy Dan Dan Noodles'), findsOneWidget);

    await tester.tap(byKey('layout-element-add'));
    await tester.pumpAndSettle();
    await tester.tap(byKey('add-kind:barcode_delivery'));
    await tester.pumpAndSettle();
    expect(find.text('Directions: 25 Beacon St, Boston, MA 02108'), findsOneWidget);

    // Print sample and verify order_id is sent to the hub
    await tester.tap(byKey('layout-sample'));
    await tester.pumpAndSettle();
    await tester.tap(byKey('sample-printer:p1'));
    await tester.pumpAndSettle();
    expect(t.hub.layoutSamples.single['order_id'], 'dlv-99');
  });

  testWidgets(
    'every field option works: built-in divider styles, two-column invert, bag/pack options, 0-or-6 tip percents, ticket kinds & scenario auto-switch',
    (tester) async {
      final t = await pumpLayouts(tester, size: const Size(1100, 3200));

      // 1. Default first profile is To-go & bag ticket: [BAG 1] and kitchen note are shown; toggling show_seats hides [BAG 1]
      expect(find.textContaining('[BAG 1]'), findsOneWidget);
      expect(find.textContaining('** cut in 8 **'), findsOneWidget);

      await show(tester, byKey('element:field:dishes'));
      await tester.tap(find.text('Dishes, choices & notes'));
      await tester.pumpAndSettle();

      await show(tester, byKey('opt:field:dishes:show_seats'));
      await tester.tap(byKey('opt:field:dishes:show_seats'));
      await tester.pumpAndSettle();
      expect(find.textContaining('[BAG 1]'), findsNothing);

      // Extra-large modifier size option is offered and selectable
      await show(tester, byKey('mod-size:field:dishes:xlarge'));
      await tester.tap(byKey('mod-size:field:dishes:xlarge'));
      await tester.pumpAndSettle();

      // 2. Built-in divider field (`top_rule`) expands and switches to Stars (* * *)
      await show(tester, byKey('element:field:top_rule'));
      await tester.tap(find.text('Header divider'));
      await tester.pumpAndSettle();
      await show(tester, byKey('rule-style:field:top_rule:stars'));
      await tester.tap(byKey('rule-style:field:top_rule:stars'));
      await tester.pumpAndSettle();
      expect(find.textContaining('* * *'), findsWidgets);

      // 3. Two-column field (`ticket_meta`) hides meaningless Left/Center/Right chips, and White on black works
      await show(tester, byKey('element:field:ticket_meta'));
      await tester.tap(find.text('Ticket number, type & time'));
      await tester.pumpAndSettle();
      expect(byKey('align:field:ticket_meta:center'), findsNothing);
      await show(tester, byKey('invert:field:ticket_meta'));
      await tester.tap(byKey('invert:field:ticket_meta'));
      await tester.pumpAndSettle();

      // 4. Ticket kinds matching chips (`void`, `allergy`) work on conditional ticket profile
      await show(tester, byKey('match-kind:void'));
      await tester.tap(byKey('match-kind:void'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Void'), findsWidgets);

      // 5. Switch to Guest bill: expanding `Delivery address & phone` auto-switches scenario to Delivery bill
      await show(tester, byKey('profile:bill-default'));
      await tester.tap(byKey('profile:bill-default'));
      await tester.pumpAndSettle();
      expect(find.textContaining('74 Elm Street'), findsNothing);

      await show(tester, byKey('element:field:delivery_info'));
      await tester.tap(find.text('Delivery address & phone'));
      await tester.pumpAndSettle();
      expect(find.textContaining('74 Elm Street'), findsOneWidget);

      // 6. Add tip_guide: uncheck all percentages (0 percents -> Blank tip lines), then enable all 6 percentages
      await show(tester, byKey('layout-element-add'));
      await tester.tap(byKey('layout-element-add'));
      await tester.pumpAndSettle();
      await tester.tap(byKey('add-kind:tip_guide'));
      await tester.pumpAndSettle();

      final tipPct18 = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('tip-pct:tip_guide-') &&
            (w.key! as ValueKey<String>).value.endsWith(':18'),
      );
      final tipId = (tipPct18.evaluate().single.widget.key! as ValueKey<String>).value.split(':')[1];

      for (final pct in const [18, 20, 25]) {
        await show(tester, byKey('tip-pct:$tipId:$pct'));
        await tester.tap(byKey('tip-pct:$tipId:$pct'));
        await tester.pumpAndSettle();
      }
      expect(find.textContaining('Blank tip lines'), findsOneWidget);
      expect(find.text('Suggested tip'), findsNothing);

      // Select all 6 percentages (15, 18, 20, 22, 25, 30)
      for (final pct in const [15, 18, 20, 22, 25, 30]) {
        await show(tester, byKey('tip-pct:$tipId:$pct'));
        await tester.tap(byKey('tip-pct:$tipId:$pct'));
        await tester.pumpAndSettle();
      }
      expect(find.textContaining('30%:'), findsOneWidget);

      // 7. Save and verify everything persisted cleanly
      await tester.tap(byKey('layouts-save'));
      await tester.pumpAndSettle();
      final savedProfiles = (t.hub.printLayouts!['profiles'] as List).cast<Map<String, dynamic>>();
      final savedTakeout = LayoutProfile.fromJson(savedProfiles.firstWhere((p) => p['id'] == 'ticket-takeout'));
      expect(savedTakeout.match.ticketKinds, ['void']);
      expect(savedTakeout.elements.firstWhere((e) => e.field == 'top_rule').options['style'], 'stars');
      expect(savedTakeout.elements.firstWhere((e) => e.field == 'ticket_meta').invert, isTrue);
      expect(savedTakeout.elements.firstWhere((e) => e.field == 'dishes').options['mod_size'], 'xlarge');

      final savedBill = LayoutProfile.fromJson(savedProfiles.firstWhere((p) => p['id'] == 'bill-default'));
      expect(savedBill.elements.firstWhere((e) => e.kind == 'tip_guide').percents, [15, 18, 20, 22, 25, 30]);
    },
  );

  testWidgets(
    '2D drag-and-drop grid editor splits rows side-by-side, stacks in columns, resizes splitters, styles borders/cells, and saves',
    (tester) async {
      final t = await pumpLayouts(tester, size: const Size(1180, 2200), initialDocType: 'bill');

      // 1. Drag `field:server_date` onto the RIGHT half of `field:order_info` to split them side-by-side!
      final startHandle = tester.getCenter(byKey('drag:field:server_date'));
      final targetBox = tester.getRect(byKey('element:field:order_info'));
      final rightZoneTarget = Offset(targetBox.left + targetBox.width * 0.78, targetBox.center.dy);

      final dragGesture = await tester.startGesture(startHandle);
      await tester.pump(const Duration(milliseconds: 50));
      await dragGesture.moveTo(rightZoneTarget);
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Right column'), findsOneWidget);
      await dragGesture.up();
      await tester.pumpAndSettle();

      // Verify a 2-column 2D row was created with 50% / 50% split
      expect(find.text('2-column 2D row · 50% / 50%'), findsOneWidget);

      final gridCard = find.byWidgetPredicate(
        (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('element:grid-'),
      );
      expect(gridCard, findsOneWidget);
      final gridId = (gridCard.evaluate().single.widget.key! as ValueKey<String>).value.substring(8);

      // Verify both fields render side-by-side horizontally on the live PaperView!
      final paper = byKey('layout-live-paper');
      final leftTableX = tester.getTopLeft(find.descendant(of: paper, matching: find.text('Table 12  4 guests'))).dx;
      final rightServerX = tester.getTopLeft(find.descendant(of: paper, matching: find.text('Server Amy'))).dx;
      expect(leftTableX, lessThan(rightServerX));

      // 2. Drag `field:footer` (`Closing lines`) into Column 2 to stack vertically under `server_date`
      final cellFinders = find.byWidgetPredicate(
        (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('grid-cell:$gridId:'),
      );
      expect(cellFinders, findsNWidgets(2));
      final col2Center = tester.getCenter(cellFinders.at(1));
      final footerHandle = tester.getCenter(byKey('drag:field:footer'));
      await tester.timedDragFrom(footerHandle, col2Center - footerHandle, const Duration(milliseconds: 180));
      await tester.pumpAndSettle();

      // 3. Drag the vertical column splitter bar left to resize Column 1 narrower / Column 2 wider
      final splitter = byKey('grid-splitter:$gridId:0');
      expect(splitter, findsOneWidget);
      await tester.drag(splitter, const Offset(-130, 0));
      await tester.pumpAndSettle();
      expect(find.text('2-column 2D row · 50% / 50%'), findsNothing);

      // 4. Open grid row inspector, apply 33% / 67% preset, Full grid border, Middle vertical align, and invert Col 1
      await tester.tap(find.textContaining('2-column 2D row ·'));
      await tester.pumpAndSettle();
      await tester.tap(byKey('grid-ratio:$gridId:4-8'));
      await tester.pumpAndSettle();
      expect(find.text('2-column 2D row · 33% / 67%'), findsOneWidget);

      await tester.tap(byKey('grid-border:$gridId:grid'));
      await tester.pumpAndSettle();
      await tester.tap(byKey('grid-valign:$gridId:center'));
      await tester.pumpAndSettle();

      final col1Invert = find
          .byWidgetPredicate(
            (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('cell-invert:$gridId:'),
          )
          .first;
      await tester.tap(col1Invert);
      await tester.pumpAndSettle();

      // 5. Tap nested `footer` (`Closing lines`) inside Column 2 to open its full-width inspector and make it Bold
      await tester.tap(find.descendant(of: cellFinders.at(1), matching: find.text('Closing lines')));
      await tester.pumpAndSettle();
      await tester.tap(byKey('bold:field:footer'));
      await tester.pumpAndSettle();

      // 6. Save and verify the 2D grid row, column flexes, cell invert, border, valign, and nested elements persist
      await tester.tap(byKey('layouts-save'));
      await tester.pumpAndSettle();

      final savedProfiles = (t.hub.printLayouts!['profiles'] as List).cast<Map<String, dynamic>>();
      final savedBill = LayoutProfile.fromJson(savedProfiles.firstWhere((p) => p['id'] == 'bill-default'));
      final savedGrid = savedBill.elements.firstWhere((e) => e.isGrid);
      expect(savedGrid.border, 'grid');
      expect(savedGrid.valign, 'center');
      expect(savedGrid.cells.length, 2);
      expect(savedGrid.cells[0].flex, 4);
      expect(savedGrid.cells[0].invert, isTrue);
      expect(savedGrid.cells[0].elements.map((e) => e.field).toList(), ['order_info']);
      expect(savedGrid.cells[1].flex, 8);
      expect(savedGrid.cells[1].elements.map((e) => e.field).toList(), ['server_date', 'footer']);
      expect(savedGrid.cells[1].elements[1].bold, isTrue);

      // 7. Unsplit restores all nested built-in fields to sequential full-width rows
      await tester.tap(byKey('grid-unsplit:$gridId'));
      await tester.pumpAndSettle();
      expect(find.textContaining('2-column 2D row'), findsNothing);
      expect(byKey('element:field:order_info'), findsOneWidget);
      expect(byKey('element:field:server_date'), findsOneWidget);
      expect(byKey('element:field:footer'), findsOneWidget);
    },
  );

  testWidgets('2D grid row supports + Column, column picker dialog, empty-column collapse, and narrow 360px phones', (
    tester,
  ) async {
    await pumpLayouts(tester, size: const Size(360, 780), textScale: 1.25, initialDocType: 'ticket');
    expect(tester.takeException(), isNull);

    // Add a 2D side-by-side grid row via AddLayoutElementDialog on a narrow 360px phone
    await show(tester, byKey('layout-element-add'));
    await tester.tap(byKey('layout-element-add'));
    await tester.pumpAndSettle();
    await tester.tap(byKey('add-kind:grid_row'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    final gridFinder = find.byWidgetPredicate(
      (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('element:grid_row-'),
    );
    final gridId = (gridFinder.evaluate().single.widget.key! as ValueKey<String>).value.substring(8);

    // Put a Delivery Address QR code into Column 1 and move `station_header` into Column 2 via PickColumnElementDialog
    final picks = find.byWidgetPredicate(
      (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('cell-pick:$gridId:'),
    );
    await show(tester, picks.at(0));
    await tester.tap(picks.at(0));
    await tester.pumpAndSettle();
    await tester.tap(byKey('col-new:barcode_delivery'));
    await tester.pumpAndSettle();

    final picksAfter = find.byWidgetPredicate(
      (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('cell-pick:$gridId:'),
    );
    await show(tester, picksAfter.at(1));
    await tester.tap(picksAfter.at(1));
    await tester.pumpAndSettle();
    await tester.ensureVisible(byKey('col-move:field:station_header'));
    await tester.pumpAndSettle();
    await tester.tap(byKey('col-move:field:station_header'));
    await tester.pumpAndSettle();

    // Add a 3rd column on the 360px narrow phone and ensure zero overflow in both Edit and Preview modes
    await show(tester, byKey('grid-add-col:$gridId'));
    await tester.tap(byKey('grid-add-col:$gridId'));
    await tester.pumpAndSettle();
    expect(find.textContaining('3-column 2D row'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Switch to Preview tab on narrow phone: Delivery scenario shows QR + station side-by-side; Dine-in collapses QR!
    await tester.tap(find.text('Preview'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Directions: 74 Elm Street'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(byKey('scenario:dine_in'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Directions: 74 Elm Street'), findsNothing);
    expect(find.text('WOK 1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
