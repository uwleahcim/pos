part of '../hub_keys_screen.dart';

/// How many times the page looks again for a tunnel that is on its way: half a minute, then it is left.
const _looksMost = 15;

/// The tunnel on its way to Cloudflare: the page looks again by itself until the tunnel says how it went, or
/// half a minute has passed.
mixin _HubKeysTunnel on _HubKeysCore {
  Timer? _look; // the next look at a tunnel that is on its way to Cloudflare
  int _looks = 0;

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
}
