part of '../hub_keys_screen.dart';

/// What the page says under a key's buttons: how the keys stand after a change, with the words for it, and
/// what a try came to once the hub answered.
mixin _HubKeysSaying on _HubKeysCore {
  void _stand(HubKeys keys, String name, String words) {
    setState(() {
      _keys = keys;
      _said[name] = (words: words, bad: false);
    });
    widget.onChanged?.call(keys);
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
}
