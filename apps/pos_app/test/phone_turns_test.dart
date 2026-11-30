// The phone's starts, restarts and stops take their turn (audit of 2026-11-29, 3.2): two that overlap used
// to leave two registrations at the PBX, or a phone that rang after it was switched off.

import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_app/phone.dart';
import 'package:pos_app/sip_ua_stack.dart';
import 'package:sip_ua/sip_ua.dart';

import 'call_screen_test.dart' show FakeScreen;
import 'phone_test.dart' show FakeStack, active;

/// A SIP stack whose starts and stops take time, as the real one's do: each waits for [gate] when there is
/// one. It knows how many registrations are up.
class SlowStack extends FakeStack {
  Completer<void>? gate;
  final log = <String>[];
  int up = 0;
  int mostUp = 0;

  @override
  Future<void> start(PhoneSettings settings, SipEvents events) async {
    log.add('start ${settings.extension}');
    await gate?.future;
    await super.start(settings, events);
    up += 1;
    if (up > mostUp) mostUp = up;
  }

  @override
  Future<void> stop() async {
    log.add('stop');
    await gate?.future;
    await super.stop();
    if (up > 0) up -= 1;
  }
}

/// sip_ua's helper, held back while it starts.
class SlowHelper extends SIPUAHelper {
  final gate = Completer<void>();
  bool running = false;
  int stops = 0;

  @override
  Future<void> start(UaSettings uaSettings) async {
    await gate.future;
    running = true;
  }

  @override
  void stop() {
    stops += 1;
    running = false;
  }
}

