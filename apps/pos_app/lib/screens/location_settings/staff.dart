part of '../location_settings_screen.dart';

/// The card only a manager or an owner opens: the staff and their PINs, who may do what, the hub's keys
/// and connections (each on a page of its own, with the one line its row says), and the switches under
/// them, which wait for the screen's Save: auto-confirm of a PIN, and the links and maps in texts.
mixin _LocationStaff on _LocationSettingsCore, _LocationSearch, _LocationFaces, _LocationToGo, _LocationReports {
  Powers? _powers; // who may do what as the hub has it; null until it answers (an older hub has no table)
  HubKeys? _hubKeys; // the hub's keys as a manager may see them; null until it answers, and from an older hub
  bool _hubKeysOlder = false; // the hub answered that it knows no keys typed in the app
  StaffList? _staffList; // the staff as a manager may change them; null until the hub answers, and from an older hub
  bool _staffOlder = false; // the hub answered that it keeps no staff a manager can change in the app
  EnrolledScreens? _screens; // the screens with keys of their own; null until the hub answers, and from an older hub
  bool _screensOlder = false; // the hub answered that it knows no screen keys

  /// One line on who may do what: what the table hands out beyond how it started.
  String get _powersLine =>
      _powers?.summary ?? 'The hub has not answered about who may do what (an older hub: update it)';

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
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Who may do what saved')));
  }

  /// One line on the hub's keys: which are set and which are not.
  String get _hubKeysLine =>
      _hubKeys?.summary ??
      (_hubKeysOlder
          ? 'This hub is older than keys typed in the app: update it (sudo hubctl update)'
          : 'The hub has not answered about its keys');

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
    unawaited(_readOnline());
    unawaited(_readLive());
    unawaited(_readAddressList());
  }

  /// One line on the screens: how many are enrolled, how many call without a key, and the rule.
  String get _screensLine =>
      _screens?.summary ??
      (_screensOlder
          ? 'This hub is older than screen keys: update it (sudo hubctl update)'
          : 'The hub has not answered about its screens');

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

  /// One line on the staff: how many, and whether anybody still signs in with a PIN from the guide.
  String get _staffListLine =>
      _staffList?.summary ??
      (_staffOlder
          ? 'This hub is older than the staff kept in the app: update it (sudo hubctl update)'
          : 'The hub has not answered about its staff');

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
    if (mounted) unawaited(_loadFaces());
  }

  /// Auto-confirm, under the staff and their PINs: whether the sign-in pad and every box that asks for a PIN
  /// send it the moment its fourth digit is typed, as an iPhone takes a passcode (on, as the pad always
  /// did), or wait for OK. It waits for Save, and every screen follows once it is saved. A hub older than
  /// the setting keeps none: the screens there send a PIN on its last digit.
  Widget _pinAutoSwitch() {
    final auto = _pinAutoDraft ?? _pinAuto;
    return SwitchListTile(
      key: const ValueKey('pin-auto'),
      value: auto ?? true,
      onChanged: auto == null || _saving ? null : (on) => setState(() => _pinAutoDraft = on),
      secondary: const Icon(Icons.pin_outlined),
      title: const Text('Auto-confirm PINs'),
      subtitle: Text(
        auto == null
            ? 'The hub has not answered about auto-confirm (an older hub: update it)'
            : auto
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
