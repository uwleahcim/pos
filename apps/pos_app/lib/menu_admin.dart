/// The menu as the editor holds it: every definition the backend sent, by kind and key, plus the edits made
/// since. Nothing is checked or saved here. `changes()` lists what differs, and the backend runs its own
/// checks on the whole menu before it saves anything.
library;

/// The kinds the editor writes, in the order the backend's catalog lists them.
const kinds = [
  'unit',
  'allergen',
  'station',
  'category',
  'item',
  'variant',
  'group',
  'word',
  'option',
  'attachment',
  'menu',
  'section',
  'entry',
  'ingredient',
  'override',
  'recipe',
];

/// A definition's key, the same way the backend names it (pos.menu.admin.KINDS).
String keyOf(String kind, Map<String, dynamic> row) => switch (kind) {
  'variant' || 'option' || 'section' || 'entry' || 'recipe' => row['id'] as String,
  'attachment' => '${row['owner_kind']}:${row['owner']}/${row['group']}',
  'override' => '${row['owner_kind']}:${row['owner']}/${row['allergen']}',
  _ => row['code'] as String,
};

/// The one-tap words on a choice whose price the menu sets, as the backend spells them, with the word the
/// order screen shows for each. "No" is not one of them: a choice left off costs nothing.
const pricedWords = {'extra': 'Extra', 'side': 'On the side', 'light': 'Light'};

/// What each word charges, as times the option's price, while the menu says nothing: the backend's standing
/// rule (Extra charges the option again).
const standingFactors = {'extra': 2.0, 'side': 1.0, 'light': 1.0};

/// The factors the editor offers for a word, with the short name on each button.
final factorChoices = <double, String>{0.5: '½×', 1.0: '1×', 1.5: '1½×', 2.0: '2×'};

/// A factor's button name: one of [factorChoices], or the number itself for one set some other way.
String factorName(double factor) => factorChoices[factor] ?? '${factorText(factor)}×';

/// A factor as the editor sends it: "2", "1.5".
String factorText(double factor) => factor == factor.roundToDouble() ? '${factor.round()}' : '$factor';

double? _factorOf(Object? stored) => stored == null ? null : double.tryParse('$stored');

/// A copy deep enough to edit without touching the original. Its words are the very words of the original, not
/// others that say the same: that makes it quick, and the two are quickly compared ([MenuCatalog.changes]).
Map<String, dynamic> copyRow(Map<dynamic, dynamic> row) => {
  for (final e in row.entries) e.key as String: _copied(e.value),
};

dynamic _copied(dynamic value) => switch (value) {
  final Map<dynamic, dynamic> fields => copyRow(fields),
  final List<dynamic> list => [for (final one in list) _copied(one)],
  _ => value,
};

class Problem {
  const Problem(this.code, this.message);
  factory Problem.fromJson(Map<String, dynamic> json) =>
      Problem(json['code'] as String? ?? '', json['message'] as String? ?? '');
  final String code;
  final String message;
}

List<Problem> problemsFrom(Object? list) => [
  for (final p in list as List? ?? const []) Problem.fromJson((p as Map).cast<String, dynamic>()),
];

class MenuCatalog {
  MenuCatalog({required this.revision, required Map<String, Map<String, Map<String, dynamic>>> rows})
    : _original = rows,
      _rows = {
        for (final kind in kinds) kind: {for (final e in (rows[kind] ?? const {}).entries) e.key: copyRow(e.value)},
      };

  factory MenuCatalog.fromJson(Map<String, dynamic> json) {
    final catalog = (json['catalog'] as Map).cast<String, dynamic>();
    return MenuCatalog(
      revision: json['revision'] as int? ?? 0,
      rows: {
        for (final kind in kinds)
          kind: {
            for (final raw in catalog[kind] as List? ?? const [])
              (raw as Map)['key'] as String: Map<String, dynamic>.from(raw)..remove('key'),
          },
      },
    )..warnings = problemsFrom(json['warnings']);
  }

  final int revision;
  final Map<String, Map<String, Map<String, dynamic>>> _original;
  final Map<String, Map<String, Map<String, dynamic>>> _rows;
  List<Problem> warnings = const [];

  /// The sizes by their dish, the options by their group and the places on the menus by the dish that stands there,
  /// each kind gone through once and kept until one of it comes or goes: a page asks about every dish of the menu,
  /// and looking through every size for each of them took a fifth of what a letter typed in the editor took. What
  /// one of these belongs to is never written into it again, so nothing moves from one list to another; the order
  /// within a list can change in place, and is made anew each time.
  final _lists = <String, Map<Object?, List<Map<String, dynamic>>>>{};

