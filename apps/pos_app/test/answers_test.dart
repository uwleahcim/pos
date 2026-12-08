// The app can read what the hub says it answers (docs/answers.md).
//
// The hub declares the shape of its main answers (`backend/src/pos/api/answers/`), and its own tests hold it
// to them. `test/answers.json` is those declarations, written out by the hub's tests
// (`backend/tests/contract/test_answers.py`); it changes when a declared answer does, and then this test
// runs. For each answer the app reads, an answer is made up from its declaration and given to the model
// that reads it, twice:
//
// - whole: every key there, nothing null. The model reads it without failing, and asks for no key the
//   declaration does not name. A key the hub renamed or dropped is one the app still asks for: it fails
//   here, and not as a blank on a tablet.
// - bare: only the keys the hub always sends, and null wherever it may say null. The model reads that
//   without failing too.
//
// A key the app asks for on purpose where the declaration names none (an older hub sent it, or one model
// reads two answers) is listed in [unnamed], with why.

import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/day_report.dart';
import 'package:pos_app/dishes_report.dart';
import 'package:pos_app/floor.dart';
import 'package:pos_app/food_cost_aim.dart';
import 'package:pos_app/kitchen_screen.dart';
import 'package:pos_app/kitchen_times.dart';
import 'package:pos_app/menu.dart';
import 'package:pos_app/orders_ahead.dart';
import 'package:pos_app/prep_list.dart';
import 'package:pos_app/sales_report.dart';
import 'package:pos_app/suggestions_report.dart';
import 'package:pos_app/today.dart';
import 'package:pos_app/voids.dart';
import 'package:pos_app/waste.dart';

final Map<String, dynamic> _file = jsonDecode(File('test/answers.json').readAsStringSync()) as Map<String, dynamic>;
final Map<String, dynamic> _schemas = _file['schemas'] as Map<String, dynamic>;
final Map<String, dynamic> _calls = _file['calls'] as Map<String, dynamic>;

/// The model that reads each declared answer, by the answer's name in the hub's declarations.
final Map<String, void Function(Map<String, dynamic>)> readers = {
  'Adjustments': AdjustmentsReport.fromJson,
  'Appended': AppendResult.fromJson,
  'Check': Check.fromJson,
  'DayReport': DayReport.fromJson,
  'Dish': ItemDetail.fromJson,
  'DishesSold': DishesReport.fromJson,
  'Floor': FloorPlan.fromJson,
  'FoodCostKept': FoodCostAim.fromJson,
  'FoodCostWeeks': FoodCostWeeks.fromJson,
  'KitchenPass': KitchenBoard.fromJson,
  'KitchenScreen': KitchenBoard.fromJson,
  'KitchenTimes': KitchenTimes.fromJson,
  'ListedOrder': Order.fromJson,
  'OpenMenu': Menu.fromJson,
  'Order': Order.fromJson,
  'OrdersAhead': OrdersAhead.fromJson,
  'PrepList': PrepList.fromJson,
  'Sales': SalesReport.fromJson,
  'SalesSheet': SalesSheet.fromJson,
  'SuggestionsTaken': SuggestionsReport.fromJson,
  'Today': TodayReport.fromJson,
  'WasteReport': WasteReport.fromJson,
};

/// For each call that declares its answer: the answers of [readers] that hold what the app reads of it.
/// Where the call's own answer is a wrapper (`{orders: [...], cursor}`), the things inside it are named.
/// A call the app never makes has none, and says so.
const Map<String, List<String>> reads = {
  'GET /floor': ['Floor'],
  'GET /kitchen/pass': ['KitchenPass'],
  'GET /kitchen/screen': ['KitchenScreen'],
  'GET /menu': ['OpenMenu'],
  'GET /menu/items/{item_id}': ['Dish'],
  'GET /orders': ['ListedOrder'], // the app asks for the brief list
  'GET /orders/ahead': ['OrdersAhead'],
  'GET /orders/ahead/prep': ['PrepList'],
  'GET /orders/last': ['Order'],
  'GET /orders/{order_id}': ['Order'],
  'GET /orders/{order_id}/check': ['Check'],
  'POST /orders/{order_id}/ops': ['Appended'],
  'GET /reports/adjustments': ['Adjustments'],
  'GET /reports/day': ['DayReport'],
  'GET /reports/dishes': ['DishesSold'],
  'GET /reports/dishes/weeks': ['FoodCostWeeks'],
  'GET /reports/kitchen': ['KitchenTimes'],
  'GET /reports/sales': ['Sales'],
  'GET /reports/sales/sheet': ['SalesSheet'],
  'GET /reports/suggestions': ['SuggestionsTaken'],
  'GET /reports/today': ['Today'],
  'GET /reports/waste': ['WasteReport'],
  'GET /settings/food_cost': ['FoodCostKept'],
  'PUT /settings/food_cost': ['FoodCostKept'],
  'PUT /settings/food_cost/category': ['FoodCostKept'],
  'PUT /settings/food_cost/dish': ['FoodCostKept'],
};

