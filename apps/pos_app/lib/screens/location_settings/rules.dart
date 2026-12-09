part of '../location_settings_screen.dart';

/// The rules a row opens in a dialog or on a page of their own, each saved there, and the one line the row
/// says of them: the points, the food cost to aim for and each category's own, the table timers, the
/// kitchen screens, the guest display, the void rules, the kitchen's one-tap notes and the waste log's
/// reasons.
mixin _LocationRules on _LocationSettingsCore, _LocationSearch {
  TableTimers? _timers; // the table timers as the hub has them; null until it answers (an older hub)
  KitchenMinutes? _kitchenMinutes; // when a station's screen turns a ticket amber and red; null likewise
  GuestDisplayRules? _guestDisplay; // what the guest displays show besides the order; null likewise
  VoidRules? _voids; // the void rules as the hub has them; null until it answers (an older hub)
  PointsRules? _points; // the rules of the points (docs/points.md); null until the hub answers (an older hub)
  FoodCostAim? _aim; // the food cost aimed for (docs/food-cost-aim.md); null until the hub answers (an older hub)
  KitchenNotes? _kitchenNotes; // the one-tap notes as the hub has them; null until it answers (an older hub)
  CentRounding? _centRounding; // how the cent is rounded, as the hub has it; null from a hub with no choice
  WasteReasons? _wasteReasons; // the waste log's reasons; null until the hub answers (an older hub)

  /// The rules of the points: how many a dollar earns, what earns, and how long they last.
  Future<void> _pointsRules() async {
    final lit = _lit;
    final was = _points!;
    final saved = await showDialog<PointsRules>(
      context: context,
      builder: (_) => lit(PointsDialog(api: widget.api, token: widget.token, rules: was)),
    );
    if (saved == null || !mounted) return;
    setState(() => _points = saved);
    // a save that turned what the bill says on or off says that; any other says who earns
    final bill = saved.onBill != was.onBill;
    final ask = saved.askNumber != was.askNumber;
    String listed(PointsRules rules) => rules.rewards.map((one) => '${one.id}:${one.points}').join(',');
    final dishes = listed(saved) != listed(was);
    final named = saved.rewardsOnBill != was.rewardsOnBill;
    // the slow times and the dates that earn more, the ones of every year among them, where they are the one
    // thing about earning that changed
    String slowly(PointsRules rules) => [
      ...rules.earning.slow.map((one) => one.bare.said),
      ...rules.earning.dates.map((one) => one.bare.said),
      ...rules.earning.yearly.map((one) => 'every ${one.bare.said}'),
    ].join(';');
    // the names the dates carry, which are no part of what earns; and the ones the slow times carry
    List<String> names(PointsRules rules) => [
      ...rules.earning.dates.map((one) => one.said),
      ...rules.earning.yearly.map((one) => 'every ${one.said}'),
    ];
    List<String> slowNames(PointsRules rules) => [...rules.earning.slow.map((one) => one.said)];
    final sameRate = saved.earning.perDollar == was.earning.perDollar && saved.on;
    final sameBonus = saved.earning.firstVisit == was.earning.firstVisit;
    final sameBack = saved.earning.back == was.earning.back && saved.earning.backDays == was.earning.backDays;
    final slowed = slowly(saved) != slowly(was) && sameRate && sameBonus && sameBack;
    // the bonus for a first visit, where it is the one thing about earning that changed
    final welcome = !sameBonus && sameRate && slowly(saved) == slowly(was) && sameBack;
    // and the bonus for coming back, or its days, likewise
    final returned = !sameBack && sameRate && sameBonus && slowly(saved) == slowly(was);
    // whether the bills name the slow days, where it is the one thing that changed
    final told = saved.slowOnBill != was.slowOnBill;
    final toldAlone = told && !bill && !ask && !named && !dishes && !slowed && !welcome && !returned;
    // a name typed, changed or taken off, of a date or of a slow time, where it is the one thing that
    // changed: nobody earns otherwise for it
    final datesRenamed = names(saved).join(';') != names(was).join(';');
    final slowRenamed = slowNames(saved).join(';') != slowNames(was).join(';');
    final renamed =
        (datesRenamed || slowRenamed) &&
        slowly(saved) == slowly(was) &&
        sameRate &&
        sameBonus &&
        sameBack &&
        !told &&
        !bill &&
        !ask &&
        !named &&
        !dishes;
    final anyName =
        saved.earning.dates.any((one) => one.name.isNotEmpty) || saved.earning.yearly.any((one) => one.name.isNotEmpty);
    final anySlowName = saved.earning.slow.any((one) => one.name.isNotEmpty);
    // where all there is to name is a date of every year that is still too far off for any bill
    final farOff =
        saved.earning.slow.isEmpty &&
        saved.earning.dates.isEmpty &&
        saved.earning.yearlyNamed(saved.today ?? DateTime.now(), saved.yearlyBillDays).isEmpty;
    final words = toldAlone && saved.earning.perDollar == was.earning.perDollar
        ? (!saved.slowOnBill
              ? 'Points saved: bills name no slow day'
              : !saved.earning.multiplies
              ? 'Points saved: bills name the slow days once one is set'
              : farOff
              ? 'Points saved: bills name a date that comes back every year in the ${saved.yearlyBillDays} days '
                    'before it'
              : 'Points saved: the next bill printed names the slow days')
        : renamed && !slowRenamed
        ? (anyName ? 'Points saved: a bill that names a date says its name' : 'Points saved: no date has a name')
        : renamed && !datesRenamed
        ? (anySlowName
              ? 'Points saved: a bill that names a slow time says its name'
              : 'Points saved: no slow time has a name')
        : renamed
        ? (anyName || anySlowName
              ? 'Points saved: a bill says the names you typed'
              : 'Points saved: no slow time or date has a name')
        : slowed && !bill && !ask && !named && !dishes
        ? (!saved.earning.multiplies
              ? 'Points saved: every day earns alike again'
              : 'Points saved: ${saved.earning.slowWords}, from today')
        : welcome && !bill && !ask && !named && !dishes
        ? (saved.earning.firstVisit > 0
              ? 'Points saved: a new number earns ${pointsWords(saved.earning.firstVisit)} with its first paid check, '
                    'from today'
              : 'Points saved: no bonus for a first visit')
        : returned && !bill && !ask && !named && !dishes
        ? (saved.earning.back > 0
              ? 'Points saved: a guest who was away ${daysAwayWords(saved.earning.backDays)} earns '
                    '${pointsWords(saved.earning.back)} the day they come back, from today'
              : 'Points saved: no bonus for coming back')
        : named && !bill && !ask
        ? (!saved.rewardsOnBill
              ? 'Points saved: bills name no dish to be had for points'
              : saved.rewards.isEmpty
              ? 'Points saved: bills name the dishes to be had for points once one is listed'
              : 'Points saved: the next bill printed names the dishes to be had for points')
        : dishes && !bill && !ask
        ? (saved.rewards.isEmpty
              ? 'Points saved: no dish can be had for points'
              : 'Points saved: ${saved.rewardsWords}')
        : bill && ask || named || told && (bill || ask)
        ? 'Points saved: the next bill printed goes by them'
        : bill
        ? (saved.onBill
              ? 'Points saved: the next bill printed says them'
              : saved.askNumber
              ? "Points saved: bills say nothing of a guest's points"
              : 'Points saved: bills say nothing of points')
        : ask
        ? (saved.askNumber
              ? 'Points saved: a bill with no guest on it asks for a number'
              : 'Points saved: bills ask for no number')
        : (saved.on ? 'Points saved: they are earned from today' : 'Points saved: nobody earns');
    // the word of the save before, if it still stands, gives way to this one
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(words)));
  }

  Future<void> _centRoundingRule() async {
    final lit = _lit;
    final saved = await showDialog<CentRounding>(
      context: context,
      builder: (_) => lit(CentRoundingDialog(api: widget.api, token: widget.token, rounding: _centRounding!)),
    );
    if (saved == null || !mounted) return;
    setState(() => _centRounding = saved);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Orders opened from now on round ${centRuleName(saved.rule).toLowerCase()}')),
    );
  }

  Future<void> _kitchenNotesList() async {
    final lit = _lit;
    final saved = await showDialog<KitchenNotes>(
      context: context,
      builder: (_) => lit(KitchenNotesDialog(api: widget.api, token: widget.token, notes: _kitchenNotes!)),
    );
    if (saved == null || !mounted) return;
    setState(() => _kitchenNotes = saved);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Kitchen notes saved')));
  }

  Future<void> _wasteReasonsList() async {
    final lit = _lit;
    final saved = await showDialog<WasteReasons>(
      context: context,
      builder: (_) => lit(WasteReasonsDialog(api: widget.api, token: widget.token, reasons: _wasteReasons!)),
    );
    if (saved == null || !mounted) return;
    setState(() => _wasteReasons = saved);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Waste reasons saved')));
  }

  Future<void> _tableTimers() async {
    final lit = _lit;
    final saved = await showDialog<TableTimers>(
      context: context,
      builder: (_) => lit(TableTimersDialog(api: widget.api, token: widget.token, timers: _timers!)),
    );
    if (saved == null || !mounted) return;
    setState(() => _timers = saved);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Table timers saved')));
  }

  /// A food cost for each category: the ones that aim for a percent of their own.
  Future<void> _foodCostCategories() async {
    final lit = _lit;
    final saved = await Navigator.of(context).push<FoodCostAim>(
      PosPageRoute(
        builder: (_) => lit(FoodCostCategoriesScreen(api: widget.api, token: widget.token, aim: _aim!)),
      ),
    );
    if (saved == null || !mounted) return;
    setState(() => _aim = saved);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Food cost for each category saved')));
  }

  /// The food cost to aim for: the percent of its price a dish may cost to make, or none.
  Future<void> _foodCostAim() async {
    final lit = _lit;
    final saved = await showDialog<FoodCostAim>(
      context: context,
      builder: (_) => lit(FoodCostAimDialog(api: widget.api, token: widget.token, aim: _aim!)),
    );
    if (saved == null || !mounted) return;
    setState(() => _aim = saved);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            saved.percent == null ? 'No food cost to aim for now' : 'Food cost to aim for: ${saved.percent}%',
          ),
        ),
      );
  }

  Future<void> _kitchenScreens() async {
    final lit = _lit;
    final saved = await showDialog<KitchenMinutes>(
      context: context,
      builder: (_) => lit(KitchenMinutesDialog(api: widget.api, token: widget.token, minutes: _kitchenMinutes!)),
    );
    if (saved == null || !mounted) return;
    setState(() => _kitchenMinutes = saved);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Kitchen screens saved')));
  }

  Future<void> _guestDisplays() async {
    final lit = _lit;
    final saved = await showDialog<GuestDisplayRules>(
      context: context,
      builder: (_) => lit(GuestDisplayDialog(api: widget.api, token: widget.token, rules: _guestDisplay!)),
    );
    if (saved == null || !mounted) return;
    setState(() => _guestDisplay = saved);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Guest display saved')));
  }

  Future<void> _voidRules() async {
    final lit = _lit;
    final saved = await showDialog<VoidRules>(
      context: context,
      builder: (_) => lit(VoidRulesDialog(api: widget.api, token: widget.token, rules: _voids!)),
    );
    if (saved == null || !mounted) return;
    setState(() => _voids = saved);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Void rules saved')));
  }

  /// One line on the void rules: who stands behind a void, and how many reasons there are to pick from.
  String get _voidsSummary {
    final voids = _voids;
    if (voids == null) return 'The hub has not answered about voids (an older hub: update it)';
    final reasons = '${voids.reasons.length} ${voids.reasons.length == 1 ? 'reason' : 'reasons'}';
    return voids.needsManager
        ? "A sent dish is voided with a reason and a manager's PIN · $reasons"
        : 'A sent dish is voided with a reason alone · $reasons';
  }

  /// One line on the one-tap notes: what a dish's sheet offers, or that a note is typed.
  String get _kitchenNotesSummary {
    final notes = _kitchenNotes;
    if (notes == null) return 'The hub has not answered about the kitchen notes (an older hub: update it)';
    if (notes.notes.isEmpty) return 'None listed: a note to the kitchen is typed';
    return 'One tap on a dish: ${notes.notes.join(', ')}';
  }

  /// One line on the waste log's reasons.
  String get _wasteReasonsSummary {
    final reasons = _wasteReasons;
    if (reasons == null) return 'The hub has not answered about the waste log (an older hub: update it)';
    return 'Why food is written into the waste log: ${reasons.reasons.join(', ')}';
  }

  /// One line on the timers: each stage's minutes to amber and to red, a dash for never.
  String get _timersSummary {
    final timers = _timers;
    if (timers == null) return 'The hub has not answered about table timers (an older hub: update it)';
    if (!timers.enabled) return 'Off: the tables show no countdown';
    String minutes(int n) => n == 0 ? '–' : '$n';
    const short = {'sat': 'Seated', 'unsent': 'Not sent', 'held': 'Held', 'fired': 'All sent'};
    return '${[for (final stage in timerStages) '${short[stage]} ${minutes(timers.timesFor(stage).warn)}/${minutes(timers.timesFor(stage).late)}'].join(' · ')} min';
  }
}
