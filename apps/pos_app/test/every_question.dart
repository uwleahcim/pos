part of 'every_box.dart';

/// Every other box of the app: the questions asked before something is thrown away, the small boxes a name or a
/// number is typed in, and what opens on a page that is itself two taps down. They are opened as a finger opens
/// them and drawn on fewer devices than the [boxes]: on a phone, and on the smallest one with large type, upright
/// and on its side, where a box has the least room (docs/one-look.md, "Every screen is drawn in every look and
/// size").

/// Prices kept for a day (docs/prices-ahead.md), with [waiting] waiting, [ran] over and [fresh] in the boxes of the
/// page behind.
Scene _ahead(
  String name,
  Future<void> Function(WidgetTester tester) then, {
  required String shows,
  List<Map<String, dynamic>> Function()? waiting,
  List<Map<String, dynamic>> Function()? ran,
  List<PriceToKeep> fresh = const [],
  bool unsaved = false,
}) => Scene(
  name,
  (t) => PricesAheadScreen(
    api: t.api,
    token: () => adminToken,
    fresh: fresh,
    revision: 7,
    unsaved: () => unsaved,
    now: ahead.now,
  ),
  fill: (hub) => hub
    ..pricesAhead = [...?waiting?.call()]
    ..pricesRan = [...?ran?.call()]
    ..pricesRevision = 12,
  then: then,
  shows: shows,
);

/// Scrolls [list] to its end. (Not with a finger: that stretches it there, and it takes a moment to come back.)
Future<void> _toTheEnd(WidgetTester tester, Finder list) async {
  final at = tester.state<ScrollableState>(find.descendant(of: list, matching: find.byType(Scrollable)).first).position;
  while (at.pixels < at.maxScrollExtent) {
    at.jumpTo(at.maxScrollExtent);
    await tester.pump();
  }
  await rest(tester);
}

/// Picks the day with the number [day] in the calendar that [button] opens.
Future<void> _pickDay(WidgetTester tester, String button, int day) async {
  await _press(tester, button);
  await _tap(tester, find.text('$day'));
  await _tap(tester, find.text('OK'));
}

/// The deliveries of a manager, who may send one to Shipday, take it back and mark it.
Scene _deliveries(
  String name,
  void Function(Hub hub) fill,
  Future<void> Function(WidgetTester tester) then, {
  required String shows,
}) => Scene(
  name,
  (t) {
    t.session.staff = both.manager;
    return DeliveriesScreen(
      api: t.api,
      outbox: t.outbox,
      session: t.session,
      roster: const Roster([drivers.tom, drivers.wei]),
      onOpen: (_) async {},
      now: theNight,
    );
  },
  fill: (hub) {
    hub
      ..withDrivers()
      ..keepsStages = true;
    fill(hub);
  },
  then: then,
  shows: shows,
);

/// The dishes a week sold, for a manager who may set what each costs and is sold at.
Scene _dishSold(String name, String button, {required String shows}) => Scene(
  name,
  (t) => DishesScreen(api: t.api, token: adminToken, now: () => sold.at(21), edits: true),
  fill: (hub) => hub
    ..dishes = {sold.theWeek: apart.apartWeek(), '': sold.today()}
    ..foodCost = aims.kept()
    ..adminMenu = costing.menu(),
  then: (tester) async {
    await _press(tester, 'dish-row:GTC');
    await _press(tester, button);
  },
  shows: shows,
);

/// Keys and connections on a hub that has every key and two accounts with GloriaFood.
Scene _hubKeys(String name, String button, {required String shows, Future<void> Function(WidgetTester)? then}) => Scene(
  name,
  (t) => HubKeysScreen(
    api: t.api,
    token: adminToken,
    keys: HubKeys.fromJson(t.hub.hubKeysSaid()),
    clock: () => DateTime.fromMillisecondsSinceEpoch(t.hub.keysAtMs),
  ),
  fill: (hub) {
    hub
      ..hubKeys = {for (final name in hub.hubKeys!.keys) name: Hub.hubKey(name)}
      ..onlineAccounts = [
        {'id': 'a1', 'name': 'China Sky catering', 'test': true},
      ]
      ..accountKeys['a1'] = Hub.hubKey('online:a1')
      ..pushDevices = ['Mikes-iPhone', 'Host-stand-iPad-by-the-door'];
    ways.texting(hub, address: 'orders.example.com', on: true);
  },
  then: (tester) async {
    await _press(tester, button);
    await then?.call(tester);
  },
  shows: shows,
);

