import 'dart:io' show SocketException;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/outbox.dart';
import 'package:pos_app/phone.dart';
import 'package:pos_app/queue_store.dart';
import 'package:pos_app/screens/status_bar.dart';
import 'package:pos_app/settings.dart';
import 'package:pos_app/words.dart' show inParts;
import 'package:shared_preferences/shared_preferences.dart';

import 'counter_test.dart';
import 'phone_test.dart';

/// The phone's state in the status icon: nothing while the phone is off or registered, a red phone mark on the
/// cloud while it is on but cannot register (a mark on a button that is always there: nothing comes into the
/// bar for it), and a Phone row in the details sheet whenever the phone is on.
void main() {
  late FakeStack stack;
  late PhoneClient phone;

  setUp(() {
    stack = FakeStack();
    phone = PhoneClient(stack);
  });

  test('the status line says what the phone is doing', () async {
    expect(phoneStatusLine(phone), 'Off. Switch on, fill in the PBX, extension and secret, then save');
    await phone.apply(active);
    expect(phoneStatusLine(phone), 'Connecting to ${inParts('pbx.example.com')}');
    stack.events!.registered();
    expect(phoneStatusLine(phone), 'Registered as 301 on ${inParts('pbx.example.com')}');
    stack.events!.incomingCall('c1', number: '7815551234');
    expect(phoneStatusLine(phone), 'Ringing · 781 555 1234');
    stack.events!.callAccepted('c1');
    expect(phoneStatusLine(phone), 'On a call · 781 555 1234');
    stack.events!.callEnded('c1', 'Terminated');
    stack.events!.disconnected('socket closed');
    expect(phoneStatusLine(phone), 'Connecting to ${inParts('pbx.example.com')} · socket closed');
    stack.events!.registrationFailed('401 Unauthorized');
    expect(phoneStatusLine(phone), 'Not registered: 401 Unauthorized');
  });

  Future<void> pumpIcon(WidgetTester tester, {Color? bar}) async {
    final t = await terminal(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(
            backgroundColor: bar,
            actions: [StatusIcon(api: t.api, outbox: t.outbox, phone: phone)],
          ),
        ),
      ),
    );
    await tester.pump();
  }

  final mark = find.byKey(const ValueKey('phone-status'));
  final cloud = find.byKey(const ValueKey('status'));

  testWidgets('a phone that is off, connecting or registered puts no mark on the cloud', (tester) async {
    await pumpIcon(tester);
    expect(mark, findsNothing);
    await phone.apply(active); // connecting, nothing wrong yet
    await tester.pump();
    expect(mark, findsNothing);
    stack.events!.registered();
    await tester.pump();
    expect(mark, findsNothing);
    expect(cloud, findsOneWidget);
    expect(tester.widget<IconButton>(cloud).tooltip, isNot(contains('Phone')));
  });

  testWidgets('a phone that cannot register is a red mark on the cloud: nothing comes into the bar for it', (
    tester,
  ) async {
    // The owner's rule: news is a mark on a button, and nothing shifts by itself. A button of its own came
    // into the bar of the home screen and of every check when the phone dropped, and pushed the rest.
    await pumpIcon(tester);
    final all = find.byType(StatusIcon);
    final (wide, at) = (tester.getSize(all), tester.getRect(cloud));
    final said = tester.widget<IconButton>(cloud).tooltip!; // what the cloud says of the hub
    await phone.apply(active);
    stack.events!.registrationFailed('401 Unauthorized');
    await tester.pump();
    expect(mark, findsOneWidget);
    expect(
      find.descendant(of: cloud, matching: mark),
      findsOneWidget,
      reason: 'on the cloud, not beside it',
    );
    expect(
      find.descendant(of: all, matching: find.byType(IconButton)),
      findsOneWidget,
      reason: 'one button',
    );
    expect((tester.getSize(all), tester.getRect(cloud)), (wide, at), reason: 'the bar is as it was');
    final glyph = tester.widget<Icon>(mark);
    expect(glyph.icon, Icons.phone_disabled);
    expect(glyph.color, Theme.of(tester.element(mark)).colorScheme.onError);
    // the mark is inside the cloud's own box, where a finger and the eye already go
    expect(tester.getRect(cloud).contains(tester.getCenter(mark)), isTrue);
    expect(tester.widget<IconButton>(cloud).tooltip, '$said. Phone: Not registered: 401 Unauthorized');

    await tester.tapAt(tester.getCenter(mark)); // a tap on the mark is a tap on the cloud
    await tester.pumpAndSettle();
    expect(find.text('Phone'), findsOneWidget);
    expect(find.text('Not registered: 401 Unauthorized'), findsOneWidget);
    // registering again clears the mark and the row follows
    stack.events!.registered();
    await tester.pumpAndSettle();
    expect(find.text('Registered as 301 on ${inParts('pbx.example.com')}'), findsOneWidget);
    Navigator.of(tester.element(find.text('Phone'))).pop();
    await tester.pumpAndSettle();
    expect(mark, findsNothing);
    expect((tester.getSize(all), tester.getRect(cloud)), (wide, at));
  });

  testWidgets('the mark is a filled badge in the colour of trouble, like the count on the other corner', (
    tester,
  ) async {
    // A crossed phone drawn bare at the cloud's foot ran into the stroke of a cloud that is crossed out
    // itself (no hub either), and the two read as one scribble. A filled badge has no line for the cloud's
    // to run into, and is what the app already puts on a button for news.
    await pumpIcon(tester);
    await phone.apply(active);
    stack.events!.registrationFailed('401 Unauthorized');
    await tester.pump();
    final scheme = Theme.of(tester.element(mark)).colorScheme;
    final disc = find.ancestor(of: mark, matching: find.byKey(const ValueKey('phone-status-disc')));
    expect(disc, findsOneWidget);
    final look = tester.widget<DecoratedBox>(disc).decoration as BoxDecoration;
    expect(look.shape, BoxShape.circle);
    expect(look.color, scheme.error);
    expect(tester.getSize(disc), const Size(16, 16), reason: 'as tall as the badge of the count');
    final (around, glyph) = (tester.getRect(disc), tester.getRect(mark));
    expect(around.contains(glyph.topLeft) && around.contains(glyph.bottomRight - const Offset(0.1, 0.1)), isTrue);
    expect(tester.getRect(cloud).contains(around.topLeft), isTrue, reason: 'inside the button it is on');
    expect(tester.getRect(cloud).contains(around.bottomRight), isTrue);
    // a ring of the bar's colour parts it from a cloud of the same red; the ring is drawn around the badge
    // and takes no room
    final ring = (look.border! as Border).top;
    expect((ring.color, ring.width, ring.strokeAlign), (scheme.surface, 1.5, BorderSide.strokeAlignOutside));

    // whatever colour the bar is just now (the colour of trouble, while orders are only taken down)
    await tester.pumpWidget(const SizedBox());
    await pumpIcon(tester, bar: Colors.amber);
    final amber = tester.widget<DecoratedBox>(disc).decoration as BoxDecoration;
    expect((amber.border! as Border).top.color, Colors.amber);
  });

  testWidgets('a dropped connection with a reason shows the mark as well', (tester) async {
    await pumpIcon(tester);
    await phone.apply(active);
    stack.events!.registered();
    stack.events!.disconnected('socket closed');
    await tester.pump();
    expect(mark, findsOneWidget);
  });

  testWidgets('the mark stands with the count of what waits: neither hides the other', (tester) async {
    // an outage takes the hub and the PBX together, and the count is what the runbook tells staff to read
    SharedPreferences.setMockInitialValues({});
    final settings = Settings(
      device: 't1',
      endpoints: ['http://hub:8000'],
      prefs: await SharedPreferences.getInstance(),
    );
    final api = PosApi(settings, client: MockClient((_) async => throw const SocketException('down')));
    final outbox = Outbox(api, settings, store: MemoryStore());
    addTearDown(outbox.dispose);
    addTearDown(api.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(
            actions: [StatusIcon(api: api, outbox: outbox, phone: phone)],
          ),
        ),
      ),
    );
    await outbox.add('o1', 'create', {'table': 4});
    await phone.apply(active);
    stack.events!.registrationFailed('408 Request Timeout');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.descendant(of: cloud, matching: mark), findsOneWidget);
    final badge = tester.widget<Badge>(find.descendant(of: cloud, matching: find.byType(Badge)));
    expect(badge.isLabelVisible, isTrue);
    expect((badge.label! as Text).data, '1');
    // the mark is at the cloud's one top corner and the count at its other: they do not touch
    final count = tester.getRect(find.descendant(of: cloud, matching: find.text('1')));
    final disc = tester.getRect(find.byKey(const ValueKey('phone-status-disc')));
    final icon = tester.getRect(find.descendant(of: cloud, matching: find.byIcon(Icons.cloud_off)));
    expect(disc.overlaps(count.inflate(4)), isFalse);
    expect(disc.center.dx, lessThan(icon.center.dx));
    expect(count.center.dx, greaterThan(icon.center.dx));
    // both at the top: at the cloud's foot the two of them left nothing of the cloud to be seen
    expect(disc.center.dy, lessThan(icon.center.dy));
    expect(disc.bottom, lessThanOrEqualTo(icon.center.dy));
    // and the middle of the cloud is left to be seen between them
    expect(disc.contains(icon.center), isFalse);
    // the badge hangs over the cloud's corner: whatever holds the two must not cut it off there
    final holds = tester.widget<Stack>(
      find.ancestor(of: find.byKey(const ValueKey('phone-status-disc')), matching: find.byType(Stack)).first,
    );
    expect(holds.clipBehavior, Clip.none);
    expect(disc.left, lessThan(icon.left));
    expect(disc.top, lessThan(icon.top));
  });

  testWidgets('the details sheet lists the phone while it is on, and not while it is off', (tester) async {
    await pumpIcon(tester);
    await tester.tap(find.byKey(const ValueKey('status')));
    await tester.pumpAndSettle();
    expect(find.text('Phone'), findsNothing);
    Navigator.of(tester.element(find.text('Everything is sent'))).pop();
    await tester.pumpAndSettle();

    await phone.apply(active);
    stack.events!.registered();
    await tester.tap(find.byKey(const ValueKey('status')));
    await tester.pumpAndSettle();
    expect(find.text('Phone'), findsOneWidget);
    expect(find.text('Registered as 301 on ${inParts('pbx.example.com')}'), findsOneWidget);
  });
}
