import 'dart:async';
import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:pos_app/api.dart';
import 'package:pos_app/live.dart';
import 'package:pos_app/settings.dart';

import 'hub.dart';

/// The hub's change feed as the app holds it: what it tells the screens, and what it does when the hub goes
/// quiet, restarts, is older than the feed, or the terminal moves to the standby.
/// Luck a test fixes: every draw is [draw], between 0 (the shortest wait) and just under 1 (the longest).
class Luck implements Random {
  Luck(this.draw);
  final double draw;
  @override
  double nextDouble() => draw;
  @override
  bool nextBool() => draw >= 0.5;
  @override
  int nextInt(int max) => (draw * max).floor();
}

/// The longest wait every time: what the waits were before they were spread.
final longest = Luck(1 - 1e-9);

void main() {
  (LiveHub, PosApi) device({List<String> endpoints = const ['http://hub:8000'], Random? random}) {
    final live = LiveHub(Hub());
    final api = PosApi(
      Settings(device: 't1', endpoints: endpoints),
      client: live.client,
      random: random ?? longest,
    );
    addTearDown(live.close);
    return (live, api);
  }

  /// Every state the feed went through and every change it told, as the test runs.
  (List<LiveState>, List<LiveChange>) watch(PosApi api) {
    final states = <LiveState>[];
    final changes = <LiveChange>[];
    api.live.addListener(() => states.add(api.live.state));
    api.live.changes.listen(changes.add);
    return (states, changes);
  }

  test('the feed opens on the backend that answers and tells what the hub says changed', () {
    fakeAsync((async) {
      final (hub, api) = device();
      final (states, changes) = watch(api);
      api.live.start();
      async.flushMicrotasks();
      expect((api.live.state, hub.opened), (LiveState.off, 0)); // no backend has answered anything yet

      unawaited(api.health());
      async.flushMicrotasks();
      expect((api.live.state, hub.opened), (LiveState.connecting, 1));
      expect(hub.asked!.url.toString(), 'http://hub:8000/live?device=t1');
      expect(hub.asked!.headers['accept'], 'text/event-stream');
      expect(hub.asked!.headers['accept-encoding'], 'identity'); // compressed, a line would wait for the next

      hub.hello();
      async.flushMicrotasks();
      expect(api.live.isLive, isTrue);
      expect(changes.single.everything, isTrue); // whatever changed before: every screen reads once

      hub.changed(orders: ['o1', 'o2']);
      hub.changed(topics: ['menu']);
      hub.changed(topics: ['settings', 'something-newer']);
      hub.changed(everything: true);
      async.flushMicrotasks();
      final [_, orders, menu, settings, everything] = changes;
      expect(orders.orders, {'o1', 'o2'});
      expect((orders.menu, orders.everything), (false, false));
      expect((orders.touches('o1'), orders.touches('o9'), orders.anyOrder), (true, false, true));
      expect((menu.menu, menu.anyOrder, menu.touches('o1')), (true, false, false));
      expect((settings.settings, settings.anyOrder, settings.menu), (true, true, false));
      expect((everything.touches('o9'), everything.anyOrder), (true, true));
      expect(states, [LiveState.connecting, LiveState.live]);

      api.dispose();
      async.flushMicrotasks();
      expect(hub.hungUp, 1);
    });
  });

  test('a hub that keeps writing stays live; one that goes quiet is given up on and asked for again', () {
    fakeAsync((async) {
      final (hub, api) = device();
      final (states, changes) = watch(api);
      api.live.start();
      unawaited(api.health());
      async.flushMicrotasks();
      hub.hello();
      async.flushMicrotasks();
      for (var second = 0; second < 30; second++) {
        async.elapse(const Duration(seconds: 1));
        hub.beat();
      }
      expect((api.live.isLive, hub.opened), (true, 1));

      // The hub's machine loses power: nothing closes the connection, it just goes quiet. Three heartbeats
      // missed and the feed is no longer live (the screens ask again), the backends are asked for their health
      // at once, and the feed is opened again after a second.
      hub.hub.requests.clear();
      async.elapse(const Duration(milliseconds: 2900));
      expect(api.live.isLive, isTrue);
      async.elapse(const Duration(milliseconds: 200));
      expect((api.live.state, hub.hungUp), (LiveState.connecting, 1));
      expect(hub.hub.requests, ['GET /health']);
      async.elapse(const Duration(seconds: 1));
      expect(hub.opened, 2);
      hub.hello();
      async.flushMicrotasks();
      expect(api.live.isLive, isTrue);
      expect(changes.where((c) => c.everything), hasLength(2)); // connected again: every screen reads once
      expect(states, [LiveState.connecting, LiveState.live, LiveState.connecting, LiveState.live]);
      api.dispose();
    });
  });

  test('a hub that restarts is found again, waiting longer while it stays away', () {
    fakeAsync((async) {
      final (hub, api) = device();
      api.live.start();
      unawaited(api.health());
      async.flushMicrotasks();
      hub.hello();
      async.flushMicrotasks();

      hub.down = true;
      hub.drop(); // the hub closes its streams as it stops
      async.flushMicrotasks();
      expect(api.live.isLive, isFalse);
      // Asked for its health at once. One call that got no answer is not said as an outage yet (shift test of
      // 2026-12-25, finding 5): the feed's next try, a second later at most, finds no hub either, and it shows.
      expect(api.connection.value.isOnline, isTrue);
      async.elapse(const Duration(seconds: 1));
      expect(api.connection.value.isOnline, isFalse);
      expect(api.live.state, LiveState.off);

      // Nothing is opened while no backend answers; the screens' own asking finds the hub when it is back.
      async.elapse(const Duration(seconds: 30));
      expect(hub.opened, 1);
      hub.down = false;
      unawaited(api.health());
      async.flushMicrotasks();
      expect((hub.opened, api.live.state), (2, LiveState.connecting));
      hub.hello();
      async.flushMicrotasks();
      expect(api.live.isLive, isTrue);

      // A feed that keeps ending on a backend that otherwise answers is tried at 1, 2, 4, 8, 8 seconds.
      final waits = <int>[];
      for (var round = 0; round < 5; round++) {
        final before = hub.opened;
        hub.drop();
        async.flushMicrotasks();
        var waited = 0;
        while (hub.opened == before) {
          async.elapse(const Duration(seconds: 1));
          waited += 1;
        }
        waits.add(waited);
      }
      expect(waits, [1, 2, 4, 8, 8]);

      // A hub that says hello and ends the feed at once (it is starting, or something between cuts every
      // stream) is not a feed that works: the waits stay long. Before the audit of 2026-11-29 a hello
      // started the count over, and every screen came back each second for as long as that lasted.
      for (var round = 0; round < 3; round++) {
        final before = hub.opened;
        hub.hello();
        async.flushMicrotasks();
        expect(api.live.isLive, isTrue);
        hub.drop();
        async.elapse(const Duration(seconds: 7));
        expect(hub.opened, before, reason: 'asked again within seconds of a hello, round $round');
        async.elapse(const Duration(seconds: 1));
        expect(hub.opened, before + 1);
      }

      // One that held for ten seconds works: when it drops after that, it is asked again a second later.
      final before = hub.opened;
      hub.hello();
      for (var second = 0; second < 10; second++) {
        async.elapse(const Duration(seconds: 1));
        hub.beat();
      }
      hub.drop();
      async.elapse(const Duration(seconds: 1));
      expect(hub.opened, before + 1);
      api.dispose();
    });
  });

  // Until 2026-12-27 a hub that was back was found by whatever a screen asked next. A page that had asked once
  // (Sales, Location, the menu editor) asked nothing more, so while it stood on the screen the terminal said that
  // no hub answers for as long as nobody touched it.
  test('while no hub answers the feed looks for one by itself, less often the longer it takes', () {
    fakeAsync((async) {
      final (hub, api) = device();
      hub.beats();
      api.live.start();
      unawaited(api.health());
      async.flushMicrotasks();
      hub.hello();
      async.flushMicrotasks();
      hub.down = true;
      hub.drop();
      async.elapse(const Duration(seconds: 1));
      expect(api.connection.value.isOnline, isFalse);

      int looked(Duration time) {
        final before = hub.missed;
        async.elapse(time);
        return hub.missed - before;
      }

      expect(looked(const Duration(seconds: 10)), 4, reason: 'every 2 seconds and a little more each time');
      expect(looked(const Duration(seconds: 50)), inInclusiveRange(8, 16));
      async.elapse(const Duration(minutes: 5));
      expect(looked(const Duration(minutes: 5)), 20, reason: 'every 15 seconds, for as long as it takes');

      hub.down = false; // back, and nobody touches this screen
      async.elapse(const Duration(seconds: 15));
      expect((api.connection.value.isOnline, hub.opened, api.live.state), (true, 2, LiveState.connecting));
      hub.hello();
      async.flushMicrotasks();
      hub.hub.requests.clear();
      async.elapse(const Duration(minutes: 1));
      expect(hub.hub.requests, isEmpty, reason: 'found: nothing is looked for any more');

      // the next outage is a new one: looked for every 2 seconds again
      hub.down = true;
      hub.drop();
      async.elapse(const Duration(seconds: 1));
      expect(looked(const Duration(seconds: 10)), 4);
      api.dispose();
      expect(looked(const Duration(minutes: 5)), 0);
      hub.close();
    });
  });

  test('a device that comes back in front in an outage looks for its hub at once', () {
    fakeAsync((async) {
      final (hub, api) = device();
      hub
        ..beats()
        ..down = true;
      api.live.start();
      async.elapse(const Duration(minutes: 10));
      expect(api.connection.value.isOnline, isFalse);
      // asleep in a pocket meanwhile: the hub is back, and no timer of the device's ran
      hub.down = false;
      api.live.wake();
      async.flushMicrotasks();
      expect((api.connection.value.isOnline, hub.opened), (true, 1));

      // and one that wakes with the hub away still goes on looking, every 2 seconds at first
      hub
        ..hello()
        ..down = true
        ..drop();
      async.elapse(const Duration(minutes: 10));
      hub.missed = 0;
      api.live.wake();
      async.elapse(const Duration(seconds: 3));
      expect(hub.missed, 2, reason: 'at once, and two seconds later');
      api.dispose();
      hub.close();
    });
  });

  test('a device that starts with no hub answering finds it when it comes', () {
    fakeAsync((async) {
      final (hub, api) = device();
      hub
        ..beats()
        ..down = true;
      api.live.start();
      async.elapse(const Duration(seconds: 30));
      expect((api.connection.value.isOnline, hub.opened), (false, 0));
      hub.down = false;
      async.elapse(const Duration(seconds: 15));
      expect((api.connection.value.isOnline, hub.opened), (true, 1));
      api.dispose();
      hub.close();
    });
  });

  test('the screens of a location do not all come back in the same instant', () {
    fakeAsync((async) {
      // Twenty terminals lose the feed in the same instant when the hub restarts. Each waits a time of its
      // own, between half the wait and the whole of it.
      int backAfter(double draw) {
        final (hub, api) = device(random: Luck(draw));
        api.live.start();
        unawaited(api.health());
        async.flushMicrotasks();
        hub.hello();
        async.flushMicrotasks();
        hub.drop();
        async.flushMicrotasks();
        var waited = 0;
        while (hub.opened == 1 && waited < 5000) {
          async.elapse(const Duration(milliseconds: 50));
          waited += 50;
        }
        api.dispose();
        return waited;
      }

      expect(backAfter(0), 500);
      expect(backAfter(0.5), 750);
      expect(backAfter(1 - 1e-9), 1000);
    });
  });

  test('an event whose data comes on several lines is read whole', () {
    fakeAsync((async) {
      final (hub, api) = device();
      final (_, changes) = watch(api);
      api.live.start();
      unawaited(api.health());
      async.flushMicrotasks();
      hub.raw('event: hello\ndata: {"cursor": 0,\ndata: "menu": 1,\ndata: "heartbeat": 1.0}\n\n');
      async.flushMicrotasks();
      expect(api.live.isLive, isTrue, reason: 'only the last line of the hello was read');
      hub.raw('event: changed\ndata: {"orders":\ndata:   ["o1", "o2"],\ndata: "topics": ["menu"]}\n\n');
      async.flushMicrotasks();
      expect(changes, hasLength(2));
      expect(changes.last.orders, {'o1', 'o2'});
      expect(changes.last.menu, isTrue);
      // an event on one line reads as before, and what a line began is not carried into the next event
      hub.changed(orders: ['o3']);
      async.flushMicrotasks();
      expect(changes.last.orders, {'o3'});
      api.dispose();
    });
  });

  test('a hub from before the feed is left to be polled, and asked again a minute later', () {
    fakeAsync((async) {
      final (hub, api) = device();
      final (_, changes) = watch(api);
      hub.refuse = 404;
      api.live.start();
      unawaited(api.health());
      async.flushMicrotasks();
      expect((api.live.state, api.live.isLive, hub.opened), (LiveState.unsupported, false, 0));
      hub.hub.requests.clear();
      async.elapse(const Duration(seconds: 59));
      expect(hub.hub.requests, isEmpty); // not asked for its health, not hammered
      async.elapse(const Duration(seconds: 1));
      expect(hub.hub.requests, ['GET /live']);
      expect(api.live.state, LiveState.unsupported);

      hub.refuse = null; // the hub was updated meanwhile
      async.elapse(const Duration(minutes: 1));
      hub.hello();
      async.flushMicrotasks();
      expect(api.live.isLive, isTrue);
      expect(changes.single.everything, isTrue);
      api.dispose();
    });
  });

  test('the feed follows the terminal to the standby when the hub dies', () {
    fakeAsync((async) {
      final first = LiveHub(Hub()), second = LiveHub(Hub(), base: 'http://hub2:8000');
      addTearDown(first.close);
      addTearDown(second.close);
      final hubs = {'hub': first, 'hub2': second};
      final api = PosApi(
        Settings(device: 't1', endpoints: const ['http://hub:8000', 'http://hub2:8000']),
        client: _Routed(hubs),
      );
      api.live.start();
      unawaited(api.health());
      async.flushMicrotasks();
      first.hello();
      async.flushMicrotasks();
      expect((api.live.isLive, first.opened, second.opened), (true, 1, 0));

      first.down = true; // power cut: the stream just goes quiet
      async.elapse(const Duration(milliseconds: 3100));
      async.flushMicrotasks();
      // Its silence was noticed, its health asked for, the standby answered: the feed is opened there at once.
      expect(api.connection.value.endpoint, 'http://hub2:8000');
      expect((first.hungUp, second.opened, api.live.state), (1, 1, LiveState.connecting));
      second.hello();
      async.flushMicrotasks();
      expect(api.live.isLive, isTrue);
      async.elapse(const Duration(seconds: 2));
      second.beat();
      async.elapse(const Duration(seconds: 2));
      expect((api.live.isLive, second.opened, first.opened), (true, 1, 1)); // no second feed, no stray retry
      api.dispose();
    });
  });

  test('what was found out about one backend is not held against the next', () {
    fakeAsync((async) {
      final old = LiveHub(Hub())..refuse = 404, updated = LiveHub(Hub(), base: 'http://hub2:8000');
      addTearDown(old.close);
      addTearDown(updated.close);
      final api = PosApi(
        Settings(device: 't1', endpoints: const ['http://hub:8000', 'http://hub2:8000']),
        client: _Routed({'hub': old, 'hub2': updated}),
      );
      api.live.start();
      unawaited(api.health());
      async.flushMicrotasks();
      expect(api.live.state, LiveState.unsupported);
      old.down = true; // the older hub goes away: the next call finds the standby, which has the feed
      unawaited(api.health());
      async.flushMicrotasks();
      expect(
        (api.connection.value.endpoint, api.live.state, updated.opened),
        ('http://hub2:8000', LiveState.connecting, 1),
      );
      updated.hello();
      async.flushMicrotasks();
      expect(api.live.isLive, isTrue);
      async.elapse(const Duration(minutes: 2));
      expect(old.hub.requests.where((r) => r == 'GET /live'), hasLength(1)); // the old hub's retry went with it
      api.dispose();
    });
  });

  test('back in front after a sleep the feed is opened afresh', () {
    fakeAsync((async) {
      final (hub, api) = device();
      final (_, changes) = watch(api);
      api.live.start();
      unawaited(api.health());
      async.flushMicrotasks();
      hub.hello();
      async.flushMicrotasks();
      api.live.wake();
      async.flushMicrotasks();
      expect((hub.hungUp, hub.opened, api.live.isLive), (1, 2, false));
      hub.hello();
      async.flushMicrotasks();
      expect((api.live.isLive, changes.length), (true, 2));
      api.dispose();
    });
  });

  test('a feed that was never started is not live: every screen polls as before', () {
    final (hub, api) = device();
    expect((api.live.isLive, api.live.state), (false, LiveState.off));
    final poll = SafetyPoll(api.live);
    expect([for (var tick = 0; tick < 5; tick++) poll.due()], everyElement(isTrue));
    expect(hub.opened, 0);
    api.dispose();
  });

  test('under a live feed a screen asks by itself only every fifteenth tick', () {
    fakeAsync((async) {
      final (hub, api) = device();
      api.live.start();
      unawaited(api.health());
      async.flushMicrotasks();
      hub.hello();
      async.flushMicrotasks();
      final poll = SafetyPoll(api.live);
      final due = [
        for (var tick = 1; tick <= 45; tick++)
          if (poll.due()) tick,
      ];
      expect(due, [15, 30, 45]);
      // a read for any other reason starts the count over
      for (var tick = 0; tick < 10; tick++) {
        poll.due();
      }
      poll.asked();
      expect(
        [
          for (var tick = 1; tick <= 15; tick++)
            if (poll.due()) tick,
        ],
        [15],
      );
      // and the moment the feed is not live, every tick asks again
      hub.drop();
      async.flushMicrotasks();
      expect(poll.due(), isTrue);
      api.dispose();
    });
  });

  // The feed tells of a change once. With the read it told of lost on the Wi-Fi, a ticket came up on the kitchen's
  // screen when the next thirty seconds were over.
  test('under a live feed a read that came to nothing is asked again at the next tick, and ever more rarely', () {
    fakeAsync((async) {
      final (hub, api) = device();
      api.live.start();
      unawaited(api.health());
      async.flushMicrotasks();
      hub.hello();
      async.flushMicrotasks();
      final poll = SafetyPoll(api.live);
      int ticks() {
        var ticks = 1;
        while (!poll.due()) {
          ticks++;
        }
        poll.asked();
        return ticks;
      }

      poll.asked();
      expect(ticks(), 15);
      // a hub that cannot do this one thing is not asked every two seconds by every screen of the house
      final waits = <int>[];
      for (var time = 0; time < 7; time++) {
        poll.missed();
        waits.add(ticks());
      }
      expect(waits, [1, 2, 4, 8, 15, 15, 15]);
      // nor after it has been in trouble all night
      for (var time = 0; time < 1000; time++) {
        poll
          ..missed()
          ..asked();
      }
      poll.missed();
      expect(ticks(), 15);
      // the last one was answered: from here on it is as before, and the next one lost is asked again at once
      expect((ticks(), ticks()), (15, 15));
      poll.missed();
      expect(ticks(), 1);
      // (a read made of two calls that are both lost is one read)
      poll
        ..missed()
        ..missed();
      expect(ticks(), 2);
      api.dispose();
    });
  });

  group('a paced reader', () {
    test('reads at once when told after a quiet spell, and once more for a burst', () {
      fakeAsync((async) {
        var reads = 0;
        final reader = Paced(const Duration(seconds: 1), () async => reads++);
        reader();
        async.flushMicrotasks();
        expect(reads, 1);
        for (var i = 0; i < 10; i++) {
          reader();
        }
        async.elapse(const Duration(milliseconds: 900));
        expect(reads, 1);
        async.elapse(const Duration(milliseconds: 100));
        expect(reads, 2);
        async.elapse(const Duration(seconds: 5));
        expect(reads, 2); // told nothing more: reads nothing more
        reader();
        async.flushMicrotasks();
        expect(reads, 3);
      });
    });

    test('never reads twice at a time, and a change told during a read is read after it', () {
      fakeAsync((async) {
        final answers = <Completer<void>>[];
        final reader = Paced(const Duration(milliseconds: 250), () {
          answers.add(Completer<void>());
          return answers.last.future;
        });
        reader();
        reader(); // told again while the first read is still out
        unawaited(reader.now(must: false)); // the timer comes round: the read under way will do
        async.elapse(const Duration(seconds: 3));
        expect(answers, hasLength(1));
        answers.first.complete();
        async.flushMicrotasks();
        expect(answers, hasLength(2)); // what it was told meanwhile
        answers.last.complete();
        async.elapse(const Duration(seconds: 3));
        expect(answers, hasLength(2));

        // asked outright, it reads whatever the gap; asked outright during a read, once more after it
        unawaited(reader.now());
        unawaited(reader.now());
        async.flushMicrotasks();
        expect(answers, hasLength(3));
        answers.last.complete();
        async.elapse(const Duration(milliseconds: 250));
        expect(answers, hasLength(4));
        answers.last.complete();

        reader.cancel();
        reader();
        unawaited(reader.now());
        async.elapse(const Duration(seconds: 3));
        expect(answers, hasLength(4));
      });
    });
  });
}

/// Two pretend hubs behind one client, by host name.
class _Routed extends http.BaseClient {
  _Routed(this.hubs);
  final Map<String, LiveHub> hubs;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      hubs[request.url.host]!.handle(request, request.finalize());
}