/// The conversation with Pat, whose last text carries [types]; a tap on [part] opens the box.
Scene _carried(
  String name,
  List<String> types,
  String part, {
  required String shows,
  required void Function(Hub hub) and,
  Future<void> Function(WidgetTester tester)? then,
}) => Scene(
  name,
  (t) => TextsScreen(api: t.api, staffId: 's1', device: 't1', open: texts.pat, nowMs: () => t.hub.clockNow),
  fill: files.carrying(types, words: 'Our catering order', and: and),
  then: (tester) async {
    await _press(tester, part);
    await then?.call(tester);
  },
  shows: shows,
);

/// The sales of a week with shifts, for a manager.
Scene _hours(String name, Future<void> Function(WidgetTester tester) then, {required String shows}) => Scene(
  name,
  (t) => TimeClockScreen(api: t.api, token: adminToken, device: 't1', now: () => DateTime(2026, 11, 16, 20)),
  fill: (hub) => hub
    ..timeClock = clock.clockOn()
    ..clockNow = tonightAt(20)
    ..shifts.add(clock.shift('a1', 's1', longGuest, 'server', tonightAt(11), outMs: tonightAt(15, 30))),
  then: then,
  shows: shows,
);

Widget _layouts(Terminal t) => PrintLayoutsScreen(api: t.api, token: adminToken);

/// An editor of the menu in which a price was changed and not saved.
Future<void> _changeAPrice(WidgetTester tester) async {
  await _press(tester, 'editor-row:item:GTC');
  await _bring(tester, _key('GTC:quart/price'));
  await tester.enterText(_key('GTC:quart/price'), '18.95');
  await rest(tester);
}

/// The menu saved by somebody else between the reading of it and a save from here.
Scene _savedElsewhere() {
  late Hub hub;
  return _editor(
    'a menu somebody else saved meanwhile',
    (tester) async {
      await _changeAPrice(tester);
      hub.adminMenu = {...hub.adminMenu!, 'revision': 8};
      await _tap(tester, find.byIcon(Icons.save));
    },
    also: (it) => hub = it,
    shows: 'Someone else saved the menu',
  );
}

