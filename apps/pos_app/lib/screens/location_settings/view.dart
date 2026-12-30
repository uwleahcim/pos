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
      body = NotRead(words: _loadError!, wordsKey: const ValueKey('location-error'), onAgain: _load);
    } else if (!_drawn) {
      body = const Center(child: ExpressiveLoadingIndicator());
    } else {
      body = ListView(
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
                  ListTile(
                    key: const ValueKey('board'),
                    leading: const Icon(Icons.inventory_2_outlined),
                    title: const Text('Sold out and running low'),
                    subtitle: Text(
                      _board == null ? _noWord('what is sold out', older: false) : EightySixBoard.summary(_board!),
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _openBoard,
                  ),
                  // the orders from the website (docs/online-orders.md): how they arrive and the ones to look at
                  ListTile(
                    key: const ValueKey('online-orders'),
                    leading: const Icon(Icons.language),
                    title: const Text('Online orders'),
                    subtitle: Text(_online?.summary ?? _noWord('online orders')),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _online == null ? null : _openOnline,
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
                          builder: (_) => DayReportScreen(api: widget.api, token: widget.token, device: widget.device),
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
                          builder: (_) => SalesScreen(api: widget.api, token: widget.token, edits: _may(settingsPower)),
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
                      subtitle: const Text('Phone customers: visits, what they spent, favourites'),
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
                      ListTile(
                        key: const ValueKey('contests'),
                        leading: const Icon(Icons.emoji_events_outlined),
                        title: const Text('Contests'),
                        subtitle: Text(_contestsSummary),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: _contests == null ? null : _openContests,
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
                    ListTile(
                      key: const ValueKey('staff-list'),
                      leading: const Icon(Icons.badge_outlined),
                      title: const Text('Staff and PINs'),
                      subtitle: Text(_staffListLine, maxLines: 3, overflow: TextOverflow.ellipsis),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _staffList == null ? null : _staffAndPins,
                    ),
                    _pinAutoSwitch(),
                    ListTile(
                      key: const ValueKey('screens'),
                      leading: const Icon(Icons.devices_outlined),
                      title: const Text('Screens'),
                      subtitle: Text(_screensLine, maxLines: 3, overflow: TextOverflow.ellipsis),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _screens == null ? null : _screensList,
                    ),
                    ListTile(
                      key: const ValueKey('powers'),
                      leading: const Icon(Icons.admin_panel_settings_outlined),
                      title: const Text('Who may do what'),
                      subtitle: Text(_powersLine, maxLines: 3, overflow: TextOverflow.ellipsis),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _powers == null ? null : _whoMayDoWhat,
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
                    ListTile(
                      key: const ValueKey('table-timers'),
                      leading: const Icon(Icons.timelapse_outlined),
                      title: const Text('Table timers'),
                      subtitle: Text(_timersSummary),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _timers == null ? null : _tableTimers,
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
                      subtitle: Text(_quotesSummary),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _quoteTimes,
                    ),
                    ListTile(
                      key: const ValueKey('to-go-question'),
                      leading: const Icon(Icons.shopping_bag_outlined),
                      title: const Text('To-go question'),
                      subtitle: Text(_bagSummary),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _bag == null ? null : _bagQuestion,
                    ),
                    ListTile(
                      key: const ValueKey('delivery-fee'),
                      leading: const Icon(Icons.delivery_dining_outlined),
                      title: const Text('Delivery fee'),
                      subtitle: Text(_feesSummary),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _fees == null ? null : _deliveryFee,
                    ),
                    ListTile(
                      key: const ValueKey('live-traffic'),
                      leading: const Icon(Icons.traffic_outlined),
                      title: const Text('Live traffic'),
                      subtitle: Text(_liveSummary),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _live == null ? null : _liveTraffic,
                    ),
                    ListTile(
                      key: const ValueKey('address-list'),
                      leading: const Icon(Icons.format_list_bulleted),
                      title: const Text('Address list'),
                      subtitle: Text(
                        _addressList == null
                            ? _noWord('the list of addresses')
                            : AddressListDialog.summary(_addressList!),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _addressList == null ? null : _addressListSetting,
                    ),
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
                    ListTile(
                      key: const ValueKey('kitchen-screens'),
                      leading: const Icon(Icons.soup_kitchen_outlined),
                      title: const Text('Kitchen screens'),
                      subtitle: Text(
                        _kitchenMinutes == null
                            ? _noWord('kitchen screens')
                            : '${_kitchenMinutes!.summary}.${_kitchenMinutes!.readyWords} A device becomes a '
                                  'station\'s screen in its own Settings.',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _kitchenMinutes == null ? null : _kitchenScreens,
                    ),
                    ListTile(
                      key: const ValueKey('kitchen-notes'),
                      leading: const Icon(Icons.edit_note_outlined),
                      title: const Text('Kitchen notes'),
                      subtitle: Text(_kitchenNotesSummary),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _kitchenNotes == null ? null : _kitchenNotesList,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ExpressiveCardGroup(
                  children: [
                    ListTile(
                      key: const ValueKey('voids'),
                      leading: const Icon(Icons.block_outlined),
                      title: const Text('Voids'),
                      subtitle: Text(_voidsSummary),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _voids == null ? null : _voidRules,
                    ),
                    _adjustmentsRow(context),
                    ListTile(
                      key: const ValueKey('cent-rounding'),
                      leading: const Icon(Icons.calculate_outlined),
                      title: const Text('Rounding to the cent'),
                      subtitle: Text(
                        _centRounding == null ? _noWord('rounding') : CentRoundingDialog.summary(_centRounding!),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _centRounding == null ? null : _centRoundingRule,
                    ),
                    ListTile(
                      key: const ValueKey('waste-reasons'),
                      leading: const Icon(Icons.delete_sweep_outlined),
                      title: const Text('Waste reasons'),
                      subtitle: Text(_wasteReasonsSummary),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _wasteReasons == null ? null : _wasteReasonsList,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ExpressiveCardGroup(
                  children: [
                    ListTile(
                      key: const ValueKey('food-cost-aim'),
                      leading: const Icon(Icons.percent),
                      title: const Text('Food cost to aim for'),
                      subtitle: Text(_aim?.summary ?? _noWord('a food cost to aim for')),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _aim == null ? null : _foodCostAim,
                    ),
                    ListTile(
                      key: const ValueKey('food-cost-categories'),
                      leading: const Icon(Icons.category_outlined),
                      title: const Text('Food cost for each category'),
                      subtitle: Text(switch (_aim) {
                        // (a hub that said it knows no food cost at all keeps none for a category either)
                        null when _asked['a food cost to aim for'] != true => _noWord('a food cost to aim for'),
                        final aim? when aim.keepsCategories => aim.categoriesSummary,
                        _ => 'The hub keeps no food cost for a category (an older hub: update it)',
                      }),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _aim?.keepsCategories == true ? _foodCostCategories : null,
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
                  subtitle: 'Kitchen printers, paper layouts, guest bill header/footer, and ticket cross-station notes',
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
                    ListTile(
                      key: const ValueKey('points'),
                      leading: const Icon(Icons.stars_outlined),
                      title: const Text('Points'),
                      subtitle: Text(_points?.summary ?? _noWord('points')),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _points == null ? null : _pointsRules,
                    ),
                    ListTile(
                      key: const ValueKey('guest-display'),
                      leading: const Icon(Icons.tv_outlined),
                      title: const Text('Guest display'),
                      subtitle: Text(
                        _guestDisplay == null ? _noWord('guest displays') : GuestDisplayDialog.summary(_guestDisplay!),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _guestDisplay == null ? null : _guestDisplays,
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
                          ListTile(
                            key: const ValueKey('desk-phones'),
                            leading: const Icon(Icons.phone_in_talk_outlined),
                            title: const Text('Desk phones'),
                            subtitle: Text(_pbxLine),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(18, 0, 18, 4),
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
                            ),
                          for (var i = 0; i < _phones.length; i++) _phoneRow(context, i),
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
                _facesCard(context),
                const SizedBox(height: 12),
                _handsFreeCard(context),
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
                    ListTile(
                      key: const ValueKey('hub-keys'),
                      leading: const Icon(Icons.key_outlined),
                      title: const Text('Keys and connections'),
                      subtitle: Text(_hubKeysLine, maxLines: 3, overflow: TextOverflow.ellipsis),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _hubKeys == null ? null : _keysAndConnections,
                    ),
                    // what the hub fetches from outside for the Texts screen: nothing shows from an older hub
                    if (_previews != null) ...[_textLinksSwitch(), _textMapsSwitch()],
                  ],
                ),
              ],
            ),
          ],
        ],
      );
    }
    final ready = _loadError == null && _drawn;
    // what was typed is looked for: the results stand where the list was, and the list waits behind them
    final finding = _searching && ready && _find.text.trim().isNotEmpty;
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
            : Text(_may(settingsPower) ? 'Location settings' : 'Location'),
        actions: [
          if (_searching)
            IconButton(
              key: const ValueKey('location-search-close'),
              tooltip: 'Close search',
              icon: const Icon(Icons.close),
              onPressed: _closeSearch,
            )
          else if (ready)
            IconButton(
              key: const ValueKey('location-search'),
              tooltip: _may(settingsPower) ? 'Search the settings' : 'Search',
              icon: const Icon(Icons.search),
              onPressed: _openSearch,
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
        hideRail: finding || !ready,
        selectedCategory: _selectedCategory,
        onSelectCategory: (id) => setState(() => _selectedCategory = id),
        child: Stack(
          children: [
            // the list stays as it is behind the results: where it was scrolled to, what waits on it
            Offstage(
              offstage: finding,
              child: ExcludeFocus(
                excluding: finding,
                child: Spotlight(key: _page, spot: ready ? widget.initialSpot : null, child: body),
              ),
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
