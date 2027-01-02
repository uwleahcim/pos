part of '../hub_keys_screen.dart';

/// A key is typed or replaced (in [HubKeyDialog], which sends it to the hub itself), or removed once the
/// manager is sure.
mixin _HubKeysChanging on _HubKeysCore, _HubKeysSaying, _HubKeysTunnel {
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

  Future<void> _remove(HubKey key, HubKeyInfo info) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove this key?'),
        scrollable: true,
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
}
