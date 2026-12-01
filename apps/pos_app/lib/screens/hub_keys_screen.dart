import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../address_list.dart' show counted;
import '../api.dart';
import '../hub_keys.dart';

/// What a try or a change of one key came to, for the line under its buttons.
typedef _Said = ({String words, bool bad});

/// [words] as a sentence: the hub's own words for a refusal start small and end without a stop.
String _sentence(String words) {
  final clean = words.trim();
  if (clean.isEmpty) return clean;
  final stopped = clean.endsWith('.') || clean.endsWith('?') || clean.endsWith('!');
  return '${clean[0].toUpperCase()}${clean.substring(1)}${stopped ? '' : '.'}';
}

/// What the hub's refusal of a change means, in words for whoever typed.
String _refusal(ApiException err) => switch (err.status) {
  401 => 'The PIN has run out. Go back and open Location again.',
  403 => 'Only a manager or an owner changes the hub\'s keys.',
  404 || 405 => 'This hub is older than keys typed in the app. Update it first.',
  null => 'The hub did not answer. Look whether it changed before trying again.',
  _ => _sentence(err.detail?['message'] as String? ?? err.message),
};

/// A key for GloriaFood's pushes, made on this screen: forty letters and digits nobody could guess. It is
/// shown while the dialog is open, for copying into GloriaFood's admin, and goes to the hub with Save.
String makePushKey() {
  const letters = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
  final dice = Random.secure();
  return [for (var n = 0; n < 40; n++) letters[dice.nextInt(letters.length)]].join();
}

/// Keys and connections (docs/hub-keys.md): the hub's keys for the services outside the restaurant, each
/// with how it stands, and for a manager the buttons to type one, replace it, try it and remove it. What
/// used to be typed in the hub's terminal, and the Twilio account the texts to customers go out with
/// (docs/texts.md). The hub keeps a typed key sealed and uses it at once; this page
/// never has a key to show, only its last characters.
class HubKeysScreen extends StatefulWidget {
  const HubKeysScreen({
    super.key,
    required this.api,
    required this.token,
    required this.keys,
    this.onChanged,
    this.clock = DateTime.now,
    this.lookEvery = const Duration(seconds: 2),
    this.makeKey = makePushKey,
  });

  final PosApi api;
  final String token;

  /// The keys as the hub has them.
  final HubKeys keys;

  /// Told how the keys stand after each change, for the row that opened this page.
  final ValueChanged<HubKeys>? onChanged;
  final DateTime Function() clock;

  /// How often the page looks again while the tunnel is on its way to Cloudflare.
  final Duration lookEvery;

  /// Makes a key for GloriaFood's pushes when the manager asks for one.
  final String Function() makeKey;

  @override
  State<HubKeysScreen> createState() => _HubKeysScreenState();
}

/// How many times the page looks again for a tunnel that is on its way: half a minute, then it is left.
const _looksMost = 15;

/// Where the page says what came of adding or removing an account: under the button that adds one.
const _accountsSaid = 'online-accounts';

/// Where the page says what came of Twilio's way in: under its own buttons, on the card of the texts.
const _waySaid = 'texts-way';

class _HubKeysScreenState extends State<HubKeysScreen> {
  late HubKeys _keys = widget.keys;
  String? _busy; // the key being tried or removed
  final _said = <String, _Said>{};
  Timer? _look; // the next look at a tunnel that is on its way to Cloudflare
  int _looks = 0;

  @override
  void initState() {
    super.initState();
    _watchTunnel();
  }

  @override
  void dispose() {
    _look?.cancel();
    super.dispose();
  }

  void _stand(HubKeys keys, String name, String words) {
    setState(() {
      _keys = keys;
      _said[name] = (words: words, bad: false);
    });
    widget.onChanged?.call(keys);
  }

  /// The tunnel has a token and has not said yet whether it reached Cloudflare.
  bool get _tunnelOnItsWay {
    final tunnel = _keys.wayIn?.tunnel;
    if (tunnel == null || !(_keys.named('online_tunnel')?.set ?? false)) return false;
    return tunnel.there && tunnel.state != 'connected' && tunnel.state != 'failing';
  }

  /// A tunnel takes a few seconds to reach Cloudflare after its token was typed. While it is on its way the
  /// page looks again by itself, so that the card says how it went without anybody pressing anything.
  void _watchTunnel() {
    _look?.cancel();
    _looks = 0;
    if (_tunnelOnItsWay) _look = Timer(widget.lookEvery, _lookAgain);
  }

  Future<void> _lookAgain() async {
    _looks += 1;
    HubKeys? keys;
    try {
      keys = await widget.api.hubKeys(widget.token);
    } on ApiException {
      keys = null; // the next look may fare better
    }
    if (!mounted) return;
    if (keys != null) {
      setState(() => _keys = keys!);
      widget.onChanged?.call(keys);
    }
    if (_tunnelOnItsWay && _looks < _looksMost) _look = Timer(widget.lookEvery, _lookAgain);
  }

  Future<void> _type(HubKey key, HubKeyInfo info) async {
    final saved = await showDialog<HubKeys>(
      context: context,
      barrierDismissible: false,
      builder: (_) => HubKeyDialog(api: widget.api, token: widget.token, was: key, info: info, makeKey: widget.makeKey),
    );
    if (saved == null || !mounted) return;
    _stand(saved, key.name, switch (key.name) {
      'online_push' => "Saved. The push door is open for it. Put the same key into GloriaFood's admin.",
      'online_tunnel' => 'Saved. The tunnel is started with it.',
      'texts' => 'Saved. Texts to customers go out through Twilio from now on. Try it with your own phone.',
      'shipday' => 'Saved. The hub reads Shipday with it from now on. Press Try it to see that it works.',
      _ => 'Saved. The hub uses it from now on.',
    });
    _watchTunnel();
  }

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

