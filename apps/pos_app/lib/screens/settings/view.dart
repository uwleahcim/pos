part of '../settings_screen.dart';

/// What the Settings screen draws: its sections from top to bottom, each row with its key (the search finds a
/// row by it), in the two-pane layout of categories on a wide screen, under the bar with the title or the
/// search box, over the Save bar.
mixin _SettingsView
    on
        _SettingsCore,
        _SettingsSearch,
        _SettingsWaiting,
        _SettingsRole,
        _SettingsSecurity,
        _SettingsFaces,
        _SettingsCalls,
        _SettingsPrinting {
  Widget _billPrinterSection(ThemeData theme, ColorScheme scheme) {
    final bill = _billSettings;
    if (bill == null || bill.printers.isEmpty) return const SizedBox.shrink();
    final own = bill.nameOf(_billPrinter) == null ? '' : _billPrinter;
    final usual = bill.nameOf(bill.printsAt);
    return Padding(
      key: const ValueKey('terminal:bill-printer'),
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.receipt_long_outlined, size: 20, color: scheme.primary),
              const SizedBox(width: 12),
              Expanded(child: Text('Bills printed from this terminal', style: theme.textTheme.titleSmall)),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            own.isEmpty
                ? "Follows the location's bill printer${usual == null ? '' : ' ($usual)'}."
                : "This terminal sends its guest bills to ${bill.nameOf(own) ?? own}.",
            style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                key: const ValueKey('settings-bill-at:'),
                label: Text(usual == null ? "Location's printer" : "Location's: $usual"),
                selected: own.isEmpty,
                onSelected: (_) => setState(() => _billPrinter = ''),
              ),
              for (final p in bill.printers)
                ChoiceChip(
                  key: ValueKey('settings-bill-at:${p.id}'),
                  label: Text(p.name),
                  selected: own == p.id,
                  onSelected: (_) => setState(() => _billPrinter = p.id),
                ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    _waits = _differs;
    final categories = <SettingsCategory>[
      SettingsCategory(
        id: 'network',
        label: 'Terminal & network',
        icon: Icons.devices_outlined,
        anchor: _networkAnchor,
      ),
      SettingsCategory(id: 'printing', label: 'Printing & bills', icon: Icons.print_outlined, anchor: _printingAnchor),
      SettingsCategory(id: 'role', label: 'Screen role', icon: Icons.tv_outlined, anchor: _roleAnchor),
      SettingsCategory(
        id: 'security',
        label: 'Security & sign-in',
        icon: Icons.lock_clock_outlined,
        anchor: _securityAnchor,
      ),
      SettingsCategory(id: 'phone', label: 'Phone & calls', icon: Icons.phone_in_talk_outlined, anchor: _phoneAnchor),
      if (!widget.firstRun)
        SettingsCategory(id: 'perf', label: 'Performance', icon: Icons.speed_outlined, anchor: _perfAnchor),
    ];

    final finding = _searching && _find.text.trim().isNotEmpty;
    final found = finding ? findSettings(_find.text, _searchable) : const <SettingEntry>[];
    final hasBillPrinters = _billSettings?.printers.isNotEmpty ?? false;

    final listContent = SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsCategorySection(
            id: 'network',
            selectedId: _selectedCategory,
            children: [
              SettingsSectionHeader(
                key: _networkAnchor,
                title: 'Terminal & network',
                icon: Icons.devices_outlined,
                first: true,
              ),
              ExpressiveCardGroup(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // (the line under the box is one line whatever it says: its usual words, or why the
                        // name got a number)
                        ValueListenableBuilder(
                          valueListenable: _defaults.note,
                          builder: (context, note, _) => TextField(
                            key: const ValueKey('terminal:device'),
                            controller: _device,
                            focusNode: _deviceFocus,
                            decoration: InputDecoration(
                              labelText: 'Device name',
                              helperText: note ?? 'Letters and digits, unique per terminal, e.g. bar1 or ipad3',
                              prefixIcon: const Icon(Icons.devices_outlined),
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),
                        if (_hubs case final hubs?) ...[
                          HubsFoundRow(key: const ValueKey('terminal:hubs-found'), search: hubs, addresses: _endpoints),
                          const SizedBox(height: 14),
                        ],
                        TextField(
                          key: const ValueKey('terminal:endpoints'),
                          controller: _endpoints,
                          focusNode: _endpointsFocus,
                          minLines: 3,
                          // (a box that hubs are written into by themselves is three lines tall whatever is
                          // in it, and moves inside itself: a hub found a moment later pushes nothing down)
                          maxLines: _hubs != null && _defaults.fillsAddresses ? 3 : 6,
                          decoration: InputDecoration(
                            labelText: 'Backend addresses, one per line, in failover order',
                            helperText:
                                'Hub first, then the standby hub, then the cloud. e.g. http://172.19.1.179:8000',
                            errorText: _unused.isEmpty
                                ? null
                                : "Not used: $_unused. Plain http is for the restaurant's own network; "
                                      'an address outside it starts with https://',
                            errorMaxLines: 4,
                            alignLabelWithHint: true,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
          SettingsCategorySection(
            id: 'printing',
            selectedId: _selectedCategory,
            children: [
              SettingsSectionHeader(
                key: _printingAnchor,
                title: 'Printing & bills',
                icon: Icons.print_outlined,
                first: _selectedCategory != null,
              ),
              ExpressiveCardGroup(
                key: const ValueKey('terminal:print-relay'),
                children: [
                  Column(
                    children: [
                      SwitchListTile(
                        value: _relay,
                        onChanged: (v) => setState(() => _relay = v),
                        secondary: const Icon(Icons.print_outlined),
                        title: const Text('Print relay'),
                        subtitle: Text(
                          widget.relay == null
                              ? 'This terminal prints queued tickets when the hub cannot reach the printers'
                              : 'Printed ${widget.relay!.printed}, failed ${widget.relay!.failed}'
                                    '${widget.relay!.lastError == null ? '' : ' · ${widget.relay!.lastError}'}',
                        ),
                      ),
                      if (widget.api != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(18, 2, 18, 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              OutlinedButton.icon(
                                onPressed: _testPrint,
                                icon: const Icon(Icons.print_outlined),
                                label: const Text('Test print on every printer'),
                              ),
                              if (_printMessage != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 10),
                                  child: Text(
                                    _printMessage!,
                                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                  if (hasBillPrinters) _billPrinterSection(theme, scheme),
                ],
              ),
            ],
          ),
          SettingsCategorySection(
            id: 'role',
            selectedId: _selectedCategory,
            children: [
              SettingsSectionHeader(
                key: _roleAnchor,
                title: 'Screen role & opening',
                icon: Icons.tv_outlined,
                first: _selectedCategory != null,
              ),
              ExpressiveCardGroup(
                children: [
                  // What this screen shows first when somebody signs in, as buttons; kept with Save.
                  Padding(
                    key: const ValueKey('terminal:opens-on'),
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.start_rounded, color: scheme.primary),
                            const SizedBox(width: 12),
                            Expanded(child: Text('This screen opens on', style: theme.textTheme.titleMedium)),
                          ],
                        ),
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
                  ),
                  // Unified M3 Expressive standby mode selector: makes mutually exclusive signed-out roles obvious.
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('While nobody is signed in', style: theme.textTheme.titleSmall),
                        const SizedBox(height: 4),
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
                  ),
                  // The pickup board: what this screen shows while nobody is signed in; kept with Save.
                  KeyedSubtree(
                    key: const ValueKey('terminal:pickup-board'),
                    child: SwitchListTile(
                      key: const ValueKey('pickup-board-switch'),
                      contentPadding: const EdgeInsets.fromLTRB(20, 8, 12, 10),
                      secondary: Icon(Icons.view_module_outlined, color: scheme.primary),
                      title: Text('Pickup board', style: theme.textTheme.titleMedium),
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
                  ),
                  // A guest display: what this screen shows while nobody is signed in, turned to the customer;
                  // the screen it is linked to is picked from the ones the hub hears from; kept with Save.
                  Padding(
                    key: const ValueKey('terminal:guest-display'),
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.tv_outlined, color: scheme.primary),
                            const SizedBox(width: 12),
                            Expanded(child: Text('Guest display', style: theme.textTheme.titleMedium)),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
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
                              : _noScreens || widget.api == null
                              ? 'For a screen turned to the guest at a register. The screens could not be read from '
                                    'the hub: come back here once it answers.'
                              : 'For a screen turned to the guest at a register. Asking the hub for the screens…',
                          key: const ValueKey('guest-display-line'),
                          style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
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
                                  label: Text(screen),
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
                  ),
                  // A kitchen screen: what this screen shows while nobody is signed in, at a station; kept with Save.
                  Padding(
                    key: const ValueKey('terminal:kitchen-screen'),
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.soup_kitchen_outlined, color: scheme.primary),
                            const SizedBox(width: 12),
                            Expanded(child: Text('Kitchen screen', style: theme.textTheme.titleMedium)),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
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
                              : _noStations || widget.api == null
                              ? 'For a screen at a station in the kitchen. The stations could not be read from '
                                    'the hub: come back here once it answers.'
                              : 'For a screen at a station in the kitchen. Asking the hub for the stations…',
                          key: const ValueKey('kitchen-screen-line'),
                          style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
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
                  ),
                ],
              ),
            ],
          ),
          SettingsCategorySection(
            id: 'security',
            selectedId: _selectedCategory,
            children: [
              SettingsSectionHeader(
                key: _securityAnchor,
                title: 'Security & sign-in',
                icon: Icons.lock_clock_outlined,
                first: _selectedCategory != null,
              ),
              ExpressiveCardGroup(
                children: [
                  // The idle lock: the minutes this screen may go untouched, as buttons; kept with Save.
                  Padding(
                    key: const ValueKey('terminal:idle-lock'),
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.lock_clock_outlined, color: scheme.primary),
                            const SizedBox(width: 12),
                            Expanded(child: Text('Lock this screen when idle', style: theme.textTheme.titleMedium)),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _lockMinutes == 0
                              ? 'This screen never locks itself. Pick the minutes it may go untouched before it '
                                    'asks who is there.'
                              : 'After ${_lockMinutes == 1 ? '1 minute' : '$_lockMinutes minutes'} without a touch '
                                    'this screen asks who is there (PIN, face or tag). Nothing is closed: an open '
                                    'order is still there after signing in.',
                          key: const ValueKey('lock-line'),
                          style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final minutes in {0, ...Settings.lockChoices, _lockMinutes}.toList()..sort())
                              ChoiceChip(
                                key: ValueKey('lock:$minutes'),
                                label: Text(minutes == 0 ? 'Never' : '$minutes min'),
                                selected: _lockMinutes == minutes,
                                onSelected: (_) => setState(() => _lockMinutes = minutes),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  // A screen several people share: after a send, leaving the check signs out.
                  KeyedSubtree(
                    key: const ValueKey('terminal:sign-out-after-send'),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: SwitchListTile(
                        key: const ValueKey('sign-out-after-send'),
                        value: _signOutAfterSend,
                        onChanged: (v) => setState(() => _signOutAfterSend = v),
                        secondary: const Icon(Icons.logout),
                        title: const Text('Back to sign-in after sending'),
                        subtitle: Text(
                          _signOutAfterSend
                              ? 'Once dishes are sent from a check, leaving that check signs out, so the next person '
                                    'signs in. For a screen several people share.'
                              : 'Leaving a check goes back to the tables, still signed in. Turn on for a screen '
                                    'several people share.',
                        ),
                      ),
                    ),
                  ),
                  // This screen's own key (docs/screens.md): enrolled with a manager PIN, typed here.
                  if (widget.api != null)
                    ListTile(
                      key: const ValueKey('terminal:this-screen'),
                      leading: Icon(
                        widget.settings.enrolled ? Icons.verified_user_outlined : Icons.shield_outlined,
                        color: widget.settings.enrolled ? scheme.primary : null,
                      ),
                      title: Text(widget.settings.enrolled ? 'This screen is enrolled' : 'This screen is not enrolled'),
                      subtitle: Text(_screenLine(), key: const ValueKey('screen-line')),
                      isThreeLine: true,
                      trailing: FilledButton.tonal(
                        key: const ValueKey('enroll'),
                        onPressed: _enrolling || widget.settings.device.isEmpty || (_standing?.older ?? false)
                            ? null
                            : _enroll,
                        child: Text(widget.settings.enrolled ? 'Enroll again' : 'Enroll'),
                      ),
                    ),
                  // How this screen reaches the hub: over https under the location's authority (docs/tls.md).
                  if (widget.api != null)
                    ValueListenableBuilder<String?>(
                      valueListenable: widget.api!.notTrusted,
                      builder: (context, notTrusted, _) {
                        final held = widget.settings.hubAuthority != null;
                        return ListTile(
                          key: const ValueKey('terminal:encrypted'),
                          leading: Icon(
                            held && notTrusted == null ? Icons.lock_outline : Icons.lock_open_outlined,
                            color: held && notTrusted == null
                                ? scheme.primary
                                : notTrusted != null
                                ? scheme.error
                                : null,
                          ),
                          title: Text(held && notTrusted == null ? 'Encrypted' : 'Not encrypted'),
                          subtitle: Text(_tlsLine(notTrusted), key: const ValueKey('tls-line')),
                          isThreeLine: true,
                          trailing: held
                              ? TextButton(
                                  key: const ValueKey('forget-authority'),
                                  onPressed: _forgetAuthority,
                                  child: const Text('Forget'),
                                )
                              : null,
                        );
                      },
                    ),
                  if (widget.api != null)
                    ListTile(
                      key: const ValueKey('terminal:face-status'),
                      leading: const Icon(Icons.face_outlined),
                      title: const Text('Face sign-in'),
                      subtitle: Text(_faceLine(), key: const ValueKey('face-line')),
                    ),
                ],
              ),
            ],
          ),
          SettingsCategorySection(
            id: 'phone',
            selectedId: _selectedCategory,
            children: [
              SettingsSectionHeader(
                key: _phoneAnchor,
                title: 'Phone & calls',
                icon: Icons.phone_in_talk_outlined,
                first: _selectedCategory != null,
              ),
              ExpressiveCardGroup(
                key: const ValueKey('terminal:phone'),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          value: _phoneOn,
                          onChanged: (v) => setState(() => _phoneOn = v),
                          title: const Text('Phone'),
                          subtitle: widget.phone == null
                              ? const Text('Take the restaurant\'s calls in this app: ring, answer, mute, hang up')
                              : ListenableBuilder(
                                  listenable: widget.phone!,
                                  builder: (context, _) => Text(phoneStatusLine(widget.phone!)),
                                ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _pbx,
                          decoration: const InputDecoration(
                            labelText: 'PBX address',
                            helperText:
                                'The FreePBX host, e.g. freepbx.chinasky.org (port 8089 unless written as host:port)',
                            prefixIcon: Icon(Icons.dns_outlined),
                          ),
                        ),
                        const SizedBox(height: 18),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _extension,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Extension',
                                  helperText: 'This terminal\'s own, e.g. 301',
                                ),
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: TextField(
                                controller: _secret,
                                obscureText: true,
                                decoration: const InputDecoration(
                                  labelText: 'Secret',
                                  helperText: 'From the extension',
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (widget.push != null)
                          ListenableBuilder(
                            listenable: widget.push!,
                            builder: (context, _) {
                              final line = widget.push!.line;
                              if (line == null) return const SizedBox.shrink();
                              return Padding(
                                padding: const EdgeInsets.only(top: 14),
                                child: Text(
                                  line,
                                  key: const ValueKey('push-line'),
                                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                                ),
                              );
                            },
                          ),
                        if (_missing != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  'For calls and desk-phone pick-ups with the screen off, this device must allow: '
                                  '$_missing.',
                                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                                ),
                                const SizedBox(height: 8),
                                OutlinedButton.icon(
                                  onPressed: _prepare,
                                  icon: const Icon(Icons.notifications_active_outlined),
                                  label: const Text('Allow'),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
          if (!widget.firstRun)
            SettingsCategorySection(
              id: 'perf',
              selectedId: _selectedCategory,
              children: [
                SettingsSectionHeader(
                  key: _perfAnchor,
                  title: 'Performance',
                  icon: Icons.speed_outlined,
                  first: _selectedCategory != null,
                ),
                KeyedSubtree(
                  key: const ValueKey('terminal:smoothness'),
                  child: SmoothnessCard(frames: widget.frames ?? FrameWatch.shared),
                ),
              ],
            ),
        ],
      ),
    );

    return SaveBarScaffold(
      appBar: AppBar(
        titleSpacing: _searching ? 0 : null,
        title: _searching
            ? SettingSearchBox(
                controller: _find,
                focusNode: _findFocus,
                hint: 'Search settings',
                onChanged: (_) => setState(() {}),
                onSubmitted: () {
                  if (found.isNotEmpty) unawaited(_pickSearchResult(found.first));
                },
                onClose: _closeSearch,
              )
            : Text(widget.firstRun ? 'Set up this terminal' : 'Settings'),
        actions: [
          if (!widget.firstRun)
            if (_searching)
              IconButton(
                key: const ValueKey('settings-search-close'),
                tooltip: 'Close search',
                icon: const Icon(Icons.close),
                onPressed: _closeSearch,
              )
            else
              IconButton(
                key: const ValueKey('settings-search'),
                tooltip: 'Search settings',
                icon: const Icon(Icons.search),
                onPressed: _openSearch,
              ),
          if (!widget.firstRun) const SizedBox(width: 4),
        ],
      ),
      // On first start nothing is kept yet and there is no screen to go back to: Save is there from the
      // beginning, and nothing asks about leaving.
      changed: _waits && !widget.firstRun,
      always: widget.firstRun,
      onSave: _saving ? null : _save,
      onBack: _searching ? _closeSearch : null,
      saveKey: const ValueKey('settings-save'),
      waiting: widget.firstRun ? 'Not saved yet' : 'Changes not saved',
      unsaved: 'Your changes to this terminal\'s settings are not saved.',
      child: SettingsTwoPane(
        categories: categories,
        hideRail: finding,
        selectedCategory: _selectedCategory,
        onSelectCategory: (id) => setState(() => _selectedCategory = id),
        child: Stack(
          // the list is as tall as the page, however few of its rows show: it scrolls wherever on the page
          // the mouse is
          fit: StackFit.expand,
          children: [
            Offstage(
              offstage: finding,
              child: ExcludeFocus(
                excluding: finding,
                child: Spotlight(key: _spotlight, spot: widget.spot, child: listContent),
              ),
            ),
            if (finding)
              NotificationListener<ScrollMetricsNotification>(
                onNotification: (_) => true,
                child: NotificationListener<ScrollNotification>(
                  onNotification: (_) => true,
                  child: SettingResults(
                    typed: _find.text,
                    found: found,
                    rows: _searchRows,
                    onPick: (entry) => unawaited(_pickSearchResult(entry)),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