class NoEvents implements SipEvents {
  final heard = <String>[];
  @override
  dynamic noSuchMethod(Invocation invocation) {
    heard.add('${invocation.memberName}');
    return null;
  }
}

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  final other = active.copyWith(extension: '302');

  final third = active.copyWith(extension: '303');

  test('settings saved twice in a row on a phone that is up: one registration, with the last settings', () async {
    final stack = SlowStack();
    final phone = PhoneClient(stack);
    await phone.apply(active);
    stack.gate = Completer<void>();
    final first = phone.apply(other);
    final second = phone.apply(third); // saved again before the first was through
    stack.gate!.complete();
    await Future.wait([first, second]);
    await settle();
    expect(stack.mostUp, 1, reason: 'never two registrations at once: ${stack.log}');
    expect(stack.up, 1);
    expect(stack.started.last.extension, '303');
    expect(phone.running, isTrue);
    phone.dispose();
  });

  test('switched off while new settings are being applied: it does not come up afterwards', () async {
    final stack = SlowStack();
    final phone = PhoneClient(stack);
    await phone.apply(active);
    stack.gate = Completer<void>();
    final applying = phone.apply(other); // lets go of the old registration first
    final stopping = phone.stop(); // and the phone is switched off before that is through
    stack.gate!.complete();
    await Future.wait([applying, stopping]);
    await settle();
    expect(stack.up, 0, reason: 'a phone switched off is registered nowhere: ${stack.log}');
    expect(phone.running, isFalse);
    expect(phone.state, PhoneState.off);
    phone.dispose();
  });

  test('switched off and on again in one breath: one registration, and it is on', () async {
    final stack = SlowStack();
    final phone = PhoneClient(stack);
    await phone.apply(active);
    stack.gate = Completer<void>();
    final off = phone.apply(active.copyWith(enabled: false));
    final on = phone.apply(other);
    stack.gate!.complete();
    await Future.wait([off, on]);
    await settle();
    expect(stack.mostUp, 1, reason: '${stack.log}');
    expect(stack.up, 1);
    expect(stack.started.last.extension, '302');
    expect(phone.running, isTrue);
    phone.dispose();
  });

  test('back from a long pause while new settings are saved: still one registration', () async {
    var now = DateTime(2026, 11, 30, 18);
    final stack = SlowStack();
    final phone = PhoneClient(stack, clock: () => now);
    await phone.apply(active);
    stack.gate = Completer<void>();
    phone.paused();
    now = now.add(const Duration(minutes: 10));
    phone.resumed(); // starts the connection over
    final saved = phone.apply(other); // and the settings screen saves at the same moment
    stack.gate!.complete();
    await saved;
    await settle();
    expect(stack.mostUp, 1, reason: '${stack.log}');
    expect(stack.up, 1);
    expect(stack.started.last.extension, '302');
    phone.dispose();
  });

  test('a phone that is closed lets go of its registration', () async {
    final stack = SlowStack();
    final phone = PhoneClient(stack);
    await phone.apply(active);
    expect(stack.up, 1);
    phone.dispose();
    await settle();
    expect(stack.up, 0, reason: 'the PBX went on ringing an extension nobody held');
  });

  test('a phone closed while it starts does not come up afterwards', () async {
    final stack = SlowStack()..gate = Completer<void>();
    final phone = PhoneClient(stack);
    final starting = phone.apply(active);
    phone.dispose();
    stack.gate!.complete();
    await starting; // nothing thrown at a closed phone
    await settle();
    expect(stack.up, 0, reason: '${stack.log}');
  });

  group('a phone closed with a call', () {
    test('ringing on the device\'s screen takes it off that screen', () async {
      final stack = SlowStack();
      final screen = FakeScreen(routesActions: true);
      final phone = PhoneClient(stack, screen: screen);
      await phone.apply(active);
      phone.registered();
      phone.incomingCall('sip1', number: '+16175551234');
      expect(screen.shown.single.$1, 'sip1');
      phone.dispose();
      expect(screen.over, [
        ('sip1', 'failed'),
      ], reason: 'the system\'s call screen went on showing a call nobody holds');
      expect(phone.state, PhoneState.off);
      await settle();
    });

    test('on takes it off the device\'s screen too', () async {
      final stack = SlowStack();
      final screen = FakeScreen(routesActions: true);
      final phone = PhoneClient(stack, screen: screen);
      await phone.apply(active);
      phone.registered();
      phone.incomingCall('sip1', number: '+16175551234');
      phone.callAccepted('sip1');
      phone.dispose();
      expect(screen.over, [('sip1', 'failed')]);
      await settle();
    });

    test('hears the PBX out without touching itself: the answer, then the hang-up', () async {
      final stack = SlowStack();
      final screen = FakeScreen(routesActions: true);
      final phone = PhoneClient(stack, screen: screen);
      await phone.apply(active);
      phone.registered();
      phone.incomingCall('sip1', number: '+16175551234');
      stack.gate = Completer<void>(); // the stack takes its time to stop, and the PBX's words still come in
      phone.dispose();
      phone.callAccepted('sip1');
      phone.callEnded('sip1', null);
      expect(screen.connectedIds, isEmpty);
      expect(screen.over, [('sip1', 'failed')], reason: 'told once, when the phone closed');
      stack.gate!.complete();
      await settle();
    });

    test('woken by a push, asking the hub where the call stands, does nothing when the hub answers', () {
      fakeAsync((async) {
        final stack = FakeStack();
        final screen = FakeScreen(routesActions: true);
        final asked = <Completer<CallOnHub>>[];
        final phone = PhoneClient(
          stack,
          screen: screen,
          callState: (id) {
            asked.add(Completer<CallOnHub>());
            return asked.last.future;
          },
        );
        phone.apply(active);
        async.flushMicrotasks();
        phone.registered();
        phone.pushed('L1', number: '+16175551234');
        async.elapse(PhoneClient.checkEvery);
        expect(asked, hasLength(1));
        phone.dispose();
        expect(screen.over, [('L1', 'failed')]);
        asked.single.complete(const CallOnHub(CallProgress.ended)); // the caller gave up meanwhile
        async.flushMicrotasks();
        async.elapse(const Duration(minutes: 1));
        expect(screen.over, hasLength(1), reason: 'the screen is told once');
        expect(asked, hasLength(1), reason: 'and a closed phone asks no more');
      });
    });

    test('and a push that comes afterwards is turned away, a test call too', () async {
      final screen = FakeScreen(routesActions: true);
      final phone = PhoneClient(FakeStack(), screen: screen);
      await phone.apply(active);
      phone.dispose();
      phone.pushed('L2', number: '+16175551234');
      phone.pushed('t1', name: 'POS test call', test: true);
      expect(screen.over, [('L2', 'failed'), ('t1', 'failed')]);
      await settle();
    });
  });

  test('the SIP stack stopped while its helper starts stops that helper once it is up', () async {
    final helpers = <SlowHelper>[];
    final stack = SipUaStack(
      helper: () {
        final made = SlowHelper();
        helpers.add(made);
        return made;
      },
    );
    final events = NoEvents();
    final starting = stack.start(active, events);
    await settle();
    await stack.stop(); // the phone was switched off before the helper was up
    helpers.single.gate.complete();
    await starting;
    await settle();
    expect(helpers.single.running, isFalse, reason: 'it would stay registered with nobody listening');
    expect(events.heard, isEmpty);
  });
}
