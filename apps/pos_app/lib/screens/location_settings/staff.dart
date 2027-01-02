part of '../location_settings_screen.dart';

/// The card only a manager or an owner opens: the staff and their PINs, who may do what, the hub's keys
/// and connections (each on a page of its own, with the one line its row says), and the switches under
/// them, which wait for the screen's Save: auto-confirm of a PIN, and the links and maps in texts.
mixin _LocationStaff on _LocationSettingsCore, _LocationAsking, _LocationSearch {
  Powers? _powers; // who may do what as the hub has it; null until it answers (an older hub has no table)
  HubKeys? _hubKeys; // the hub's keys as a manager may see them; null until it answers, and from an older hub
  StaffList? _staffList; // the staff as a manager may change them; null until the hub answers, and from an older hub
  EnrolledScreens? _screens; // the screens with keys of their own; null until the hub answers, and from an older hub

  /// The table of who may do what, on its own screen; back here the row says what it hands out now.
  Future<void> _whoMayDoWhat() async {
    final lit = _lit;
    final saved = await Navigator.of(context).push(
      PosPageRoute<Powers>(
        builder: (_) => lit(PowersScreen(api: widget.api, token: widget.token, powers: _powers!)),
      ),
    );
    if (saved == null || !mounted) return;
    setState(() => _powers = saved);
    ScaffoldMessenger.of(context).say(const SnackBar(content: Text('Who may do what saved')));
  }

  /// The hub's keys on their own page; the row here follows every change made there.
  Future<void> _keysAndConnections() async {
    final lit = _lit;
    await Navigator.of(context).push(
      PosPageRoute<void>(
        builder: (_) => lit(
          HubKeysScreen(
            api: widget.api,
            token: widget.token,
            keys: _hubKeys!,
            onChanged: (keys) {
              if (mounted) setState(() => _hubKeys = keys);
            },
          ),
        ),
      ),
    );
    // a key changes what the hub can do: the cards that say so (online orders, live traffic) read again
    if (!mounted) return;
    unawaited(_askAll(const [_Ask.online, _Ask.live, _Ask.addresses]));
  }

  /// The screens on their own page; the row here follows every change made there.
  Future<void> _screensList() async {
    final lit = _lit;
    await Navigator.of(context).push(
      PosPageRoute<void>(
        builder: (_) => lit(
          ScreensScreen(
            api: widget.api,
            token: widget.token,
            screens: _screens!,
            onChanged: (screens) {
              if (mounted) setState(() => _screens = screens);
            },
          ),
        ),
      ),
    );
  }

  /// The staff and their PINs on their own page; the row here follows every change made there, and so does
  /// the list of faces and tags below.
  Future<void> _staffAndPins() async {
    final lit = _lit;
    await Navigator.of(context).push(
      PosPageRoute<void>(
        builder: (_) => lit(
          StaffScreen(
            api: widget.api,
            token: widget.token,
            staff: _staffList!,
            onChanged: (staff) {
              if (mounted) setState(() => _staffList = staff);
            },
          ),
        ),
      ),
    );
    if (mounted) unawaited(_ask(_Ask.faces));
  }

  /// Auto-confirm, under the staff and their PINs: whether the sign-in pad and every box that asks for a PIN
  /// send it the moment its fourth digit is typed, as an iPhone takes a passcode (on, as the pad always
  /// did), or wait for OK. It waits for Save, and every screen follows once it is saved. A hub older than
  /// the setting keeps none, and its row says so: the screens there send a PIN on its last digit.
  Widget _pinAutoSwitch() {
    const key = 'pin-auto', icon = Icons.pin_outlined, title = 'Auto-confirm PINs';
    final auto = _pinAutoDraft ?? _pinAuto;
    if (auto == null) return _without(_Ask.pinAuto, key: key, icon: icon, title: title);
    return SwitchListTile(
      key: const ValueKey(key),
      value: auto,
      onChanged: _saving ? null : (on) => setState(() => _pinAutoDraft = on),
      secondary: const Icon(icon),
      title: const Text(title),
      subtitle: Text(
        auto
            ? 'A PIN is taken the moment its fourth digit is typed, with nothing more to tap'
            : 'A PIN waits for OK after its fourth digit',
      ),
    );
  }

  /// Link previews, under the hub's keys (docs/text-inbox.md, "Links in a text"): whether the hub looks at a
  /// link a customer texts and the Texts screen shows what it leads to. To look, the hub fetches the page
  /// the link names, so the site it is on sees the hub's address: a manager who would not have that turns
  /// it off, and a link is then its words only. It waits for Save.
  Widget _textLinksSwitch() {
    final previews = _previewsDraft ?? _previews ?? const TextPreviews();
    return SwitchListTile(
      key: const ValueKey('text-links'),
      value: previews.links,
      onChanged: _saving ? null : (on) => setState(() => _previewsDraft = TextPreviews(links: on, maps: previews.maps)),
      secondary: const Icon(Icons.link),
      title: const Text('Preview links in texts'),
      subtitle: Text(
        previews.links
            ? 'A link a customer texts shows what it leads to: a video, a place, a page. The hub looks it up'
            : 'A link in a text shows as its words only, and the hub looks nothing up',
      ),
    );
  }

  /// Small maps, under the link previews: whether a place a customer shares (a pin from their phone, a maps
  /// link) is drawn as a small map. The map's pieces come from OpenStreetMap, which is told where the place
  /// is and nothing else. Off, a place shows by its name and address. It waits for Save.
  Widget _textMapsSwitch() {
    final previews = _previewsDraft ?? _previews ?? const TextPreviews();
    return SwitchListTile(
      key: const ValueKey('text-maps'),
      value: previews.maps,
      onChanged: _saving
          ? null
          : (on) => setState(() => _previewsDraft = TextPreviews(links: previews.links, maps: on)),
      secondary: const Icon(Icons.map_outlined),
      title: const Text('Maps in texts'),
      subtitle: Text(
        previews.maps
            ? 'A place a customer shares shows on a small map, drawn from OpenStreetMap'
            : 'A place a customer shares shows by its name and address, with no map',
      ),
    );
  }
}