  /// Another account with GloriaFood: its name, its key and whether it is for testing, typed in one dialog.
  Future<void> _addAccount() async {
    final saved = await showDialog<HubKeys>(
      context: context,
      barrierDismissible: false,
      builder: (_) => OnlineAccountDialog(api: widget.api, token: widget.token),
    );
    if (saved == null || !mounted) return;
    setState(() => _said.remove(_accountsSaid));
    final added = saved.added;
    _stand(
      saved,
      added == null ? _accountsSaid : OnlineAccount.slotOf(added),
      'Added. The hub asks it every minute from now on.',
    );
  }

  /// An account's name, and whether it is the one for testing.
  Future<void> _editAccount(OnlineAccount account) async {
    final saved = await showDialog<HubKeys>(
      context: context,
      barrierDismissible: false,
      builder: (_) => OnlineAccountDialog(api: widget.api, token: widget.token, was: account),
    );
    if (saved == null || !mounted) return;
    _stand(saved, account.key.name, 'Saved. Orders that come from now on say so.');
  }

  /// A further account is taken away whole, its key with it.
  Future<void> _removeAccount(OnlineAccount account) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove this account?'),
        content: Text(
          '${account.called}. The hub stops asking GloriaFood for its orders, and its key is forgotten. The orders '
          'already on the POS stay as they are. It can be added again at any time.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Keep it')),
          FilledButton(
            key: const ValueKey('key-remove-sure'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    final name = account.key.name;
    setState(() {
      _busy = name;
      _said.remove(name);
    });
    try {
      final saved = await widget.api.removeOnlineAccount(widget.token, account.id);
      if (mounted) _stand(saved, _accountsSaid, 'Removed ${account.called}. The hub no longer asks it.');
    } on ApiException catch (err) {
      if (mounted) setState(() => _said[name] = (words: 'Not removed. ${_refusal(err)}', bad: true));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _remove(HubKey key, HubKeyInfo info) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove this key?'),
        content: Text('${info.title}. ${info.removing} It can be typed again at any time.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Keep it')),
          FilledButton(
            key: const ValueKey('key-remove-sure'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() {
      _busy = key.name;
      _said.remove(key.name);
    });
    try {
      final saved = await widget.api.removeHubKey(widget.token, key.name);
      if (mounted) _stand(saved, key.name, 'Removed. The hub no longer uses it.');
    } on ApiException catch (err) {
      if (mounted) setState(() => _said[key.name] = (words: 'Not removed. ${_refusal(err)}', bad: true));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  /// Runs one try of [name] and puts what it came to under the key's buttons.
  Future<void> _trying(String name, Future<_Said> Function() ask) async {
    setState(() {
      _busy = name;
      _said.remove(name);
    });
    _Said said;
    try {
      said = await ask();
    } on ApiException catch (err) {
      said = (
        words: err.status == null
            ? 'The hub did not answer.'
            : _sentence(err.detail?['message'] as String? ?? err.message),
        bad: true,
      );
    }
    if (!mounted) return;
    setState(() {
      _busy = null;
      _said[name] = said;
    });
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

  /// Twilio's way in is turned on: the hub makes its address for Twilio. With [again] a new one, which
  /// kills the one Twilio has, so it is asked first.
  Future<void> _turnOnWay({bool again = false}) async {
    if (again) {
      final sure = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Make a new address?'),
          content: const Text(
            'The address Twilio has stops working at once: until the new one is in Twilio\'s console, texts show '
            'a few seconds later again, and a picture cannot be sent. Do it when the address may have been seen by '
            'somebody who should not have it.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Keep it')),
            FilledButton(
              key: const ValueKey('texts-way-sure'),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Make a new one'),
            ),
          ],
        ),
      );
      if (sure != true || !mounted) return;
    }
    await _trying(_waySaid, () async {
      final HubKeys saved;
      try {
        saved = await widget.api.turnOnTextsWay(widget.token, again: again);
      } on ApiException catch (err) {
        if (err.status == 409) {
          return (words: 'This hub has no Twilio account in force. Type it again here.', bad: true);
        }
        if (err.status == 404 || err.status == 405) {
          return (words: 'This hub is older than instant delivery and pictures. Update it first.', bad: true);
        }
        return (words: 'Not turned on. ${_refusal(err)}', bad: true);
      }
      if (mounted) {
        setState(() => _keys = saved);
        widget.onChanged?.call(saved);
      }
      final way = saved.textsWay;
      if (again) return (words: "A new address is made. Copy it into Twilio's console now.", bad: false);
      if (way != null && way.ready) {
        return (words: "On. Copy the address into Twilio's console: How to set it up says where.", bad: false);
      }
      return (
        words: "On. Next the hub needs its name on the internet: press Try it. How to set it up has every step.",
        bad: false,
      );
    });
  }

  Future<void> _turnOffWay() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Turn it off?'),
        content: const Text(
          "The hub turns Twilio's calls away from then on. Texts still come, a few seconds later, and a text "
          'carries no picture. Turning it on again makes a new address, which has to go into Twilio\'s console '
          'again.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Keep it on')),
          FilledButton(
            key: const ValueKey('texts-way-sure'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Turn off'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    await _trying(_waySaid, () async {
      final HubKeys saved;
      try {
        saved = await widget.api.turnOffTextsWay(widget.token);
      } on ApiException catch (err) {
        return (words: 'Not turned off. ${_refusal(err)}', bad: true);
      }
      if (mounted) {
        setState(() => _keys = saved);
        widget.onChanged?.call(saved);
      }
      return (
        words: "Off. Empty the box \"A message comes in\" in Twilio's console too, so Twilio stops calling.",
        bad: false,
      );
    });
  }

  /// Twilio's way in is tried: the hub calls its own address for Twilio at its push door, and from outside
  /// under its name on the internet. The name is asked for first, and the hub remembers it.
  Future<void> _tryWay() async {
    final asked = await showDialog<HubKeys>(
      context: context,
      barrierDismissible: false,
      builder: (_) => WayInDialog(api: widget.api, token: widget.token, keys: _keys, twilio: true),
    );
    if (asked == null || !mounted) return;
    setState(() => _keys = asked);
    widget.onChanged?.call(asked);
    await _trying(_waySaid, () async {
      final HubKeys answer;
      try {
        answer = await widget.api.tryTextsWay(widget.token);
      } on ApiException catch (err) {
        if (err.status == 409) return (words: 'It is not turned on yet. Turn it on first.', bad: true);
        if (err.status == 404 || err.status == 405) {
          return (words: 'This hub is older than instant delivery and pictures. Update it first.', bad: true);
        }
        rethrow;
      }
      if (mounted) {
        setState(() => _keys = answer);
        widget.onChanged?.call(answer);
      }
      final tried = answer.textsWayTried;
      if (tried == null) return (words: 'The hub did not say what the try came to.', bad: true);
      return (words: tried.words, bad: tried.bad);
    });
  }

  /// The address for Twilio goes onto the clipboard, whole: the page shows it with its middle left out.
  Future<void> _copyWay() async {
    final url = _keys.textsWay?.url;
    if (url == null) return;
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    setState(
      () => _said[_waySaid] = (
        words:
            "Copied. In Twilio's console it goes under your number, Messaging, \"A message comes in\": Webhook, "
            'HTTP POST.',
        bad: false,
      ),
    );
  }

  void _howWay() {
    unawaited(showDialog<void>(context: context, builder: (_) => const TextsWayHelp()));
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

  /// One key's card. [account] is the account of GloriaFood's the key belongs to, on a hub that knows of
  /// accounts: its card can also be named, marked for testing and, but for the first, taken away whole.
  Widget _card(BuildContext context, HubKey key, HubKeyInfo info, {OnlineAccount? account}) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final quiet = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final busy = _busy == key.name;
    final said = _said[key.name];
    // a further account goes with its key: there is no hub's file behind it to fall back on
    final whole = account != null && !account.isFirst;
    return Card(
      key: ValueKey('key-${key.name}'),
      margin: EdgeInsets.zero,
      child: Padding(
        // an account's card has a pencil at the end of its title, which is taller than the title: the room
        // for it comes out of the card's own edge, so the title stands where every card's does
        padding: EdgeInsets.fromLTRB(16, account != null ? 4 : 12, account != null ? 8 : 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: account != null ? CrossAxisAlignment.center : CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.only(top: account != null ? 0 : 2, right: 8),
                  child: Icon(
                    key.set ? Icons.check_circle : Icons.radio_button_unchecked,
                    size: 20,
                    color: key.set ? scheme.primary : scheme.outline,
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: account != null ? 8 : 0),
                    child: Text(info.title, style: theme.textTheme.titleMedium),
                  ),
                ),
                if (account != null && account.test)
                  Container(
                    key: ValueKey('account-${account.id}-test'),
                    margin: const EdgeInsets.only(left: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(color: scheme.inverseSurface, borderRadius: BorderRadius.circular(4)),
                    child: Text(
                      'For testing',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onInverseSurface,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                // its name and whether it is for testing: at the title it changes, and off the row of
                // buttons, which a fourth one would push onto a second line on a phone
                if (account != null)
                  IconButton(
                    key: ValueKey('account-${account.id}-edit'),
                    tooltip: 'Name, and whether it is for testing',
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                    iconSize: 20,
                    onPressed: _busy != null ? null : () => _editAccount(account),
                    icon: const Icon(Icons.edit_outlined),
                  ),
              ],
            ),
            if (account == null) const SizedBox(height: 4),
            Text(
              key.words(widget.clock()),
              key: ValueKey('key-${key.name}-state'),
              style: theme.textTheme.bodyMedium?.copyWith(color: key.unreadable ? scheme.error : null),
            ),
            ..._wayInLines(context, key),
            ..._textsLines(context, key),
            ..._shipdayLines(context, key),
            const SizedBox(height: 4),
            Text(
              [
                info.about,
                if (!key.set) info.without,
                if (account != null && account.test) 'Its orders say TEST ORDER on every ticket and screen.',
              ].join(' '),
              style: quiet,
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.tonal(
                  key: ValueKey('key-${key.name}-type'),
                  onPressed: _busy != null ? null : () => _type(key, info),
                  child: Text(
                    key.set
                        ? 'Replace'
                        : key.name == 'online_tunnel'
                        ? 'Paste the token'
                        : key.name == 'texts'
                        ? 'Type the account'
                        : 'Type the key',
                  ),
                ),
                if (key.set)
                  OutlinedButton(
                    key: ValueKey('key-${key.name}-try'),
                    onPressed: _busy != null ? null : () => _try(key, account),
                    child: const Text('Try it'),
                  ),
                if (key.set || key.unreadable || whole)
                  TextButton(
                    key: ValueKey('key-${key.name}-remove'),
                    onPressed: _busy != null ? null : () => whole ? _removeAccount(account) : _remove(key, info),
                    child: const Text('Remove'),
                  ),
                if (busy) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
              ],
            ),
            if (said != null) _saidLine(context, said, ValueKey('key-${key.name}-said')),
            ..._textsWayLines(context, key),
          ],
        ),
      ),
    );
  }

  /// Under the Twilio account's own lines and buttons: Twilio's way in (docs/text-inbox.md, "Instant
  /// delivery and pictures"). How it stands, the address for Twilio's console with its middle left out, and
  /// the buttons to turn it on, copy the address, try it, and read how it is set up. Only on a hub that
  /// knows of it and has a Twilio account in force.
  List<Widget> _textsWayLines(BuildContext context, HubKey key) {
    final way = _keys.textsWay;
    if (key.name != 'texts' || !key.set || way == null || !(_keys.texts?.on ?? false)) return const [];
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final quiet = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final busy = _busy == _waySaid;
    final said = _said[_waySaid];
    return [
      const SizedBox(height: 10),
      Divider(height: 1, color: scheme.outlineVariant),
      const SizedBox(height: 10),
      Row(
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Icon(
              way.ready ? Icons.check_circle : Icons.radio_button_unchecked,
              size: 18,
              color: way.ready ? scheme.primary : scheme.outline,
            ),
          ),
          Expanded(child: Text('Instant delivery and pictures', style: theme.textTheme.titleSmall)),
        ],
      ),
      const SizedBox(height: 2),
      Text(way.words(widget.clock()), key: const ValueKey('texts-way-state'), style: theme.textTheme.bodyMedium),
      if (way.on && way.door == false)
        Text(
          'The hub could not tell its push door of the address, so the door turns Twilio away. Update the hub '
          '(sudo hubctl update).',
          key: const ValueKey('texts-way-door'),
          style: theme.textTheme.bodyMedium?.copyWith(color: scheme.error),
        ),
      if (way.ready)
        Text('For Twilio: ${way.shown}', key: const ValueKey('texts-way-url'), style: theme.textTheme.bodyMedium),
      const SizedBox(height: 4),
      Text(
        "With it a customer's text shows the moment it comes, a text you sent says Delivered by itself, and a "
        'text can carry pictures. Twilio reaches the hub through the Cloudflare Tunnel on this page.',
        style: quiet,
      ),
      const SizedBox(height: 6),
      Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (!way.on)
            FilledButton.tonal(
              key: const ValueKey('texts-way-on'),
              onPressed: _busy != null ? null : _turnOnWay,
              child: const Text('Turn on'),
            ),
          if (way.ready)
            FilledButton.tonalIcon(
              key: const ValueKey('texts-way-copy'),
              onPressed: _busy != null ? null : _copyWay,
              icon: const Icon(Icons.copy_outlined, size: 18),
              label: const Text('Copy the address'),
            ),
          if (way.on)
            OutlinedButton(
              key: const ValueKey('texts-way-try'),
              onPressed: _busy != null ? null : _tryWay,
              child: const Text('Try it'),
            ),
          TextButton(key: const ValueKey('texts-way-how'), onPressed: _howWay, child: const Text('How to set it up')),
          if (way.on)
            PopupMenuButton<String>(
              key: const ValueKey('texts-way-more'),
              tooltip: 'More',
              enabled: _busy == null,
              onSelected: (picked) => picked == 'again' ? _turnOnWay(again: true) : _turnOffWay(),
              itemBuilder: (context) => const [
                PopupMenuItem(key: ValueKey('texts-way-again'), value: 'again', child: Text('Make a new address')),
                PopupMenuItem(key: ValueKey('texts-way-off'), value: 'off', child: Text('Turn off')),
              ],
            ),
          if (busy) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
        ],
      ),
      if (said != null) _saidLine(context, said, const ValueKey('texts-way-said')),
    ];
  }

  /// What the two cards of the way in say beyond their key: the tunnel's, whether it has reached Cloudflare;
  /// the key for pushes', the address that goes into GloriaFood's admin once one is known, and a door that
  /// could not be told its key.
  List<Widget> _wayInLines(BuildContext context, HubKey key) {
    final way = _keys.wayIn;
    if (way == null || !key.set) return const [];
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (key.name == 'online_tunnel') {
      final tunnel = way.tunnel;
      return [
        const SizedBox(height: 2),
        Text(
          tunnel.words(widget.clock()),
          key: const ValueKey('tunnel-state'),
          style: theme.textTheme.bodyMedium?.copyWith(
            color: tunnel.bad ? scheme.error : null,
            fontWeight: tunnel.connected || tunnel.bad ? FontWeight.w600 : null,
          ),
        ),
      ];
    }
    if (key.name != 'online_push') return const [];
    final endpoint = way.endpoint;
    return [
      if (way.door == false) ...[
        const SizedBox(height: 2),
        Text(
          'The hub could not tell the push door its key, so the door goes by the old one. Update the hub (sudo '
          'hubctl update).',
          key: const ValueKey('door-not-told'),
          style: theme.textTheme.bodyMedium?.copyWith(color: scheme.error),
        ),
      ],
      if (endpoint != null)
        Row(
          children: [
            Expanded(
              child: Text(
                'GloriaFood sends to $endpoint',
                key: const ValueKey('way-in-endpoint'),
                style: theme.textTheme.bodyMedium,
              ),
            ),
            IconButton(
              key: const ValueKey('way-in-copy'),
              tooltip: 'Copy the address',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
              iconSize: 18,
              onPressed: () => Clipboard.setData(ClipboardData(text: endpoint)),
              icon: const Icon(Icons.copy_outlined),
            ),
          ],
        ),
    ];
  }

  /// What the card of the Twilio account says beyond its key: how many texts went out in the last day,
  /// and the last one that did not go, with why. Nothing of a customer's is in it.
  List<Widget> _textsLines(BuildContext context, HubKey key) {
    final texts = _keys.texts;
    if (key.name != 'texts' || !key.set || texts == null || !texts.on) return const [];
    final theme = Theme.of(context);
    final failed = texts.failedWords;
    return [
      const SizedBox(height: 2),
      Text(texts.dayWords, key: const ValueKey('texts-day'), style: theme.textTheme.bodyMedium),
      if (failed != null)
        Text(
          failed,
          key: const ValueKey('texts-failed'),
          style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.error),
        ),
    ];
  }

  /// What the card of Shipday's key says beyond the key: when Shipday last answered and how much it
  /// listed, or why it does not answer, and what the account's plan leaves out. No order and no customer.
  List<Widget> _shipdayLines(BuildContext context, HubKey key) {
    final shipday = _keys.shipday;
    if (key.name != 'shipday' || !key.set || shipday == null || !shipday.on) return const [];
    final theme = Theme.of(context);
    final words = shipday.words;
    final plan = shipday.planWords;
    return [
      if (words != null) ...[
        const SizedBox(height: 2),
        Text(
          words,
          key: const ValueKey('shipday-state'),
          style: theme.textTheme.bodyMedium?.copyWith(color: shipday.trouble != null ? theme.colorScheme.error : null),
        ),
      ],
      if (plan != null) Text(plan, key: const ValueKey('shipday-plan'), style: theme.textTheme.bodyMedium),
    ];
  }

  /// What a try or a change came to, under the buttons it belongs to.
  Widget _saidLine(BuildContext context, _Said said, Key key) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1, right: 6),
            child: Icon(
              said.bad ? Icons.error_outline : Icons.check,
              size: 16,
              color: said.bad ? scheme.error : scheme.onSurface,
            ),
          ),
          Expanded(
            child: Text(
              said.words,
              key: key,
              style: theme.textTheme.bodySmall?.copyWith(
                color: said.bad ? scheme.error : scheme.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// GloriaFood's part of the page: a card for each of the restaurant's accounts there, and, on a hub that
  /// can hold several, the way to add another.
  List<Widget> _online(BuildContext context, HubKeyInfo info) {
    final theme = Theme.of(context);
    final accounts = _keys.accounts;
    final several = accounts.length > 1;
    final can = _keys.onlineAccounts != null; // a hub from before there could be several has the one key
    final said = _said[_accountsSaid];
    return [
      for (final account in accounts) ...[
        const SizedBox(height: 12),
        _card(
          context,
          account.key,
          several || account.name.isNotEmpty ? info.titled('GloriaFood · ${account.called}') : info,
          account: can ? account : null,
        ),
      ],
      if (can)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey('account-add'),
                  onPressed: _busy != null ? null : _addAccount,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Add another GloriaFood account'),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  'For a second website, or an account you only test with. Each has its own key.',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
              // several accounts and the first one still nameless: its orders would say no website
              if (several && accounts.first.name.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                  child: Text(
                    'The first account has no name yet. Tap the pencil on its card, so that its orders say which '
                    'website they came from too.',
                    key: const ValueKey('account-first-unnamed'),
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ),
              if (said != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: _saidLine(context, said, const ValueKey('accounts-said')),
                ),
            ],
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final known = [for (final name in hubKeyInfo.keys) ?_keys.named(name)];
    return Scaffold(
      appBar: AppBar(title: const Text('Keys and connections')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            children: [
              Text(
                'The hub\'s keys for the services outside the restaurant. A key typed here is sealed on the '
                'hub and used at once. It is never shown again: only its last characters, to tell one key '
                'from another.',
                key: const ValueKey('keys-intro'),
                style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
              if (!_keys.kept)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    'This hub has nowhere to keep a typed key: one typed now lasts until the hub restarts. '
                    'Update the hub (sudo hubctl update) and type it then.',
                    key: const ValueKey('keys-not-kept'),
                    style: theme.textTheme.bodyMedium?.copyWith(color: scheme.error),
                  ),
                ),
              if (known.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Text(_keys.summary, key: const ValueKey('keys-none')),
                ),
              for (final key in known)
                if (key.name == 'online')
                  ..._online(context, hubKeyInfo[key.name]!)
                else ...[
                  const SizedBox(height: 12),
                  _card(context, key, hubKeyInfo[key.name]!),
                ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A manager types one key. The dialog sends it to the hub itself, so that what the hub says about it (not
/// a key, a wrong id) shows here with everything typed still in the boxes. Pops with how the keys stand
/// once the hub took it.
class HubKeyDialog extends StatefulWidget {
  const HubKeyDialog({
    super.key,
    required this.api,
    required this.token,
    required this.was,
    required this.info,
    this.makeKey = makePushKey,
  });

  final PosApi api;
  final String token;

  /// The key as it stands: Apple's ids start from the ones in force, and so do the Twilio account's SID and
  /// what its texts are sent from.
  final HubKey was;
  final HubKeyInfo info;

  /// Makes a key for GloriaFood's pushes: that one key is the restaurant's own to make.
  final String Function() makeKey;

  @override
  State<HubKeyDialog> createState() => _HubKeyDialogState();
}

class _HubKeyDialogState extends State<HubKeyDialog> {
  final _key = TextEditingController();
  late final _keyId = TextEditingController(text: widget.was.shown['key_id'] ?? '');
  late final _teamId = TextEditingController(text: widget.was.shown['team_id'] ?? '');
  late final _bundleId = TextEditingController(text: widget.was.shown['bundle_id'] ?? '');
  late final _account = TextEditingController(text: widget.was.shown['account'] ?? '');
  late final _sender = TextEditingController(text: widget.was.shown['sender'] ?? '');
  late final _keySid = TextEditingController(text: widget.was.shown['key_sid'] ?? '');
  bool _hidden = true;
  bool _busy = false;
  bool _made = false; // the key in the box was made here, and is still to be copied
  bool _copied = false;
  String? _message;

  bool get _apple => widget.was.name == 'push_apple';
  bool get _push => widget.was.name == 'online_push';
  bool get _tunnel => widget.was.name == 'online_tunnel';
  bool get _texts => widget.was.name == 'texts';

  void _make() {
    setState(() {
      _key.text = widget.makeKey();
      _hidden = false;
      _made = true;
      _copied = false;
      _message = null;
    });
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _key.text.trim()));
    if (mounted) setState(() => _copied = true);
  }

  @override
  void dispose() {
    _key.dispose();
    _keyId.dispose();
    _teamId.dispose();
    _bundleId.dispose();
    _account.dispose();
    _sender.dispose();
    _keySid.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final key = _key.text.trim();
    if (key.isEmpty) {
      setState(
        () => _message = _apple
            ? 'Paste the text of the .p8 file first.'
            : _tunnel
            ? 'Paste the token, or the command Cloudflare shows, first.'
            : _push
            ? 'Paste the key, or press Make one, first.'
            : _texts
            ? 'Paste the Auth Token first.'
            : 'Type or paste the key first.',
      );
      return;
    }
    if (_texts && (_account.text.trim().isEmpty || _sender.text.trim().isEmpty)) {
      setState(() => _message = 'Twilio needs the Account SID and the number the texts are sent from.');
      return;
    }
    if (_apple && (_keyId.text.trim().isEmpty || _teamId.text.trim().isEmpty)) {
      setState(() => _message = 'Apple\'s key needs its Key ID and the Team ID.');
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final saved = await widget.api.saveHubKey(widget.token, widget.was.name, {
        'key': key,
        if (_apple) ...{
          'key_id': _keyId.text.trim().toUpperCase(),
          'team_id': _teamId.text.trim().toUpperCase(),
          'bundle_id': _bundleId.text.trim(),
        },
        if (_texts) ...{'account': _account.text.trim(), 'sender': _sender.text.trim(), 'key_sid': _keySid.text.trim()},
      });
      if (mounted) Navigator.of(context).pop(saved);
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = _refusal(err);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final quiet = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final ids = [FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')), LengthLimitingTextInputFormatter(10)];
    return AlertDialog(
      title: Text(widget.info.title),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.info.where, key: const ValueKey('key-where'), style: quiet),
              const SizedBox(height: 10),
              if (_texts) ...[
                TextField(
                  key: const ValueKey('key-account'),
                  controller: _account,
                  autofocus: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    isDense: true,
                    labelText: 'Account SID',
                    helperText: 'It begins with AC',
                  ),
                ),
                const SizedBox(height: 10),
              ],
              if (_apple || _tunnel)
                TextField(
                  key: const ValueKey('key-field'),
                  controller: _key,
                  autofocus: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  minLines: 3,
                  maxLines: 5,
                  style: theme.textTheme.bodySmall,
                  decoration: InputDecoration(
                    isDense: true,
                    border: const OutlineInputBorder(),
                    labelText: _tunnel ? "The token, or Cloudflare's command" : 'The text of the .p8 file',
                    alignLabelWithHint: true,
                    helperText: _tunnel
                        ? 'The token is one very long word that starts with eyJ'
                        : 'Open the file in a text editor, copy all of it, and paste it here',
                    helperMaxLines: 3,
                  ),
                )
              else
                TextField(
                  key: const ValueKey('key-field'),
                  controller: _key,
                  autofocus: !_texts,
                  obscureText: _hidden,
                  // a key that is shown is shown whole, over as many lines as it takes: one made here has to be
                  // read or copied before it is saved
                  minLines: 1,
                  maxLines: _hidden ? 1 : 6,
                  textInputAction: TextInputAction.done,
                  autocorrect: false,
                  enableSuggestions: false,
                  onSubmitted: (_) => _busy ? null : _save(),
                  decoration: InputDecoration(
                    isDense: true,
                    labelText: _texts ? 'Auth Token' : 'The key',
                    suffixIcon: IconButton(
                      key: const ValueKey('key-show'),
                      tooltip: _hidden ? 'Show what is typed' : 'Hide what is typed',
                      icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                      onPressed: () => setState(() => _hidden = !_hidden),
                    ),
                  ),
                ),
              if (_texts) ...[
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey('key-sender'),
                  controller: _sender,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(
                    isDense: true,
                    labelText: 'Send from',
                    hintText: '781 555 0100',
                    helperText: "A number of the Twilio account's that can text, or a Messaging Service's SID (MG…)",
                    helperMaxLines: 3,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey('key-sid'),
                  controller: _keySid,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(
                    isDense: true,
                    labelText: 'API key SID (optional)',
                    helperText:
                        'Only with an API key in place of the Auth Token: its SID here (SK…), and its secret in the '
                        'Auth Token box',
                    helperMaxLines: 3,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'In the United States the phone companies deliver a business\'s texts only from a number that is '
                  "registered for them (A2P 10DLC, in Twilio's console under Messaging, Regulatory Compliance). "
                  'Until that is done Twilio takes a text and the phone company drops it.',
                  key: const ValueKey('key-texts-note'),
                  style: quiet,
                ),
              ],
              if (_push) ...[
                Wrap(
                  spacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TextButton.icon(
                      key: const ValueKey('key-make'),
                      onPressed: _busy ? null : _make,
                      icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                      label: Text(_made ? 'Make another' : 'Make one'),
                    ),
                    if (_made)
                      TextButton.icon(
                        key: const ValueKey('key-copy'),
                        onPressed: _busy ? null : _copy,
                        icon: Icon(_copied ? Icons.check : Icons.copy_outlined, size: 18),
                        label: Text(_copied ? 'Copied' : 'Copy'),
                      ),
                  ],
                ),
                if (_made)
                  Text(
                    "Copy it now, for GloriaFood's admin. Once it is saved it is not shown again, to anybody.",
                    key: const ValueKey('key-made-note'),
                    style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                  ),
              ],
              if (_apple) ...[
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey('key-id'),
                  controller: _keyId,
                  autocorrect: false,
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: ids,
                  decoration: const InputDecoration(
                    isDense: true,
                    labelText: 'Key ID',
                    helperText: 'The ten letters and digits in the file\'s name',
                    helperMaxLines: 2,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey('key-team'),
                  controller: _teamId,
                  autocorrect: false,
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: ids,
                  decoration: const InputDecoration(
                    isDense: true,
                    labelText: 'Team ID',
                    helperText: 'In the Apple developer account, under Membership details',
                    helperMaxLines: 2,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey('key-bundle'),
                  controller: _bundleId,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    isDense: true,
                    labelText: 'Bundle ID',
                    helperText: 'Leave it empty unless the app was renamed at Apple',
                    helperMaxLines: 2,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Text(
                _texts
                    ? 'From then on every to-go order that has a phone number gets its texts through Twilio. The hub '
                          'is not restarted.'
                    : widget.was.set
                    ? 'It takes the place of the key in use now, at once. The hub is not restarted.'
                    : 'The hub uses it at once. The hub is not restarted.',
                style: quiet,
              ),
              if (_message != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    _message!,
                    key: const ValueKey('key-problem'),
                    style: TextStyle(color: scheme.error),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(key: const ValueKey('key-save'), onPressed: _busy ? null : _save, child: const Text('Save')),
      ],
    );
  }
}

/// One of the restaurant's accounts with GloriaFood, typed by a manager: a new one ([was] is null) with its
/// name, its key and whether it is for testing, or the name and the testing of one that is there. The
/// dialog sends it to the hub itself, so what the hub says of it shows here with everything still in the
/// boxes. Pops with how the keys stand once the hub took it.
class OnlineAccountDialog extends StatefulWidget {
  const OnlineAccountDialog({super.key, required this.api, required this.token, this.was});

  final PosApi api;
  final String token;

  /// The account that is changed; null to add one.
  final OnlineAccount? was;

  @override
  State<OnlineAccountDialog> createState() => _OnlineAccountDialogState();
}

class _OnlineAccountDialogState extends State<OnlineAccountDialog> {
  late final _name = TextEditingController(text: widget.was?.name ?? '');
  final _key = TextEditingController();
  late bool _test = widget.was?.test ?? false;
  bool _hidden = true;
  bool _busy = false;
  String? _message;

  bool get _adding => widget.was == null;

  @override
  void dispose() {
    _name.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final key = _key.text.trim();
    final was = widget.was;
    // the first account may go without a name: with one account nothing needs telling apart
    if (name.isEmpty && !(was?.isFirst ?? false)) {
      setState(() => _message = 'Give the account a name: it is how its orders are told from the others\'.');
      return;
    }
    if (_adding && key.isEmpty) {
      setState(() => _message = 'Type or paste the key first.');
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final saved = was == null
          ? await widget.api.addOnlineAccount(widget.token, name: name, key: key, test: _test)
          : await widget.api.changeOnlineAccount(widget.token, was.id, name: name, test: _test);
      if (mounted) Navigator.of(context).pop(saved);
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = _refusal(err);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final quiet = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    return AlertDialog(
      title: Text(_adding ? 'Add a GloriaFood account' : 'GloriaFood account'),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                key: const ValueKey('account-name'),
                controller: _name,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                inputFormatters: [LengthLimitingTextInputFormatter(30)],
                onSubmitted: (_) => _busy || _adding ? null : _save(),
                decoration: const InputDecoration(
                  isDense: true,
                  labelText: 'Name',
                  hintText: 'Sushi site',
                  helperText: 'Yours to choose. It is said on the account\'s orders and their tickets',
                  helperMaxLines: 2,
                ),
              ),
              if (_adding) ...[
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey('key-field'),
                  controller: _key,
                  obscureText: _hidden,
                  // a key that is shown is shown whole, over as many lines as it takes
                  minLines: 1,
                  maxLines: _hidden ? 1 : 6,
                  textInputAction: TextInputAction.done,
                  autocorrect: false,
                  enableSuggestions: false,
                  onSubmitted: (_) => _busy ? null : _save(),
                  decoration: InputDecoration(
                    isDense: true,
                    labelText: 'The key',
                    helperText:
                        'In that account\'s GloriaFood admin: Others, Third party integrations, the key of the '
                        'integration Poll Accepted Order v2',
                    helperMaxLines: 3,
                    suffixIcon: IconButton(
                      key: const ValueKey('key-show'),
                      tooltip: _hidden ? 'Show what is typed' : 'Hide what is typed',
                      icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                      onPressed: () => setState(() => _hidden = !_hidden),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 4),
              SwitchListTile(
                key: const ValueKey('account-test'),
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: _test,
                onChanged: _busy ? null : (value) => setState(() => _test = value),
                title: const Text('For testing'),
                subtitle: const Text(
                  'Its orders go on the POS and print, with TEST ORDER, DO NOT MAKE on every ticket and screen. '
                  'Void them when you are done.',
                ),
              ),
              if (_adding) Text('The hub asks it at once, and every minute. The hub is not restarted.', style: quiet),
              if (_message != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    _message!,
                    key: const ValueKey('key-problem'),
                    style: TextStyle(color: scheme.error),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const ValueKey('key-save'),
          onPressed: _busy ? null : _save,
          child: Text(_adding ? 'Add' : 'Save'),
        ),
      ],
    );
  }
}

/// Before the way in is tried: the address GloriaFood sends its pushes to, which the hub remembers. The
/// dialog saves a changed address itself, so that what the hub says of it (not a name on the internet) shows
/// here with the address still in the box. Pops with how the keys stand, to go on and try.
class WayInDialog extends StatefulWidget {
  const WayInDialog({super.key, required this.api, required this.token, required this.keys, this.twilio = false});

  final PosApi api;
  final String token;
  final HubKeys keys;

  /// It is Twilio's way in that is tried: the same name on the internet, asked for in Twilio's words.
  final bool twilio;

  @override
  State<WayInDialog> createState() => _WayInDialogState();
}

class _WayInDialogState extends State<WayInDialog> {
  late final _address = TextEditingController(text: widget.keys.wayIn?.address ?? '');
  bool _busy = false;
  String? _message;

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  Future<void> _try() async {
    final address = _address.text.trim();
    if (address == (widget.keys.wayIn?.address ?? '')) {
      Navigator.of(context).pop(widget.keys);
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final saved = await widget.api.savePushAddress(widget.token, address);
      if (mounted) Navigator.of(context).pop(saved);
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = _refusal(err);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final twilio = widget.twilio;
    return AlertDialog(
      title: Text(twilio ? "Try Twilio's way in" : 'Try the way in'),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                key: const ValueKey('way-in-address'),
                controller: _address,
                autofocus: true,
                autocorrect: false,
                enableSuggestions: false,
                keyboardType: TextInputType.url,
                onSubmitted: (_) => _busy ? null : _try(),
                decoration: InputDecoration(
                  isDense: true,
                  labelText: twilio ? "The hub's name on the internet" : 'Address GloriaFood sends to',
                  hintText: 'orders.example.com',
                  helperText: twilio
                      ? "The name you gave the tunnel's route at Cloudflare, the same one GloriaFood's pushes "
                            'use. Leave it empty to try the push door alone'
                      : "The name you gave the tunnel's route at Cloudflare. Leave it empty to try the push door "
                            'alone',
                  helperMaxLines: 4,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                twilio
                    ? 'The hub calls its own address for Twilio at its push door, and with a name from outside, '
                          'the way Twilio comes. Nothing is sent to Twilio, and nothing goes on the POS.'
                    : 'The hub knocks at its own push door, and with an address from outside, the way GloriaFood '
                          'comes. No key is sent anywhere, and nothing goes on the POS.',
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
              if (_message != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    _message!,
                    key: const ValueKey('way-in-problem'),
                    style: TextStyle(color: scheme.error),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(key: const ValueKey('way-in-try'), onPressed: _busy ? null : _try, child: const Text('Try')),
      ],
    );
  }
}

/// **How to set it up**: what a manager does, once, so that Twilio can reach the hub (docs/text-inbox.md,
/// "Instant delivery and pictures"). The steps at Cloudflare and at Twilio are theirs: the POS cannot do them.
class TextsWayHelp extends StatelessWidget {
  const TextsWayHelp({super.key});

  static const steps = [
    (
      'The tunnel',
      'On this page, the card Cloudflare Tunnel (the way in) has to say "Connected to Cloudflare". If it has no '
          'token yet: at Cloudflare, under Networking, Tunnels, create a tunnel, copy the command it shows for '
          'installing it and paste that on the card. It needs a Cloudflare account (free) and a domain name '
          'that Cloudflare looks after.',
    ),
    (
      "The hub's name, at Cloudflare",
      'In the tunnel, under Routes: Add route, then Published application. A subdomain (orders), your domain, '
          'no path, and the Service URL http://door:8090. If a route of yours has the path online/push from '
          'GloriaFood\'s pushes, empty it: the hub\'s door lets in GloriaFood\'s pushes and Twilio\'s calls '
          'and turns everything else away.',
    ),
    (
      'Turn it on, and try it',
      'Here: Turn on, then Try it. It asks for the name from the step before (orders.example.com, your own) '
          'and should say "The whole way in works".',
    ),
    (
      "The address, in Twilio's console",
      'Here: Copy the address. At console.twilio.com: Phone Numbers, Manage, Active numbers, your number, and '
          'under Messaging, "A message comes in": Webhook, paste the address, HTTP POST, Save. If you send from '
          'a Messaging Service, it is on the service instead: Integration, "Send a webhook", the same address.',
    ),
    (
      'Look',
      'Text the restaurant from your own phone: it is on the Texts screen at once, and this card says when '
          'Twilio last called. Then answer with a picture.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return AlertDialog(
      key: const ValueKey('texts-way-help'),
      title: const Text('Setting up instant delivery and pictures'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (n, (title, words)) in steps.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 22, child: Text('${n + 1}.', style: theme.textTheme.titleSmall)),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title, style: theme.textTheme.titleSmall),
                            const SizedBox(height: 2),
                            Text(words, style: theme.textTheme.bodyMedium),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              Text(
                'Until it is set up, and whenever the tunnel is down, nothing is lost: the hub asks Twilio for new '
                'texts every few seconds, as before. The address holds a word only this hub and Twilio know: give '
                "it to nobody else. The labels in Cloudflare's and Twilio's pages may read a little differently "
                'from these.',
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
      actions: [
        FilledButton(
          key: const ValueKey('texts-way-help-close'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

/// A mobile number to try the texts with: the manager's own.
class _NumberDialog extends StatefulWidget {
  const _NumberDialog();

  @override
  State<_NumberDialog> createState() => _NumberDialogState();
}

class _NumberDialogState extends State<_NumberDialog> {
  final _number = TextEditingController();

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  void _send() {
    final number = _number.text.trim();
    if (number.isNotEmpty) Navigator.of(context).pop(number);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Try it with a text'),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                key: const ValueKey('key-try-number'),
                controller: _number,
                autofocus: true,
                autocorrect: false,
                enableSuggestions: false,
                keyboardType: TextInputType.phone,
                inputFormatters: [LengthLimitingTextInputFormatter(24)],
                onSubmitted: (_) => _send(),
                decoration: const InputDecoration(
                  isDense: true,
                  labelText: 'A mobile number',
                  hintText: 'Your own, with its area code',
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'The hub sends one text to this number through your Twilio account, and waits a few seconds to '
                'hear whether it arrived. Twilio bills it like any text. The number is kept nowhere.',
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(key: const ValueKey('key-try-send'), onPressed: _send, child: const Text('Send')),
      ],
    );
  }
}

/// An address to try a map service with.
class _AddressDialog extends StatefulWidget {
  const _AddressDialog();

  @override
  State<_AddressDialog> createState() => _AddressDialogState();
}

class _AddressDialogState extends State<_AddressDialog> {
  final _address = TextEditingController();

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  void _ask() {
    final address = _address.text.trim();
    if (address.isNotEmpty) Navigator.of(context).pop(address);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Try it with an address'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              key: const ValueKey('key-try-address'),
              controller: _address,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              onSubmitted: (_) => _ask(),
              decoration: const InputDecoration(
                isDense: true,
                labelText: 'An address nearby',
                hintText: 'Number, street and town',
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'The hub asks this one service how far it is from the restaurant. It counts as one question of '
              'the day, and nothing is kept.',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(key: const ValueKey('key-try-ask'), onPressed: _ask, child: const Text('Ask')),
      ],
    );
  }
}
