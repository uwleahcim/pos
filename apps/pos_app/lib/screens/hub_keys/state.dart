part of '../hub_keys_screen.dart';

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

/// Where the page says what came of adding or removing an account: under the button that adds one.
const _accountsSaid = 'online-accounts';

/// Where the page says what came of Twilio's way in: under its own buttons, on the card of the texts.
const _waySaid = 'texts-way';

/// What the page of the hub's keys holds that more than one of its parts reads: the keys as the hub last gave
/// them, the key being tried or removed, and what the last try or change of each key came to, for the line
/// under its buttons.
abstract class _HubKeysCore extends State<HubKeysScreen> {
  late HubKeys _keys = widget.keys;
  String? _busy; // the key being tried or removed
  final _said = <String, _Said>{};
}
