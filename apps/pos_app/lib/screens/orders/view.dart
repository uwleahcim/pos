part of '../orders_screen.dart';

/// What the home screen draws: the bar with its ways out, the row over the list, the floor map or the list
/// of checks, and the two buttons that start a check with no table.
mixin _OrdersView
    on
        _OrdersCore,
        _OrdersRoster,
        _OrdersReads,
        _OrdersOpening,
        _OrdersBooking,
        _OrdersChecks,
        _OrdersFinding,
        _OrdersSeating,
        _OrdersTables,
        _OrdersWaysOut,
        _OrdersCheckRow {
  /// Nothing of the screen is drawn, or takes a tap, before its bar has its buttons ([_OrdersOpening]).
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Theme.of(context).scaffoldBackgroundColor,
    child: Offstage(
      offstage: !_whole,
      child: RoomToType(builder: (typed) => _home(context, typed)),
    ),
  );

  Widget _home(BuildContext context, Typed typed) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final posColors = PosColors.of(context);
    final small = compact(context);
    // by the hub's clock: it prints an order sent ahead, and ends the rush, by its own
    final now = DateTime.fromMillisecondsSinceEpoch(widget.api.nowMs());
    // Every check, and above them the to-go orders by stage: a chip narrows the list to its orders, the
    // one due first at the top. The row shows once there is a to-go order to sort.
    // While a check is being looked for, the row is the search box and the list is what the words find.
    final checks = _listed;
    final finding = _finding;
    final tabsOnly = !finding && _tabsOnly;
    final chip = finding || tabsOnly ? null : _chip;
    final counts = chipCounts(checks.map((row) => row.$1), now);
    // The bar's open tabs: Tabs stands first in the row while there is one, and lists them by name.
    final tabs = [
      for (final row in checks)
        if (row.$1.isTab && row.$1.isOpen) row,
    ];
    final listed = finding
        ? [
            for (final row in checks)
              if (checkMatches(row.$1, _find.text)) row,
          ]
        : tabsOnly
        ? tabsByName(tabs, (row) => row.$1)
        : chip == null
        ? checks
        : dueFirst(checks.where((row) => inChip(chip, row.$1, now)), (row) => row.$1);
    // The whole list ends with how many checks are older than it goes back (docs/left-open.md). A search has
    // those on it, and a list of some checks only (a chip's, the tabs) is about those.
    final older = finding || tabsOnly || chip != null || _leftOpen == 0
        ? null
        : LeftOpenLine(count: _leftOpen, onTap: _olderChecks);
    final sorts = chip != null || checks.any((row) => row.$1.isTakeout && row.$1.isOpen);
    final showsTabs = tabsOnly || tabs.isNotEmpty;
    // What the menu offers follows what the person signed in may do (docs/roles.md).
    final powers = widget.api.powers.value;
    final role = widget.session.staff?.role;
    final manages = alwaysRoles.contains(role); // a manager finds a check of any day
    final rush = _quotes?.rush;
    final runs = rush != null && rush.runsAt(now);
    // The waitlist: its button stands in the bar on every screen, a phone's too, for as long as the hub
    // keeps a waitlist. (On a phone it used to come when the first party waited and go with the last one,
    // and the switch beside it moved over each time: docs/nothing-shifts.md.) It is in the menu behind More
    // as well.
    final wait = _wait;
    final waiting = wait?.waiting.length ?? 0;
    final waitInBar = wait != null;
    final waitLevel = wait?.levelAt(widget.api.nowMs()) ?? TimerLevel.ok;
    // The booked tables of today still to sit down are counted on the same button, under the parties
    // waiting: whoever gives tables out sees both at a glance. The menu says the count on Reservations.
    final toCome = _book?.toCome.length ?? 0;
    final bookLevel = _book?.levelAt(widget.api.nowMs()) ?? TimerLevel.ok;
    // Texts with customers, for whoever may read them (docs/text-inbox.md): a tile of the menu with the
    // number of conversations that hold something nobody has read, and the dot on More while one waits. A
    // hub with no Twilio account shows it to a manager only, who is told there where the account goes.
    final texts = _texts;
    final unreadTexts = texts?.unread ?? 0;
    final showsTexts = texts != null && (texts.on || manages);
    // Every way out of this screen, by its group in the menu behind More (docs/home-screen.md). A new one
    // is one more line here: the bar and the menu lay themselves out. The quick ones also stand in the bar
    // of a tablet or a Mac while it has the room.
    final entries = <HomeEntry>[
      if (wait != null)
        HomeEntry(
          'waitlist',
          'Waitlist',
          Icons.groups_2_outlined,
          _waitlist,
          note: waiting == 0 ? null : '$waiting waiting',
          count: waiting,
          level: waitLevel,
        ),
      HomeEntry(
        'reservations',
        'Reservations',
        Icons.event_available_outlined,
        _reservations,
        note: toCome == 0 ? null : '$toCome to come',
        count: toCome,
        level: bookLevel,
        quick: true,
      ),
      HomeEntry('ahead', 'Orders ahead', Icons.event_note_outlined, _ahead, quick: true),
      // where the hub says who takes deliveries out (docs/delivery.md), or reads the restaurant's Shipday
      // account (docs/shipday.md): the POS's own deliveries and Shipday's are one screen
      if (_roster.drivers.isNotEmpty || (_shipday?.on ?? false))
        HomeEntry(
          'deliveries',
          'Deliveries',
          Icons.delivery_dining_outlined,
          _deliveries,
          note: (_shipday?.on ?? false) ? _shipday!.note : null,
          count: (_shipday?.on ?? false) ? _shipday!.needDriver.length : 0,
          quick: true,
        ),
      // where the hub takes orders from the website: how they are doing, and the ones to look at
      if (manages && (_online?.isOn ?? false))
        HomeEntry(
          'online',
          'Online orders',
          Icons.language,
          _onlineOrders,
          // what there is to look at is counted on its button, which stands in a manager's bar on a tablet or
          // a Mac for that; while no order is reaching the POS the button is the colour of trouble
          note: _online!.mark,
          briefer: [if (_online!.urgent != null) 'Not arriving'],
          count: _online!.urgent == null ? _online!.news : 0,
          attention: _online!.alert != null,
          trouble: _online!.urgent != null,
          quick: true,
          yields: true,
        ),
      if (showsTexts)
        HomeEntry(
          'texts',
          'Texts',
          Icons.sms_outlined,
          _openTexts,
          note: unreadNote(unreadTexts),
          count: unreadTexts,
          attention: unreadTexts > 0,
        ),
      if (powers.holds(role, 'rush') && (_quotes?.takesRush ?? false))
        HomeEntry(
          'rush',
          'Kitchen rush',
          Icons.local_fire_department_outlined,
          _rush,
          note: runs ? '+${rush.minutes} min until ${clockTime(rush.until)}' : null,
          briefer: [
            if (runs) ...['+${rush.minutes} until ${clockTime(rush.until)}', '+${rush.minutes} min'],
          ],
          on: runs,
        ),
      if (_clockOn)
        HomeEntry('clock', 'Time clock', Icons.punch_clock_outlined, _timeClock, section: HomeSection.shift),
      if (_notesUp > 0)
        HomeEntry(
          'notes',
          'Notes',
          Icons.sticky_note_2_outlined,
          _notes,
          section: HomeSection.shift,
          note: _notesUp == 1 ? '1 up' : '$_notesUp up',
        ),
      if (_contestsShown > 0)
        HomeEntry('contests', 'Contests', Icons.emoji_events_outlined, _contests, section: HomeSection.shift),
      HomeEntry('waste', 'Waste', Icons.delete_sweep_outlined, _waste, section: HomeSection.shift),
      if (powers.holds(role, 'reports')) ...[
        HomeEntry('today', 'Today', Icons.today_outlined, _today, section: HomeSection.manage),
        HomeEntry('reports', 'Reports', Icons.analytics_outlined, _reportsHub, section: HomeSection.manage),
      ],
      // the checks nobody closed for days, while there are any: a manager closes them there (docs/left-open.md)
      if (manages && _leftOpen > 0)
        HomeEntry(
          'left-open',
          'Older checks',
          Icons.history,
          _olderChecks,
          section: HomeSection.manage,
          note: '${counted(_leftOpen)} still open',
        ),
      // the guest list, one tap from here for whoever may read it (it is a row of Location too)
      if (powers.holds(role, 'guests'))
        HomeEntry('guests', 'Guests', Icons.people_outline, _guests, section: HomeSection.manage),
      if (powers.opensLocation(role))
        HomeEntry('location', 'Location', Icons.storefront_outlined, _location, section: HomeSection.manage),
      if (powers.holds(role, 'menu'))
        HomeEntry(
          'menu',
          'Menu editor',
          Icons.edit_note,
          () => Navigator.of(context).push(
            PosPageRoute(
              builder: (_) => MenuEditorScreen(api: widget.api, settings: widget.settings),
            ),
          ),
          section: HomeSection.manage,
        ),
      // the list of checks with the last day's closed ones in it: a switch, filled while it is on
      HomeEntry(
        'closed',
        'Closed checks',
        _showClosed ? Icons.visibility : Icons.visibility_off_outlined,
        () {
          setState(() {
            _showClosed = !_showClosed;
            // turned on, the list they are in comes up: nothing of it shows on the floor map
            if (_showClosed && _floor) {
              _floor = false;
              _moving = null;
            }
            _refresh();
          });
          if (_showClosed) _endSeating();
        },
        section: HomeSection.device,
        note: _showClosed ? 'Shown in the list' : 'Hidden',
        on: _showClosed,
      ),
      HomeEntry('display', 'Display', Icons.text_fields, _openDisplay, section: HomeSection.device),
      HomeEntry('settings', 'Settings', Icons.settings_outlined, _openSettings, section: HomeSection.device),
    ];
    return Scaffold(
      resizeToAvoidBottomInset: typed != Typed.nothing,
      // (the bar is built again by itself when the hub drops out or comes back: nothing else on the screen
      // changes for it)
      appBar: WhileCapturing(
        api: widget.api,
        bar: (context, capturing) => HomeBar(
          capturing: capturing,
          name: widget.session.staff?.name ?? '',
          role: role == null || role.isEmpty ? '' : roleName(role),
          device: widget.settings.device,
          camera: widget.camera.preview(),
          floor: _floor,
          onFloor: (floor) {
            setState(() {
              _floor = floor;
              _moving = null; // a table is moved on the map: leaving it leaves the move
            });
            _endSeating(); // and so is a tab seated there
          },
          status: StatusIcon(api: widget.api, outbox: widget.outbox, phone: widget.phone, behind: _behind),
          entries: entries,
          // (a phone has no button for the online orders in its bar: what a manager has to look at is said
          // under their name there)
          notice: manages && (_online?.alert != null)
              ? HomeNotice(_online!.briefs, trouble: _online!.urgent != null)
              : null,
          onSignOut: widget.session.signOut,
          waitlist: !waitInBar
              ? null
              : HomeWaitlist(
                  tooltip: [
                    waiting == 0 ? 'Waitlist' : 'Waitlist: $waiting waiting',
                    if (toCome > 0) bookedToComeWords(toCome),
                  ].join(' · '),
                  onTap: _waitlist,
                  icon: ({required worded}) => Badge(
                    key: ValueKey('waitlist-badge:${waitLevel.name}'),
                    isLabelVisible: waiting > 0,
                    label: Text('$waiting'),
                    backgroundColor: switch (waitLevel) {
                      TimerLevel.ok => scheme.primary,
                      TimerLevel.warn => posColors.timerWarn,
                      TimerLevel.late => posColors.timerLate,
                    },
                    textColor: switch (waitLevel) {
                      TimerLevel.ok => scheme.onPrimary,
                      TimerLevel.warn => posColors.timerWarnText,
                      TimerLevel.late => posColors.timerLateText,
                    },
                    child: toCome == 0
                        ? const Icon(Icons.groups_2_outlined)
                        : Stack(
                            clipBehavior: Clip.none,
                            children: [
                              const Icon(Icons.groups_2_outlined),
                              // across the icon from the round badge, so the two numbers never meet, large
                              // type or not; beside the button's word it keeps inside the outline
                              Positioned(
                                left: worded ? -8 : -10,
                                bottom: worded ? -6 : -10,
                                child: BookedMark(
                                  key: ValueKey('waitlist-booked:${bookLevel.name}'),
                                  count: toCome,
                                  level: bookLevel,
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
        ),
      ),
      body: Column(
        children: [
          // One row over the list: the way into the search and the to-go orders by stage; the search box
          // takes the whole of it while a check is being looked for.
          if (!_floor)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: finding
                  ? CheckSearchBar(
                      controller: _find,
                      focusNode: _findFocus,
                      onChanged: (_) => setState(() {}),
                      onClose: _stopFinding,
                      day: _findDay,
                      onPickDay: manages ? _pickFindDay : null,
                      onClearDay: _clearFindDay,
                    )
                  : Row(
                      children: [
                        FindCheckButton(
                          key: const ValueKey('find-open'),
                          wide: !sorts && !showsTabs,
                          onTap: _startFinding,
                        ),
                        if (sorts || showsTabs) ...[
                          const SizedBox(width: 6),
                          Expanded(
                            child: ToGoChips(
                              key: const ValueKey('to-go-chips'),
                              counts: counts,
                              picked: chip,
                              onPicked: (picked) => setState(() {
                                _chip = picked;
                                _tabsOnly = false;
                              }),
                              toGo: sorts,
                              tabs: showsTabs ? tabs.length : null,
                              tabsPicked: tabsOnly,
                              onTabs: (on) => setState(() {
                                _tabsOnly = on;
                                _chip = null;
                              }),
                            ),
                          ),
                        ],
                      ],
                    ),
            ),
          if (_floor && _moving != null) MovingBar(table: _moving!, onCancel: () => setState(() => _moving = null)),
          if (_floor && _seating != null)
            MovingBar.words(
              'Seating ${_seating!.order.tabLabel}. Tap their table.',
              key: const ValueKey('seating-bar'),
              onCancel: _endSeating,
            ),
          if (_floor && _seatingParty != null)
            MovingBar.words(
              switch (_seatingParty!) {
                Booking(:final label, :final tableLabel) when tableLabel.isNotEmpty =>
                  'Seating $label. Table $tableLabel is held for them: tap it, or another.',
                final party => 'Seating ${party.label}. Tap their table.',
              },
              key: const ValueKey('seating-party-bar'),
              onCancel: _endSeating,
            ),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              layoutBuilder: oneOfEach(), // (the map and the list, back and forth with a quick finger)
              child: _floor
                  ? FloorView(
                      key: _floorKey,
                      api: widget.api,
                      outbox: widget.outbox,
                      onTable: _onTable,
                      onTableHeld: _onTableHeld,
                      moving: _moving?.id,
                      opening: _openingAt,
                      me: _me,
                      mine: widget.session.prefs.myTables,
                      onMine: _setMine,
                    )
                  : listed.isEmpty && !_ordersRead
                  // nothing a hub said yet: reading, or (no hub answered) not read. Never "No checks are open".
                  ? (_ordersNotRead != null
                        ? NotRead.because(
                            _ordersNotRead!,
                            key: const ValueKey('checks-away'),
                            onAgain: () {
                              setState(() => _ordersNotRead = null); // reading again, and it shows
                              unawaited(_refresh());
                            },
                          )
                        : const Center(child: ExpressiveLoadingIndicator()))
                  : FromTheTop(
                      of: finding ? (_find.text, _findDay) : (tabsOnly ? _tabsOnly : chip),
                      // Each way the list can be empty says so as every screen does (docs/one-look.md): a sign of
                      // what would be there over its words, in the middle.
                      child: listed.isNotEmpty
                          ? _checkRows(listed, now: now, finding: finding, older: older)
                          : finding
                          ? MiddleWords(
                              key: const ValueKey('empty-find'),
                              icon: Icons.search_off,
                              words: _find.text.trim().isEmpty
                                  ? 'No checks were opened ${_findDay == null ? 'in the last day' : 'that day'}.'
                                  : 'No check matches.',
                            )
                          : tabsOnly
                          ? const MiddleWords(
                              key: ValueKey('empty-chip:tabs'),
                              icon: Icons.local_bar_outlined,
                              words: 'No tabs are open.',
                            )
                          : chip != null
                          ? MiddleWords(
                              key: ValueKey('empty-chip:${chip.name}'),
                              icon: Icons.shopping_bag_outlined,
                              words: chip.none,
                            )
                          : MiddleWords(
                              key: const ValueKey('empty-orders'),
                              icon: Icons.receipt_long_outlined,
                              // It told people to "Tap + to start one" long after the + had become the two buttons
                              // under the list, which say what they start themselves.
                              words: older == null
                                  ? 'No checks are open.'
                                  : 'No checks are open from the last three days.',
                              under: older,
                            ),
                    ),
            ),
          ),
        ],
      ),
      // Two ways to start a check with no table: a bar tab and a to-go order. With a caller on the phone, or
      // just off it, To go names the caller (the order starts with the number), and on a phone Tab makes
      // room for that by being its glass alone. While a tab is being seated the next tap is a table's, so
      // neither shows. On a phone's floor map the two stand above the words under the map (what the colours
      // of a table say), where the map leaves room anyway; held on its side a phone has no words there.
      floatingActionButton: _seating != null || _seatingParty != null
          ? null
          : Padding(
              padding: EdgeInsets.only(bottom: small && _floor && !onItsSide(context) ? 44 : 0),
              // The narrowest phone with large type has no room for the two side by side while To go names a
              // caller: they are drawn a little smaller then, and never run off the screen.
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: math.max(0, MediaQuery.sizeOf(context).width - 32)),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (small && (widget.phone?.callerForOrder?.formatted.isNotEmpty ?? false))
                        FloatingActionButton(
                          key: const ValueKey('new-tab'),
                          heroTag: 'new-tab',
                          tooltip: 'Open a tab',
                          backgroundColor: scheme.secondaryContainer,
                          foregroundColor: scheme.onSecondaryContainer,
                          onPressed: _newTab,
                          child: const Icon(Icons.local_bar_outlined),
                        )
                      else
                        FloatingActionButton.extended(
                          key: const ValueKey('new-tab'),
                          heroTag: 'new-tab',
                          tooltip: 'Open a tab',
                          backgroundColor: scheme.secondaryContainer,
                          foregroundColor: scheme.onSecondaryContainer,
                          onPressed: _newTab,
                          icon: const Icon(Icons.local_bar_outlined),
                          label: const Text('Tab'),
                        ),
                      const SizedBox(width: 10),
                      // While the kitchen is busy the button that starts a to-go order says by how much the
                      // quotes are longer, on a tag over its own corner: it takes no room, so nothing moves
                      // when a manager sets the rush on another screen, or when it runs out.
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          FloatingActionButton.extended(
                            key: const ValueKey('to-go'),
                            heroTag: 'to-go',
                            tooltip: runs ? 'Kitchen is busy: new quotes +${rush.minutes} min' : null,
                            onPressed: () => _oneTap(_newOrder),
                            icon: const Icon(Icons.shopping_bag_outlined),
                            label: Text(switch (widget.phone?.callerForOrder) {
                              null => 'To go',
                              final caller => caller.formatted.isEmpty ? 'To go' : 'To go · ${caller.formatted}',
                            }),
                          ),
                          if (runs)
                            Positioned(
                              right: 8,
                              top: -11,
                              child: IgnorePointer(
                                child: RushTag(key: const ValueKey('rush-tag'), minutes: rush.minutes),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}