  List<Map<String, dynamic>> _listOf(String kind, String whose, String owner) {
    var lists = _lists[kind];
    if (lists == null) {
      lists = _lists[kind] = {};
      for (final row in all(kind)) {
        (lists[row[whose]] ??= []).add(row);
      }
    }
    return lists[owner] ?? const [];
  }

  /// The dishes, the sizes and the options of the whole menu in their order, each kind put in order once. What was
  /// moved in its place since is seen by looking over them, two neighbours at a time, which is quickly done;
  /// putting 539 dishes in order asks each of them for its place some twenty times.
  final _orders = <String, List<Map<String, dynamic>>>{};

  List<Map<String, dynamic>> _inOrder(String kind) {
    final rows = _orders[kind] ??= _sorted(all(kind));
    for (var i = 1; i < rows.length; i++) {
      if (_byOrder(rows[i - 1], rows[i]) > 0) return _orders[kind] = _sorted(rows);
    }
    return rows;
  }

  Map<String, dynamic>? get(String kind, String key) => _rows[kind]?[key];
  Iterable<Map<String, dynamic>> all(String kind) => _rows[kind]!.values;

  /// Adds or replaces a definition. Changing what its key is made of (an item's code) is a new definition:
  /// pass the key it had as `replacing` and the old one goes.
  void put(String kind, Map<String, dynamic> row, {String? replacing}) {
    final key = keyOf(kind, row);
    if (replacing != null && replacing != key) _rows[kind]!.remove(replacing);
    _rows[kind]![key] = row;
    _cameOrWent(kind);
  }

  void delete(String kind, String key) {
    _rows[kind]!.remove(key);
    _cameOrWent(kind);
  }

  void _cameOrWent(String kind) {
    _lists.remove(kind);
    _orders.remove(kind);
  }

  /// A definition as the hub had it when the menu was read, whatever was changed here since; null for one
  /// that is new. To read, never to change.
  Map<String, dynamic>? saved(String kind, String key) => _original[kind]?[key];

  bool isChanged(String kind, String key) => !_same(_rows[kind]![key], _original[kind]?[key]);

  /// What the backend needs to make its menu this one: a put for every new or changed definition, a delete
  /// for every one that went.
  List<Map<String, dynamic>> changes() => [
    for (final kind in kinds)
      if (_original[kind] ?? const <String, Map<String, dynamic>>{} case final was)
        for (final MapEntry(:key, value: now) in _rows[kind]!.entries)
          if (!_same(now, was[key])) {'kind': kind, 'op': 'put', 'data': now},
    for (final kind in kinds.reversed)
      for (final key in (_original[kind] ?? const {}).keys)
        if (!_rows[kind]!.containsKey(key)) {'kind': kind, 'op': 'delete', 'key': key},
  ];

  bool get dirty => changes().isNotEmpty;

  /// How many changes those are, as the Save button counts them, and the word that they were saved: one for
  /// each definition. A dish's place on a menu holds every price that menu has of its own for the dish, each
  /// typed in a box of its own: it counts one for each of them that is another, and one for the rest of it.
  int get changed => countOf(changes());

  /// [changed], of [changes] worked out already.
  int countOf(List<Map<String, dynamic>> changes) {
    Map<String, dynamic> without(Map<String, dynamic> entry) => {...entry}..remove('price_overrides');
    var count = 0;
    for (final change in changes) {
      final now = change['kind'] == 'entry' ? change['data'] as Map<String, dynamic>? : null;
      final was = now == null ? null : saved('entry', keyOf('entry', now));
      if (now == null || was == null) {
        count++; // (a dish put on a menu is one change, whatever it sells for there, and so is one taken off)
        continue;
      }
      final has = now['price_overrides'] as Map? ?? const {}, had = was['price_overrides'] as Map? ?? const {};
      final own = {...has.keys, ...had.keys}.where((size) => has[size] != had[size]).length;
      count += own == 0 || !_same(without(now), without(was)) ? own + 1 : own;
    }
    return count;
  }

  /// What [changes] are made of, each by its kind and its key: to ask of many definitions whether they are
  /// changed. ([isChanged] compares the one it is asked of, and [changes] every one of the menu.)
  static Set<(String, String)> keysOf(List<Map<String, dynamic>> changes) => {
    for (final change in changes)
      (
        change['kind'] as String,
        change['key'] as String? ?? keyOf(change['kind'] as String, change['data'] as Map<String, dynamic>),
      ),
  };

