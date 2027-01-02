part of '../hub_keys_screen.dart';

/// Twilio's way in (docs/text-inbox.md, "Instant delivery and pictures"): turned on and off, tried, its
/// address copied for Twilio's console, and the page that says how it is set up.
mixin _HubKeysTextsWay on _HubKeysCore, _HubKeysSaying {
  /// Twilio's way in is turned on: the hub makes its address for Twilio. With [again] a new one, which
  /// kills the one Twilio has, so it is asked first.
  Future<void> _turnOnWay({bool again = false}) async {
    if (again) {
      final sure = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Make a new address?'),
          scrollable: true,
          content: const Text(
            'The address Twilio has stops working at once: until the new one is in Twilio\'s console, texts show '
            'a few seconds later again, and a picture cannot be sent. The links to files already sent in texts '
            'stop working too. Do it when the address may have been seen by somebody who should not have it.',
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
        scrollable: true,
        content: const Text(
          "The hub turns Twilio's calls away from then on. Texts still come, a few seconds later, and a text "
          'carries no picture and no file. The links to files already sent in texts stop working. Turning it on '
          'again makes a new address, which has to go into Twilio\'s console again.',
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
}