/// Keys the app asks for where the hub's declaration names none, each with why it asks. A new line here is
/// a decision, not a way to get the test to pass; a line the app no longer asks for fails too.
final Map<String, String> unnamed = {
  for (final by in ['by_reason', 'by_staff', 'by_approver']) 'Adjustments.$by[].count': _alsoCounted,
  'Check.tax_table.rates[].amount': _alsoTaxLine,
  // the day's report, alone and as Today holds the day that is running
  for (final day in ['DayReport', 'Today.day']) ...{
    for (final split in _notOfEverySplit.entries)
      for (final key in split.value) '$day.${split.key}[].$key': _alsoEverySplit,
    for (final list in ['open', 'unpaid', 'tax_exempt.checks']) '$day.$list[].day': _alsoEarlier,
  },
  'DayReport.clock.net_per_hour': _alsoTodaysClock,
  // a span of sales: the two the sales report holds, and the week-ago one of Today
  for (final span in ['Sales.span', 'Sales.before', 'Today.before']) ...{
    for (final split in _notOfEverySplit.entries)
      if (split.key != 'staff')
        for (final key in split.value) '$span.${split.key}[].$key': _alsoEverySplit,
    '$span.tax_exempt.checks': _alsoTheDaysExempt,
  },
  // a list of dishes sold: the report's own, and each week's of the food cost week after week
  for (final list in ['DishesSold', 'FoodCostWeeks.weeks[]'])
    for (final rows in _notOfEveryRow.entries)
      for (final key in rows.value) '$list.${rows.key}.$key': _alsoEveryRow,
  'FoodCostWeeks.weeks[].max_days': _alsoTheList,
  'FoodCostWeeks.weeks[].now_ms': _alsoTheList,
  'Floor.seated.*[].size': _alsoWholeParty,
  'Floor.seated.*[].note': _alsoWholeParty,
  'Floor.seated.*[].from': _alsoWholeParty,
  'Floor.seated.*[].key': _alsoWholeParty,
  'Floor.seated.*[].listed': _alsoWholeParty,
  'Floor.seated.*[].pays': _alsoWholeParty,
  'Floor.seated.*[].points': _alsoWholeParty,
  'Floor.seated.*[].back_due': _alsoWholeParty,
  'Floor.seated.*[].first_due': _alsoWholeParty,
  'KitchenScreen.pass': _alsoPass,
  'KitchenScreen.tickets[].lines[].cooks': _alsoPass,
  'KitchenScreen.recent[].lines[].cooks': _alsoPass,
  // the kitchen's times: a row of every list of the span, and the days before with no list at all
  for (final rows in _notOfEveryTime.entries)
    for (final key in rows.value) 'KitchenTimes.span.${rows.key}[].$key': _alsoEveryTime,
  for (final list in ['stations', 'silent', 'hours', 'days', 'dishes', 'slowest'])
    'KitchenTimes.before.$list': _alsoTheSpan,
  'ListedOrder.lines.*.request': _alsoWhole,
  'ListedOrder.lines.*.priced': _alsoWhole,
  'ListedOrder.lines.*.kitchen': _alsoWhole,
  'Order.opened_ms': _alsoBrief,
  'Order.due': _alsoBrief,
  'Order.seated': _alsoBrief,
  'WasteReport.days[].typed': _alsoWastedDish,
  'WasteReport.reasons[].typed': _alsoWastedDish,
};

/// The lists of the kitchen's times, each with what `TookRow` asks its rows for and they do not say.
const Map<String, List<String>> _notOfEveryTime = {
  'stations': ['hour', 'day'],
  'silent': ['hour', 'day', 'tickets', 'count', 'avg_ms', 'median_ms', 'longest_ms', 'late'],
  'hours': ['code', 'name', 'day'],
  'days': ['code', 'name', 'hour'],
  'dishes': ['code', 'hour', 'day', 'tickets'],
};

const _alsoEveryTime =
    'TookRow.fromJson reads a row of every list of the kitchen\'s times, and each says only its own: a '
    'station has no hour and no day, an hour no name, a dish is counted and not in tickets, and a station '
    'that marked nothing says only how many it was sent. The model takes a row without them';

const _alsoTheSpan =
    'KitchenTimesSpan.fromJson reads the days before too, which say only what all their tickets come to; '
    'the model takes them with no list';

