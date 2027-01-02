part of '../api.dart';

/// Worker: the `/menu/items` answer split into one JSON text per dish, under the name [PosApi.item] reads
/// it back by, with the menu revision the answer carries. Decoding ten megabytes and encoding each dish
/// again takes long enough to be felt, so it runs off the UI thread (`compute`).
(int, Map<String, String>) splitItems((String, String) bodyAndLocale) {
  final (body, locale) = bodyAndLocale;
  final json = jsonDecode(body) as Map<String, dynamic>;
  final items = (json['items'] as List).cast<Map<String, dynamic>>();
  return (
    json['revision'] as int? ?? 0,
    {for (final d in items) _itemName(d['item'] as String, d['entry_id'] as String?, locale): jsonEncode(d)},
  );
}

/// The menu: what the screens read of it and keep on the device, the price of a line, the 86 board, the
/// allergens, the food cost to aim for, and the menu editor.
mixin _MenuApi on PosTransport {
  /// The menus open now on this channel, in the given language, and the revision they were read at; the
  /// last ones read when nothing answers, with what was sold out until a time that is past on sale again.
  Future<(int, Menus)> menus({String channel = 'pos', String locale = 'en'}) async {
    (int, Menus) read(Map<String, dynamic> json) => (json['revision'] as int? ?? 0, Menus.fromJson(json));
    return _menusLast = await _repeated(
      '/menu',
      query: {'channel': channel, 'locale': locale},
      remember: 'menu:$channel:$locale',
      parseSaved: (json) => read(asOf(json, nowMs())),
      read,
    );
  }

  /// What [menus] gave last, from a hub or from the device: what a dish saved on the device is held against.
  (int, Menus)? _menusLast;

  /// [menus] as last read ([_held]): what the menu panel of a check shows from its first frame, while the
  /// hub is asked whether it still stands.
  (int, Menus)? menusHeld({String channel = 'pos', String locale = 'en'}) =>
      _held('/menu?${Uri(queryParameters: {'channel': channel, 'locale': locale}).query}');

  /// The sizes of which the last one is sold ([Menus.allSold]), by the menus as this device read them last.
  Set<String> get allSold => _menusLast?.$2.allSold ?? const {};

  /// Moves whenever a manager saves the menu: a screen showing the menu reloads when it does.
  Future<int> menuRevision() => _get('/menu/revision').read((json) => json['revision'] as int? ?? 0);

  /// A dish's sizes and choices; the saved ones when nothing answers (any size of the dish, if this entry
  /// was never read: the backend prices the line for real once it is back). The dishes are saved once for
  /// each time the menu is edited, and what runs out changes by the hour: a saved dish has its sizes and
  /// choices sold out as the menus last read say it.
  Future<ItemDetail> item(String itemId, {String? entryId, String locale = 'en'}) async {
    try {
      return await _repeated(
        '/menu/items/$itemId',
        ItemDetail.fromJson,
        query: _itemQuery(entryId, locale),
        remember: _itemName(itemId, entryId, locale),
        parseSaved: _kept,
      );
    } on ApiException catch (err) {
      if (err.status != null || cache == null) rethrow;
      final any = cache!.names('item:$itemId|').firstOrNull;
      final saved = any == null ? null : _asSaved(await cache!.get(any));
      if (saved == null) rethrow;
      return saved;
    }
  }

  /// A dish as a hub last gave it ([_held]).
  ItemDetail? _itemHeld(String itemId, String? entryId, String locale) =>
      _held('/menu/items/$itemId?${Uri(queryParameters: _itemQuery(entryId, locale)).query}');

  /// A dish as this device saved it with the menu ([prefetchItems]), without a word from a hub; null where the
  /// dishes it has are not those of the menu on the screen.
  Future<ItemDetail?> _itemSaved(String itemId, String? entryId, String locale) async {
    final (saved, shown) = (cache, menusHeld(locale: locale)?.$1);
    if (saved == null || shown == null || saved.itemsRevision(locale: locale) != shown) return null;
    return _asSaved(await saved.get(_itemName(itemId, entryId, locale)));
  }

  /// A dish as it was saved, with what the menus last read have sold out.
  ItemDetail _kept(Map<String, dynamic> saved) =>
      markedDish(ItemDetail.fromJson(saved), _menusLast?.$2.onSale ?? const {});

  /// A dish as this device saved it, or null where it can make nothing of the copy.
  ItemDetail? _asSaved(Map<String, dynamic>? saved) {
    try {
      return saved == null ? null : _kept(saved);
    } on Object {
      return null;
    }
  }

  static Map<String, String> _itemQuery(String? entryId, String locale) => {'entry': ?entryId, 'locale': locale};

  /// Saves every dish's sizes and choices, in one read, so a dish can still be configured when no backend
  /// answers: once per menu [revision] per device, since the cache keeps the revision whose dishes it has,
  /// however many screens ask (one read at a time; a second screen asking meanwhile gets the same read).
  /// With this menu that is 559 dishes and over ten megabytes, so the answer is split and encoded off the
  /// UI thread, and nothing is downloaded at all when the dishes of this revision are already here. Returns
  /// how many were saved; nothing without a cache.
  Future<int> prefetchItems({required int revision, String channel = 'pos', String locale = 'en'}) {
    final cache = this.cache;
    if (cache == null || cache.itemsRevision(channel: channel, locale: locale) == revision) return Future.value(0);
    return _prefetching ??= _prefetchItems(cache, channel, locale).whenComplete(() => _prefetching = null);
  }

  Future<int>? _prefetching;

  Future<int> _prefetchItems(ReadCache cache, String channel, String locale) async {
    final body = await _getText(
      '/menu/items',
      query: {'channel': channel, 'locale': locale},
      timeout: const Duration(seconds: 15),
    );
    final (int, Map<String, String>) split;
    try {
      split = await compute(splitItems, (body, locale));
    } on Object catch (err) {
      // not JSON, or not the dishes as this app reads them: a failure of the read like any other
      throw ApiException(hubUnreadable, status: 200, cause: err);
    }
    final (revision, items) = split;
    // A disk that takes no write: none kept, and the next load asks again.
    final kept = await cache.saveItems(items, revision: revision, channel: channel, locale: locale);
    return kept ? items.length : 0;
  }

  /// The backend's price for a configured line, before it is added.
  Future<Priced> price(LineRequest request) => _post('/menu/price', request.toJson()).read(Priced.fromJson);

  /// 86 a size or a choice ([Standing.today], back by itself once the night is over, or [Standing.stays],
  /// until somebody brings it back), or bring it back ([Standing.onSale]), and [also] the same way in the
  /// same moment: the other sizes of the dish, the same choice in other groups. With [left], a size that is
  /// on sale gets that number left instead: every one sold takes it down, one taken off a check gives it
  /// back, the hub marks it sold out at zero and the number clears overnight. Without it a number already
  /// there is taken off.
  Future<void> set86(String targetId, Standing standing, {List<String> also = const [], int? left, String? by}) =>
      _post('/menu/86', {
        'target_id': targetId,
        if (also.isNotEmpty) 'also': also,
        'status': standing == Standing.onSale ? 'available' : 'sold_out',
        if (standing == Standing.today) 'until': 'tonight',
        'remaining': ?(standing == Standing.onSale ? left : null),
        'by': ?by,
      });

  /// The 86 board: what is sold out, then every dish with a number left, the fewest first.
  Future<List<BoardRow>> board() => _get('/menu/86').read(
    (json) => [for (final row in json['items'] as List? ?? const []) BoardRow.fromJson(row as Map<String, dynamic>)],
  );

  /// The allergens the menu names, in its order: what a server picks from when a guest tells of an allergy.
  /// The last list read when nothing answers, so an allergy can still be noted (ADR 6). Null from a hub
  /// older than allergies on the order, which would refuse the operation: the screen then offers none.
  Future<List<Allergen>?> allergens() async {
    try {
      return await _repeated(
        '/menu/allergens',
        remember: 'allergens',
        (json) => [for (final a in json['allergens'] as List) Allergen.fromJson(a as Map<String, dynamic>)],
      );
    } on ApiException catch (err) {
      if (err.status == 404) return null;
      rethrow;
    }
  }

  /// [allergens] as last answered ([_held]): a check offers "Allergy" with them from its first frame.
  List<Allergen>? get allergensHeld => _held('/menu/allergens');

  // The food cost to aim for (docs/food-cost-aim.md). ------------------------------------------------------

  /// The percent of its price a dish may cost to make, read with the session of whoever may edit the menu
  /// or read the reports ([token]): the hub answers nobody else, and no ordering screen asks. Null from a
  /// hub older than it, where nothing is held against anything and no box is shown.
  Future<FoodCostAim?> foodCostAim(String token) async {
    try {
      return await _get('/settings/food_cost', headers: _bearer(token)).read(FoodCostAim.fromJson);
    } on ApiException catch (err) {
      if (err.status == 404) return null;
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) types the percent, or empties the box for none. The hub keeps
  /// what the categories have of their own; [withCategories] sends those of [aim] too, all of them, and
  /// the hub then keeps exactly those.
  Future<FoodCostAim> saveFoodCostAim(String token, FoodCostAim aim, {bool withCategories = false}) => _withFailover(
    (base) => _client.put(
      Uri.parse('$base/settings/food_cost'),
      headers: {'content-type': 'application/json', ..._bearer(token)},
      body: jsonEncode(aim.toJson(withCategories: withCategories)),
    ),
  ).read(FoodCostAim.fromJson);

  /// A manager (token from [adminSession]) gives the one dish with the code [dish] a food cost of its own to
  /// aim for, or with a null [percent] takes the dish's own away (docs/food-cost-aim.md, "A dish's number
  /// from Dishes sold"). Nothing else is said, and the hub changes nothing else of what it keeps: not the
  /// location's number, not a category's, not another dish's. The answer is all that it keeps. A hub older
  /// than this answers 404.
  Future<FoodCostAim> saveDishFoodCost(String token, String dish, int? percent) => _withFailover(
    (base) => _client.put(
      Uri.parse('$base/settings/food_cost/dish'),
      headers: {'content-type': 'application/json', ..._bearer(token)},
      body: jsonEncode({'dish': dish, 'aim_percent': percent}),
    ),
  ).read(FoodCostAim.fromJson);

  /// A manager (token from [adminSession]) gives the one category with the code [category] a food cost of
  /// its own to aim for, or with a null [percent] takes the category's own away (docs/food-cost-aim.md, "A
  /// category's number from Dishes sold"). Nothing else is said, and the hub changes nothing else of what it
  /// keeps: not the location's number, not another category's, not a dish's. The answer is all that it
  /// keeps. A hub older than this answers 404.
  Future<FoodCostAim> saveCategoryFoodCost(String token, String category, int? percent) => _withFailover(
    (base) => _client.put(
      Uri.parse('$base/settings/food_cost/category'),
      headers: {'content-type': 'application/json', ..._bearer(token)},
      body: jsonEncode({'category': category, 'aim_percent': percent}),
    ),
  ).read(FoodCostAim.fromJson);

  // Menu editor: a manager's PIN buys a token for an hour; every other call carries it. -----------------

  /// The whole menu by kind, its revision, and what the backend's checks find.
  Future<MenuCatalog> adminMenu(String token) =>
      _get('/admin/menu', headers: _bearer(token), timeout: const Duration(seconds: 15)).read(MenuCatalog.fromJson);

  /// Saves changes made from `revision`; 409 when someone saved since, 422 with `errors` when the menu
  /// would break. `dryRun` only checks. Hands back what the hub warns of in the menu as it stands then.
  Future<List<Problem>> saveMenu(
    String token,
    List<Map<String, dynamic>> changes, {
    required int revision,
    bool dryRun = false,
  }) => _post(
    '/admin/menu/changes',
    {'changes': changes, 'revision': revision, 'dry_run': dryRun},
    headers: _bearer(token),
    timeout: const Duration(seconds: 15),
  ).read((json) => problemsFrom(json['warnings']));

  /// The menu's saves in words, newest first (docs/menu-editor-look.md): a page of them, or the page before the save
  /// numbered [before]. 404 from a hub older than it.
  Future<MenuHistory> menuHistory(String token, {int? before}) => _get(
    '/admin/menu/history',
    query: {'before': ?before?.toString()},
    headers: _bearer(token),
  ).read(MenuHistory.fromJson);

  /// The prices that saves of the menu changed, newest first (docs/price-changes.md): the last [saves] of
  /// them, with every price before and after. 404 from a hub older than the list.
  Future<PriceChanges> priceChanges(String token, {int saves = 20}) => _get(
    '/admin/menu/price-changes',
    query: {'saves': '$saves'},
    headers: _bearer(token),
  ).read(PriceChanges.fromJson);

  /// Prints the prices one save changed, by the number the list gives the save ([PriceSave.save]), at
  /// [printer] (the one this screen keeps for its bills, by id) or, without one, where the location's bills
  /// print. Returns the name of the printer it was sent to. 409 with a `message` when the location has no
  /// printer, 404 when the save is not in the list any more.
  Future<String> printPriceChanges(String token, int save, {String? printer}) => _post(
    '/admin/menu/price-changes/print',
    {'save': save, 'printer': ?printer},
    headers: _bearer(token),
    timeout: const Duration(seconds: 6),
    once: true,
  ).read(_printedAt);

  /// Puts the old prices of one save back on the menu (docs/price-changes.md, "Put the old prices back"),
  /// by the number the list gives the save ([PriceSave.save]), as one save by whoever is signed in.
  /// [prices] is every line this screen showed would go back ([PriceSave.backs]) and [revision] the menu's
  /// as the list said it ([PriceChanges.revision]): the hub puts exactly those on the menu, or nothing.
  /// Returns the list as the hub reads it afterwards and how many prices went back. 409 without a
  /// `message` where the menu was saved since, 409 with one for the start of a stretch of days whose end
  /// still waits, 422 with one where nothing would go back, 404 `no_such_save` for a save that is not in the
  /// list any more, and 404 or 405 without that word from a hub older than this.
  ///
  /// Sent once: a hub that took it and did not answer may have put them back, so no other is asked and the
  /// screen says that they may have been put back ([ApiException.unsure]), never that they were not.
  Future<PutBack> putPricesBack(String token, int save, {required int revision, required List<PriceToKeep> prices}) =>
      _post(
        '/admin/menu/price-changes/$save/back',
        {
          'revision': revision,
          'prices': [for (final price in prices) price.toJson()],
        },
        headers: _bearer(token),
        timeout: const Duration(seconds: 15),
        once: true,
      ).read(PutBack.fromJson);

  /// The new prices that wait for their day (docs/prices-ahead.md), the soonest day first, each with every
  /// price as the menu has it now and as it will be. 404 from a hub older than prices kept for a day.
  Future<PricesAhead> pricesAhead(String token) =>
      _get('/admin/menu/prices-ahead', headers: _bearer(token)).read(PricesAhead.fromJson);

  /// Keeps [prices] to start on [day] ("2027-01-01"). The menu is not changed: until the day everything
  /// rings as it does, and on it the hub puts the prices on the menu by itself. With [last] (that day or one
  /// after it) they are kept for the days up to it, and the prices the menu has when they start come back by
  /// themselves the day after; a hub older than a last day keeps them without one, and the list it answers
  /// says none. With [name] ("New Year's Eve") every list says it beside their days; a hub older than names
  /// keeps them without one, and the list it answers says none. [revision] is the menu's as the editor
  /// read it. Returns the sets that wait, the new one among them. Sent once: prices kept twice
  /// would be refused the second time as waiting already. 422 with a `message` for a day that is not after
  /// today, a price that is none and a set with no new price in it; 409 with a `message` where one of them
  /// waits for a new price already, and 409 without one when the menu was saved since [revision].
  Future<PricesAhead> keepPricesAhead(
    String token, {
    required String day,
    String? last,
    String? name,
    required List<PriceToKeep> prices,
    required int revision,
  }) => _post(
    '/admin/menu/prices-ahead',
    {
      'day': day,
      'last': ?last,
      'name': ?name,
      'prices': [for (final price in prices) price.toJson()],
      'revision': revision,
    },
    headers: _bearer(token),
    timeout: const Duration(seconds: 15),
    once: true,
  ).read(PricesAhead.fromJson);

  /// Changes a set that waits, by the number the list gives it ([PricesAheadSet.id]): the day it starts
  /// ([day], "2027-01-02"; left out, the day stays), its last day ([last]: a day, or "none" for none, so that
  /// its prices stay; left out, as it was) and of its prices the ones in [prices], each the new price that
  /// is to wait or, with none, taken out of the set. The menu is not changed. Returns the sets
  /// that wait, the changed one among them. 422 with a `message` for a day that will not do, a price that
  /// is none or of something the set has no price for, and a change that would leave the set empty; 409
  /// with a `message` once its prices are on the menu, 404 for a set that waits no longer, 405 from a hub
  /// older than this.
  ///
  /// Sent once: a hub that took it and did not answer may have changed the set, so no other is asked and
  /// the screen says that it may have been changed ([ApiException.unsure]), never that it was not. Asked
  /// again by hand, the hub answers what changes nothing as done.
  Future<PricesAhead> changePricesAhead(
    String token,
    int id, {
    String? day,
    String? last,
    List<WaitingPrice> prices = const [],
  }) => _withFailover(
    (base) => _client.put(
      Uri.parse('$base/admin/menu/prices-ahead/$id'),
      headers: {'content-type': 'application/json', ..._bearer(token)},
      body: jsonEncode({
        'day': ?day,
        'last': ?last,
        'prices': [for (final price in prices) price.toJson()],
      }),
    ),
    timeout: const Duration(seconds: 15),
    once: true,
  ).read(PricesAhead.fromJson);

  /// Names a set of prices kept for a day, by the number the list gives it ([PricesAheadSet.id]), or with no
  /// [name] takes its name away: for one that waits and for one whose days are over alike. A name is a
  /// label: no price and no day changes. The prices that come back after a stretch of days share the name
  /// of that stretch, so naming either names both. Returns the list as the hub reads it now, what ran
  /// with it. 422 with a `message` for a name that is too long, 404 `no_such_set` for a set that was taken
  /// back, and 404 or 405 without that word from a hub older than names.
  ///
  /// Asked again where no answer came: the same name a second time changes nothing.
  Future<PricesAhead> namePricesAhead(String token, int id, String? name) => _withFailover(
    (base) => _client.put(
      Uri.parse('$base/admin/menu/prices-ahead/$id/name'),
      headers: {'content-type': 'application/json', ..._bearer(token)},
      body: jsonEncode({'name': name}),
    ),
    timeout: const Duration(seconds: 15),
  ).read(PricesAhead.fromJson);

  /// Takes a set back before its day, by the number the list gives it ([PricesAheadSet.id]): it never
  /// starts. Returns the sets that still wait. 409 with a `message` once its prices are on the menu, 404
  /// for a set the hub does not keep.
  Future<PricesAhead> takePricesBack(String token, int id) =>
      _withFailover((base) => _client.delete(Uri.parse('$base/admin/menu/prices-ahead/$id'), headers: _bearer(token)))
          .read(PricesAhead.fromJson);

  /// Ends a stretch of days now, before its last day (docs/prices-ahead.md, "End holiday prices early"): the
  /// set of the prices that come back after it, by the number the list gives it ([PricesAheadSet.id]), is
  /// put on the menu at once, as a save by whoever is signed in. [prices] is every line this screen showed
  /// of that set ([PricesAheadSet.shown]) and [revision] the menu's as the list said it
  /// ([PricesAhead.revision]): the hub puts exactly those on the menu, or nothing. Returns the list as the
  /// hub reads it afterwards, what ran with it. 409 without a `message` where the menu was saved or the set
  /// changed since, 409 with one once the prices are on the menu, 422 with one where the menu has them
  /// already, 404 `no_such_set` for a set that was taken back, and 404 or 405 without that word from a hub
  /// older than this.
  ///
  /// Sent once: a hub that took it and did not answer may have ended them, so no other is asked and the
  /// screen says that they may have been ended ([ApiException.unsure]), never that they were not.
  Future<PricesAhead> endPricesNow(String token, int id, {required int revision, required List<PriceToKeep> prices}) =>
      _post(
        '/admin/menu/prices-ahead/$id/now',
        {
          'revision': revision,
          'prices': [for (final price in prices) price.toJson()],
        },
        headers: _bearer(token),
        timeout: const Duration(seconds: 15),
        once: true,
      ).read(PricesAhead.fromJson);

  /// Starts prices that wait for their first day now, before that day (docs/prices-ahead.md, "Start
  /// prices early"): the set, by the number the list gives it, is put on the menu at once, as a save by
  /// whoever is signed in. [prices] and [revision] are what this screen showed, as of [endPricesNow], and
  /// the hub puts exactly those on the menu, or nothing. Returns the list as the hub reads it afterwards.
  /// Answered as that call is, and 409 with a `message` of a set of prices that come back.
  ///
  /// Sent once, as that call is: a hub that took it and did not answer may have started them.
  Future<PricesAhead> startPricesNow(
    String token,
    int id, {
    required int revision,
    required List<PriceToKeep> prices,
  }) => _post(
    '/admin/menu/prices-ahead/$id/start',
    {
      'revision': revision,
      'prices': [for (final price in prices) price.toJson()],
    },
    headers: _bearer(token),
    timeout: const Duration(seconds: 15),
    once: true,
  ).read(PricesAhead.fromJson);

  /// Adds new prices to a set that waits for its first day (docs/prices-ahead.md, "Add to prices that
  /// wait"), by the number the list gives it, in place of keeping them as prices of their own for the same
  /// day: they start and end with the set, under its name. [day] and [last] are the set's days as this
  /// screen showed them, and [revision] the menu's as the editor read it: the hub adds to that set as it
  /// was shown, or nothing. The menu is not changed. Returns the sets that wait, the one added to among
  /// them. 409 with a `message` where the set's days were changed since, where one of the prices waits
  /// already, of prices that come back, and once the set's prices are on the menu; 409 without one when the
  /// menu was saved since [revision]; 422 with one for a price that is none and where none is new; 404
  /// `no_such_set` for a set that was taken back, and 404 without that word from a hub older than this.
  ///
  /// Sent once: a hub that took it and did not answer may have added them, and asked a second time it
  /// would refuse them as waiting already. The screen says that they may have been added
  /// ([ApiException.unsure]), never that they were not.
  Future<PricesAhead> addPricesAhead(
    String token,
    int id, {
    required String day,
    String? last,
    required List<PriceToKeep> prices,
    required int revision,
  }) => _post(
    '/admin/menu/prices-ahead/$id/prices',
    {
      'revision': revision,
      'day': day,
      'last': last,
      'prices': [for (final price in prices) price.toJson()],
    },
    headers: _bearer(token),
    timeout: const Duration(seconds: 15),
    once: true,
  ).read(PricesAhead.fromJson);

  /// Prints the prices of one set that waits, at [printer] (the one this screen keeps for its bills, by
  /// id) or, without one, where the location's bills print. Returns the name of the printer it was sent
  /// to. 409 with a `message` when the location has no printer, 404 when the set waits no longer.
  Future<String> printPricesAhead(String token, int id, {String? printer}) => _post(
    '/admin/menu/prices-ahead/print',
    {'id': id, 'printer': ?printer},
    headers: _bearer(token),
    timeout: const Duration(seconds: 6),
    once: true,
  ).read(_printedAt);
}

/// The name a dish is saved under on the device ([ReadCache]): its id, the menu entry it was opened from,
/// and the language.
String _itemName(String itemId, String? entryId, String locale) => 'item:$itemId|${entryId ?? ''}:$locale';
