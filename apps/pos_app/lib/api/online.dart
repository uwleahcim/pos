part of '../api.dart';

/// Online orders: how they are coming in, and asking for them now.
mixin _OnlineApi on PosTransport {
  // Online orders (docs/online-orders.md). -------------------------------------------------------------------

  /// How the online orders are doing: how they arrive, today's by what became of them, the ones to look at
  /// and what is wrong right now. The very same object as last time while nothing changed. Null from a hub
  /// older than online orders.
  Future<OnlineStatus?> onlineStatus() async {
    try {
      return await _repeated('/online/status', OnlineStatus.fromJson);
    } on ApiException catch (err) {
      if (err.status == 404) return null;
      rethrow;
    }
  }

  /// How the online orders were doing when last read ([onlineStatus]).
  OnlineStatus? get onlineStatusHeld => _held('/online/status');

  /// Somebody ([by], by name) looked at the online orders to look at: they stay listed, and no screen says
  /// they are new any more. Answers how the online orders stand after it. 404 from a hub older than that.
  Future<OnlineStatus> onlineSeen(String by) async =>
      OnlineStatus.fromJson(await _post('/online/seen', {'by': by.length > 80 ? by.substring(0, 80) : by}));

  /// Asks the website for orders now, out of the hub's own turn: the button "Ask now". Answers with what
  /// came of it and how the online orders stand after. The hub waits for the website, so this waits longer
  /// than most calls. 409 from a hub with no key for asking.
  Future<OnlineAsked> onlineFetch() async => OnlineAsked.fromJson(
    await _post('/online/fetch', const <String, dynamic>{}, timeout: const Duration(seconds: 30)),
  );
}
