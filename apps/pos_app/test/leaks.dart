import 'package:flutter/foundation.dart';

/// The objects of type [T] made while [body] ran and not disposed by its end: Flutter tells of every
/// notifier (a text box's controller, a value others listen to) as it is made and as it is disposed.
Future<List<T>> notDisposed<T extends Object>(Future<void> Function() body) async {
  final alive = <T>[];
  void hear(ObjectEvent event) {
    final object = event.object;
    if (object is! T) return;
    if (event is ObjectCreated) alive.add(object);
    if (event is ObjectDisposed) alive.removeWhere((one) => identical(one, object));
  }

  FlutterMemoryAllocations.instance.addListener(hear);
  try {
    await body();
  } finally {
    FlutterMemoryAllocations.instance.removeListener(hear);
  }
  return alive;
}
