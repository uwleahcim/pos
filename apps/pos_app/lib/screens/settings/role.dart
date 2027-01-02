part of '../settings_screen.dart';

/// What this screen is while nobody is signed in: a terminal, the pickup board, the guest's side of another
/// screen, or a kitchen screen. The stations and the screens the hub names to pick from, and the one choice
/// among the four.
mixin _SettingsRole on _SettingsCore {
  /// A device that is being set up has no hub to ask yet.
  static const _later = 'Come back here once this device has its hub.';

  StationList? _stations; // the location's stations, to pick a kitchen screen's from; null until the hub says
  Unread? _noStations; // the hub did not say, and why
  List<String>? _screens; // the screens the hub hears from, to pick that one from; null until the hub says
  Unread? _noScreens; // the hub did not say, and why

  Future<void> _askStations() async {
    final api = widget.api;
    if (api == null) return;
    try {
      final stations = await api.printStations();
      if (mounted) setState(() => _stations = stations);
    } on ApiException catch (err) {
      if (mounted) setState(() => _noStations = unread(err, 'The stations'));
    }
  }

  Future<void> _askScreens() async {
    final api = widget.api;
    if (api == null) return;
    try {
      final screens = await api.devicesSeen();
      if (mounted) setState(() => _screens = screens);
    } on ApiException catch (err) {
      if (mounted) setState(() => _noScreens = unread(err, 'The screens'));
    }
  }

  /// The screens a guest display can be linked to: the ones the hub hears from, without this one, and the
  /// one this device is already linked to (it may be switched off right now).
  List<String> get _linkable {
    final own = widget.settings.device.toLowerCase();
    final found = [
      for (final screen in _screens ?? const <String>[])
        if (screen.toLowerCase() != own) screen,
    ];
    final kept = widget.settings.guestDisplayOf;
    return [...found, if (kept.isNotEmpty && !found.any((screen) => screen.toLowerCase() == kept.toLowerCase())) kept];
  }

  /// The stations a kitchen screen can stand at: the location's, and any this device was already set to.
  List<({String code, String name})> get _offered => [
    for (final station in _stations?.stations ?? const <StationInfo>[]) (code: station.code, name: station.name),
    for (final code in _kitchen)
      if (_stations?.byCode(code) == null) (code: code, name: code),
  ];

  /// "Wok", "Wok and Fryer", "Wok, Fryer and Sushi bar": the stations picked, by name.
  String get _kitchenNames {
    final names = [
      for (final station in _offered)
        if (_kitchen.contains(station.code)) station.name,
    ];
    if (names.length < 2) return names.join();
    return '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';
  }

  /// Active standby mode when nobody is signed in on this terminal.
  String get _standbyMode {
    if (_pickupBoard) return 'pickup';
    if (_guestOf.isNotEmpty) return 'guest';
    if (_kitchen.isNotEmpty || _pass) return 'kitchen';
    return 'pos';
  }

  void _selectStandbyMode(String mode) {
    setState(() {
      switch (mode) {
        case 'pos':
          _pickupBoard = false;
          _guestOf = '';
          _kitchen.clear();
          _pass = false;
        case 'pickup':
          _pickupBoard = true;
          _guestOf = '';
          _kitchen.clear();
          _pass = false;
        case 'guest':
          _pickupBoard = false;
          _kitchen.clear();
          _pass = false;
          if (_guestOf.isEmpty && _linkable.isNotEmpty) _guestOf = _linkable.first;
        case 'kitchen':
          _pickupBoard = false;
          _guestOf = '';
          if (_kitchen.isEmpty && !_pass) {
            if (_offered.isNotEmpty) {
              _kitchen.add(_offered.first.code);
            } else {
              _pass = true;
            }
          }
      }
    });
  }

  /// What this screen shows first when somebody signs in, as buttons; kept with Save.
  Widget _opensOnRow(ThemeData theme, ColorScheme scheme) {
    return Padding(
      key: const ValueKey('terminal:opens-on'),
      padding: const EdgeInsets.fromLTRB(ExpressiveCardGroup.side, 16, ExpressiveCardGroup.side, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SettingName(icon: Icons.start_rounded, name: 'This screen opens on'),
          const SizedBox(height: 6),
          Text(
            _opensOn == Settings.listOfChecks
                ? 'Whoever signs in here starts on the list of checks, where the to-go orders are by '
                      'stage. The floor map is one tap away.'
                : 'Whoever signs in here starts on the floor map. The list of checks, with the to-go '
                      'orders, is one tap away.',
            key: const ValueKey('opens-on-line'),
            style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final MapEntry(key: value, value: label) in Settings.opensOnChoices.entries)
                ChoiceChip(
                  key: ValueKey('opens-on:$value'),
                  label: Text(label),
                  selected: _opensOn == value,
                  onSelected: (_) => setState(() => _opensOn = value),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// Unified M3 Expressive standby mode selector: makes mutually exclusive signed-out roles obvious.
  Widget _standbyRow(ThemeData theme, ColorScheme scheme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(ExpressiveCardGroup.side, 16, ExpressiveCardGroup.side, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SettingName(icon: Icons.person_off_outlined, name: 'While nobody is signed in'),
          const SizedBox(height: 6),
          Text(
            'A terminal plays one standby role at a time: sign-in pad, pickup shelf board, guest display, '
            'or kitchen station.',
            style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          ExpressiveButtonGroup<String>(
            key: const ValueKey('standby-role-selector'),
            expand: true,
            compactPadding: true,
            segments: const [
              ExpressiveSegment(value: 'pos', icon: Icons.dialpad, label: 'POS pad'),
              ExpressiveSegment(value: 'pickup', icon: Icons.view_module_outlined, label: 'Pickup'),
              ExpressiveSegment(value: 'guest', icon: Icons.tv_outlined, label: 'Guest'),
              ExpressiveSegment(value: 'kitchen', icon: Icons.soup_kitchen_outlined, label: 'Kitchen'),
            ],
            selected: _standbyMode,
            onSelected: _selectStandbyMode,
          ),
        ],
      ),
    );
  }

  /// The pickup board: what this screen shows while nobody is signed in; kept with Save.
  Widget _pickupBoardRow(ThemeData theme, ColorScheme scheme) {
    return KeyedSubtree(
      key: const ValueKey('terminal:pickup-board'),
      child: SwitchListTile(
        key: const ValueKey('pickup-board-switch'),
        contentPadding: const EdgeInsets.fromLTRB(ExpressiveCardGroup.side, 8, ExpressiveCardGroup.side, 10),
        secondary: const Icon(Icons.view_module_outlined),
        title: const Text('Pickup board'),
        subtitle: Text(
          _pickupBoard
              ? 'While nobody is signed in, this screen lists the to-go orders being made and the ones '
                    'ready, by number and first name. Staff, in its corner, brings up the sign-in pad.'
              : 'For a screen facing the pickup shelf: while nobody is signed in it lists the to-go '
                    'orders being made and the ones ready, by number and first name.',
          key: const ValueKey('pickup-board-line'),
        ),
        value: _pickupBoard,
        // (one thing only: a board for the customers shows no kitchen tickets, and no guest's order)
        onChanged: (on) => setState(() {
          _pickupBoard = on;
          if (on) {
            _kitchen.clear();
            _pass = false;
            _guestOf = '';
          }
        }),
      ),
    );
  }

  /// A guest display: what this screen shows while nobody is signed in, turned to the customer;
  /// the screen it is linked to is picked from the ones the hub hears from; kept with Save.
  Widget _guestDisplayRow(ThemeData theme, ColorScheme scheme) {
    return Padding(
      key: const ValueKey('terminal:guest-display'),
      padding: const EdgeInsets.fromLTRB(ExpressiveCardGroup.side, 16, ExpressiveCardGroup.side, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SettingName(icon: Icons.tv_outlined, name: 'Guest display'),
          const SizedBox(height: 6),
          AsksAgain(
            onAgain: _screens == null && _noScreens != null ? _askScreens : null,
            lost: _noScreens?.lost ?? false,
            child: Text(
              _guestOf.isNotEmpty
                  ? 'While nobody is signed in, this screen faces the guest: it shows the order open on '
                        '$_guestOf as it is rung up, dish by dish, with the total. Staff, in its corner, '
                        'brings up the sign-in pad.'
                  : _linkable.isNotEmpty
                  ? 'For a screen turned to the guest at a register: while nobody is signed in it shows '
                        'the order being rung up on the screen it is linked to, dish by dish, with the '
                        'total. Pick that screen.'
                  : _screens != null
                  ? 'For a screen turned to the guest at a register. No other screen is up right now: '
                        'start the app on the register\'s screen, then come back here.'
                  : 'For a screen turned to the guest at a register. '
                        '${_noScreens?.words ?? (widget.api == null ? _later : _until('The screens', asked: 'Asking the hub for the screens…'))}',
              key: const ValueKey('guest-display-line'),
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          if (_linkable.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final screen in _linkable)
                  ChoiceChip(
                    key: ValueKey('guest-display-of:$screen'),
                    label: OnAChip(screen),
                    selected: _guestOf.toLowerCase() == screen.toLowerCase(),
                    // (tapped again, it is a guest display no longer; and it is one thing only:
                    // no pickup board, no kitchen screen)
                    onSelected: (on) => setState(() {
                      _guestOf = on ? screen : '';
                      if (on) {
                        _pickupBoard = false;
                        _kitchen.clear();
                        _pass = false;
                      }
                    }),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// A kitchen screen: what this screen shows while nobody is signed in, at a station; kept with Save.
  Widget _kitchenScreenRow(ThemeData theme, ColorScheme scheme) {
    return Padding(
      key: const ValueKey('terminal:kitchen-screen'),
      padding: const EdgeInsets.fromLTRB(ExpressiveCardGroup.side, 16, ExpressiveCardGroup.side, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SettingName(icon: Icons.soup_kitchen_outlined, name: 'Kitchen screen'),
          const SizedBox(height: 6),
          AsksAgain(
            onAgain: _stations == null && _noStations != null ? _askStations : null,
            lost: _noStations?.lost ?? false,
            child: Text(
              _pass
                  ? 'While nobody is signed in, this screen is the pass: it lists every dish of each '
                        'ticket with what each station has made, and a tap says a dish went out. It '
                        'watches ${_kitchen.isEmpty ? 'every station' : _kitchenNames}. Staff, in its '
                        'corner, brings up the sign-in pad.'
                  : _kitchen.isNotEmpty
                  ? 'While nobody is signed in, this screen lists what $_kitchenNames '
                        '${_kitchen.length == 1 ? 'has' : 'have'} to make, and a tap marks a dish made. '
                        'Staff, in its corner, brings up the sign-in pad.'
                  : _offered.isNotEmpty
                  ? 'For a screen at a station in the kitchen: while nobody is signed in it lists what '
                        'the station has to make, and a tap marks a dish made. Pick the station it '
                        'stands at.'
                  : _stations != null
                  ? 'For a screen at a station in the kitchen. The menu names no station yet.'
                  : 'For a screen at a station in the kitchen. '
                        '${_noStations?.words ?? (widget.api == null ? _later : _until('The stations', asked: 'Asking the hub for the stations…'))}',
              key: const ValueKey('kitchen-screen-line'),
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          if (_offered.isNotEmpty) ...[
            const SizedBox(height: 12),
            // (the same buttons a kitchen screen offers under its own name)
            KitchenStationChips(
              offered: _offered,
              picked: _kitchen,
              most: _pass ? Settings.kitchenPassMax : Settings.kitchenStationsMax,
              onChanged: (code, on) => setState(() {
                if (on) {
                  _kitchen.add(code);
                  _pickupBoard = false;
                  _guestOf = '';
                } else {
                  _kitchen.remove(code);
                }
              }),
            ),
          ],
          // The pass: the screen of whoever calls the orders, in place of a station's.
          SwitchListTile(
            key: const ValueKey('kitchen-pass-switch'),
            contentPadding: EdgeInsets.zero,
            title: const Text('This screen is the pass'),
            subtitle: Text(
              _pass
                  ? (_kitchen.isEmpty
                        ? 'Pick stations to watch those alone.'
                        : 'It leaves out the stations not picked.')
                  : 'For whoever calls the orders: each ticket whole, with what every station has made.',
            ),
            value: _pass,
            onChanged: (on) => setState(() {
              _pass = on;
              if (on) {
                _pickupBoard = false;
                _guestOf = '';
              }
            }),
          ),
          // Larger tickets, for a screen that is read from across the kitchen: off, unless
          // this device is told so. (Over the sound, whose button to play it comes and goes
          // under its own switch: this one is never moved by it.)
          if (_kitchen.isNotEmpty || _pass)
            SwitchListTile(
              key: const ValueKey('kitchen-large-switch'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Larger text'),
              subtitle: const Text(
                'For a screen that is read from across the kitchen. The tickets are a third '
                'larger, so fewer fit side by side.',
              ),
              value: _large,
              onChanged: (on) => setState(() => _large = on),
            ),
          // The chime when a ticket comes in: on, unless this device is told to keep quiet.
          if (_kitchen.isNotEmpty || _pass)
            SwitchListTile(
              key: const ValueKey('kitchen-sound-switch'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Sound when a ticket comes in'),
              subtitle: const Text(
                'A chime for a new ticket, and for a dish voided or changed after it was sent. '
                'The device\'s own volume sets how loud.',
              ),
              value: _sound,
              onChanged: (on) => setState(() => _sound = on),
            ),
          if ((_kitchen.isNotEmpty || _pass) && _sound && widget.bell != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const ValueKey('kitchen-sound-try'),
                icon: const Icon(Icons.volume_up_outlined),
                label: const Text('Play it'),
                onPressed: () => unawaited(widget.bell!.play()),
              ),
            ),
        ],
      ),
    );
  }
}