  /// Whether this menu, as it was read, has all of [changes] that another copy of it lists (its [changes]):
  /// they were saved. What else is in it says nothing, somebody else may have saved that.
  bool has(List<Map<String, dynamic>> changes) => changes.every((change) {
    final rows = _original[change['kind']] ?? const {};
    if (change['op'] == 'delete') return !rows.containsKey(change['key']);
    final sent = change['data'] as Map<String, dynamic>;
    final kept = rows[keyOf(change['kind'] as String, sent)];
    return kept != null && sent.entries.every((e) => _same(e.value, kept[e.key]));
  });

  // --- the shapes the screens list ---------------------------------------------------------------------

  List<Map<String, dynamic>> categories() => _sorted(all('category'));

  List<Map<String, dynamic>> itemsIn(String category) => _sorted(all('item').where((i) => i['category'] == category));

  /// Every category's dishes by the category's code, each category's in menu order: [itemsIn] for the whole
  /// menu in one pass, for a page that lists them all.
  Map<String, List<Map<String, dynamic>>> itemsByCategory() {
    final by = <String, List<Map<String, dynamic>>>{};
    for (final i in _inOrder('item')) {
      (by['${i['category']}'] ??= []).add(i);
    }
    return by;
  }

  /// A category with the categories above it, nearest first.
  List<String> categoryChain(String categoryKey) {
    final chain = <String>[];
    String? key = categoryKey;
    while (key != null && !chain.contains(key)) {
      chain.add(key);
      key = get('category', key)?['parent'] as String?;
    }
    return chain;
  }

  /// Every dish in a category or in the categories under it, in menu order (the backend's `items_in`).
  List<Map<String, dynamic>> itemsUnder(String categoryKey) =>
      _sorted(all('item').where((i) => categoryChain(i['category'] as String).contains(categoryKey)));

  List<Map<String, dynamic>> variantsOf(String item) => _sorted(_listOf('variant', 'item', item));

  /// Every dish's sizes by the dish's code, each dish's in menu order: [variantsOf] for the whole menu in one
  /// pass, for a page that lists them all.
  Map<String, List<Map<String, dynamic>>> variantsByItem() {
    final by = <String, List<Map<String, dynamic>>>{};
    for (final v in _inOrder('variant')) {
      (by['${v['item']}'] ??= []).add(v);
    }
    return by;
  }

  List<Map<String, dynamic>> entriesOf(String item) => _listOf('entry', 'item', item).toList();

  List<Map<String, dynamic>> optionsOf(String group) => _sorted(_listOf('option', 'group', group));

  /// Every group's options by the group's code, each group's in its own order: [optionsOf] for the whole
  /// menu in one pass, for a page that lists them all.
  Map<String, List<Map<String, dynamic>>> optionsByGroup() {
    final by = <String, List<Map<String, dynamic>>>{};
    for (final o in _inOrder('option')) {
      (by['${o['group']}'] ??= []).add(o);
    }
    return by;
  }

  /// The groups an item asks for: its own attachments, then its category's (shown but edited on the category).
  List<Map<String, dynamic>> attachmentsOf(String ownerKind, String owner) => _sorted(
    all('attachment').where((a) => a['owner_kind'] == ownerKind && a['owner'] == owner && a['excluded'] != true),
  );

  List<Map<String, dynamic>> groups() => _sorted(all('group'));

  /// Every menu section, for the "on the menu at" picker.
  List<Map<String, dynamic>> sections() => _sorted(all('section'));

  /// The menus (Food, Lunch, Drinks) as the order screen tabs them: by priority, highest first.
  List<Map<String, dynamic>> menus() => all('menu').toList()
    ..sort((a, b) {
      final byPriority = ((b['priority'] as int?) ?? 0).compareTo((a['priority'] as int?) ?? 0);
      return byPriority != 0 ? byPriority : '${a['code']}'.compareTo('${b['code']}');
    });

  /// Whether a category is on a menu: the import and the editor both name its section there `menu/category`.
  bool categoryOn(String categoryKey, String menu) => get('section', '$menu/$categoryKey') != null;

  List<Map<String, dynamic>> stations() => all('station').toList();

  // --- what a dish costs to make ------------------------------------------------------------------------

  /// Whether the hub keeps what a dish costs to make (docs/cost-per-dish.md): every size it sent then
  /// carries `cost`. An older hub refuses the field, so the editor offers no box for it there.
  bool get keepsCosts => all('variant').any((v) => v.containsKey('cost'));

  /// Whether the hub keeps what an option costs to make (docs/cost-per-dish.md, "What an option costs"):
  /// every option it sent then carries `cost`. An older hub refuses the field, so the editor offers no box
  /// for it there.
  bool get keepsOptionCosts => all('option').any((o) => o.containsKey('cost'));

