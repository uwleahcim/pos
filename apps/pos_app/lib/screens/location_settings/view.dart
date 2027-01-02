part of '../location_settings_screen.dart';

/// What the Location screen draws: its domain sections from top to bottom, each row with its key (the search
/// finds a row by it), inside a Material 3 two-pane category layout on tablets and Macs (`>= 840dp`), under
/// the bar with the title or the search box, over the Save bar.
mixin _LocationView
    on
        _LocationSettingsCore,
        _LocationSearch,
        _LocationWaiting,
        _LocationCourses,
        _LocationDeskPhones,
        _LocationPrinters,
        _LocationFaces,
        _LocationToGo,
        _LocationRules,
        _LocationReports,
        _LocationClock,
        _LocationStaff,
        _LocationLoading,
        _LocationSaving {
  List<SettingsCategory> get _categories => [
    SettingsCategory(id: 'ops', label: 'Reports & operations', icon: Icons.analytics_outlined, anchor: _opsAnchor),
    if (_may(settingsPower)) ...[
      SettingsCategory(id: 'team', label: 'Team & permissions', icon: Icons.badge_outlined, anchor: _teamAnchor),
      SettingsCategory(
        id: 'dining',
        label: 'Dining & floor',
        icon: Icons.table_restaurant_outlined,
        anchor: _diningAnchor,
      ),
      SettingsCategory(
        id: 'takeout',
        label: 'Takeout & delivery',
        icon: Icons.delivery_dining_outlined,
        anchor: _takeoutAnchor,
      ),
      SettingsCategory(
        id: 'kitchen',
        label: 'Kitchen, voids & cost',
        icon: Icons.soup_kitchen_outlined,
        anchor: _kitchenAnchor,
      ),
      SettingsCategory(id: 'printers', label: 'Printers & bills', icon: Icons.print_outlined, anchor: _printersAnchor),
      SettingsCategory(
        id: 'loyalty',
        label: 'Loyalty, clock & phones',
        icon: Icons.stars_outlined,
        anchor: _loyaltyAnchor,
      ),
      SettingsCategory(
        id: 'biometrics',
        label: 'Biometrics & tags',
        icon: Icons.face_outlined,
        anchor: _biometricsAnchor,
      ),
      SettingsCategory(id: 'keys', label: 'Keys & connections', icon: Icons.key_outlined, anchor: _keysAnchor),
    ],
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final waiting = _waiting;
    _shown = waiting.join('|');
    final Widget body;
    if (_loadError != null) {
      body = NotRead.because(_loadError!, wordsKey: const ValueKey('location-error'), onAgain: _load);
    } else if (!_open) {
      body = const Center(child: ExpressiveLoadingIndicator());
    } else {
      body = _askingAgain(
        page: ListView(
          key: _list,
          padding: const EdgeInsets.all(16),
          // every row is built, not only the ones near the screen: the search reads which rows are here and
          // scrolls to any of them
          scrollCacheExtent: _wholeList,
          children: [
            SettingsCategorySection(
              id: 'ops',
              selectedId: _selectedCategory,
              children: [
                SettingsSectionHeader(
                  key: _opsAnchor,
                  title: 'Reports & operations',
                  icon: Icons.analytics_outlined,
                  first: true,
                ),
                // first, above the settings: what a manager comes to look at in the middle of service or at close
                ExpressiveCardGroup(
                  children: [
                    _row(
                      _Ask.board,
                      _board,
                      key: 'board',
                      icon: Icons.inventory_2_outlined,
                      title: 'Sold out and running low',
                      says: EightySixBoard.summary,
                      open: _openBoard,
                      always: true,
                    ),
                    // the orders from the website (docs/online-orders.md): how they arrive and the ones to look at
                    _row(
                      _Ask.online,
                      _online,
                      key: 'online-orders',
                      icon: Icons.language,
                      title: 'Online orders',
                      says: (online) => online.summary,
                      open: _openOnline,
                    ),
                    // the night as it stands, on one screen (docs/today.md)
                    if (_may('reports'))
                      ListTile(
                        key: const ValueKey('today'),
                        leading: const Icon(Icons.today_outlined),
                        title: const Text('Today'),
                        subtitle: const Text('The night as it stands, beside the same day last week'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.of(context).push(
                          PosPageRoute<void>(
                            builder: (_) => TodayScreen(
                              api: widget.api,
                              token: widget.token,
                              holds: widget.holds,
                              device: widget.device ?? '',
                            ),
                          ),
                        ),
                      ),
                    // and what a manager comes to look at when service is over
                    if (_may('reports'))
                      ListTile(
                        key: const ValueKey('day-report'),
                        leading: const Icon(Icons.summarize_outlined),
                        title: const Text('The day'),
                        subtitle: const Text('Sales, the money taken, what came off and what is still open'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.of(context).push(
                          PosPageRoute<void>(
                            builder: (_) =>
                                DayReportScreen(api: widget.api, token: widget.token, device: widget.device),
                          ),
                        ),
                      ),
                    if (_may('reports'))
                      ListTile(
                        key: const ValueKey('sales-report'),
                        leading: const Icon(Icons.insights_outlined),
                        title: const Text('Sales'),
                        subtitle: const Text('Any days, beside the same days the weeks before'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.of(context).push(
                          PosPageRoute<void>(
                            builder: (_) =>
                                SalesScreen(api: widget.api, token: widget.token, edits: _may(settingsPower)),
                          ),
                        ),
                      ),
                    if (_may('reports'))
                      ListTile(
                        key: const ValueKey('dishes-report'),
                        leading: const Icon(Icons.format_list_numbered),
                        title: const Text('Dishes sold'),
                        subtitle: const Text('Best to worst, with their sizes and options'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.of(context).push(
                          PosPageRoute<void>(
                            builder: (_) =>
                                DishesScreen(api: widget.api, token: widget.token, edits: _may(settingsPower)),
                          ),
                        ),
                      ),
                    // what the tray "Goes with" brought (docs/goes-with.md)
                    if (_may('reports'))
                      ListTile(
                        key: const ValueKey('suggestions-report'),
                        leading: const Icon(Icons.add_task_outlined),
                        title: const Text('Suggestions taken'),
                        subtitle: const Text('What was added from "Goes with", by person and by dish'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.of(context).push(
                          PosPageRoute<void>(
                            builder: (_) => SuggestionsScreen(api: widget.api, token: widget.token),
                          ),
                        ),
                      ),
                    if (_may('reports'))
                      ListTile(
                        key: const ValueKey('kitchen-times-report'),
                        leading: const Icon(Icons.timer_outlined),
                        title: const Text('Kitchen times'),
                        subtitle: const Text('How long tickets take, by station, hour and dish'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.of(context).push(
                          PosPageRoute<void>(
                            builder: (_) => KitchenTimesScreen(api: widget.api, token: widget.token),
                          ),
                        ),
                      ),
                    if (_may('guests'))
                      ListTile(
                        key: const ValueKey('guests-report'),
                        leading: const Icon(Icons.people_outline),
                        title: const Text('Guests'),
                        subtitle: const Text('Phone customers: visits, what they spent, favorites'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.of(context).push(
                          PosPageRoute<void>(
                            builder: (_) =>
                                GuestsScreen(api: widget.api, token: widget.token, device: widget.device ?? ''),
                          ),
                        ),
                      ),
                    // not a sale: what the kitchen made or bought and did not sell
                    if (_may('waste'))
                      ListTile(
                        key: const ValueKey('waste-report'),
                        leading: const Icon(Icons.delete_sweep_outlined),
                        title: const Text('Waste'),
                        subtitle: const Text('What was made and not sold, by reason, by dish and by day'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.of(context).push(
                          PosPageRoute<void>(
                            builder: (_) => WasteScreen(
                              api: widget.api,
                              staffId: widget.staffId ?? '',
                              device: widget.device,
                              token: widget.token,
                            ),
                          ),
                        ),
                      ),
                    if (_may('reports') && !_may(settingsPower)) _adjustmentsRow(context),
                  ],
                ),
                // what the managers tell the staff, and each other
                if (_may('notes') || _may('logbook') || _may('reports')) ...[
                  const SizedBox(height: 12),
                  ExpressiveCardGroup(
                    children: [
                      // a board for the staff: reading every number of it is a report
                      if (_may('reports'))
                        _row(
                          _Ask.contests,
                          _contests,
                          key: 'contests',
                          icon: Icons.emoji_events_outlined,
                          title: 'Contests',
                          says: _contestsSummary,
                          open: _openContests,
                        ),
                      if (_may('notes'))
                        ListTile(
                          key: const ValueKey('shift-notes'),
                          leading: const Icon(Icons.sticky_note_2_outlined),
                          title: const Text('Notes for the shift'),
                          subtitle: const Text('What everybody sees once after signing in: the specials, what is out'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.of(context).push(
                            PosPageRoute<void>(
                              builder: (_) =>
                                  ShiftNotesScreen(api: widget.api, device: widget.device ?? '', token: widget.token),
                            ),
                          ),
                        ),
                      if (_may('logbook'))
                        ListTile(
                          key: const ValueKey('logbook'),
                          leading: const Icon(Icons.menu_book_outlined),
                          title: const Text("Manager's log"),
                          subtitle: const Text('What happened in a shift, by subject, for the next manager'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.of(context).push(
                            PosPageRoute<void>(
                              builder: (_) =>
                                  LogbookScreen(api: widget.api, token: widget.token, device: widget.device ?? ''),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
                if (_may('time_clock') && !_may(settingsPower)) ...[
                  const SizedBox(height: 12),
                  ExpressiveCardGroup(children: [_hoursRow(context)]),
                ],
              ],
            ),
            if (_may(settingsPower)) ...[
              SettingsCategorySection(
                id: 'team',
                selectedId: _selectedCategory,
                children: [
                  SettingsSectionHeader(
                    key: _teamAnchor,
                    title: 'Team & permissions',
                    icon: Icons.badge_outlined,
                    subtitle: 'Staff PINs, auto-confirm unlock, the screens, and role permissions',
                    first: _selectedCategory != null,
                  ),
                  ExpressiveCardGroup(
                    children: [
                      _row(
                        _Ask.staff,
                        _staffList,
                        key: 'staff-list',
                        icon: Icons.badge_outlined,
                        title: 'Staff and PINs',
                        says: (staff) => staff.summary,
                        open: _staffAndPins,
                      ),
                      _pinAutoSwitch(),
                      _row(
                        _Ask.screens,
                        _screens,
                        key: 'screens',
                        icon: Icons.devices_outlined,
                        title: 'Screens',
                        says: (screens) => screens.summary,
                        open: _screensList,
                      ),
                      _row(
                        _Ask.powers,
                        _powers,
                        key: 'powers',
                        icon: Icons.admin_panel_settings_outlined,
                        title: 'Who may do what',
                        says: (powers) => powers.summary,
                        open: _whoMayDoWhat,
                      ),
                    ],
                  ),
                ],
              ),

              SettingsCategorySection(
                id: 'dining',
                selectedId: _selectedCategory,
                children: [
                  SettingsSectionHeader(
                    key: _diningAnchor,
                    title: 'Dining & floor',
                    icon: Icons.table_restaurant_outlined,
                    subtitle: 'Course firing order, guest seat tracking, floor plan editor, and table timers',
                    first: _selectedCategory != null,
                  ),
                  ExpressiveCardGroup(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SwitchListTile(
                              key: const ValueKey('coursing-enabled'),
                              value: _enabled,
                              onChanged: (on) => setState(() => _enabled = on),
                              title: const Text('Course the dishes'),
                              subtitle: Text(
                                _enabled
                                    ? 'Each dish goes to a course that is held and fired on its own'
                                    : 'Every dish is sent together; the order screen shows no courses',
                              ),
                            ),
                            if (_enabled) ...[
                              Padding(
                                padding: const EdgeInsets.fromLTRB(18, 4, 18, 4),
                                child: Text(
                                  'In the order the kitchen serves them. The star marks where a dish goes unless the menu names its course.',
                                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                                ),
                              ),
                              ReorderableListView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                buildDefaultDragHandles: false,
                                itemCount: _rows.length,
                                onReorderItem: _reorder,
                                itemBuilder: (context, i) => _courseRow(context, i),
                              ),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: TextButton.icon(
                                    key: const ValueKey('course-add'),
                                    onPressed: _add,
                                    icon: const Icon(Icons.add),
                                    label: const Text('Add course'),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      _seatsSwitch(),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // the floor the map shows and its stage countdown rings, together under Dining & Floor
                  ExpressiveCardGroup(
                    children: [
                      ListTile(
                        key: const ValueKey('floor-plan'),
                        leading: const Icon(Icons.dashboard_customize_outlined),
                        title: const Text('Floor plan'),
                        subtitle: const Text('Move, size and turn the tables, add and take off tables and rooms'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.of(context).push(
                          PosPageRoute<void>(
                            builder: (_) => FloorEditorScreen(api: widget.api, token: widget.token),
                          ),
                        ),
                      ),
                      _row(
                        _Ask.timers,
                        _timers,
                        key: 'table-timers',
                        icon: Icons.timelapse_outlined,
                        title: 'Table timers',
                        says: _timersSummary,
                        open: _tableTimers,
                      ),
                    ],
                  ),
                ],
              ),

              SettingsCategorySection(
                id: 'takeout',
                selectedId: _selectedCategory,
                children: [
                  SettingsSectionHeader(
                    key: _takeoutAnchor,
                    title: 'Takeout & delivery',
                    icon: Icons.delivery_dining_outlined,
                    subtitle: 'Promise times, pre-send prompts, delivery zones, live traffic, and Shipday dispatch',
                    first: _selectedCategory != null,
                  ),
                  ExpressiveCardGroup(
                    children: [
                      ListTile(
                        key: const ValueKey('quote-times'),
                        leading: const Icon(Icons.timer_outlined),
                        title: const Text('Quote times'),
                        subtitle: UnbrokenText(_quotesSummary),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: _quoteTimes,
                      ),
                      _row(
                        _Ask.bag,
                        _bag,
                        key: 'to-go-question',
                        icon: Icons.shopping_bag_outlined,
                        title: 'To-go question',
                        says: _bagSummary,
                        open: _bagQuestion,
                      ),
                      _row(
                        _Ask.fees,
                        _fees,
                        key: 'delivery-fee',
                        icon: Icons.delivery_dining_outlined,
                        title: 'Delivery fee',
                        says: _feesSummary,
                        open: _deliveryFee,
                      ),
                      _row(
                        _Ask.live,
                        _live,
                        key: 'live-traffic',
                        icon: Icons.traffic_outlined,
                        title: 'Live traffic',
                        says: _liveSummary,
                        open: _liveTraffic,
                      ),
                      _row(
                        _Ask.addresses,
                        _addressList,
                        key: 'address-list',
                        icon: Icons.format_list_bulleted,
                        title: 'Address list',
                        says: AddressListDialog.summary,
                        open: _addressListSetting,
                      ),
                      if (_shipdayMoves == null && !_lacks(_Ask.shipday))
                        _without(_Ask.shipday, key: 'shipday', icon: Icons.local_shipping_outlined, title: 'Shipday'),
                      if (_shipdayMoves != null) _shipdaySwitch(),
                      if (_shipdayTells != null) _shipdayReadySwitch(),
                      if (_shipdayPickup != null) _shipdayPickupRow(),
                    ],
                  ),
                ],
              ),

              SettingsCategorySection(
                id: 'kitchen',
                selectedId: _selectedCategory,
                children: [
                  SettingsSectionHeader(
                    key: _kitchenAnchor,
                    title: 'Kitchen, voids & food cost',
                    icon: Icons.soup_kitchen_outlined,
                    subtitle: 'Station ticket thresholds, one-tap kitchen notes, void approvals, rounding, waste, and cost targets',
                    first: _selectedCategory != null,
                  ),
                  ExpressiveCardGroup(
                    children: [
                      _row(
                        _Ask.kitchen,
                        _kitchenMinutes,
                        key: 'kitchen-screens',
                        icon: Icons.soup_kitchen_outlined,
                        title: 'Kitchen screens',
                        says: (minutes) =>
                            '${minutes.summary}.${minutes.readyWords} A device becomes a station\'s screen in its '
                            'own Settings.',
                        open: _kitchenScreens,
                      ),
                      _row(
                        _Ask.kitchenNotes,
                        _kitchenNotes,
                        key: 'kitchen-notes',
                        icon: Icons.edit_note_outlined,
                        title: 'Kitchen notes',
                        says: _kitchenNotesSummary,
                        open: _kitchenNotesList,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ExpressiveCardGroup(
                    children: [
                      _row(
                        _Ask.voids,
                        _voids,
                        key: 'voids',
                        icon: Icons.block_outlined,
                        title: 'Voids',
                        says: _voidsSummary,
                        open: _voidRules,
                      ),
                      _adjustmentsRow(context),
                      _row(
                        _Ask.rounding,
                        _centRounding,
                        key: 'cent-rounding',
                        icon: Icons.calculate_outlined,
                        title: 'Rounding to the cent',
                        says: CentRoundingDialog.summary,
                        open: _centRoundingRule,
                      ),
                      _row(
                        _Ask.waste,
                        _wasteReasons,
                        key: 'waste-reasons',
                        icon: Icons.delete_sweep_outlined,
                        title: 'Waste reasons',
                        says: _wasteReasonsSummary,
                        open: _wasteReasonsList,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ExpressiveCardGroup(
                    children: [
                      _row(
                        _Ask.aim,
                        _aim,
                        key: 'food-cost-aim',
                        icon: Icons.percent,
                        title: 'Food cost to aim for',
                        says: (aim) => aim.summary,
                        open: _foodCostAim,
                      ),
                      if (_aim?.keepsCategories == false)
                        ListTile(
                          key: const ValueKey('food-cost-categories'),
                          leading: const Icon(Icons.category_outlined),
                          title: const Text('Food cost for each category'),
                          subtitle: Text(_olderThan('a food cost for each category')),
                        )
                      else
                        _row(
                          _Ask.aim,
                          _aim,
                          key: 'food-cost-categories',
                          icon: Icons.category_outlined,
                          title: 'Food cost for each category',
                          says: (aim) => aim.categoriesSummary,
                          open: _foodCostCategories,
                        ),
                    ],
                  ),
                ],
              ),

              SettingsCategorySection(
                id: 'printers',
                selectedId: _selectedCategory,
                children: [
                  SettingsSectionHeader(
                    key: _printersAnchor,
                    title: 'Printers, tickets & bills',
                    icon: Icons.print_outlined,
                    subtitle:
                        'Kitchen printers, paper layouts, guest bill header/footer, and ticket cross-station notes',
                    first: _selectedCategory != null,
                  ),
                  _printersCard(context),
                ],
              ),

              SettingsCategorySection(
                id: 'loyalty',
                selectedId: _selectedCategory,
                children: [
                  SettingsSectionHeader(
                    key: _loyaltyAnchor,
                    title: 'Loyalty, clock & phones',
                    icon: Icons.stars_outlined,
                    subtitle: 'Guest points and customer displays, staff time clock rules, and linked desk phones',
                    first: _selectedCategory != null,
                  ),
                  ExpressiveCardGroup(
                    children: [
                      _row(
                        _Ask.points,
                        _points,
                        key: 'points',
                        icon: Icons.stars_outlined,
                        title: 'Points',
                        says: (points) => points.summary,
                        open: _pointsRules,
                      ),
                      _row(
                        _Ask.guestDisplay,
                        _guestDisplay,
                        key: 'guest-display',
                        icon: Icons.tv_outlined,
                        title: 'Guest display',
                        says: GuestDisplayDialog.summary,
                        open: _guestDisplays,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _clockCard(context),
                  const SizedBox(height: 12),
                  ExpressiveCardGroup(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (_pbx case final pbx?)
                              ListTile(
                                key: const ValueKey('desk-phones'),
                                leading: const Icon(Icons.phone_in_talk_outlined),
                                title: const Text('Desk phones'),
                                subtitle: Text(_pbxLine(pbx)),
                              )
                            else
                              _without(
                                _Ask.pbx,
                                key: 'desk-phones',
                                icon: Icons.phone_in_talk_outlined,
                                title: 'Desk phones',
                              ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                              child: Text(
                                'A call taken on a linked phone opens the caller\'s order on that screen, as if the '
                                'screen had taken the call. The device is the name that screen shows under Settings.',
                                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                              ),
                            ),
                            if (_phones.isEmpty)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(18, 8, 18, 4),
                                child: Text('No desk phone is linked yet.', style: theme.textTheme.bodyMedium),
                              )
                            else
                              _phoneRows(context),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(10, 4, 10, 2),
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: TextButton.icon(
                                  key: const ValueKey('desk-add'),
                                  onPressed: _addPhone,
                                  icon: const Icon(Icons.add),
                                  label: const Text('Add phone'),
                                ),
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
                id: 'biometrics',
                selectedId: _selectedCategory,
                children: [
                  SettingsSectionHeader(
                    key: _biometricsAnchor,
                    title: 'Biometrics & tags',
                    icon: Icons.face_outlined,
                    subtitle: 'Face recognition enrollment, NFC badge tags, and hands-free station switching',
                    first: _selectedCategory != null,
                  ),
                  ExpressiveCardGroup(children: [_facesRows(context), _handsFreeRows(context)]),
                ],
              ),

              SettingsCategorySection(
                id: 'keys',
                selectedId: _selectedCategory,
                children: [
                  SettingsSectionHeader(
                    key: _keysAnchor,
                    title: 'Keys & connections',
                    icon: Icons.key_outlined,
                    subtitle: 'External service credentials, Twilio SMS link previews, and shared customer maps',
                    first: _selectedCategory != null,
                  ),
                  ExpressiveCardGroup(
                    children: [
                      _row(
                        _Ask.keys,
                        _hubKeys,
                        key: 'hub-keys',
                        icon: Icons.key_outlined,
                        title: 'Keys and connections',
                        says: (keys) => keys.summary,
                        open: _keysAndConnections,
                      ),
                      // what the hub fetches from outside for the Texts screen: nothing shows from an older hub
                      if (_previews != null) ...[
                        _textLinksSwitch(),
                        _textMapsSwitch(),
                      ] else if (!_lacks(_Ask.texts))
                        _without(_Ask.texts, key: 'texts', icon: Icons.link, title: 'Links and maps in texts'),
                    ],
                  ),
                ],
              ),
            ],
          ],
        ),
      );
    }
    // what was typed is looked for: the results stand where the list was, and the list waits behind them
    final finding = _searching && _open && _find.text.trim().isNotEmpty;
    if (_searching) WidgetsBinding.instance.addPostFrameCallback((_) => _followRows());
    return SaveBarScaffold(
      appBar: AppBar(
        titleSpacing: _searching ? 0 : null,
        title: _searching
            ? SettingSearchBox(
                controller: _find,
                focusNode: _findFocus,
                hint: _may(settingsPower) ? 'Search the settings' : 'Search',
                onChanged: (_) => setState(() {}),
                onSubmitted: () {
                  final found = _found;
                  if (found.isNotEmpty) unawaited(_goTo(found.first));
                },
                onClose: _closeSearch,
              )
            : OneLine(_may(settingsPower) ? 'Location settings' : 'Location'),
        actions: [
          if (_searching)
            IconButton(
              key: const ValueKey('location-search-close'),
              tooltip: 'Close search',
              icon: const Icon(Icons.close),
              onPressed: _closeSearch,
            )
          else
            // (there from the first frame, and pressed once the page is: the name beside it is as large as its room
            // allows, and shrank as this came)
            IconButton(
              key: const ValueKey('location-search'),
              tooltip: _may(settingsPower) ? 'Search the settings' : 'Search',
              icon: const Icon(Icons.search),
              onPressed: _open ? _openSearch : null,
            ),
          const SizedBox(width: 4),
        ],
      ),
      changed: waiting.isNotEmpty,
      onSave: _saving ? null : _save,
      // Back closes the search before it leaves the screen
      onBack: _searching ? _closeSearch : null,
      saveKey: const ValueKey('location-save'),
      waiting: 'Not saved: ${_small(waiting.join(', '))}',
      // (a part put back as it was waits no longer, and what was said about it goes with it)
      problems: [
        for (final problem in _problems)
          if (waiting.contains(problem.about)) problem,
      ],
      unsaved: 'Not saved yet: ${_small(_named(waiting))}.',
      child: SettingsTwoPane(
        categories: _categories,
        hideRail: finding || !_open,
        selectedCategory: _selectedCategory,
        onSelectCategory: (id) => setState(() => _selectedCategory = id),
        child: Stack(
          children: [
            // the list stays as it is behind the results: where it was scrolled to, what waits on it
            KeptBehind(
              behind: finding,
              child: Spotlight(key: _page, spot: _open ? widget.initialSpot : null, child: body),
            ),
            if (finding)
              // the results' own scrolling is not the page's: the Save bar goes on following the list
              NotificationListener<ScrollMetricsNotification>(
                onNotification: (_) => true,
                child: NotificationListener<ScrollNotification>(
                  onNotification: (_) => true,
                  child: SettingResults(
                    typed: _find.text,
                    found: _found,
                    rows: _allRows,
                    onPick: (entry) => unawaited(_goTo(entry)),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// A length no list of settings reaches: with it as what the list keeps built beyond the screen, every
  /// row of the list is built.
  static const _wholeList = ScrollCacheExtent.pixels(1000000);
}
