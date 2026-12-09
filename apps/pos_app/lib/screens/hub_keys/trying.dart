part of '../hub_keys_screen.dart';

/// A key is tried: each service in its own way (an address measured, a list of addresses, GloriaFood asked
/// now, a notification, a text, the way in, Shipday read once), and [_try] picks the way by the key's name.
mixin _HubKeysTrying on _HubKeysCore, _HubKeysSaying, _HubKeysTunnel {
  /// The way in for GloriaFood's pushes is tried: the hub knocks at its own push door, and from outside at
  /// the address GloriaFood sends to. The address is asked for first, and the hub remembers it.
  Future<void> _tryWayIn(String name) async {
    final asked = await showDialog<HubKeys>(
      context: context,
      barrierDismissible: false,
      builder: (_) => WayInDialog(api: widget.api, token: widget.token, keys: _keys),
    );
    if (asked == null || !mounted) return;
    setState(() => _keys = asked);
    widget.onChanged?.call(asked);
    await _trying(name, () async {
      final HubKeys answer;
      try {
        answer = await widget.api.tryWayIn(widget.token);
      } on ApiException catch (err) {
        if (err.status == 409) {
          return (
            words:
                'This hub has no key for pushes yet. Set the GloriaFood push key first: the way in leads to the '
                'push door, and the door is shut without it.',
            bad: true,
          );
        }
        if (err.status == 404 || err.status == 405) {
          return (words: 'This hub is older than trying the way in from the app. Update it first.', bad: true);
        }
        rethrow;
      }
      if (mounted) {
        setState(() => _keys = answer);
        widget.onChanged?.call(answer);
      }
      final tried = answer.tried;
      if (tried == null) return (words: 'The hub did not say what the try came to.', bad: true);
      return (words: tried.words, bad: tried.bad);
    });
    if (mounted) _watchTunnel();
  }

  /// A map service is tried with an address: how far it is from the restaurant.
  Future<void> _tryMaps(String name, String via, String service) async {
    final address = await showDialog<String>(context: context, builder: (_) => const _AddressDialog());
    if (address == null || !mounted) return;
    await _trying(name, () async {
      try {
        final measured = await widget.api.tryMaps(address, via);
        return (words: '$service answered: ${measured.words} from the restaurant. The key works.', bad: false);
      } on ApiException catch (err) {
        final words = switch (err.detail?['reason']) {
          'refused' => '$service refused the key. Check it where it came from, and type it again.',
          'not_found' => '$service answered, so the key works, but it did not find that address.',
          'unreachable' => '$service is not answering. The hub may have no way out to the internet right now.',
          'limit' => '$service has been asked as often as it may be today, so it was not asked.',
          _ => null,
        };
        if (words == null) rethrow;
        return (words: words, bad: err.detail?['reason'] != 'not_found');
      }
    });
  }

  /// A map service that lists addresses while one is typed is asked once, about the restaurant's own
  /// address, whether the list uses it yet or not (Location, Address list).
  Future<void> _tryAddresses(String name, String via, String service) => _trying(name, () async {
    final tried = await widget.api.tryAddressList(widget.token, service: via);
    if (!tried.ok) return (words: tried.message.isEmpty ? '$service gave no list.' : tried.message, bad: true);
    final left = tried.left == null ? '' : ' ${counted(tried.left!)} free lookups are left this month.';
    return (
      words:
          '$service answered: the key works.$left It is asked for addresses once it is turned on under '
          'Location, Address list.',
      bad: false,
    );
  });

  /// GloriaFood is asked for orders now, as the button "Ask now" does. Where the hub asks several accounts
  /// it asks them all, and what is said here is what [account] answered.
  Future<void> _tryOnline(String name, OnlineAccount? account) => _trying(name, () async {
    final asked = await widget.api.onlineFetch();
    final mine = account == null || !asked.asked ? null : asked.wordsFor(account.id);
    if (mine != null) return (words: mine, bad: asked.answeredFor(account!.id) == false);
    final works = asked.asked && asked.answered ? ' The key works.' : '';
    return (words: '${asked.words}$works', bad: asked.bad || (!asked.asked && !asked.soon));
  });

  /// A notification to one iPhone or iPad that registered with the hub.
  Future<void> _tryApple(String name) async {
    final List<String> devices;
    try {
      final status = await widget.api.pushStatus();
      devices = {
        for (final row in status['list'] as List? ?? const [])
          if (row is Map && row['kind'] == 'alert' && row['device'] is String) row['device'] as String,
      }.toList()..sort();
    } on ApiException {
      if (mounted) setState(() => _said[name] = (words: 'The hub did not answer.', bad: true));
      return;
    }
    if (!mounted) return;
    if (devices.isEmpty) {
      setState(
        () => _said[name] = (
          words:
              'No iPhone or iPad has registered with this hub yet. Open the app on one, signed with push '
              'on, and try again.',
          bad: false,
        ),
      );
      return;
    }
    final device = devices.length == 1
        ? devices.single
        : await showDialog<String>(
            context: context,
            builder: (context) => SimpleDialog(
              title: const Text('Which screen gets the test?'),
              children: [
                for (final device in devices)
                  SimpleDialogOption(
                    key: ValueKey('key-try-device-$device'),
                    onPressed: () => Navigator.of(context).pop(device),
                    child: Text(device),
                  ),
              ],
            ),
          );
    if (device == null || !mounted) return;
    await _trying(name, () async {
      final answer = await widget.api.testPush(device);
      final sent = (answer['sent'] as num?)?.toInt() ?? 0;
      if (sent > 0) return (words: 'Apple took a notification for $device. It should show there now.', bad: false);
      final results = answer['results'] as List? ?? const [];
      final reason = results.isNotEmpty && results.first is Map ? '${(results.first as Map)['reason'] ?? ''}' : '';
      return (
        words: reason.isEmpty
            ? 'Nothing went out to $device.'
            : 'Apple did not take the notification for $device: $reason.',
        bad: true,
      );
    });
  }

  /// The Twilio account is tried with one text to a mobile number the manager types: their own.
  Future<void> _tryTexts(String name) async {
    final number = await showDialog<String>(context: context, builder: (_) => const _NumberDialog());
    if (number == null || !mounted) return;
    await _trying(name, () async {
      final HubKeys answer;
      try {
        answer = await widget.api.tryTexts(widget.token, number);
      } on ApiException catch (err) {
        if (err.status == 409) {
          return (words: 'This hub has no Twilio account in force. Type it again here.', bad: true);
        }
        if (err.status == 404 || err.status == 405) {
          return (words: 'This hub is older than texts sent through Twilio. Update it first.', bad: true);
        }
        rethrow;
      }
      if (mounted) {
        setState(() => _keys = answer);
        widget.onChanged?.call(answer);
      }
      final tried = answer.textTried;
      if (tried == null) return (words: 'The hub did not say what the try came to.', bad: true);
      return (words: tried.words, bad: tried.bad);
    });
  }

  /// Shipday is asked once with the key in force, for its deliveries and its drivers. Nothing is changed
  /// there.
  Future<void> _tryShipday(String name) => _trying(name, () async {
    final HubKeys answer;
    try {
      answer = await widget.api.tryShipday(widget.token);
    } on ApiException catch (err) {
      if (err.status == 409) return (words: 'This hub has no key for Shipday in force. Type it again here.', bad: true);
      if (err.status == 404 || err.status == 405) {
        return (words: 'This hub is older than reading Shipday. Update it first.', bad: true);
      }
      rethrow;
    }
    if (mounted) {
      setState(() => _keys = answer);
      widget.onChanged?.call(answer);
    }
    final tried = answer.shipdayTried;
    if (tried == null) return (words: 'The hub did not say what the try came to.', bad: true);
    return (words: tried.words, bad: tried.bad);
  });

  void _try(HubKey key, OnlineAccount? account) {
    switch (key.name) {
      case 'texts':
        _tryTexts(key.name);
      case 'shipday':
        _tryShipday(key.name);
      case 'maps':
        _tryMaps(key.name, 'geocodio', 'Geocodio');
      case 'maps_google':
        _tryMaps(key.name, 'google', 'Google Maps');
      case 'maps_mapbox':
        _tryAddresses(key.name, 'mapbox', 'Mapbox');
      case 'maps_azure':
        _tryAddresses(key.name, 'azure', 'Azure Maps');
      case 'push_apple':
        _tryApple(key.name);
      case 'online_push' || 'online_tunnel':
        _tryWayIn(key.name);
      case _ when account != null || key.name == 'online':
        _tryOnline(key.name, account);
    }
  }
}
