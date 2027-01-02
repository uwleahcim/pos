import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/print_layouts.dart';
import 'package:pos_app/screens/location_settings_screen.dart';
import 'package:pos_app/screens/paper_view.dart';
import 'package:pos_app/screens/print_layouts_screen.dart';
import 'package:pos_app/screens/printers_screen.dart';

import 'hub.dart';
import 'text_size.dart';

Finder byKey(String name) => find.byKey(ValueKey(name));

Future<void> show(WidgetTester tester, Finder finder) async {
  final scrollable = find.byType(Scrollable).first;
  if (finder.evaluate().isEmpty) {
    final state = tester.state<ScrollableState>(scrollable);
    if (state.position.pixels > 0) {
      state.position.jumpTo(0);
      await tester.pumpAndSettle();
    }
  }
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(finder, 200, scrollable: scrollable);
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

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
  test('models, emblem generator and 0-ms preview handle atomic fields, sizes, 58mm paper and custom blocks', () {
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
        const LayoutElement(
          id: 'txt',
          kind: 'custom_text',
          text: 'Table {table} · Server {server} · {phone}',
          size: 'small',
        ),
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
    // (the sample of an unpaid bill is a table's, as on the hub: it has no order number; a delivery's has)
    expect(steps.any((s) => s.kind == 'barcode' && s.text == 'https://pay.example/?due=16.22'), isTrue);
    expect(steps.any((s) => s.kind == 'line' && s.text == 'Pay # (16.22)'), isTrue);
    final delivered = buildInstantPreview(customBill, [emblem], scenario: 'delivery').single;
    expect(delivered.any((s) => s.kind == 'barcode' && s.text == 'https://pay.example/88?due=0.00'), isTrue);
    expect(delivered.any((s) => s.kind == 'line' && s.text == 'Pay #88 (0.00)'), isTrue);
    expect(steps.any((s) => s.kind == 'line' && s.text == 'Table 12 · Server Amy · (781) 555-0148'), isTrue);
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

    // Move station_header down below grid:ticket_meta
    await show(tester, byKey('down:field:station_header'));
    await tester.tap(byKey('down:field:station_header'));
    await tester.pumpAndSettle();

    // Expand Dishes field: verify Medium size chip works, then set Extra large size, Center align, Inverted, and Medium modifier size
    await show(tester, byKey('element:field:dishes'));
    await tester.tap(find.text('Dishes, choices & notes'));
    await tester.pumpAndSettle();

    await show(tester, byKey('size-slider:field:dishes'));
    await pickSize(tester, 'size-slider:field:dishes', 'medium');
    expect(find.textContaining('Medium'), findsWidgets);

    await pickSize(tester, 'size-slider:field:dishes', 'xlarge');

    await tester.tap(byKey('align:field:dishes:center'));
    await tester.pumpAndSettle();

    await tester.tap(byKey('invert:field:dishes'));
    await tester.pumpAndSettle();

    await show(tester, byKey('mod-size-slider:field:dishes'));
    await pickSize(tester, 'mod-size-slider:field:dishes', 'medium');

    // Save changes via SaveBarScaffold
    await tester.tap(byKey('layouts-save'));
    await tester.pumpAndSettle();

    expect(t.hub.printLayoutsAuth, 'Bearer tok-admin');
    final savedProfiles = (t.hub.printLayouts!['profiles'] as List).cast<Map<String, dynamic>>();
    final savedKitchen = LayoutProfile.fromJson(savedProfiles.firstWhere((p) => p['id'] == 'ticket-default'));
    expect(savedKitchen.paperWidth, '58mm');
    expect(savedKitchen.elements[0].id, 'grid:ticket_meta');
    expect(savedKitchen.elements[1].field, 'station_header');
    expect(savedKitchen.findElement('field:server')!.enabled, isFalse);

    final dishes = savedKitchen.findElement('field:dishes')!;
    expect(dishes.size, 'xlarge');
    expect(dishes.align, 'center');
    expect(dishes.invert, isTrue);
    expect(dishes.options['mod_size'], 'medium');
  });

  testWidgets('a barcode whose typed data is more than its kind holds says so under the data', (tester) async {
    // The hub prints no code of a part of its data, and does not save such a layout (audit of 2026-12-10,
    // fourth pass). It also refuses to draw the draft, so the editor has only its own drawing, and nothing
    // said why the save would fail.
    await pumpLayouts(tester, size: const Size(1100, 2600), initialDocType: 'bill');
    await tester.tap(byKey('layout-element-add'));
    await tester.pumpAndSettle();
    await tester.tap(byKey('add-kind:barcode_2d'));
    await tester.pumpAndSettle();
    final card = find.byWidgetPredicate(
      (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('sym:barcode_2d-'),
    );
    await show(tester, card.first);
    final id = (card.evaluate().first.widget.key! as ValueKey<String>).value.split(':')[1];
    const tooLong = 'Too long before any placeholder is filled in: ';

    await tester.enterText(byKey('barcode-data:$id'), '${'a' * 270}{order_no}');
    await tester.pumpAndSettle();
    expect(find.textContaining(tooLong), findsNothing);

    await tester.enterText(byKey('barcode-data:$id'), '${'a' * 271}{order_no}');
    await tester.pumpAndSettle();
    expect(find.text('${tooLong}271 bytes, and a QR code holds 270.'), findsOneWidget);

    await tester.tap(byKey('sym:$id:pdf417'));
    await tester.pumpAndSettle();
    expect(find.text('${tooLong}271 bytes, and a PDF417 holds 240.'), findsOneWidget);

    await tester.enterText(byKey('barcode-data:$id'), 'https://pay.pos.local/check/{order_no}');
    await tester.pumpAndSettle();
    expect(find.textContaining(tooLong), findsNothing);
  });

  testWidgets('adds 2D barcodes (QR, PDF417, Data Matrix), logos, custom text, tip guide, divider & spacer', (
    tester,
  ) async {
    final t = await pumpLayouts(tester, size: const Size(1100, 2600), initialDocType: 'bill');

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
    await show(tester, barcodeCard.first);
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
    await show(tester, byKey('layout-element-add'));
    await tester.tap(byKey('layout-element-add'));
    await tester.pumpAndSettle();
    await tester.tap(byKey('add-kind:logo'));
    await tester.pumpAndSettle();

    expect(find.text('Add monochrome logo'), findsOneWidget);
    // (a device that does not open its photos: said in the words the texts say it in, and in none of its own)
    const photos = MethodChannel('plugins.flutter.io/image_picker');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      photos,
      (_) async =>
          throw PlatformException(code: 'photo_access_denied', message: 'The user did not allow photo access.'),
    );
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(photos, null));
    await tester.tap(byKey('logo-upload-file'));
    await tester.pumpAndSettle();
    expect(find.text('The pictures could not be opened on this device.'), findsOneWidget);
    await tester.enterText(byKey('logo-emblem-text'), 'DRAGON');
    await tester.pumpAndSettle();
    expect(find.textContaining('could not be opened'), findsNothing);
    await tester.tap(byKey('logo-emblem-invert'));
    await tester.pumpAndSettle();
    await tester.tap(byKey('logo-confirm'));
    await tester.pumpAndSettle();
    expect(find.text('Logo · DRAGON'), findsOneWidget);

    // 3. Add suggested tips & signature block
    await show(tester, byKey('layout-element-add'));
    await tester.tap(byKey('layout-element-add'));
    await tester.pumpAndSettle();
    await tester.tap(byKey('add-kind:tip_guide'));
    await tester.pumpAndSettle();
    await show(tester, find.text('Suggested tips & signature'));
    expect(find.text('Suggested tips & signature'), findsOneWidget);

    // 4. Add custom text
    await show(tester, byKey('layout-element-add'));
    await tester.tap(byKey('layout-element-add'));
    await tester.pumpAndSettle();
    await tester.tap(byKey('add-kind:custom_text'));
    await tester.pumpAndSettle();

    // 5. Add double divider and 3-line spacer
    await show(tester, byKey('layout-element-add'));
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
    expect(
      kinds,
      containsAll(['logo', 'field', 'grid_row', 'barcode_2d', 'tip_guide', 'custom_text', 'divider', 'spacer']),
    );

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
    final t = await pumpLayouts(tester, size: const Size(1100, 2200));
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
    await show(tester, presetFinder);
    expect(presetFinder, findsOneWidget);

    // Switch QR code option to Delivery address (Maps)
    await tester.tap(presetFinder);
    await tester.pumpAndSettle();

    expect(find.text('QR code · Delivery address'), findsOneWidget);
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

  testWidgets('dragging fields, 2D grid rows, and added elements by their handles rearranges the print order', (
    tester,
  ) async {
    final t = await pumpLayouts(tester, size: const Size(1100, 2200));
    await tester.tap(byKey('profile:ticket-default'));
    await tester.pumpAndSettle();

    // Initially station_header is above grid:order_banner
    expect(
      tester.getTopLeft(byKey('element:field:station_header')).dy,
      lessThan(tester.getTopLeft(byKey('element:grid:order_banner')).dy),
    );

    // Drag grid:order_banner upward above station_header by its handle
    await tester.drag(byKey('drag:grid:order_banner'), const Offset(0, -280));
    await tester.pumpAndSettle();

    expect(
      tester.getTopLeft(byKey('element:grid:order_banner')).dy,
      lessThan(tester.getTopLeft(byKey('element:field:station_header')).dy),
    );

    // Focus grid:footer_stamp, add a divider right below it, then drag the divider upward above grid:footer_stamp
    await show(tester, byKey('element:grid:footer_stamp'));
    await tester.tap(
      find.descendant(of: byKey('element:grid:footer_stamp'), matching: find.textContaining('2-column')),
    );
    await tester.pumpAndSettle();

    await show(tester, byKey('layout-element-add'));
    await tester.tap(byKey('layout-element-add'));
    await tester.pumpAndSettle();
    await tester.tap(byKey('add-kind:divider'));
    await tester.pumpAndSettle();

    final divHandle = find.byWidgetPredicate(
      (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('drag:divider-'),
    );
    await show(tester, divHandle);
    final divId = (divHandle.evaluate().single.widget.key! as ValueKey<String>).value.substring(5);
    expect(
      tester.getTopLeft(byKey('element:$divId')).dy,
      greaterThan(tester.getTopLeft(byKey('element:grid:footer_stamp')).dy),
    );

    await tester.drag(divHandle, const Offset(0, -260));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(byKey('element:$divId')).dy,
      lessThan(tester.getTopLeft(byKey('element:grid:footer_stamp')).dy),
    );

    // Save and verify the dragged order is persisted
    await tester.tap(byKey('layouts-save'));
    await tester.pumpAndSettle();
    final saved = (t.hub.printLayouts!['profiles'] as List).cast<Map<String, dynamic>>();
    final kitchen = LayoutProfile.fromJson(saved.firstWhere((p) => p['id'] == 'ticket-default'));
    expect(kitchen.elements.first.id, 'grid:order_banner');
    expect(
      kitchen.elements.indexWhere((e) => e.id == divId),
      lessThan(kitchen.elements.indexWhere((e) => e.id == 'grid:footer_stamp')),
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
              'phone': '617-555-0192',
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

    await tester.tap(byKey('preview-station:bar'));
    await tester.pumpAndSettle();
    expect(find.text('2 x Yuzu Spritz'), findsOneWidget);
    expect(find.text('1 x Crispy Duck'), findsNothing);

    await tester.tap(byKey('preview-existing-ticket'));
    await tester.pumpAndSettle();
    // The ticket the preview shows now is lit in the list, with no tick after it (docs/one-look.md).
    ListTile line(String order) => tester.widget<ListTile>(byKey('existing-ticket:$order'));
    final scheme = Theme.of(tester.element(byKey('existing-ticket:tbl-15'))).colorScheme;
    expect(line('tbl-15').selected, isTrue);
    expect(line('tbl-15').selectedTileColor, scheme.primaryContainer);
    expect(line('tbl-15').selectedColor, scheme.onPrimaryContainer);
    expect(line('tbl-15').trailing, isNull);
    expect(line('dlv-99').selected, isFalse);
    await tester.tap(byKey('existing-ticket:dlv-99'));
    await tester.pumpAndSettle();
    expect(find.text('1 x Spicy Dan Dan Noodles'), findsOneWidget);

    await show(tester, byKey('layout-element-add'));
    await tester.tap(byKey('layout-element-add'));
    await tester.pumpAndSettle();
    await tester.tap(byKey('add-kind:barcode_delivery'));
    await tester.pumpAndSettle();
    expect(find.text('Directions: 25 Beacon St, Boston, MA 02108'), findsOneWidget);

    await tester.tap(byKey('layout-sample'));
    await tester.pumpAndSettle();
    await tester.tap(byKey('sample-printer:p1'));
    await tester.pumpAndSettle();
    expect(t.hub.layoutSamples.single['order_id'], 'dlv-99');
  });

  testWidgets(
    'every field option & split atomic delivery/phone/totals fields work: divider styles, two-column invert, phone options, 0-or-6 tip percents & scenario auto-switch',
    (tester) async {
      final t = await pumpLayouts(tester, size: const Size(1100, 3600));

      // 1. Select To-go & bag ticket override: [BAG 1] and kitchen note are shown; toggling show_seats hides [BAG 1]
      await tester.tap(byKey('profile:ticket-takeout'));
      await tester.pumpAndSettle();
      expect(find.textContaining('[BAG 1]'), findsOneWidget);
      expect(find.textContaining('** cut in 8 **'), findsOneWidget);

      await show(tester, byKey('element:field:dishes'));
      await tester.tap(find.text('Dishes, choices & notes'));
      await tester.pumpAndSettle();

      await show(tester, byKey('opt:field:dishes:show_seats'));
      await tester.tap(byKey('opt:field:dishes:show_seats'));
      await tester.pumpAndSettle();
      expect(find.textContaining('[BAG 1]'), findsNothing);

      await show(tester, byKey('mod-size-slider:field:dishes'));
      await pickSize(tester, 'mod-size-slider:field:dishes', 'xlarge');

      // 2. Built-in divider field (`top_rule`) expands and switches to Stars (* * *)
      await show(tester, byKey('element:field:top_rule'));
      await tester.tap(find.text('Header divider'));
      await tester.pumpAndSettle();
      await show(tester, byKey('rule-style:field:top_rule:stars'));
      await tester.tap(byKey('rule-style:field:top_rule:stars'));
      await tester.pumpAndSettle();
      expect(find.textContaining('* * *'), findsWidgets);

      // 3. Nested atomic field (`ticket_number` inside `grid:ticket_meta`) opens full-width inspector & supports alignment/invert
      await show(tester, byKey('element:field:ticket_number'));
      await tester.tap(find.text('Ticket #'));
      await tester.pumpAndSettle();
      expect(byKey('align:field:ticket_number:center'), findsOneWidget);
      await tester.tap(byKey('invert:field:ticket_number'));
      await tester.pumpAndSettle();

      // 4. Expand collapsible matching rules (`toggle-match-rules`) and verify ticket kinds (`void`) chip works
      await show(tester, byKey('toggle-match-rules'));
      await tester.tap(byKey('toggle-match-rules'));
      await tester.pumpAndSettle();
      await show(tester, byKey('match-kind:void'));
      await tester.tap(byKey('match-kind:void'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Void'), findsWidgets);

      // 5. Switch to Bills & receipts (`family:bill` auto-selects Default Guest bill): verify split atomic fields
      await show(tester, byKey('family:bill'));
      await tester.tap(byKey('family:bill'));
      await tester.pumpAndSettle();
      expect(find.text('Delivery heading'), findsOneWidget);
      expect(find.text('Delivery address'), findsOneWidget);
      expect(find.text('Customer phone'), findsOneWidget);
      expect(find.text('Delivery / driver note'), findsOneWidget);
      expect(find.text('Subtotal'), findsWidgets);
      expect(find.text('Discounts & comps'), findsOneWidget);
      expect(find.text('Service & delivery charges'), findsOneWidget);
      expect(find.text('Sales tax'), findsOneWidget);
      expect(find.text('Payments & change'), findsOneWidget);
      expect(find.text('Balance due / paid status'), findsOneWidget);

      // Two-column field (`Subtotal`) hides Left/Center/Right chips
      await show(tester, byKey('element:field:subtotal'));
      await tester.tap(byKey('element:field:subtotal'));
      await tester.pumpAndSettle();
      expect(byKey('align:field:subtotal:center'), findsNothing);

      // Expanding `Delivery address` auto-switches preview scenario to Delivery bill
      expect(find.textContaining('74 Elm Street'), findsNothing);
      await show(tester, byKey('element:field:delivery_address'));
      await tester.tap(find.text('Delivery address'));
      await tester.pumpAndSettle();
      expect(find.textContaining('74 Elm Street'), findsOneWidget);
      expect(find.text('Phone (781) 555-0148'), findsOneWidget);
      expect(find.text('Ring side buzzer'), findsOneWidget);

      // Expand `Customer phone` and toggle `Show "Phone" prefix` off -> `(781) 555-0148` without prefix!
      await show(tester, byKey('element:field:customer_phone'));
      await tester.tap(find.text('Customer phone'));
      await tester.pumpAndSettle();
      await show(tester, byKey('opt:field:customer_phone:show_label'));
      await tester.tap(byKey('opt:field:customer_phone:show_label'));
      await tester.pumpAndSettle();
      expect(find.text('Phone (781) 555-0148'), findsNothing);
      expect(find.text('(781) 555-0148'), findsOneWidget);

      // Toggle `Delivery / driver note` off independently while keeping `Delivery address` and `Customer phone`!
      await show(tester, byKey('toggle:field:delivery_note'));
      await tester.tap(byKey('toggle:field:delivery_note'));
      await tester.pumpAndSettle();
      expect(find.text('Ring side buzzer'), findsNothing);
      expect(find.textContaining('74 Elm Street'), findsOneWidget);
      expect(find.text('(781) 555-0148'), findsOneWidget);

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
      await show(tester, tipPct18);
      final tipId = (tipPct18.evaluate().single.widget.key! as ValueKey<String>).value.split(':')[1];

      for (final pct in const [18, 20, 25]) {
        await show(tester, byKey('tip-pct:$tipId:$pct'));
        await tester.tap(byKey('tip-pct:$tipId:$pct'));
        await tester.pumpAndSettle();
      }
      expect(find.textContaining('Blank tip lines'), findsOneWidget);
      expect(find.text('Suggested tip'), findsNothing);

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
      expect(savedTakeout.findElement('field:top_rule')!.options['style'], 'stars');
      expect(savedTakeout.findElement('field:ticket_number')!.invert, isTrue);
      expect(savedTakeout.findElement('field:dishes')!.options['mod_size'], 'xlarge');

      final savedBill = LayoutProfile.fromJson(savedProfiles.firstWhere((p) => p['id'] == 'bill-default'));
      expect(savedBill.findElement('field:customer_phone')!.options['show_label'], isFalse);
      expect(savedBill.findElement('field:delivery_note')!.enabled, isFalse);
      expect(savedBill.elements.firstWhere((e) => e.kind == 'tip_guide').percents, [15, 18, 20, 22, 25, 30]);
    },
  );

  testWidgets(
    '2D drag-and-drop grid editor splits atomic fields side-by-side (e.g. Delivery address | Customer phone), stacks in columns, resizes splitters, styles borders/cells, and saves',
    (tester) async {
      final t = await pumpLayouts(tester, size: const Size(1180, 2800), initialDocType: 'bill');
      await tester.tap(byKey('scenario:delivery'));
      await tester.pumpAndSettle();

      // 1. Drag `field:customer_phone` onto the RIGHT half of `field:delivery_address` to place them side-by-side!
      await show(tester, byKey('element:field:customer_phone'));
      final startHandle = tester.getCenter(byKey('drag:field:customer_phone'));
      final targetBox = tester.getRect(byKey('element:field:delivery_address'));
      final rightZoneTarget = Offset(targetBox.left + targetBox.width * 0.78, targetBox.center.dy);

      final dragGesture = await tester.startGesture(startHandle);
      await tester.pump(const Duration(milliseconds: 50));
      await dragGesture.moveTo(rightZoneTarget);
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Right column'), findsOneWidget);
      await dragGesture.up();
      await tester.pumpAndSettle();

      // Verify a new 2-column 2D row was created with 50% / 50% split
      expect(find.text('2-column 2D row · 50% / 50%'), findsOneWidget);

      final gridCard = find.byWidgetPredicate(
        (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('element:grid-'),
      );
      expect(gridCard, findsOneWidget);
      final gridId = (gridCard.evaluate().single.widget.key! as ValueKey<String>).value.substring(8);

      // Verify Delivery address and Customer phone render side-by-side horizontally on the live PaperView!
      final paper = byKey('layout-live-paper');
      final leftAddrX = tester
          .getTopLeft(find.descendant(of: paper, matching: find.textContaining('74 Elm Street')))
          .dx;
      final rightPhoneX = tester.getTopLeft(find.descendant(of: paper, matching: find.text('Phone (781) 555-0148'))).dx;
      expect(leftAddrX, lessThan(rightPhoneX));

      // 2. Drag `field:delivery_note` into Column 2 to stack vertically under `customer_phone`
      final cellFinders = find.byWidgetPredicate(
        (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('grid-cell:$gridId:'),
      );
      expect(cellFinders, findsNWidgets(2));
      final col2Center = tester.getCenter(cellFinders.at(1));
      final noteHandle = tester.getCenter(byKey('drag:field:delivery_note'));
      await tester.timedDragFrom(noteHandle, col2Center - noteHandle, const Duration(milliseconds: 180));
      await tester.pumpAndSettle();

      // 3. Drag the vertical column splitter bar left to resize Column 1 narrower / Column 2 wider
      final splitter = byKey('grid-splitter:$gridId:0');
      expect(splitter, findsOneWidget);
      await tester.drag(splitter, const Offset(-130, 0));
      await tester.pumpAndSettle();
      expect(find.text('2-column 2D row · 50% / 50%'), findsNothing);

      // 4. Open grid row inspector, apply 33% / 67% preset, Full grid border, Middle vertical align, and invert Col 1
      await tester.tap(find.textContaining('2-column 2D row ·').first);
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

      // 5. Tap nested `delivery_note` inside Column 2 to open its full-width inspector and toggle Bold off
      await tester.tap(find.descendant(of: cellFinders.at(1), matching: find.text('Delivery / driver note')));
      await tester.pumpAndSettle();
      await tester.tap(byKey('bold:field:delivery_note'));
      await tester.pumpAndSettle();

      // 6. Save and verify the 2D grid row, column flexes, cell invert, border, valign, and nested elements persist
      await tester.tap(byKey('layouts-save'));
      await tester.pumpAndSettle();

      final savedProfiles = (t.hub.printLayouts!['profiles'] as List).cast<Map<String, dynamic>>();
      final savedBill = LayoutProfile.fromJson(savedProfiles.firstWhere((p) => p['id'] == 'bill-default'));
      final savedGrid = savedBill.elements.firstWhere((e) => e.id == gridId);
      expect(savedGrid.border, 'grid');
      expect(savedGrid.valign, 'center');
      expect(savedGrid.cells.length, 2);
      expect(savedGrid.cells[0].flex, 4);
      expect(savedGrid.cells[0].invert, isTrue);
      expect(savedGrid.cells[0].elements.map((e) => e.field).toList(), ['delivery_address']);
      expect(savedGrid.cells[1].flex, 8);
      expect(savedGrid.cells[1].elements.map((e) => e.field).toList(), ['customer_phone', 'delivery_note']);
      expect(savedGrid.cells[1].elements[1].bold, isFalse);

      // 7. Unsplit restores all nested built-in fields to sequential full-width rows
      await tester.tap(byKey('grid-unsplit:$gridId'));
      await tester.pumpAndSettle();
      expect(byKey('element:field:delivery_address'), findsOneWidget);
      expect(byKey('element:field:customer_phone'), findsOneWidget);
      expect(byKey('element:field:delivery_note'), findsOneWidget);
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

    // Add a 3rd column on the 360px narrow phone (there the button stands in the row's settings) and ensure zero
    // overflow in both Edit and Preview modes
    await show(tester, byKey('element:$gridId'));
    await tester.tap(find.descendant(of: byKey('element:$gridId'), matching: find.byIcon(Icons.tune_outlined)));
    await tester.pumpAndSettle();
    await show(tester, byKey('grid-add-col:$gridId'));
    await tester.tap(byKey('grid-add-col:$gridId'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: byKey('element:$gridId'), matching: find.textContaining('Col 3 · ')), findsOneWidget);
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

  testWidgets(
    'bounding box groups elements & 2D rows inside divider-matching outlines, shrinks printable width via margin, and unboxes cleanly',
    (tester) async {
      final t = await pumpLayouts(tester, size: const Size(1180, 1800), initialDocType: 'bill');

      // 1. Add a Bounding box from Add element
      await show(tester, byKey('layout-element-add'));
      await tester.tap(byKey('layout-element-add'));
      await tester.pumpAndSettle();
      expect(find.text('Bounding box'), findsOneWidget);
      await tester.tap(byKey('add-kind:box'));
      await tester.pumpAndSettle();

      final boxFinder = find.byWidgetPredicate(
        (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('element:box-'),
      );
      expect(boxFinder, findsOneWidget);
      final boxId = (boxFinder.evaluate().single.widget.key! as ValueKey<String>).value.substring(8);

      // 2. Drag `restaurant_name` directly onto the bounding box drop zone, and move `subtotal` + `grid:order_info` via `+` picker
      await show(tester, byKey('box-drop:$boxId'));
      final dragName = await tester.startGesture(tester.getCenter(byKey('drag:field:restaurant_name')));
      await tester.pump(const Duration(milliseconds: 50));
      await dragName.moveTo(tester.getCenter(byKey('box-drop:$boxId')));
      await tester.pump(const Duration(milliseconds: 50));
      await dragName.up();
      await tester.pumpAndSettle();

      await show(tester, byKey('box-pick:$boxId'));
      await tester.tap(byKey('box-pick:$boxId'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(byKey('col-move:field:subtotal'));
      await tester.pumpAndSettle();
      await tester.tap(byKey('col-move:field:subtotal'));
      await tester.pumpAndSettle();

      await show(tester, byKey('box-pick:$boxId'));
      await tester.tap(byKey('box-pick:$boxId'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(byKey('col-move:grid:order_info'));
      await tester.pumpAndSettle();
      await tester.tap(byKey('col-move:grid:order_info'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Bounding box · Solid line (3)'), findsOneWidget);

      // 3. Cycle through divider-matching outline styles (`dashed`, `stars`, `double`) and adjust outer `margin` to 48 dots
      for (final st in const ['dashed', 'stars', 'double']) {
        await show(tester, byKey('box-style:$boxId:$st'));
        await tester.tap(byKey('box-style:$boxId:$st'));
        await tester.pumpAndSettle();
      }
      await show(tester, byKey('box-margin:$boxId:48'));
      await tester.tap(byKey('box-margin:$boxId:48'));
      await tester.pumpAndSettle();
      await show(tester, byKey('box-padding:$boxId:20'));
      await tester.tap(byKey('box-padding:$boxId:20'));
      await tester.pumpAndSettle();

      // Margin 48 + Double border (6) + Padding 20 on 576 dots -> inner width 428 dots (74% printable width)
      expect(find.textContaining('Margin 48 dots · 74% printable width'), findsOneWidget);

      // Verify live PaperView receives the `box` step with `double` style, `margin: 48`, `padding: 20`, and nested steps
      final livePaper = tester.widget<PaperView>(byKey('layout-live-paper'));
      final boxStep = livePaper.pages.first.firstWhere((s) => s.kind == 'box');
      expect(boxStep.ruleStyle, 'double');
      expect(boxStep.margin, 48);
      expect(boxStep.padding, 20);
      expect(boxStep.steps.any((s) => s.kind == 'line' && s.text == 'Golden Dragon Kitchen'), isTrue);
      expect(boxStep.steps.any((s) => s.kind == 'cols' && s.text == 'Subtotal'), isTrue);
      expect(boxStep.steps.any((s) => s.kind == 'grid'), isTrue);
      expect(tester.takeException(), isNull);

      // 4. Save to the hub and verify the bounding box and its nested elements persist cleanly
      await tester.tap(byKey('layouts-save'));
      await tester.pumpAndSettle();

      final savedProfiles = (t.hub.printLayouts!['profiles'] as List).cast<Map<String, dynamic>>();
      final savedBill = LayoutProfile.fromJson(savedProfiles.firstWhere((p) => p['id'] == 'bill-default'));
      final savedBox = savedBill.elements.firstWhere((e) => e.id == boxId);
      expect(savedBox.isBox, isTrue);
      expect(savedBox.style, 'double');
      expect(savedBox.margin, 48);
      expect(savedBox.padding, 20);
      expect(savedBox.elements.map((e) => e.id).toList(), [
        'field:restaurant_name',
        'field:subtotal',
        'grid:order_info',
      ]);

      // 5. Unbox (`box-unbox:<id>`) unwraps all nested fields and 2D rows back to top-level without losing anything
      await show(tester, byKey('box-unbox:$boxId'));
      await tester.tap(byKey('box-unbox:$boxId'));
      await tester.pumpAndSettle();
      expect(byKey('element:$boxId'), findsNothing);
      expect(byKey('element:field:restaurant_name'), findsOneWidget);
      expect(byKey('element:field:subtotal'), findsOneWidget);
      expect(byKey('element:grid:order_info'), findsOneWidget);
    },
  );

  testWidgets(
    'organizes paper types into 4 dedicated tabs with Default base layout selected first and priority-numbered overrides',
    (tester) async {
      final t = await pumpLayouts(tester, size: const Size(1100, 1500));

      // 1. Opens on Kitchen & bar tickets (`family:ticket`) with Default `Kitchen ticket` selected ABOVE `#1 To-go & bag ticket`
      expect(find.text('Kitchen & bar tickets'), findsOneWidget);
      expect(find.text('Bills & receipts'), findsOneWidget);
      expect(find.text('Pack sheets'), findsOneWidget);
      expect(find.text('Bag labels'), findsOneWidget);
      expect(find.text('DEFAULT'), findsOneWidget);
      expect(find.text('2D layout grid & fields · Kitchen ticket'), findsOneWidget);
      expect(
        tester.getTopLeft(byKey('profile:ticket-default')).dy,
        lessThan(tester.getTopLeft(byKey('profile:ticket-takeout')).dy),
      );
      expect(find.text('#1'), findsOneWidget);
      expect(find.text('Standard'), findsOneWidget);

      // 2. Toggle override `ticket-takeout` off in 1 tap without leaving `Kitchen ticket`
      await tester.tap(byKey('override-enabled:ticket-takeout'));
      await tester.pumpAndSettle();
      expect(find.text('Off'), findsOneWidget);
      expect(find.text('2D layout grid & fields · Kitchen ticket'), findsOneWidget);

      // 3. Switch to `Bills & receipts` (`family:bill`): Default `Guest bill` is auto-selected above `#1 Paid receipt`
      await tester.tap(byKey('family:bill'));
      await tester.pumpAndSettle();
      expect(find.text('2D layout grid & fields · Guest bill'), findsOneWidget);
      expect(
        tester.getTopLeft(byKey('profile:bill-default')).dy,
        lessThan(tester.getTopLeft(byKey('profile:bill-receipt')).dy),
      );

      // Creating a new profile while on `Bills & receipts` pre-selects `bill` paper type and auto-expands matching rules
      await tester.tap(byKey('layout-profile-add'));
      await tester.pumpAndSettle();
      await tester.enterText(byKey('new-profile-name'), 'Patio check');
      await tester.tap(byKey('new-profile-save'));
      await tester.pumpAndSettle();
      expect(find.text('2D layout grid & fields · Patio check'), findsOneWidget);
      expect(byKey('match-pay:unpaid'), findsOneWidget);

      // 4. Switch to `Pack sheets` and `Bag labels`: each selects its `DEFAULT` layout cleanly
      await tester.tap(byKey('family:pack'));
      await tester.pumpAndSettle();
      expect(find.text('DEFAULT'), findsOneWidget);

      await tester.tap(byKey('family:labels'));
      await tester.pumpAndSettle();
      expect(find.text('DEFAULT'), findsOneWidget);

      await tester.tap(byKey('layouts-save'));
      await tester.pumpAndSettle();
      final saved = (t.hub.printLayouts!['profiles'] as List).cast<Map<String, dynamic>>();
      expect(saved.firstWhere((p) => p['id'] == 'ticket-takeout')['enabled'], isFalse);
      expect(saved.any((p) => p['id'] == 'patio-check' && p['doc_type'] == 'bill'), isTrue);
    },
  );

  testWidgets(
    'inserts new elements right where focus last was (including collapsed items, sequential adds, inline insert-below, and inside bounding boxes)',
    (tester) async {
      final t = await pumpLayouts(tester, size: const Size(1100, 1200), initialDocType: 'bill');

      // Initially with no focused item, hint shows top-of-paper placement
      expect(find.textContaining('Inserts at top of paper'), findsOneWidget);

      // 1. Scroll down to `Subtotal`, tap to focus it, then tap AGAIN to collapse it — focus stays on `Subtotal`!
      await show(tester, byKey('element:field:subtotal'));
      await tester.tap(find.descendant(of: byKey('element:field:subtotal'), matching: find.text('Subtotal')).first);
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: byKey('element:field:subtotal'), matching: find.text('Subtotal')).first);
      await tester.pumpAndSettle();

      // Scroll all the way back up to `Add element` and add a Divider line
      await show(tester, byKey('layout-element-add'));
      expect(find.text('Inserts below "Subtotal"'), findsOneWidget);
      await tester.tap(byKey('layout-element-add'));
      await tester.pumpAndSettle();
      expect(find.text('Inserts below "Subtotal"'), findsWidgets);
      await tester.tap(byKey('add-kind:divider'));
      await tester.pumpAndSettle();

      final divCard = find.byWidgetPredicate(
        (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('element:divider-'),
      );
      expect(divCard, findsOneWidget);
      final divId = (divCard.evaluate().single.widget.key! as ValueKey<String>).value.substring(8);

      // Verify _scrollInsertedIntoView automatically scrolled `divCard` onto stage right below `Subtotal`!
      expect(
        tester.getTopLeft(byKey('element:$divId')).dy,
        greaterThan(tester.getTopLeft(byKey('element:field:subtotal')).dy),
      );
      await show(tester, byKey('element:field:discounts'));
      expect(
        tester.getTopLeft(byKey('element:$divId')).dy,
        lessThan(tester.getTopLeft(byKey('element:field:discounts')).dy),
      );

      // 2. Adding a second element (`Custom text`) immediately inserts right below that newly focused divider!
      await show(tester, byKey('layout-element-add'));
      await tester.tap(byKey('layout-element-add'));
      await tester.pumpAndSettle();
      await tester.tap(byKey('add-kind:custom_text'));
      await tester.pumpAndSettle();

      final txtCard = find.byWidgetPredicate(
        (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('element:custom_text-'),
      );
      expect(txtCard, findsOneWidget);
      final txtId = (txtCard.evaluate().single.widget.key! as ValueKey<String>).value.substring(8);
      expect(tester.getTopLeft(byKey('element:$txtId')).dy, greaterThan(tester.getTopLeft(byKey('element:$divId')).dy));
      await show(tester, byKey('element:field:discounts'));
      expect(
        tester.getTopLeft(byKey('element:$txtId')).dy,
        lessThan(tester.getTopLeft(byKey('element:field:discounts')).dy),
      );

      // 3. Inline `Add element below` (`insert-below:field:total`) inserts right below `Total`
      await show(tester, byKey('element:field:total'));
      await tester.tap(find.descendant(of: byKey('element:field:total'), matching: find.text('Total')).first);
      await tester.pumpAndSettle();
      await show(tester, byKey('insert-below:field:total'));
      await tester.tap(byKey('insert-below:field:total'));
      await tester.pumpAndSettle();
      await tester.tap(byKey('add-kind:spacer'));
      await tester.pumpAndSettle();

      final spCard = find.byWidgetPredicate(
        (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('element:spacer-'),
      );
      final spId = (spCard.evaluate().single.widget.key! as ValueKey<String>).value.substring(8);

      // 4. Focusing an element inside a Bounding box inserts subsequent elements inside that box right below it!
      await show(tester, byKey('layout-element-add'));
      await tester.tap(byKey('layout-element-add'));
      await tester.pumpAndSettle();
      await tester.tap(byKey('add-kind:box'));
      await tester.pumpAndSettle();

      final boxCard = find.byWidgetPredicate(
        (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('element:box-'),
      );
      final boxId = (boxCard.evaluate().single.widget.key! as ValueKey<String>).value.substring(8);

      for (final fid in const ['field:tax', 'field:service_charges']) {
        await show(tester, byKey('box-pick:$boxId'));
        await tester.tap(byKey('box-pick:$boxId'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(byKey('col-move:$fid'));
        await tester.pumpAndSettle();
        await tester.tap(byKey('col-move:$fid'));
        await tester.pumpAndSettle();
      }

      // Tap `Sales tax` (first item inside the box) to focus it, then click top-level `Add element` -> `Divider line`
      await show(tester, byKey('element:field:tax'));
      await tester.tap(find.descendant(of: byKey('element:field:tax'), matching: find.text('Sales tax')).first);
      await tester.pumpAndSettle();

      await show(tester, byKey('layout-element-add'));
      expect(find.text('Inserts inside bounding box below "Sales tax"'), findsOneWidget);
      await tester.tap(byKey('layout-element-add'));
      await tester.pumpAndSettle();
      await tester.tap(byKey('add-kind:divider'));
      await tester.pumpAndSettle();

      // Save and verify exact ordering both at top-level and inside the bounding box!
      await tester.tap(byKey('layouts-save'));
      await tester.pumpAndSettle();

      final savedProfiles = (t.hub.printLayouts!['profiles'] as List).cast<Map<String, dynamic>>();
      final savedBill = LayoutProfile.fromJson(savedProfiles.firstWhere((p) => p['id'] == 'bill-default'));
      final topIds = savedBill.elements.map((e) => e.id).toList();

      final subIdx = topIds.indexOf('field:subtotal');
      expect(topIds[subIdx + 1], divId);
      expect(topIds[subIdx + 2], txtId);
      expect(topIds[subIdx + 3], 'field:discounts');

      final totIdx = topIds.indexOf('field:total');
      expect(topIds[totIdx + 1], spId);
      expect(topIds[totIdx + 2], boxId); // box was added right after spacer focus!

      final savedBox = savedBill.elements.firstWhere((e) => e.id == boxId);
      expect(savedBox.elements.length, 3);
      expect(savedBox.elements[0].id, 'field:tax');
      expect(savedBox.elements[1].kind, 'divider');
      expect(savedBox.elements[2].id, 'field:service_charges');
    },
  );
}
