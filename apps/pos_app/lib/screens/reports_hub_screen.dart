import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../contests.dart';
import '../menu.dart';
import '../online_orders.dart';
import '../powers.dart';
import 'adjustments_screen.dart';
import 'contests_screen.dart';
import 'day_report_screen.dart';
import 'dishes_screen.dart';
import 'eighty_six_board.dart';
import 'expressive.dart';
import 'from_the_top.dart';
import 'guests_screen.dart';
import 'kitchen_times_screen.dart';
import 'location_search.dart';
import 'logbook_screen.dart';
import 'middle_words.dart';
import 'not_read.dart';
import 'one_line.dart';
import 'online_orders_screen.dart';
import 'sales_screen.dart';
import 'settings_pane.dart';
import 'shift_notes_screen.dart';
import 'suggestions_screen.dart';
import 'theme.dart';
import 'time_clock_screen.dart';
import 'today_screen.dart';
import 'waste_screen.dart';

/// Dedicated Material 3 Reports & Operations hub: live service boards, sales and kitchen analytics, and
/// shift logs separated cleanly from configuration settings.
class ReportsHubScreen extends StatefulWidget {
  const ReportsHubScreen({
    super.key,
    required this.api,
    required this.token,
    this.holds,
    this.staffId,
    this.by,
    this.device,
  });

  final PosApi api;
  final String token;
  final Set<String>? holds;
  final String? staffId;
  final String? by;
  final String? device;

  @override
  State<ReportsHubScreen> createState() => _ReportsHubScreenState();
}

class _ReportsHubScreenState extends State<ReportsHubScreen> {
  final _liveAnchor = GlobalKey();
  final _analyticsAnchor = GlobalKey();
  final _shiftAnchor = GlobalKey();
  String? _selectedCategory;

  final TextEditingController _search = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  bool _searching = false;

  // How things stand, which three of the rows say: null until a hub told of it.
  List<BoardRow>? _board;
  OnlineStatus? _online;
  ContestList? _contests;

  /// Whether the list stands there: with the last of the three answers, since a row that says more once it was told
  /// pushes the ones under it down (docs/nothing-shifts.md, "How a screen opens"); [_patience] after it was opened at
  /// the latest, and at once where no hub is in reach.
  late bool _whole = !widget.api.connection.value.isOnline;
  static const _patience = Duration(milliseconds: 400);
  Timer? _holding;

  /// What asks once more for each of the three that was lost on its way ([AsksAgain]).
  final _lost = <Future<void> Function()>{};

