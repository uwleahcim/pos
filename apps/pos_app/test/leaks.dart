import 'dart:developer' show reachabilityBarrier;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show State;
import 'package:flutter_test/flutter_test.dart';

/// The objects of type [T] made while [body] ran and not disposed by its end: Flutter tells of every
/// notifier (a text box's controller, a value others listen to) as it is made and as it is disposed.
Future<List<T>> notDisposed<T extends Object>(Future<void> Function() body) async {
  final alive = Set<T>.identity();
  void hear(ObjectEvent event) {
    final object = event.object;
    if (object is! T) return;
    if (event is ObjectCreated) alive.add(object);
    if (event is ObjectDisposed) alive.remove(object);
  }

  FlutterMemoryAllocations.instance.addListener(hear);
  try {
    await body();
  } finally {
    FlutterMemoryAllocations.instance.removeListener(hear);
  }
  return [...alive];
}

/// The state of every widget made while [body] ran, held weakly: [heldStill] says of which something goes on holding.
Future<List<WeakReference<State>>> statesMade(Future<void> Function() body) async {
  final made = <WeakReference<State>>[];
  void hear(ObjectEvent event) {
    if (event is ObjectCreated && event.object is State) made.add(WeakReference(event.object as State));
  }

  FlutterMemoryAllocations.instance.addListener(hear);
  try {
    await body();
  } finally {
    FlutterMemoryAllocations.instance.removeListener(hear);
  }
  return made;
}

/// Has Dart look through the whole memory for what nobody holds any more (it does so by itself when room is short, and
/// says no other way that it has): after two such rounds a [WeakReference] to such a thing is empty.
void collectGarbage() {
  final from = reachabilityBarrier;
  var junk = <List<int>>[];
  while (reachabilityBarrier < from + 3) {
    junk.add(List.filled(1 << 14, 0));
    if (junk.length > 400) junk = [];
  }
}

/// The kinds of those [made] ([statesMade]) that something still holds, once the garbage was collected
/// ([collectGarbage]): a screen that is gone and left a listener on the queue, the sign-in or the hub's feed is held
/// whole, once for every time it was open.
Set<String> heldStill(Iterable<WeakReference<State>> made) => {
  for (final it in made)
    if (it.target case final state?) '${state.runtimeType}',
};

/// Whatever is asked of a plugin nobody stands in for is answered "there is none". Left without an answer, whoever
/// asked waits for ever, and the binding holds it.
void nobodyAtThePlugins(WidgetTester tester) {
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.allMessagesHandler = (channel, handler, message) => handler?.call(message);
  addTearDown(() => messenger.allMessagesHandler = null);
}