const _alsoCounted =
    'ReportTotal.fromJson reads a total of the voids, of the dishes taken off and of the typed ones too, '
    'which says how many rows it adds up; a total of the discounts says only what they take off, and the '
    'model takes it without a count';

const _alsoWastedDish =
    'WasteRow.fromJson reads a dish of the waste too, and only a dish says whether it was typed; the model '
    'takes a day or a reason without it';

/// The splits of a day's sales, each with what `DayRow` asks its rows for and they do not say. A span of
/// sales has them all but the one by who rang a dish in.
const Map<String, List<String>> _notOfEverySplit = {
  'menus': ['guests', 'hour'],
  'categories': ['guests', 'hour'],
  'kinds': ['menu', 'hour'],
  'staff': ['menu', 'guests', 'hour'],
  'hours': ['name', 'menu', 'guests'],
  'discounts': ['menu', 'guests', 'hour'],
  'money.taken': ['menu', 'guests', 'hour'],
};

/// The rows under a dish sold and the rest of a category, each with what `SoldRow` asks it for and it does
/// not say.
const Map<String, List<String>> _notOfEveryRow = {
  'dishes[].sizes[]': ['group'],
  'dishes[].typed[]': [
    'group',
    'before_count',
    'before_amount',
    'cost',
    'costed_count',
    'before_cost',
    'before_costed_count',
    'over_aim',
    'aim_each',
    'each',
    'variant',
  ],
  'dishes[].options[]': [
    'cost',
    'costed_count',
    'before_cost',
    'before_costed_count',
    'over_aim',
    'aim_each',
    'each',
    'variant',
  ],
  'categories[].rest': ['name', 'group', 'over_aim', 'aim_each', 'each', 'variant'],
};

const _alsoEveryRow =
    'SoldRow.fromJson reads a size of a dish, a name typed for one, a choice made on one and the rest of a '
    'category, and each says only its own: only a choice has a group, a typed name has no days before and '
    'no cost, a choice no cost, the rest of a category no name, and only a size says what one sold for, is '
    'held to a food cost or is told apart by its code. The model takes a row without them';

const _alsoTheList =
    'DishesReport.fromJson reads Dishes sold itself too, which says the most days it reads and its clock; a '
    'week of the food cost says neither (the answer the weeks come in says the clock once), and the model '
    'takes a week without them';

const _alsoEverySplit =
    'DayRow.fromJson reads a row of every split of a day\'s sales or a span\'s and of the money taken, and '
    'each says only its own: a menu has no hour and no guests, an hour no name. The model takes a row '
    'without them';

const _alsoTheDaysExempt =
    'TaxExempts.fromJson reads the checks charged no tax of the day\'s report too, which lists them; a span '
    'of sales only adds them up, and the model takes it with no list';

const _alsoEarlier =
    'DayCheck.fromJson reads a check left open from an earlier day too, and only that list says which day; '
    'the model takes a check without it';

const _alsoTodaysClock =
    'DayClock.fromJson reads the time clock\'s part of Today too, which says the net sales for each hour '
    'worked; the day\'s report says none, and the model takes the clock without it';

const _alsoTaxLine =
    'TaxLine.fromJson reads a line of the check\'s tax too, which says what it came to; a rate of the table '
    'says none, and the model takes it without';

const _alsoWholeParty =
    'SeatedParty.fromJson reads who sits at one check too (GET /orders/{id}/seated), which says all of it; '
    'the map is told only the name and the tags, and the model takes a party with no more';

const _alsoPass =
    'KitchenBoard.fromJson reads the pass too, and only the pass says that it is one and where each dish '
    'is cooked; the model takes a screen that says neither for a station\'s';

const _alsoBrief =
    'Order.fromJson reads an order of the brief list too, and only that list says it; the model takes an '
    'order without it';

const _alsoWhole =
    'Order.fromJson reads a whole order too, whose dishes carry it; a brief list leaves it out, and the '
    'model takes a dish without it';

/// Words a made-up answer needs where any string will not do: the app reads the string as something.
const Map<String, String> words = {
  // WeekFoodCost.of reads nothing more of a week whose days are no dates
  'Today.food_cost.first': '2026-03-02',
  'Today.food_cost.last': '2026-03-08',
};

Map<String, dynamic> _named(Map<String, dynamic> schema) {
  var at = schema;
  while (at[r'$ref'] is String) {
    at = _schemas[(at[r'$ref'] as String).split('/').last] as Map<String, dynamic>;
  }
  return at;
}

String? _name(Map<String, dynamic> schema) =>
    schema[r'$ref'] is String ? (schema[r'$ref'] as String).split('/').last : null;

/// A map of an answer that notes each key it is asked for and the declaration does not name.
class _Told extends MapView<String, dynamic> {
  _Told(super.map, this.path, this.declared, this.strays);

