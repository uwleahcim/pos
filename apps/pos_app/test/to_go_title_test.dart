import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/takeout.dart' show whenFor;

import 'every_look.dart';
import 'hub.dart';
import 'look_leftovers_test.dart' show whole;
import 'pin_no_hub_test.dart' show deviceLetters;

/// The name of a to-go order in the bar over its check, in the letters a device draws: the longest of its forms
/// that the bar has the room for, and never one that is cut short in the middle of a name.
void main() {
  setUpAll(deviceLetters);

  /// What the bar calls the order [id] on [look], once it is seen to be whole.
  Future<String> title(WidgetTester tester, Look look, String id, {void Function(Hub hub)? fill}) async {
    late String said;
    late bool all;
    final scene = Scene(
      'the bar of $id',
      (t) => OrderScreen(
        api: t.api,
        outbox: t.outbox,
        photos: t.photos,
        orderId: id,
        session: t.session,
        now: () => theNight().millisecondsSinceEpoch,
      ),
      fill: (hub) {
        evening(hub);
        fill?.call(hub);
      },
      service: true,
    );
    final reported = await draw(
      tester,
      scene,
      PosTheme.light(),
      look,
      drawn: () async {
        final bar = find.descendant(of: find.byKey(const ValueKey('order-title')), matching: find.byType(RichText));
        final words = tester.renderObject<RenderParagraph>(bar);
        (all, said) = (whole(words), words.text.toPlainText());
      },
    );
    expect(reported, isEmpty);
    expect(all, isTrue, reason: '${look.name}: "$said"');
    return said;
  }

  /// The order [id] of the evening with [fields] of its own.
  void Function(Hub hub) having(String id, Map<String, dynamic> fields, {String status = 'open'}) => (hub) {
    final order = hub.orders.firstWhere((order) => order['order_id'] == id)..['status'] = status;
    (order['fields'] as Map<String, dynamic>).addAll(fields);
  };

  for (final (what, id, fill, said) in [
    (
      'a name and a time: a phone keeps the time, whose name stands in the line under it',
      't2',
      null,
      ['#62 · 7:32 PM', '#62', '#62 Linda Chen · 7:32 PM', '#62 Linda Chen · 7:32 PM', '#62 Linda Chen · 7:32 PM'],
    ),
    (
      'a name of forty letters',
      't1',
      null,
      ['#61 · 7:31 PM', '#61', '#61 Maximiliana K · 7:31 PM', '#61 $longGuest · 7:31 PM', '#61 $longGuest · 7:31 PM'],
    ),
    (
      'nobody gave a name',
      't2',
      having('t2', {'customer_name': ''}),
      ['#62 · 7:32 PM', '#62', '#62 To go · 7:32 PM', '#62 To go · 7:32 PM', '#62 To go · 7:32 PM'],
    ),
    (
      'one the hub has not numbered yet is called what it is where a number would stand alone',
      't2',
      having('t2', {'order_no': null}),
      ['To go · 7:32 PM', 'To go', '#… Linda Chen · 7:32 PM', '#… Linda Chen · 7:32 PM', '#… Linda Chen · 7:32 PM'],
    ),
    (
      'a closed one says so everywhere',
      't2',
      having('t2', {}, status: 'closed'),
      [
        '#62 Linda Chen · closed',
        '#62 · closed',
        '#62 Linda Chen · 7:32 PM · closed',
        '#62 Linda Chen · 7:32 PM · closed',
        '#62 Linda Chen · 7:32 PM · closed',
      ],
    ),
  ]) {
    testWidgets(what, (tester) async {
      expect([
        for (final look in [phone, smallPhone, tabletUp, tabletSide, macWide])
          await title(tester, look, id, fill: fill),
      ], said);
    });
  }

  testWidgets('one for another day gives the day up before the name: the line under the bar says it', (tester) async {
    final at = DateTime.now().add(const Duration(days: 5)).copyWith(hour: 12, minute: 0, second: 0, millisecond: 0);
    final later = having('t2', {'promised_at': at.millisecondsSinceEpoch, 'for_later': true});
    expect(
      [
        for (final look in [phone, smallPhone, tabletSide]) await title(tester, look, 't2', fill: later),
      ],
      ['#62 Linda Chen', '#62', '#62 Linda Chen · ${whenFor(at.millisecondsSinceEpoch, DateTime.now())}'],
    );
  });
}