final questions = <Scene>[
  // on a check, the floor and the deliveries
  Scene(
    'the choices of a dish that comes with another',
    (t) => opensBox(
      (_) => DishChoicesSheet(
        api: t.api,
        option: ItemDetail.fromJson(fixture('item_c5')).groups.first.options
            .firstWhere((option) => option.optionId == 'entree_slot:gtc'),
        kitchenNotes: const ['Rush', 'Split for 2'],
      ),
    ),
    then: openBox,
    shows: 'Note to the kitchen',
  ),
  Scene(
    'the change to hand back',
    (t) => _opens(
      (context) => unawaited(
        showChange(
          context,
          outbox: t.outbox,
          paid: payOp(
            const PayChoice(method: 'cash', tendered: '2000.00'),
            paymentId: 'p1',
            due: '710.71',
            by: 'Amy',
          ),
        ),
      ),
    ),
    then: openBox,
    shows: r'Change $1,289.29',
  ),
  Scene(
    'an order from the website, whole',
    (t) => _toGo(t, id: 'w1'),
    fill: (hub) => hub.orders.add(
      web.website(
        'w1',
        name: longGuest,
        store: 'China Sky catering',
        test: true,
        payment: 'CASH',
        note:
            'No onions in anything please, my son is allergic. Ring the bell on the left, not the one beside the door: '
            'that one is the neighbor.',
      ),
    ),
    then: (tester) => _press(tester, 'online-strip'),
    shows: 'Customer wrote',
  ),
  Scene(
    "a bag's name",
    (t) => _toGo(t, id: 'o1'),
    fill: (hub) => hub
      ..orders.add(bags.linda({'L1': bags.toGoLine('Egg roll', bag: 1)}, names: {'1': 'Office'}))
      ..check = {
        ...platters(),
        'lines': [
          {'line_id': 'L1', 'name': 'Egg roll', 'qty': 1, 'total': '5.00'},
        ],
        'bags': true,
      },
    then: (tester) async {
      await checkTab(tester);
      await _tap(tester, find.byTooltip('Change what this bag is called'));
    },
    shows: 'Prints on the tickets',
  ),
  Scene(
    'an order to go that nobody can say the price of',
    (t) => checkOf(t, 't2', listed: true),
    fill: (hub) {
      evening(hub);
      hub.failsOn.add('/orders/t2/check');
    },
    service: true,
    then: (tester) => _press(tester, 'action:Pay & send'),
    shows: 'Send it without taking money?',
  ),
  _onCheck(
    'a dish the kitchen has, taken off',
    (tester) => _press(tester, 'bin-L1'),
    fill: (hub) => hub.voids = null, // (one that asks for no reason, as a hub from before the reasons)
    shows: 'Keep it',
  ),
  Scene(
    'the sales tax charged again',
    theCheck,
    fill: (hub) {
      evening(hub);
      hub.check = {...longCheck(), 'exempts': true, 'tax_exempt': exempt.marked()['tax_exempt']};
    },
    then: (tester) async {
      await checkTab(tester);
      await _press(tester, 'tax-exempt-row');
    },
    shows: 'Charge sales tax again?',
  ),
  Scene(
    'a party that joins a table',
    theOrders,
    fill: (hub) {
      evening(hub);
      hub
        ..clockNow = wait.seven
        ..parties = [Hub.waitParty('p1', longGuest, 12, atMs: wait.seven)];
    },
    then: (tester) async {
      await _press(tester, 'waitlist-open');
      await _press(tester, 'party-seat:p1');
      await _tap(tester, find.text('A8'));
    },
    shows: 'join the table?',
  ),
  _deliveries(
    'a delivery Shipday has, delivered',
    (hub) => hub
      ..orders.add(drivers.bag('t1', 14, driver: drivers.tom))
      ..shipday = both.stands([Hub.shipdayOrder(7001, '1270166229', check: Hub.shipdayCheck('t1', 14))]),
    (tester) => _press(tester, 'delivered-t1'),
    shows: 'Delivered?',
  ),
  _deliveries(
    'a delivery sent to Shipday',
    (hub) => hub
      ..shipday = sending.sending()
      ..orders.addAll(sending.checksOf(sending.sending())),
    (tester) => _press(tester, 'shipday-send-o-14'),
    shows: 'Send to Shipday?',
  ),
  _deliveries(
    'a delivery taken back from its driver',
    (hub) => hub.shipday = shipday.evening(),
    (tester) => _press(tester, 'shipday-take-7002'),
    shows: 'Take it back from ',
  ),
  _deliveries('a delivery marked delivered', (hub) => hub.shipday = shipday.evening(), (tester) async {
    await _press(tester, 'shipday-mark-7003');
    await _press(tester, 'shipday-step-ALREADY_DELIVERED');
  }, shows: 'Mark it delivered?'),

  // signing in and out, and the time clock
  Scene(
    'a PIN from the guide',
    (t) => SignInScreen(session: t.session, settings: t.settings, camera: NoCamera()),
    fill: (hub) => hub.guidePinsOff = guide.said,
    then: (tester) async {
      for (var n = 0; n < 4; n++) {
        await _tap(tester, find.widgetWithText(FilledButton, '9'));
      }
    },
    shows: 'That PIN is from the guide',
  ),
  Scene(
    'the time clock of whoever types a PIN',
    theOrders,
    fill: (hub) {
      evening(hub);
      hub
        ..timeClock = clock.clockOn()
        ..clockNow = tonightAt(20)
        ..shifts.add(clock.shift('a1', 's2', 'Ben', 'bartender', tonightAt(16)));
    },
    then: (tester) async {
      await _tap(tester, find.byTooltip('More'));
      await _tap(tester, find.text('Time clock'));
      await tester.enterText(_key('clock-pin'), '2222');
      await rest(tester);
    },
    shows: 'Clock out',
  ),
  _hours('a shift taken off', (tester) async {
    await _press(tester, 'shift:a1');
    await _press(tester, 'shift-take-off');
  }, shows: 'Take off '),
  _hours('a shift added', (tester) => _press(tester, 'shift-add'), shows: 'Add a shift'),

  // texts, and what they carry
  _carried(
    'the words of a file in a text',
    ['text/plain'],
    'text-words:t1/0',
    and: (hub) => hub.textCards['t1/0'] = {
      'is': 'words',
      'words': 'For Saturday at 6:\n12 egg rolls\n4 lo mein, two without shrimp\n2 trays of General Tso, not spicy',
      'more': true,
    },
    shows: 'two without shrimp',
  ),
  _carried(
    'the sheets of a file in a text',
    [office.excel],
    'text-sheet:t1/0',
    and: (hub) => hub.textCards['t1/0'] = office.prices,
    shows: 'Beef with broccoli',
  ),
  _carried(
    'the pages of a file in a text',
    ['application/pdf'],
    'text-pages:t1/0',
    and: (hub) {
      hub.textCards['t1/0'] = {'is': 'pages', 'pages': 2, 'more': 3};
      hub.textMade['t1/0/page'] = texts.dot;
      hub.textMade['t1/0/page/2'] = texts.dot;
    },
    then: (tester) => _toTheEnd(tester, _key('text-pages-large')), // (it is under two sheets of paper)
    shows: 'more pages are not shown',
  ),
  Scene(
    'a video no player here can play',
    (t) => opensBox((_) => TextVideoDialog(mp4: Uint8List(8), folder: () => throw const FileSystemException('full'))),
    then: openBox,
    shows: 'could not play the video',
  ),
  Scene(
    'a picture in a text',
    (t) => TextsScreen(api: t.api, staffId: 's1', device: 't1', open: texts.pat, nowMs: () => t.hub.clockNow),
    fill: (hub) {
      files.carrying(['image/jpeg'], words: 'Is this what we had?')(hub);
      hub.textPictures['t1/0'] = texts.dot;
    },
    then: (tester) => _press(tester, 'text-picture:t1/0'),
    shows: 'Is this what we had?',
  ),

  // Location
  _location(
    'a person taken off the staff',
    'staff-list',
    then: (tester) async {
      await _press(tester, 'person:s1');
      await _press(tester, 'person-remove');
    },
    shows: 'off the staff?',
  ),
  Scene(
    'a face enrolled',
    (t) => opensBox(
      (_) => FaceEnrollDialog(
        api: t.api,
        token: adminToken,
        staff: const StaffEntry(staffId: 's2', name: longGuest, role: 'bartender'),
        camera: faces.FrameCamera(),
        device: 't1',
      ),
    ),
    then: openBox,
    shows: 'of 5 views',
  ),
  _location(
    "a screen's key taken back",
    'screens',
    fill: (hub) => hub.screensKept = [Hub.onScreens('s1', 'ipad1'), Hub.onScreens('s2', 'Host-stand-iPad-by-the-door')],
    then: (tester) => _press(tester, 'revoke:s2'),
    shows: "'s key?",
  ),
  Scene(
    "the hub's authority forgotten",
    (t) {
      t.settings.hubAuthority = HubAuthority.fromJson(Hub.tls);
      return SettingsScreen(settings: t.settings, api: t.api);
    },
    fill: everything,
    then: (tester) => _press(tester, 'forget-authority'),
    shows: "Forget the hub's authority?",
  ),
  _hubKeys('a key removed', 'key-maps-remove', shows: 'Remove this key?'),
  _hubKeys('an account with GloriaFood removed', 'key-online:a1-remove', shows: 'Remove this account?'),
  _hubKeys('a map tried with an address', 'key-maps-try', shows: 'Try it with an address'),
  _hubKeys('the texts tried with a number', 'key-texts-try', shows: 'Try it with a text'),
  _hubKeys('which screen gets the test', 'key-push_apple-try', shows: 'Which screen gets the test?'),
  _hubKeys('how texts come at once', 'texts-way-how', shows: 'Setting up instant delivery and pictures'),
  _hubKeys(
    'a new address for the texts',
    'texts-way-more',
    then: (tester) => _press(tester, 'texts-way-again'),
    shows: 'Make a new address?',
  ),
  _hubKeys(
    'texts that come at once, turned off',
    'texts-way-more',
    then: (tester) => _press(tester, 'texts-way-off'),
    shows: 'Turn it off?',
  ),
  Scene(
    'which size of a dish for points',
    (t) => LocationSettingsScreen(api: t.api, token: adminToken, device: 't1'),
    fill: everything,
    then: (tester) async {
      await _press(tester, 'points');
      await _press(tester, 'points-reward-add');
      await tester.enterText(_key('dish-finder-typed'), 'tso');
      await rest(tester);
      await _press(tester, 'dish-found:GTC:pint');
    },
    shows: 'Any size, for the same points',
  ),
  _location(
    'leaving what was not saved',
    'restaurant-details',
    then: (tester) async {
      await tester.enterText(_key('restaurant-name'), 'China Sky');
      await rest(tester);
      await tester.binding.handlePopRoute();
      await rest(tester);
    },
    shows: 'Leave without saving?',
  ),
  Scene(
    'stations that print together',
    (t) => PrintersScreen(api: t.api, token: adminToken),
    fill: (hub) {
      const more = ['Dim sum', 'Hot line', 'Cold line', 'Sushi bar', 'Roasted meats', 'Noodles and soup', 'Dessert'];
      hub
        ..printers = tickets.printers(tickets: 'each')
        ..stations = {
          ...tickets.stations,
          'stations': [
            ...tickets.stations['stations']! as List<dynamic>,
            for (final (n, name) in more.indexed) station('more$n', name, dishes: 10, printer: 'line'),
          ],
        };
      ((hub.printers['printers'] as List).first as Map<String, dynamic>)['stations'] = [
        'wok1',
        'wok2',
        'fryer',
        for (var n = 0; n < more.length; n++) 'more$n',
      ];
    },
    then: (tester) => _press(tester, 'printer-group-add:line'),
    shows: 'Print together',
  ),
  Scene(
    'what goes in a column of a ticket',
    _layouts,
    then: (tester) async {
      await _press(tester, 'layout-element-add');
      await _press(tester, 'add-kind:grid_row');
      await _tap(
        tester,
        find.byWidgetPredicate(
          (w) => switch (w.key) {
            ValueKey<String>(:final value) => value.startsWith('cell-pick:'),
            _ => false,
          },
        ),
      );
    },
    shows: 'New element in this column',
  ),
  Scene(
    'a logo for the papers',
    _layouts,
    then: (tester) async {
      await _press(tester, 'layout-element-add');
      await _press(tester, 'add-kind:logo');
    },
    shows: 'Add monochrome logo',
  ),
  Scene(
    'a layout named another way',
    _layouts,
    then: (tester) async {
      await _press(tester, 'layout-profile-add');
      await tester.enterText(_key('new-profile-name'), 'Sushi rush ticket');
      await _press(tester, 'new-profile-save');
      await _press(tester, 'layout-profile-menu');
      await _tap(tester, find.text('Rename profile…'));
    },
    shows: 'Rename profile',
  ),
  Scene(
    "a new room's name",
    (t) => FloorEditorScreen(api: t.api, token: adminToken),
    then: (tester) => _press(tester, 'add-room'),
    shows: 'New room',
  ),
  Scene(
    'the floor plan as it came',
    (t) => FloorEditorScreen(api: t.api, token: adminToken),
    fill: (hub) => hub.floorDrawn = fixture('floor'),
    then: (tester) async {
      await _press(tester, 'floor-more');
      await _press(tester, 'floor-put-back');
    },
    shows: 'Put back the original plan?',
  ),

  // the menu editor
  _editor('a new station', (tester) async {
    await _press(tester, 'editor-row:item:GTC');
    await _tap(tester, find.textContaining("Category's station"));
    await _tap(tester, find.text('A new station…'));
  }, shows: 'New station'),
  _editor('options for a whole category', (tester) async {
    await _press(tester, 'editor-row:category:mains');
    await _press(tester, 'mains/add-group');
  }, shows: 'Ask for which options?'),
  _editor('a choice that prints at another station too', (tester) async {
    await _tap(tester, find.text('Option groups'));
    await _tap(tester, find.text('Rice'));
    await _press(tester, 'rice:white/routes');
  }, shows: 'also prints the dish at'),
  _editor('a dish deleted', (tester) async {
    await _press(tester, 'editor-row:item:GTC');
    await _tap(tester, find.text('Delete this dish'));
  }, shows: 'It goes from every menu'),
  _editor(
    "what is wrong with the menu",
    (tester) => _tap(tester, find.text('Show')),
    also: (hub) => hub.adminMenu = {
      ...hub.adminMenu!,
      'warnings': [
        {
          'code': 'no_station',
          'message': "General Tso's Chicken (Quart) has no station: it prints on the first printer",
        },
        {'code': 'no_choice', 'message': 'Rice asks for one choice and none of its options is on sale'},
      ],
    },
    shows: 'Warnings',
  ),
  _editor('a menu with nothing wrong', (tester) async {
    final words = find.text('Check');
    await _tap(tester, words.evaluate().isEmpty ? find.byTooltip('Check') : words);
  }, shows: 'Nothing stops a save.'),
  _savedElsewhere(),
  _editor('a menu read again over what was typed', (tester) async {
    await _changeAPrice(tester);
    await _tap(tester, find.byTooltip('Reload'));
  }, shows: 'Reload without saving?'),
  Scene(
    'prices put back',
    (t) => PriceChangesScreen(api: t.api, token: adminToken, now: ahead.now),
    fill: (hub) => hub
      ..priceChanges = [back.raised(), back.weekBefore()]
      ..priceRevision = 12,
    then: (tester) => _press(tester, 'price-save-back:17'),
    shows: 'Put back',
  ),
  Scene(
    'prices that cannot be put back',
    (t) => PriceChangesScreen(api: t.api, token: adminToken, now: ahead.now, unsaved: () => true),
    fill: (hub) => hub
      ..priceChanges = [back.raised(), back.weekBefore()]
      ..priceRevision = 12,
    then: (tester) => _press(tester, 'price-save-back:17'),
    shows: 'OK',
  ),
  _ahead(
    'new prices for a day that has some',
    (tester) async {
      await _pickDay(tester, 'prices-ahead-day', 31);
      await _press(tester, 'prices-ahead-keep');
    },
    waiting: () => [starting.eveWaits()],
    fresh: adding.forgotten,
    shows: 'already waits for',
  ),
  _ahead(
    'new prices for a day that has two sets',
    (tester) async {
      await _pickDay(tester, 'prices-ahead-day', 31);
      await _press(tester, 'prices-ahead-keep');
      await _press(tester, 'prices-add-yes');
    },
    waiting: () => [starting.eveWaits(), adding.beerWaits()],
    fresh: adding.forgotten,
    shows: 'Add to which prices?',
  ),
  _ahead(
    'prices that ran, kept again',
    (tester) async {
      await _press(tester, again.ranRow);
      await _press(tester, again.again);
    },
    ran: () => [again.thanksgiving(), again.halloween()],
    shows: 'Keep',
  ),
  _ahead(
    'prices that run, ended now',
    (tester) => _press(tester, 'prices-ahead-now:9'),
    waiting: () => [ending.weekBack()],
    shows: 'End now',
  ),
  _ahead(
    'the last day of prices that wait',
    (tester) => _press(tester, 'prices-ahead-last:7'),
    waiting: () => [lastly.eve()],
    shows: 'Another day',
  ),
  _ahead(
    'a name for prices that wait',
    (tester) => _press(tester, 'prices-ahead-name:7'),
    waiting: () => [
      {...lastly.eve(), 'name': "New Year's Eve"},
    ],
    shows: 'No name',
  ),
  _ahead(
    'one price that waits',
    (tester) => _press(tester, 'prices-ahead-line:3:1'),
    waiting: () => [changing.newYear()],
    shows: 'Take out',
  ),
  _ahead(
    'prices that wait, taken back',
    (tester) => _press(tester, 'prices-ahead-back:3'),
    waiting: () => [ahead.newYear()],
    shows: 'Take these prices back?',
  ),
  _ahead(
    'prices that cannot be ended now',
    (tester) => _press(tester, 'prices-ahead-now:9'),
    waiting: () => [ending.weekBack()],
    unsaved: true,
    shows: 'OK',
  ),

  // the reports and the notes
  Scene(
    "a picture in a check's history",
    (t) => CheckHistoryScreen(api: t.api, token: adminToken, orderId: 'o1'),
    fill: (hub) => hub
      ..histories = {'o1': past.dinner()}
      ..eventPhotos['ph-sent'] = past.picture
      ..eventPhotos['ph-void'] = past.picture,
    then: (tester) => _press(tester, 'history-photo:4'),
    shows: 'Close',
  ),
  _dishSold("a dish's own food cost", 'dish-aim:GTC', shows: 'Its own food cost'),
  _dishSold('what each size of a dish costs', 'dish-cost:GTC', shows: 'Quart'),
  _dishSold('what each size of a dish is sold at', 'dish-price:GTC', shows: 'Quart'),
  Scene(
    'a contest taken away',
    (t) => ContestsScreen(
      api: t.api,
      device: 't1',
      token: adminToken,
      edits: true,
      now: () => DateTime(2026, 11, 16, 16, 2),
    ),
    fill: contests.maiTais,
    then: (tester) => _press(tester, 'contest-away:mai-tai-month'),
    shows: 'It is gone from every screen',
  ),
  Scene(
    'a note for the shift taken down',
    (t) => ShiftNotesScreen(api: t.api, device: 't1', token: adminToken, now: theNight),
    fill: (hub) => hub.shiftNotes = [notes.note('n1', 'Out tonight: lobster. Push the duck, we have twelve.')],
    then: (tester) => _press(tester, 'note-down:n1'),
    shows: 'Take this note down?',
  ),
  Scene(
    "a page of the manager's log struck out",
    (t) => LogbookScreen(api: t.api, token: adminToken, device: 't1', now: theNight),
    fill: (hub) => hub.logbook = notes.fiveEntries(),
    then: (tester) => _press(tester, 'log-strike:e4'),
    shows: 'Strike this entry out?',
  ),
  Scene(
    'waste struck out',
    (t) => WasteScreen(api: t.api, staffId: 's3', token: adminToken, now: theNight),
    fill: waste.night,
    then: (tester) async {
      await _tap(tester, find.text('Entries'));
      await _press(tester, 'waste-strike:w3');
    },
    shows: 'Strike this out?',
  ),
  Scene(
    'who paid a check',
    _guests,
    fill: (hub) => hub
      ..guests = guests.year()
      ..guestDetails = {guests.linda: paid.lindaAtTables()}
      ..paidChecks = paid.noted(),
    then: (tester) async {
      await _press(tester, 'guest-row:${guests.linda}');
      await _press(tester, 'guest-visit-paid:${guests.linda}:w1');
    },
    shows: 'Who paid?',
  ),
];
