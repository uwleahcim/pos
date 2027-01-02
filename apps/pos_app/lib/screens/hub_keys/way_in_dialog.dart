part of '../hub_keys_screen.dart';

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
      titlePadding: boxTitle(context),
      contentPadding: boxInside(context),
      title: Text(twilio ? "Try Twilio's way in" : 'Try the way in'),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(top: 8), // the first label stands above its box, and is not cut off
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