  final String path;
  final Set<String>? declared; // null: a map by ids of the restaurant's own, where any key may be asked
  final Set<String> strays;

  void _asked(Object? key) {
    if (declared != null && key is String && !declared!.contains(key)) strays.add('$path.$key');
  }

  @override
  dynamic operator [](Object? key) {
    _asked(key);
    return super[key];
  }

  @override
  bool containsKey(Object? key) {
    _asked(key);
    return super.containsKey(key);
  }

  /// (A model that reads a thing inside through `cast` is still asking this map, not the plain one in it.)
  @override
  Map<RK, RV> cast<RK, RV>() => Map.castFrom<String, dynamic, RK, RV>(this);
}

/// An answer made up from its declaration. [whole]: every key and nothing null; else only what is always
/// there, and null wherever null is allowed. A thing that holds its own kind (a section's sections) holds
/// one, which holds none.
dynamic _made(
  Map<String, dynamic> schema,
  String path,
  Set<String> strays, {
  required bool whole,
  List<String> inside = const [],
}) {
  final name = _name(schema);
  final within = name == null ? inside : [...inside, name];
  final s = _named(schema);
  final kinds = (s['anyOf'] as List?)?.cast<Map<String, dynamic>>();
  if (kinds != null) {
    if (!whole && kinds.any((kind) => kind['type'] == 'null')) return null;
    final first = kinds.firstWhere((kind) => kind['type'] != 'null');
    return _made(first, path, strays, whole: whole, inside: within);
  }
  if (s.containsKey('const')) return s['const'];
  if (s['enum'] is List) return (s['enum'] as List).first;
  switch (s['type']) {
    case 'object':
      final fields = s['properties'] as Map<String, dynamic>?;
      if (fields != null) {
        final always = Set<String>.from(s['required'] as List? ?? const []);
        return _Told(
          {
            for (final field in fields.entries)
              if (whole || always.contains(field.key))
                field.key: _made(
                  field.value as Map<String, dynamic>,
                  '$path.${field.key}',
                  strays,
                  whole: whole,
                  inside: within,
                ),
          },
          path,
          fields.keys.toSet(),
          strays,
        );
      }
      final each = s['additionalProperties'];
      return _Told(
        {if (whole && each is Map<String, dynamic>) 'k1': _made(each, '$path.*', strays, whole: whole, inside: within)},
        path,
        null,
        strays,
      );
    case 'array':
      final items = s['items'] as Map<String, dynamic>? ?? const {};
      final again = _name(items) != null && within.where((n) => n == _name(items)).length >= 2;
      return <dynamic>[if (whole && !again) _made(items, '$path[]', strays, whole: whole, inside: within)];
    case 'string':
      return words[path] ?? (s['pattern'] is String ? '1.00' : 'x');
    case 'integer':
      return 1;
    case 'number':
      return 1.5;
    case 'boolean':
      return true;
  }
  return null; // anything at all: the hub passes it on unread
}

void main() {
  test('every call that declares its answer says here what the app reads of it', () {
    expect(reads.keys.toSet(), _calls.keys.toSet(), reason: 'a call that declares its answer gets a line in `reads`');
    for (final read in reads.entries) {
      for (final name in read.value) {
        expect(readers, contains(name), reason: '${read.key}: no model in `readers` reads $name');
        expect(_schemas, contains(name), reason: '${read.key}: the hub declares no $name');
      }
    }
    expect(
      readers.keys.toSet(),
      reads.values.expand((names) => names).toSet(),
      reason: 'a model in `readers` reads an answer no call in `reads` names',
    );
  });

  final strays = <String>{};
  for (final reader in readers.entries) {
    final schema = {r'$ref': '#/components/schemas/${reader.key}'};

    test('${reader.key}: the app reads the whole answer and asks for nothing the hub does not declare', () {
      final asked = <String>{};
      reader.value(_made(schema, reader.key, asked, whole: true) as Map<String, dynamic>);
      strays.addAll(asked);
      expect(
        asked.difference(unnamed.keys.toSet()),
        isEmpty,
        reason:
            'the app asks for keys the hub does not declare for ${reader.key}. If the hub renamed or '
            'dropped one, follow it in the model; if the app asks for it on purpose, say why in `unnamed`.',
      );
    });

    test('${reader.key}: the app reads an answer with only what the hub always sends', () {
      reader.value(_made(schema, reader.key, <String>{}, whole: false) as Map<String, dynamic>);
    });
  }

  test('every key in `unnamed` is one the app still asks for', () {
    expect(unnamed.keys.toSet().difference(strays), isEmpty, reason: 'take these out of `unnamed`');
  });
}