  bool _may(String power) => widget.holds == null || widget.holds!.contains(power);

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
    if (!_whole) _holding = Timer(_patience, _stand);
    unawaited(Future.wait([_readBoard(), _readOnline(), if (_may('reports')) _readContests()]).whenComplete(_stand));
  }

  /// The list is there, and stays.
  void _stand() {
    _holding?.cancel();
    if (mounted && !_whole) setState(() => _whole = true);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _holding?.cancel();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent || event.logicalKey != LogicalKeyboardKey.keyF) return false;
    final kb = HardwareKeyboard.instance;
    if (!(kb.isMetaPressed || kb.isControlPressed) || kb.isAltPressed) return false;
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    _openSearch();
    return true;
  }

  void _openSearch() {
    if (_searching) {
      _searchFocus.requestFocus();
      return;
    }
    setState(() => _searching = true);
  }

  void _closeSearch() {
    if (!_searching) return;
    setState(() {
      _searching = false;
      _search.clear();
    });
  }

  Future<void> _readBoard() => _read(_readBoard, widget.api.board(), (rows) => _board = rows);

  Future<void> _readOnline() => _read(_readOnline, widget.api.onlineStatus(), (status) => _online = status);

  Future<void> _readContests() =>
      _read(_readContests, widget.api.contestList(), (list) => _contests = list, copy: 'contests');

  /// How things stand is a help and no more. Until a hub told of it, and where none does, the row says what the page
  /// behind it is for, and leads there all the same: that page reads for itself, and says what is the matter.
  ///
  /// Where this device keeps a [copy] of it, under that name, the row says what that says while no hub answers. What
  /// the hub has was lost all the same.
  Future<void> _read<T>(
    Future<void> Function() again,
    Future<T> answer,
    void Function(T it) keep, {
    String? copy,
  }) async {
    var lost = false;
    try {
      final it = await answer;
      if (mounted) setState(() => keep(it));
      if (copy != null) lost = widget.api.whyCopied(copy)?.away ?? false;
    } on ApiException catch (err) {
      lost = err.away;
    }
    if (mounted) setState(() => lost ? _lost.add(again) : _lost.remove(again));
  }

  String get _contestsSummary {
    final contests = _contests;
    if (contests == null) return 'A board of who rings in the most sales, or the most of a dish';
    final running = [
      for (final c in contests.contests)
        if (c.state == 'running') c.name,
    ];
    final coming = [
      for (final c in contests.contests)
        if (c.isComing) c.name,
    ];
    if (running.isNotEmpty) return 'Running: ${running.join(', ')}';
    if (coming.isNotEmpty) return 'Coming: ${coming.join(', ')}';
    return contests.contests.isEmpty ? 'None set up yet' : 'None running';
  }

  Future<void> _openBoard() async {
    final rows = await showDialog<List<BoardRow>>(
      context: context,
      builder: (_) => EightySixBoard(api: widget.api),
    );
    if (rows != null && mounted) setState(() => _board = rows);
  }

  Future<void> _openOnline() async {
    await Navigator.of(context).push(
      PosPageRoute<void>(
        builder: (_) => OnlineOrdersScreen(api: widget.api, by: widget.by ?? '', status: _online),
      ),
    );
    if (mounted) await _readOnline();
  }

  Future<void> _openContests() async {
    await Navigator.of(context).push(
      PosPageRoute<void>(
        builder: (_) => ContestsScreen(
          api: widget.api,
          device: widget.device ?? '',
          token: widget.token,
          edits: _may(settingsPower),
        ),
      ),
    );
    if (mounted) await _readContests();
  }

  List<_ReportItem> _allItems(BuildContext context) => [
    if (_may('reports'))
      _ReportItem(
        id: 'today',
        group: 'live',
        icon: Icons.today_outlined,
        title: 'Today',
        subtitle: 'The night as it stands, beside the same day last week',
        keywords: 'live tonight snapshot sales now',
        onTap: () => Navigator.of(context).push(
          PosPageRoute<void>(
            builder: (_) => TodayScreen(
              api: widget.api,
              token: widget.token,
              holds: widget.holds,
              by: widget.by,
              device: widget.device ?? '',
            ),
          ),
        ),
      ),
    _ReportItem(
      id: 'board',
      group: 'live',
      icon: Icons.inventory_2_outlined,
      title: 'Sold out and running low',
      subtitle: _board == null ? 'What is sold out, and what has a number left' : EightySixBoard.summary(_board!),
      keywords: '86 eighty-six count stock unavailable',
      onTap: _openBoard,
    ),
    _ReportItem(
      id: 'online-orders',
      group: 'live',
      icon: Icons.language,
      title: 'Online orders',
      subtitle: _online?.summary ?? 'How the orders from the website arrive, and the ones to look at',
      keywords: 'website web gloriafood internet',
      onTap: _openOnline,
    ),
    if (_may('reports')) ...[
      _ReportItem(
        id: 'day-report',
        group: 'analytics',
        icon: Icons.summarize_outlined,
        title: 'The day',
        subtitle: 'Sales, the money taken, what came off and what is still open',
        keywords: 'close out end of day cash tips payments',
        onTap: () => Navigator.of(context).push(
          PosPageRoute<void>(
            builder: (_) => DayReportScreen(api: widget.api, token: widget.token, device: widget.device),
          ),
        ),
      ),
      _ReportItem(
        id: 'sales-report',
        group: 'analytics',
        icon: Icons.insights_outlined,
        title: 'Sales',
        subtitle: 'Any days, beside the same days the weeks before',
        keywords: 'revenue compare week month',
        onTap: () => Navigator.of(context).push(
          PosPageRoute<void>(
            builder: (_) => SalesScreen(api: widget.api, token: widget.token, edits: _may(settingsPower)),
          ),
        ),
      ),
      _ReportItem(
        id: 'dishes-report',
        group: 'analytics',
        icon: Icons.format_list_numbered,
        title: 'Dishes sold',
        subtitle: 'Best to worst, with their sizes and options',
        keywords: 'items product mix best sellers margin',
        onTap: () => Navigator.of(context).push(
          PosPageRoute<void>(
            builder: (_) => DishesScreen(api: widget.api, token: widget.token, edits: _may(settingsPower)),
          ),
        ),
      ),
      _ReportItem(
        id: 'suggestions-report',
        group: 'analytics',
        icon: Icons.add_task_outlined,
        title: 'Suggestions taken',
        subtitle: 'What was added from "Goes with", by person and by dish',
        keywords: 'upsell goes with pairings',
        onTap: () => Navigator.of(context).push(
          PosPageRoute<void>(
            builder: (_) => SuggestionsScreen(api: widget.api, token: widget.token),
          ),
        ),
      ),
      _ReportItem(
        id: 'kitchen-times-report',
        group: 'analytics',
        icon: Icons.timer_outlined,
        title: 'Kitchen times',
        subtitle: 'How long tickets take, by station, hour and dish',
        keywords: 'speed cook ticket time kds',
        onTap: () => Navigator.of(context).push(
          PosPageRoute<void>(
            builder: (_) => KitchenTimesScreen(api: widget.api, token: widget.token),
          ),
        ),
      ),
      _ReportItem(
        id: 'adjustments-report',
        group: 'analytics',
        icon: Icons.receipt_long_outlined,
        title: 'Voids and comps report',
        subtitle: 'What came off the checks: by reason, by person and by manager',
        keywords: 'discounts voids comps removed',
        onTap: () => Navigator.of(context).push(
          PosPageRoute<void>(
            builder: (_) => AdjustmentsScreen(api: widget.api, token: widget.token),
          ),
        ),
      ),
    ],
    if (_may('guests'))
      _ReportItem(
        id: 'guests-report',
        group: 'shift',
        icon: Icons.people_outline,
        title: 'Guests',
        subtitle: 'Phone customers: visits, what they spent, favorites and points',
        keywords: 'customers regulars loyalty directory',
        onTap: () => Navigator.of(context).push(
          PosPageRoute<void>(
            builder: (_) => GuestsScreen(api: widget.api, token: widget.token, device: widget.device ?? ''),
          ),
        ),
      ),
    if (_may('time_clock'))
      _ReportItem(
        id: 'time-clock-hours',
        group: 'shift',
        icon: Icons.schedule,
        title: 'Hours',
        subtitle: 'Who is on the clock, what each person worked, and corrections',
        keywords: 'timesheet payroll punches shifts time clock',
        onTap: () => Navigator.of(context).push(
          PosPageRoute<void>(
            builder: (_) => TimeClockScreen(api: widget.api, token: widget.token, device: widget.device),
          ),
        ),
      ),
    if (_may('waste'))
      _ReportItem(
        id: 'waste-report',
        group: 'shift',
        icon: Icons.delete_sweep_outlined,
        title: 'Waste',
        subtitle: 'What was made and not sold, by reason, by dish and by day',
        keywords: 'spoiled dropped thrown away log',
        onTap: () => Navigator.of(context).push(
          PosPageRoute<void>(
            builder: (_) =>
                WasteScreen(api: widget.api, staffId: widget.staffId ?? '', device: widget.device, token: widget.token),
          ),
        ),
      ),
    if (_may('reports'))
      _ReportItem(
        id: 'contests',
        group: 'shift',
        icon: Icons.emoji_events_outlined,
        title: 'Contests',
        subtitle: _contestsSummary,
        keywords: 'competition leaderboard staff prize',
        onTap: _openContests,
      ),
    if (_may('notes'))
      _ReportItem(
        id: 'shift-notes',
        group: 'shift',
        icon: Icons.sticky_note_2_outlined,
        title: 'Notes for the shift',
        subtitle: 'What everybody sees once after signing in: the specials, what is out',
        keywords: 'specials announcement briefing',
        onTap: () => Navigator.of(context).push(
          PosPageRoute<void>(
            builder: (_) => ShiftNotesScreen(api: widget.api, device: widget.device ?? '', token: widget.token),
          ),
        ),
      ),
    if (_may('logbook'))
      _ReportItem(
        id: 'logbook',
        group: 'shift',
        icon: Icons.menu_book_outlined,
        title: "Manager's log",
        subtitle: 'What happened in a shift, by subject, for the next manager',
        keywords: 'diary journal logbook',
        onTap: () => Navigator.of(context).push(
          PosPageRoute<void>(
            builder: (_) => LogbookScreen(api: widget.api, token: widget.token, device: widget.device ?? ''),
          ),
        ),
      ),
  ];

  static Widget _cardFor(List<_ReportItem> items) => ExpressiveCardGroup(
    children: [
      for (final item in items)
        ListTile(
          key: ValueKey('reports-hub:${item.id}'),
          leading: Icon(item.icon),
          title: Text(item.title),
          subtitle: Text(item.subtitle),
          trailing: const Icon(Icons.chevron_right),
          onTap: item.onTap,
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final all = _allItems(context);
    final query = _search.text.trim().toLowerCase();
    final filtered = query.isEmpty
        ? all
        : [
            for (final item in all)
              if ('${item.title} ${item.subtitle} ${item.keywords}'.toLowerCase().contains(query)) item,
          ];

    final live = [
      for (final i in all)
        if (i.group == 'live') i,
    ];
    final analytics = [
      for (final i in all)
        if (i.group == 'analytics') i,
    ];
    final shift = [
      for (final i in all)
        if (i.group == 'shift') i,
    ];

    final categories = <SettingsCategory>[
      if (live.isNotEmpty)
        SettingsCategory(id: 'live', label: 'Live service & stock', icon: Icons.bolt_outlined, anchor: _liveAnchor),
      if (analytics.isNotEmpty)
        SettingsCategory(
          id: 'analytics',
          label: 'Sales & kitchen',
          icon: Icons.insights_outlined,
          anchor: _analyticsAnchor,
        ),
      if (shift.isNotEmpty)
        SettingsCategory(
          id: 'shift',
          label: 'Guests, shift & logs',
          icon: Icons.assignment_outlined,
          anchor: _shiftAnchor,
        ),
    ];

    return Scaffold(
      appBar: AppBar(
        titleSpacing: _searching ? 0 : null,
        title: _searching
            ? SettingSearchBox(
                controller: _search,
                focusNode: _searchFocus,
                hint: 'Search reports and operations',
                onChanged: (_) => setState(() {}),
                onSubmitted: () => filtered.firstOrNull?.onTap(),
                onClose: _closeSearch,
              )
            : const OneLine('Reports & operations'),
        actions: [
          if (_searching)
            IconButton(tooltip: 'Close search', icon: const Icon(Icons.close), onPressed: _closeSearch)
          else
            IconButton(
              key: const ValueKey('reports-hub-search'),
              tooltip: 'Search reports',
              icon: const Icon(Icons.search),
              onPressed: _openSearch,
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: AsksAgain(
        onAgain: _lost.isEmpty ? null : () => _lost.toList().forEach((again) => unawaited(again())),
        lost: true,
        child: SettingsTwoPane(
          categories: categories,
          hideRail: query.isNotEmpty || !_whole,
          selectedCategory: _selectedCategory,
          onSelectCategory: (id) => setState(() => _selectedCategory = id),
          child: FromTheTop(
            of: query.isEmpty ? null : query,
            child: !_whole
                ? const Center(child: ExpressiveLoadingIndicator())
                : query.isNotEmpty && filtered.isEmpty
                ? MiddleWords(
                    key: const ValueKey('reports-hub-none'),
                    icon: Icons.search_off,
                    words: 'No report matches "${_search.text.trim()}".',
                  )
                : query.isNotEmpty
                ? ListView(padding: const EdgeInsets.all(16), children: [_cardFor(filtered)])
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (live.isNotEmpty)
                        SettingsCategorySection(
                          id: 'live',
                          selectedId: _selectedCategory,
                          children: [
                            SettingsSectionHeader(
                              key: _liveAnchor,
                              title: 'Live service & stock',
                              icon: Icons.bolt_outlined,
                              subtitle: 'Tonight in real time, 86 counts, and incoming website orders',
                              first: true,
                            ),
                            _cardFor(live),
                          ],
                        ),
                      if (analytics.isNotEmpty)
                        SettingsCategorySection(
                          id: 'analytics',
                          selectedId: _selectedCategory,
                          children: [
                            SettingsSectionHeader(
                              key: _analyticsAnchor,
                              title: 'Sales, dishes & kitchen',
                              icon: Icons.insights_outlined,
                              subtitle: 'End-of-day totals, historical comparisons, menu mix, and ticket speed',
                              first: live.isEmpty || _selectedCategory != null,
                            ),
                            _cardFor(analytics),
                          ],
                        ),
                      if (shift.isNotEmpty)
                        SettingsCategorySection(
                          id: 'shift',
                          selectedId: _selectedCategory,
                          children: [
                            SettingsSectionHeader(
                              key: _shiftAnchor,
                              title: 'Guests, shift & logs',
                              icon: Icons.assignment_outlined,
                              subtitle: 'Guest directory, time clock hours, waste log, contests, and shift notes',
                              first: (live.isEmpty && analytics.isEmpty) || _selectedCategory != null,
                            ),
                            _cardFor(shift),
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

class _ReportItem {
  const _ReportItem({
    required this.id,
    required this.group,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.keywords,
    required this.onTap,
  });

  final String id;
  final String group;
  final IconData icon;
  final String title;
  final String subtitle;
  final String keywords;
  final VoidCallback onTap;
}
