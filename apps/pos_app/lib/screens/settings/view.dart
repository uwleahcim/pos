part of '../settings_screen.dart';

/// What the Settings screen draws: its sections from top to bottom, each row with its key (the search finds a
/// row by it), in the two-pane layout of categories on a wide screen, under the bar with the title or the
/// search box, over the Save bar. A row is drawn by the part that keeps what it shows (`role.dart`,
/// `security.dart`, `faces.dart`, `calls.dart`, `printing.dart`, `light.dart`); here is which rows there are, and in which
/// order.
mixin _SettingsView
    on
        _SettingsCore,
        _SettingsSearch,
        _SettingsWaiting,
        _SettingsRole,
        _SettingsSecurity,
        _SettingsFaces,
        _SettingsCalls,
        _SettingsPrinting,
        _SettingsLight {
  /// The sections, as the rail of a wide screen lists them.
  List<SettingsCategory> get _categories => <SettingsCategory>[
    SettingsCategory(id: 'network', label: 'Terminal & network', icon: Icons.devices_outlined, anchor: _networkAnchor),
    SettingsCategory(id: 'printing', label: 'Printing & bills', icon: Icons.print_outlined, anchor: _printingAnchor),
    SettingsCategory(id: 'role', label: 'Screen role', icon: Icons.tv_outlined, anchor: _roleAnchor),
    SettingsCategory(
      id: 'security',
      label: 'Security & sign-in',
      icon: Icons.lock_clock_outlined,
      anchor: _securityAnchor,
    ),
    SettingsCategory(
      id: 'screen',
      label: 'Screen & brightness',
      icon: Icons.brightness_6_outlined,
      anchor: _screenAnchor,
    ),
    SettingsCategory(id: 'phone', label: 'Phone & calls', icon: Icons.phone_in_talk_outlined, anchor: _phoneAnchor),
    if (!widget.firstRun)
      SettingsCategory(id: 'perf', label: 'Performance', icon: Icons.speed_outlined, anchor: _perfAnchor),
  ];

  /// The device's name and the hub's addresses: what a terminal is set up with first.
  ///
  /// The help under each box is whole on a phone, where it takes two or three lines, and other words take
  /// its place by themselves: why the name got a number, what is wrong with an address. Each line is as
  /// tall as the tallest thing it can come to say ([LineUnderBox]), so nothing under it moves when they do.
  Widget _terminalRows() {
    const nameHelp = 'Letters and digits, unique per terminal, e.g. bar1 or ipad3';
    // (a name on the edge of a box is one line and no more: what does not fit a phone there is said here.
    // The example goes to the next line whole: U+2060 lets no line end after its two strokes.)
    const addressHelp =
        'One per line, in failover order. Hub first, then the standby hub, then the cloud. '
        'e.g. http://\u2060172.19.1.179:8000';
    final trouble = _addressTrouble;
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ValueListenableBuilder(
            valueListenable: _defaults.note,
            builder: (context, note, _) => TextField(
              key: const ValueKey('terminal:device'),
              controller: _device,
              focusNode: _deviceFocus,
              decoration: InputDecoration(
                labelText: 'Device name',
                // (its usual words, or why the name got a number: in the room of both)
                helper: LineUnderBox(note ?? nameHelp, also: [nameHelp, ?_defaults.noteToCome]),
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
              labelText: 'Backend addresses',
              helper: const LineUnderBox(addressHelp),
              // (what is wrong with a line takes the help's place while it is typed: in the help's room)
              error: trouble == null ? null : LineUnderBox(trouble, also: const [addressHelp], mistake: true),
              alignLabelWithHint: true,
            ),
          ),
        ],
      ),
    );
  }

  /// Every section, one under the other, each a heading over a card of its rows.
  Widget _sections(ThemeData theme, ColorScheme scheme) {
    final hasBillPrinters = _billSettings?.printers.isNotEmpty ?? false;
    return SingleChildScrollView(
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
              ExpressiveCardGroup(children: [_terminalRows()]),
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
                children: [_relayRows(theme, scheme), if (hasBillPrinters) _billPrinterSection(theme, scheme)],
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
                  _opensOnRow(theme, scheme),
                  _standbyRow(theme, scheme),
                  _pickupBoardRow(theme, scheme),
                  _guestDisplayRow(theme, scheme),
                  _kitchenScreenRow(theme, scheme),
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
                  _idleLockRow(theme, scheme),
                  _signOutRow(),
                  if (widget.api != null) _thisScreenRow(scheme),
                  if (widget.api != null) _encryptedRow(scheme),
                  if (widget.api != null) _faceRow(),
                ],
              ),
            ],
          ),
          SettingsCategorySection(
            id: 'screen',
            selectedId: _selectedCategory,
            children: [
              SettingsSectionHeader(
                key: _screenAnchor,
                title: 'Screen & brightness',
                icon: Icons.brightness_6_outlined,
                first: _selectedCategory != null,
              ),
              ExpressiveCardGroup(children: [_keepOnRow(), _roomLightRow()]),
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
              ExpressiveCardGroup(key: const ValueKey('terminal:phone'), children: [_phoneRows(theme, scheme)]),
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
                // last on the page: a line that comes into it pushes nothing down
                KeyedSubtree(
                  key: const ValueKey('terminal:mishaps'),
                  child: MishapsCard(mishaps: widget.mishaps ?? Mishaps.shared),
                ),
              ],
            ),
        ],
      ),
    );
  }

  /// The bar over the page: the title, or the box a setting is searched for in. [found] is what the search
  /// has found so far, of which Enter picks the first.
  PreferredSizeWidget _bar(List<SettingEntry> found) {
    return AppBar(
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
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    _waits = _differs;
    final finding = _searching && _find.text.trim().isNotEmpty;
    final found = finding ? findSettings(_find.text, _searchable) : const <SettingEntry>[];
    final listContent = _sections(theme, scheme);

    return SaveBarScaffold(
      appBar: _bar(found),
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
        categories: _categories,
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
