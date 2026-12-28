part of '../api.dart';

/// The reports (adjustments, the day's, today, sales, dishes, the kitchen's times, suggestions) and the
/// contests for the staff.
mixin _ReportsApi on PosTransport {
  /// What came off the register since [sinceMs] (wall-clock ms) and why: voids of sent dishes, discounts
  /// and comps, with totals by reason, by who did it and by who approved it. Read with the session of
  /// whoever holds `reports` ([token]): the hub answers nobody else.
  Future<AdjustmentsReport> adjustmentsReport(String token, {required int sinceMs}) => _get(
    '/reports/adjustments',
    query: {'since': '$sinceMs'},
    headers: _bearer(token),
  ).read(AdjustmentsReport.fromJson);

  // The day's report (docs/day-report.md). ------------------------------------------------------------------

  /// The day's report (manager token) for [day], named as the hub names a day ("2026-11-16"); without one,
  /// the day of service that is running, which counts the open checks nobody touched for days and names none of
  /// them (`recent`, docs/left-open.md). 404 from a hub older than the report.
  Future<DayReport> dayReport(String token, {String? day}) =>
      _get('/reports/day', query: {'day': ?day, 'recent': 'true'}, headers: _bearer(token)).read(DayReport.fromJson);

  /// Prints the day's report (manager token) at [printer] (the one this screen keeps for its bills, by id)
  /// or, without one, where the location's bills print. Returns the name of the printer it was sent to.
  /// 409 with a `message` when the location has no printer.
  Future<String> printDay(String token, {String? day, String? printer}) => _post(
    '/reports/day/print',
    {'day': ?day, 'printer': ?printer},
    headers: _bearer(token),
    timeout: const Duration(seconds: 6),
    once: true,
  ).read(_printedAt);

  /// Today so far beside the same weekday a week ago (docs/today.md), with the token of somebody who may
  /// see the reports. It counts the open checks nobody touched for days, as [dayReport] does. 404 from a hub
  /// older than it.
  Future<TodayReport> today(String token) =>
      _get('/reports/today', query: const {'recent': 'true'}, headers: _bearer(token)).read(TodayReport.fromJson);

  /// The sales of the days [from] to [to] (manager token), each named as the hub names a day
  /// ("2026-11-16"), and of as many days whole weeks earlier to hold beside them (docs/sales-report.md);
  /// without either, the day of service that is running. The first reading of many days takes the hub some
  /// seconds, so this waits far longer than other calls. 404 from a hub older than the report, 422 with a
  /// `message` for a span the hub will not add up.
  Future<SalesReport> salesReport(String token, {String? from, String? to}) => _get(
    '/reports/sales',
    query: {'from': ?from, 'to': ?to},
    headers: _bearer(token),
    timeout: const Duration(seconds: 90),
  ).read(SalesReport.fromJson);

  /// The days [from] to [to] as a table for a spreadsheet (manager token): a line a day and a line of totals
  /// (docs/sales-report.md, "For the accountant"). The days are asked as [salesReport] asks them, and it
  /// waits as long: the same checks are read. 404 from a hub older than the table.
  Future<SalesSheet> salesSheet(String token, {String? from, String? to}) => _get(
    '/reports/sales/sheet',
    query: {'from': ?from, 'to': ?to},
    headers: _bearer(token),
    timeout: const Duration(seconds: 90),
  ).read(SalesSheet.fromJson);

  /// The dishes sold in a span of days and in as many days whole weeks earlier (manager token), each with its
  /// sizes and options (docs/dishes-sold.md). The days are asked as [salesReport] asks them, and it waits as
  /// long: the same checks are read. 404 from a hub older than the list.
  Future<DishesReport> dishesReport(String token, {String? from, String? to}) => _get(
    '/reports/dishes',
    query: {'from': ?from, 'to': ?to},
    headers: _bearer(token),
    timeout: const Duration(seconds: 90),
  ).read(DishesReport.fromJson);

  /// The food cost week after week (manager token; docs/food-cost-aim.md): the eight weeks before today, the
  /// newest first, each as [dishesReport] reads its seven days, without the dishes. It waits as long: the
  /// first reading adds up nine weeks of checks. 404 from a hub older than it. With [dish], the code of a
  /// dish of the menu, each week also has that dish's own row ([FoodCostWeeks.dish] is then the code said
  /// back; a hub from before that says none). 422 for a code the menu does not have.
  Future<FoodCostWeeks> foodCostWeeks(String token, {String? dish}) => _get(
    '/reports/dishes/weeks',
    query: {'dish': ?dish},
    headers: _bearer(token),
    timeout: const Duration(seconds: 90),
  ).read(FoodCostWeeks.fromJson);

  /// How long the kitchen took in a span of days, and in as many days whole weeks earlier (manager token):
  /// its tickets as the kitchen screens marked them, by station, hour, day and dish (docs/kitchen-times.md).
  /// The days are asked as [salesReport] asks them, and it waits as long. 404 from a hub older than it.
  Future<KitchenTimes> kitchenTimes(String token, {String? from, String? to}) => _get(
    '/reports/kitchen',
    query: {'from': ?from, 'to': ?to},
    headers: _bearer(token),
    timeout: const Duration(seconds: 90),
  ).read(KitchenTimes.fromJson);

  /// The suggestions taken in a span of days (manager token): the dishes added from the tray "Goes with ..."
  /// under the dish each went with, and who rang them in (docs/goes-with.md). The days are asked as
  /// [salesReport] asks them, and it waits as long: the same checks are read. 404 from a hub older than it.
  Future<SuggestionsReport> suggestionsReport(String token, {String? from, String? to}) => _get(
    '/reports/suggestions',
    query: {'from': ?from, 'to': ?to},
    headers: _bearer(token),
    timeout: const Duration(seconds: 90),
  ).read(SuggestionsReport.fromJson);

  // Contests for the staff (docs/contests.md). ---------------------------------------------------------------

  /// The contests the location keeps, each with where it stands in time and whether the staff's screens show
  /// it, and what a form needs to set one up. No number is in it. The very same object as last time while
  /// nothing changed, and the last list read when nothing answers. Null from a hub older than contests.
  Future<ContestList?> contestList() async {
    try {
      return await _repeated('/settings/contests', ContestList.fromJson, remember: 'contests');
    } on ApiException catch (err) {
      if (err.status == 404) return null;
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) sets the contests: the whole list, a new one without an id.
  Future<ContestList> saveContests(String token, List<Contest> contests) => _withFailover(
    (base) => _client.put(
      Uri.parse('$base/settings/contests'),
      headers: {'content-type': 'application/json', ..._bearer(token)},
      body: jsonEncode({
        'contests': [for (final contest in contests) contest.toJson()],
      }),
    ),
  ).read(ContestList.fromJson);

  /// The contests on the staff's screens as [staffId] may see each: their own number and place, who is in
  /// front, and the whole board only where the manager said everybody sees it. The hub adds a board up from
  /// the checks of all its days, and the first reading of a long contest takes it some seconds, so this
  /// waits as long as the sales report does.
  Future<MyContests> myContests(String staffId) =>
      _get('/contests', query: {'staff_id': staffId}, timeout: const Duration(seconds: 90)).read(MyContests.fromJson);

  /// One contest with its whole board (a token whose holder may read the reports). It waits as long as
  /// [myContests], for the same reason.
  Future<Contest> contestBoard(String token, String contestId) => _get(
    '/reports/contests/$contestId',
    headers: _bearer(token),
    timeout: const Duration(seconds: 90),
  ).read(Contest.fromJson);
}