  // --- the course a dish goes to -------------------------------------------------------------------------

  /// Whether the hub keeps the course a category's dishes go to (docs/own-course.md): every category it sent
  /// then carries `course`. An older hub refuses the field, so the editor offers no box for it there.
  bool get keepsCourses => all('category').any((c) => c.containsKey('course'));

  /// The course a category's dishes go to: its own, else that of the nearest category above it that names
  /// one, else none (the backend's `inherited`).
  String? courseOf(String categoryKey) {
    for (final key in categoryChain(categoryKey)) {
      if (get('category', key)?['course'] case final String course) return course;
    }
    return null;
  }

  // --- what the one-tap words charge ---------------------------------------------------------------------

  /// Whether the hub keeps what Extra, On the side and Light charge: every group it sent then carries
  /// `word_factors`. An older hub refuses the field and the `word` kind, so the editor offers neither there.
  bool get pricesWords => all('group').any((g) => g.containsKey('word_factors'));

  /// How many times an option's price [word] charges at this location: the menu's `word` row, or the
  /// standing rule while nobody has said.
  double locationFactor(String word) => _factorOf(get('word', word)?['factor']) ?? standingFactors[word] ?? 1;

  /// Sets what [word] charges at this location. Setting it to what it already is changes nothing.
  void setLocationFactor(String word, double factor) {
    if (locationFactor(word) == factor) return;
    final was = _original['word']?[word]?['factor'];
    if (was == null && factor == standingFactors[word]) {
      delete('word', word); // nobody had said and it is the standing rule again: nothing to save
    } else {
      // back at the saved number: the saved row as it was, so nothing shows as changed
      put('word', {'code': word, 'factor': _factorOf(was) == factor ? was : factorText(factor)});
    }
  }

  /// What [word] charges on the choices of a group that says so itself; null while it follows the location.
  double? groupFactor(String groupKey, String word) =>
      _factorOf((get('group', groupKey)?['word_factors'] as Map?)?[word]);

  /// What [word] charges on a group's choices in the end: the group's own rule, else the location's.
  double factorIn(String groupKey, String word) => groupFactor(groupKey, word) ?? locationFactor(word);

  /// Sets what [word] charges on a group's choices, or with null puts the group back on the location's rule
  /// for that word. A group with no rule of its own left carries none at all.
  void setGroupFactor(String groupKey, String word, double? factor) {
    final group = get('group', groupKey)!;
    final own = Map<String, dynamic>.from(group['word_factors'] as Map? ?? const {});
    if (factor == null) {
      own.remove(word);
    } else {
      final was = (_original['group']?[groupKey]?['word_factors'] as Map?)?[word];
      own[word] = _factorOf(was) == factor ? was : factorText(factor);
    }
    group['word_factors'] = own.isEmpty ? null : own;
  }

  static List<Map<String, dynamic>> _sorted(Iterable<Map<String, dynamic>> rows) => rows.toList()..sort(_byOrder);

  static int _byOrder(Map<String, dynamic> a, Map<String, dynamic> b) {
    final bySort = ((a['sort'] as int?) ?? 0).compareTo((b['sort'] as int?) ?? 0);
    return bySort != 0 ? bySort : '${a['code'] ?? a['id']}'.compareTo('${b['code'] ?? b['id']}');
  }
}

/// The names of a dish that are no language of the menu: what its kitchen ticket calls it, in English
/// (`kitchen`) and in Chinese (`kitchen_zh`), as the hub has them (pos.menu.kitchen_names).
const kitchenNames = {'kitchen', 'kitchen_zh'};

/// A name in the editor's language, falling back to any name it has.
String nameOf(Map<String, dynamic>? row, [String locale = 'en']) {
  final names = (row?['names'] as Map?)?.cast<String, dynamic>() ?? const {};
  final own = names[locale] as String?;
  if (own != null && own.isNotEmpty) return own;
  for (final e in names.entries) {
    if (!kitchenNames.contains(e.key) && (e.value as String? ?? '').isNotEmpty) return e.value as String;
  }
  return '${row?['code'] ?? row?['id'] ?? ''}';
}

/// Whether two rows, or two things that stand in them, say the same.
bool _same(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    var same = true;
    // (for every field of the menu, with each letter typed: `forEach` takes half the time of a `for` over the entries,
    // and nearly every word is the very one of the row that was read, [copyRow])
    a.forEach((key, value) {
      if (!same) return;
      final other = b[key];
      same = (identical(value, other) || _same(value, other)) && (other != null || b.containsKey(key));
    });
    return same;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_same(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}
