import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../live.dart';
import '../made_once.dart';
import '../party_text.dart';
import '../reservations.dart' show Book;
import '../table_timers.dart' show TimerLevel;
import '../takeout.dart' show clockTime;
import '../waitlist.dart';
import 'bar_note.dart';
import 'bonus_due.dart';
import 'booked_mark.dart';
import 'expressive.dart';
import 'fold_away.dart';
import 'guest_tag_mark.dart';
import 'middle_words.dart';
import 'not_read.dart';
import 'party_dialog.dart';
import 'party_text.dart';
import 'row_card.dart';
import 'say.dart';
import 'tag_guest.dart';
import 'texts_screen.dart' show showTextsWith;
import 'theme.dart';

/// What the waitlist was left with when a party is to sit down: the floor map comes up, and the next table
/// tapped is theirs.
class SeatParty {
  const SeatParty(this.party);

  final WaitParty party;
}

/// The waitlist was left for the reservation book (docs/reservations.md).
class OpenReservations {
  const OpenReservations();
}

/// The waitlist (docs/waitlist.md): the parties waiting for a table tonight, in the order they came. Each
/// says how long it has waited beside the wait it was told, amber when that time is nearly up and red once
/// it has passed. A party is put on the list with **Add party**, sits down with **Seat** (the floor map
/// comes up for its table), and a tap on it offers the rest: called, change, left, no-show. The ones that
/// went off the list tonight are underneath, each with a way back onto it.
///
/// A party that left a number has a button that texts its guest that the table is ready, where the hub sends
/// texts and whoever is at the screen may text with guests (party_text.dart). What became of the text and
/// what the guest answers stand beside the name.
///
/// At the top, when tables are booked for today that are still to sit down, a row says how many and which
/// is next (docs/reservations.md): a walk-in is told a wait with the book in sight. It leads to the book.
///
/// The hub keeps the list and tells this screen when another one changed it. Pops a [SeatParty] when a party
/// is to be seated and an [OpenReservations] for the reservation book; nothing otherwise.
class WaitlistScreen extends StatefulWidget {
  const WaitlistScreen({
    super.key,
    required this.api,
    required this.staffId,
    this.list,
    this.book,
    this.nowMs,
    this.device,
    this.texts = true,
  });

  final PosApi api;

  /// This device's name, for the PIN that tags a guest from their line of the list (docs/guest-list.md,
  /// "From a reservation or the waitlist"). Null offers no Tags button.
  final String? device;

  /// Whether whoever is at the screen may text with guests (the power `texts`). The hub says so itself with
  /// each list it gives them ([PartyText.can]). This is for the list shown while no hub answers, which
  /// somebody else may have read on this device.
  final bool texts;

  /// Who is at the screen: the list keeps who put a party on it and who took it off.
  final String staffId;

  /// The list as the screen underneath last read it, shown until the hub answers.
  final Waitlist? list;

  /// Today's reservation book as the screen underneath last read it, likewise.
  final Book? book;

  /// The hub's clock; the app's reading of it when null.
  final int Function()? nowMs;

  @override
  State<WaitlistScreen> createState() => _WaitlistScreenState();
}

enum _Do { seat, called, change, left, noShow, tags, ready, texts }

class _WaitlistScreenState extends State<WaitlistScreen> {
  late Waitlist? _list = widget.list;
  late Book? _book = widget.book; // today's reservations, for the row of booked tables still to come
  bool _away = false; // no hub answers: the list is what was last read
  String? _refused; // a hub answers and will not give the list: in its words
  // What the middle says of a list that could not be read (`notRead`), while there is none to show. Null
  // while the hub is asked, and for good once it gave the list.
  String? _notRead;
  bool _older = false; // the hub that answers has no waitlist
  bool _earlier = false; // the parties that went off the list are shown
  String? _busy; // the party a change is on its way for
  Timer? _timer;
  // Rings once, at the next moment the clock alone changes a wait shown here: its minutes, or its colour.
  Timer? _clock;
  final _texted = MadeOnce<(String, bool)>(); // a tap on Table ready, by its party, and whether it is one more
  late final _poll = SafetyPoll(widget.api.live);
  late final _reader = Paced(const Duration(seconds: 1), _read);
  StreamSubscription<LiveChange>? _live;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (_poll.due()) unawaited(_reader.now(must: false));
    });
    _live = widget.api.live.changes.listen((change) {
      if (change.waitlist || change.texts || change.reservations || change.everything) _reader();
    });
    unawaited(_reader.now());
    _armClock();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _clock?.cancel();
    unawaited(_live?.cancel());
    _reader.cancel();
    super.dispose();
  }

  int _now() => (widget.nowMs ?? widget.api.nowMs)();

  /// Today's book, for the row of booked tables. A hub that does not answer, or one older than the book,
  /// leaves the row as it was: the list is what this screen is for.
  Future<void> _readBook() async {
    try {
      final book = await widget.api.reservations();
      if (!mounted || identical(book, _book)) return;
      setState(() => _book = book);
      _armClock();
    } on ApiException {
      // the row keeps what it showed
    }
  }

  Future<void> _read() async {
    _poll.asked();
    unawaited(_readBook());
    try {
      // the list itself asks for the bonus that is due each party: the host says it at the door
      final list = await widget.api.waitlist(bonus: true);
      if (!mounted) return;
      if (list == null) {
        if (!_older) setState(() => _older = true);
        return;
      }
      // with no hub answering, the api hands back the list as it was last read
      final away = !widget.api.connection.value.isOnline;
      if (identical(list, _list) && away == _away && _refused == null && !_older) return;
      setState(() {
        _list = list;
        _away = away;
        _refused = null;
        _notRead = null;
        _older = false;
      });
      _armClock();
    } on ApiException catch (err) {
      if (!mounted) return;
      // No hub answered, or one did and would not give the list: the bar says which. With no list to show,
      // the middle says that it could not be read, where "Nobody is waiting" would be a guess.
      final away = err.status == null;
      final refused = away ? null : (err.detail?['message'] as String?) ?? err.message;
      final words = _list == null ? notRead(err, 'The waitlist') : null;
      if (away == _away && refused == _refused && words == _notRead) return;
      setState(() {
        _away = away;
        _refused = refused;
        _notRead = words;
      });
    }
  }

  void _armClock() {
    _clock?.cancel();
    final now = _now();
    final turns = [?_list?.nextChange(now), ?_book?.nextChange(now)];
    if (turns.isEmpty) return;
    final next = turns.reduce((a, b) => a < b ? a : b);
    final wait = Duration(milliseconds: (next - now).clamp(1000, 60000) + 200);
    _clock = Timer(wait, () {
      if (!mounted) return;
      setState(() {});
      _armClock();
    });
  }

  void _say(String words, {Key? key}) {
    ScaffoldMessenger.of(context).say(SnackBar(key: key, content: Text(words)));
  }

  /// Makes one change at the hub and shows the list as it stands afterwards. What the hub refuses, and a hub
  /// that does not answer, is said in a line at the bottom.
  Future<Waitlist?> _change(String partyId, Future<Waitlist> Function() call) async {
    if (_busy != null) return null;
    setState(() => _busy = partyId);
    try {
      final list = await call();
      if (!mounted) return list;
      setState(() {
        _list = list;
        _away = false;
      });
      _armClock();
      return list;
    } on ApiException catch (err) {
      if (!mounted) return null;
      _say(
        err.status == null
            ? 'The hub cannot be reached, and the list is kept there. Try again in a moment.'
            : err.detail?['message'] as String? ?? err.message,
        key: const ValueKey('waitlist-problem'),
      );
      unawaited(_reader.now());
      return null;
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _add() async {
    final list = await showDialog<Waitlist>(
      context: context,
      builder: (_) => PartyDialog(api: widget.api, staffId: widget.staffId, list: _list ?? const Waitlist()),
    );
    if (list == null || !mounted) return;
    setState(() {
      _list = list;
      _away = false;
    });
    _armClock();
  }

  Future<void> _edit(WaitParty party) async {
    final list = await showDialog<Waitlist>(
      context: context,
      builder: (_) => PartyDialog(
        api: widget.api,
        staffId: widget.staffId,
        list: _list ?? const Waitlist(),
        party: party,
        nowMs: widget.nowMs,
      ),
    );
    if (list == null || !mounted) return;
    setState(() {
      _list = list;
      _away = false;
    });
    _armClock();
  }

  void _seat(WaitParty party) => Navigator.of(context).pop(SeatParty(party));

  /// What is shown of a party's texts to whoever is at the screen.
  PartyText? _textOf(WaitParty party) => widget.texts ? party.text : party.text?.withoutTheGuests;

  /// The guest is texted that the table is ready; once more with [again]. The message that says so has the way
  /// back, for the seconds the hub holds the text.
  Future<void> _sayReady(WaitParty party, {bool again = false}) async {
    final api = widget.api, me = widget.staffId, messenger = ScaffoldMessenger.of(context);
    PartyTexted? done;
    await _change(party.id, () async {
      try {
        final texted = await _texted.send((party.id, again), (id) {
          return api.textParty(me, party.id, id: id, again: again);
        });
        done = texted;
        return texted.list;
      } on ApiException catch (err) {
        final why = err.status == 403
            ? ApiException('Only ${api.powers.value.whose('texts')} can text with guests.', status: 403)
            : err;
        if (!mounted && messenger.mounted) sayNotTexted(messenger, party, why); // (else the list says it)
        throw why;
      }
    });
    if (done case final done? when messenger.mounted) {
      sayTexted(
        messenger,
        party,
        done,
        onUndo: (held) async {
          final list = await takeTextBack(api, me, party, held, messenger);
          if (list == null || !mounted) return;
          setState(() => _list = list);
          _armClock();
        },
      );
    }
  }

  /// The conversation with the party's guest. What was unread in it is read by then, so the list is read anew.
  Future<void> _texts(WaitParty party) async {
    await showTextsWith(
      context,
      api: widget.api,
      staffId: widget.staffId,
      phone: party.phone,
      name: party.name,
      device: widget.device ?? '',
    );
    if (mounted) unawaited(_reader.now());
  }

  /// A party was tapped: what can be done with it, as buttons.
  Future<void> _open(WaitParty party) async {
    final picked = await showModalBottomSheet<_Do>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _PartySheet(
        party: party,
        text: _textOf(party),
        waited: party.waitedAt(_now()),
        tags: widget.device != null && canTagGuest(party.phone),
      ),
    );
    if (picked == null || !mounted) return;
    final api = widget.api, me = widget.staffId;
    switch (picked) {
      case _Do.seat:
        _seat(party);
      case _Do.called:
        await _change(party.id, () => api.partyCalled(me, party.id, on: party.calledMs == null));
      case _Do.change:
        await _edit(party);
      case _Do.left:
        final list = await _change(party.id, () => api.partyLeft(me, party.id));
        if (list != null && mounted) _undo(party, '${party.name} is off the list');
      case _Do.noShow:
        final list = await _change(party.id, () => api.partyLeft(me, party.id, why: 'no_show'));
        if (list != null && mounted) _undo(party, '${party.name} is off the list as a no-show');
      case _Do.tags:
        await _tag(party);
      case _Do.ready:
        await _sayReady(party, again: party.text?.told ?? false);
      case _Do.texts:
        await _texts(party);
    }
  }

  /// The guest's tags, put on or taken off from their line of the list by whoever may read the guest list.
  /// They are the number's and not the party's: the list only shows them, and reads again to do so.
  Future<void> _tag(WaitParty party) async {
    final device = widget.device;
    if (device == null) return;
    final kept = await tagGuestHere(context, api: widget.api, device: device, name: party.name, phone: party.phone);
    if (kept == null || !mounted) return;
    ScaffoldMessenger.of(context)
        .say(SnackBar(key: const ValueKey('guest-tagged'), content: Text(tagsSavedWords(party.name, kept))));
    await _read();
  }

  /// Says a party went off the list, with the way back beside it. The message outlives the page: **Put back**
  /// does it from the floor map too.
  void _undo(WaitParty party, String words) {
    final api = widget.api, me = widget.staffId, messenger = ScaffoldMessenger.of(context);
    messenger.say(
      SnackBar(
        // A button does not keep it up: Flutter would, until it is tapped, and it was written to go.
        persist: false,
        key: const ValueKey('party-off'),
        content: Text(words),
        action: SnackBarAction(
          label: 'Put back',
          onPressed: () => unawaited(mounted ? _back(party, quiet: true) : _backFromAfar(api, me, party, messenger)),
        ),
      ),
    );
  }

  /// Puts a party back on the list once the page is gone, and says so: the list does not show it then.
  static Future<void> _backFromAfar(
    PosApi api,
    String staffId,
    WaitParty party,
    ScaffoldMessengerState messenger,
  ) async {
    String said;
    try {
      await api.partyBack(staffId, party.id);
      said = '${party.name} is back on the list';
    } on ApiException catch (err) {
      said = err.status == null
          ? 'The hub cannot be reached: ${party.name} may still be off the list.'
          : err.detail?['message'] as String? ?? err.message;
    }
    if (messenger.mounted) messenger.say(SnackBar(key: const ValueKey('party-is-back'), content: Text(said)));
  }

  Future<void> _back(WaitParty party, {bool quiet = false}) async {
    final list = await _change(party.id, () => widget.api.partyBack(widget.staffId, party.id));
    if (list == null || !mounted || quiet) return;
    _say(
      party.isSeated && party.tableLabel.isNotEmpty
          ? '${party.name} is back on the list. The check at ${party.tableLabel} stays as it is.'
          : '${party.name} is back on the list',
      key: const ValueKey('party-is-back'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final list = _list;
    final now = _now();
    final waiting = list?.waiting ?? const <WaitParty>[];
    final earlier = list?.earlier ?? const <WaitParty>[];
    final counts = list?.counts ?? const WaitCounts();
    final toCome = _book?.toCome ?? const [];
    final width = MediaQuery.sizeOf(context).width;
    final side = width > 744 ? (width - 720) / 2 : 12.0;
    // What a hub said against giving the list is the bar's to say while the list is up; with none to show
    // the middle has it.
    final refused = list == null ? null : _refused;
    final behind = (_away || refused != null) && !_older;
    return Scaffold(
      // While the hub cannot be reached, or will not give the list, the bar says so, in its colour and in the
      // line under its title: the list under it stays where it is (bar_note.dart).
      appBar: AppBar(
        backgroundColor: awayBarColor(context, away: behind),
        title: BarTitle(
          title: const Text('Waitlist'),
          // With no list to show there is nothing that may be behind: the bar says where the list is.
          note: behind
              ? (refused ?? (list == null ? 'The hub is not answering: the list is kept there' : awayWords))
              : waiting.isNotEmpty
              ? '${waiting.length == 1 ? '1 party' : '${waiting.length} parties'} · ${guestWords(counts.guests)}'
              : null,
          briefer: !behind
              ? const []
              : refused == null
              ? awayBriefer
              : [firstOf(refused)],
          noteKey: ValueKey(behind ? 'waitlist-away' : 'waitlist-count'),
          noteColor: behind ? null : scheme.onSurfaceVariant,
        ),
        actions: [
          // The way over to the reservation book: by its name where there is room for it.
          if (width < 600)
            IconButton(
              key: const ValueKey('waitlist-reservations'),
              tooltip: 'Reservations',
              onPressed: () => Navigator.of(context).pop(const OpenReservations()),
              icon: const Icon(Icons.event_available_outlined),
            )
          else
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: TextButton.icon(
                key: const ValueKey('waitlist-reservations'),
                onPressed: () => Navigator.of(context).pop(const OpenReservations()),
                icon: const Icon(Icons.event_available_outlined),
                label: const Text('Reservations'),
              ),
            ),
        ],
      ),
      floatingActionButton: _older
          ? null
          : FloatingActionButton.extended(
              key: const ValueKey('party-add'),
              onPressed: _add,
              icon: const Icon(Icons.person_add_alt_1_outlined),
              label: const Text('Add party'),
            ),
      body: Column(
        children: [
          Expanded(
            child: _older
                // a hub from before the waitlist: said as every such place says it
                ? const NotRead(
                    key: ValueKey('waitlist-older'),
                    older: true,
                    words: 'This hub is older than the waitlist. Update the hub for it.',
                  )
                : list == null
                // Nothing a hub said yet: reading, or (no hub gave it) not read, with the way to ask again.
                // Never "Nobody is waiting": that is for the hub to say (docs/one-look.md).
                ? (_notRead != null
                      ? NotRead(
                          key: const ValueKey('waitlist-not-read'),
                          words: _notRead!,
                          onAgain: () {
                            setState(() => _notRead = null); // reading again, and it shows
                            unawaited(_reader.now());
                          },
                        )
                      : const Center(child: ExpressiveLoadingIndicator()))
                : waiting.isEmpty && toCome.isEmpty && earlier.isEmpty
                // An empty list says so as every empty place does, in the middle of the screen.
                ? const MiddleWords(
                    key: ValueKey('waitlist-empty'),
                    icon: Icons.groups_2_outlined,
                    words: 'Nobody is waiting.',
                  )
                : ListView(
                    key: const ValueKey('waitlist'),
                    // A tablet keeps the rows a hand's width: a name and its Seat button stay together.
                    padding: EdgeInsets.fromLTRB(side, 10, side, 88),
                    children: [
                      if (toCome.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: BookedToCome(
                            key: const ValueKey('waitlist-booked'),
                            toCome: toCome,
                            nowMs: now,
                            onTap: () => Navigator.of(context).pop(const OpenReservations()),
                          ),
                        ),
                      // Nobody waits, and something else is on the screen (tables booked for today, who sat
                      // down earlier): the same words head the part that is empty.
                      if (waiting.isEmpty)
                        const MiddleWords(
                          key: ValueKey('waitlist-empty'),
                          icon: Icons.groups_2_outlined,
                          words: 'Nobody is waiting.',
                          snug: true,
                        ),
                      for (final party in waiting)
                        _PartyCard(
                          key: ValueKey('party:${party.id}'),
                          party: party,
                          text: _textOf(party),
                          nowMs: now,
                          waited: party.waitedAt(now),
                          level: party.levelAt(now),
                          calledAgo: party.calledMs == null ? null : ((now - party.calledMs!) ~/ 60000).clamp(0, 999),
                          busy: _busy == party.id,
                          onTap: () => _open(party),
                          onSeat: () => _seat(party),
                          onReady: () => _sayReady(party),
                          onTexts: () => _texts(party),
                        ),
                      if (earlier.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        ListTile(
                          key: const ValueKey('waitlist-earlier'),
                          dense: true,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          title: Text(
                            [
                              'Earlier tonight',
                              if (counts.seated > 0) '${counts.seated} seated',
                              if (counts.left > 0) '${counts.left} left',
                            ].join(' · '),
                            style: theme.textTheme.titleSmall,
                          ),
                          subtitle: counts.averageWaitMinutes == null
                              ? null
                              : Text('Seated after ${waitWords(counts.averageWaitMinutes!)} on average'),
                          trailing: FoldArrow(out: _earlier),
                          onTap: () => setState(() => _earlier = !_earlier),
                        ),
                        Unfold(
                          open: _earlier,
                          builder: (context) => Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final party in earlier)
                                ListTile(
                                  key: ValueKey('earlier:${party.id}'),
                                  dense: true,
                                  contentPadding: const EdgeInsets.only(left: 12, right: 4),
                                  leading: _SizeBadge(size: party.size, muted: true),
                                  title: Text(party.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                                  subtitle: Text(
                                    [
                                      if (party.isSeated)
                                        party.tableLabel.isEmpty ? 'Seated' : 'Seated at ${party.tableLabel}'
                                      else
                                        leftWords(party.leftWhy),
                                      if (party.waitedMinutes != null) 'after ${waitWords(party.waitedMinutes!)}',
                                      if (party.endedBy.isNotEmpty) party.endedBy,
                                    ].join(' · '),
                                  ),
                                  trailing: TextButton(
                                    key: ValueKey('party-back:${party.id}'),
                                    onPressed: _busy != null ? null : () => _back(party),
                                    child: const Text('Put back'),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

/// How many guests a party is, in a square: what a host looks for first when a table of four comes free.
class _SizeBadge extends StatelessWidget {
  const _SizeBadge({required this.size, this.muted = false});

  final int size;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: muted ? scheme.surfaceContainerHighest : scheme.primaryContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        '$size',
        semanticsLabel: guestWords(size),
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w800,
          color: muted ? scheme.onSurfaceVariant : scheme.onPrimaryContainer,
          fontFeatures: PosTheme.tabular,
        ),
      ),
    );
  }
}

/// One waiting party: how many, the name, how long it has waited beside what it was told, the button that
/// texts its guest, and **Seat**.
class _PartyCard extends StatelessWidget {
  const _PartyCard({
    super.key,
    required this.party,
    required this.text,
    required this.nowMs,
    required this.waited,
    required this.level,
    required this.calledAgo,
    required this.busy,
    required this.onTap,
    required this.onSeat,
    required this.onReady,
    required this.onTexts,
  });

  final WaitParty party;

  /// The texts with its guest; null where none can go to them.
  final PartyText? text;
  final int nowMs;
  final int waited;
  final TimerLevel level;

  /// The minutes since it was told its table is ready; null when it was not.
  final int? calledAgo;
  final bool busy;
  final VoidCallback onTap;
  final VoidCallback onSeat;
  final VoidCallback onReady;
  final VoidCallback onTexts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final pos = PosColors.of(context);
    final (pill, pillText) = switch (level) {
      TimerLevel.ok => (scheme.surfaceContainerHighest, scheme.onSurface),
      TimerLevel.warn => (pos.timerWarn, pos.timerWarnText),
      TimerLevel.late => (pos.timerLate, pos.timerLateText),
    };
    final small = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final quoted = party.quotedMinutes;
    final text = this.text;
    final seat = FilledButton.tonal(
      key: ValueKey('party-seat:${party.id}'),
      style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10)),
      onPressed: busy ? null : onSeat,
      child: const Text('Seat'),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: RowCard.gap),
      child: RowCard(
        onTap: busy ? null : onTap,
        leading: _SizeBadge(size: party.size),
        title: PartyName(name: party.name, text: text, nowMs: nowMs),
        subtitle: Wrap(
          spacing: 6,
          runSpacing: 2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Container(
              key: ValueKey('party-wait:${party.id}'),
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
              decoration: BoxDecoration(color: pill, borderRadius: BorderRadius.circular(8)),
              child: Text(
                waitWords(waited),
                semanticsLabel:
                    'waited ${waitWords(waited)}'
                    '${level == TimerLevel.late
                        ? ', past the time told'
                        : level == TimerLevel.warn
                        ? ', nearly the time told'
                        : ''}',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: pillText,
                  fontWeight: FontWeight.w700,
                  fontFeatures: PosTheme.tabular,
                ),
              ),
            ),
            Text(quoted == null ? 'no time told' : 'told ${waitWords(quoted)}', style: small),
            if (calledAgo != null)
              Text(
                calledAgo == 0 ? 'called just now' : 'called ${waitWords(calledAgo!)} ago',
                key: ValueKey('party-called:${party.id}'),
                style: small?.copyWith(color: scheme.primary, fontWeight: FontWeight.w600),
              ),
            // who it is, as the guest list has them ("VIP"), before what they asked for
            for (final tag in party.tags) GuestTagMark(tag, key: ValueKey('party-tag:${party.id}:$tag')),
            // and the bonus a check of today would earn them, for the host to say at the door
            if (party.backDue > 0)
              BonusDue(
                key: ValueKey('party-back-due:${party.id}'),
                points: party.backDue,
                what: BonusDue.forComingBack,
                style: small,
              )
            else if (party.firstDue > 0)
              BonusDue(
                key: ValueKey('party-first-due:${party.id}'),
                points: party.firstDue,
                what: BonusDue.forAFirstVisit,
                style: small,
              ),
            if (party.note.isNotEmpty) Text(party.note, style: small),
          ],
        ),
        trailing: text == null || !text.can
            ? seat
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PartyTextButton(
                    key: ValueKey('party-text:${party.id}'),
                    name: party.name,
                    text: text,
                    onReady: busy ? null : onReady,
                    onTexts: busy ? null : onTexts,
                  ),
                  const SizedBox(width: 6),
                  seat,
                ],
              ),
      ),
    );
  }
}

/// What can be done with a waiting party, as buttons, under what the host knows of it.
class _PartySheet extends StatelessWidget {
  const _PartySheet({required this.party, required this.text, required this.waited, this.tags = false});

  final WaitParty party;
  final PartyText? text;
  final int waited;

  /// Whether Tags is among the buttons: the party has a phone number to keep the guest's tags by.
  final bool tags;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final quoted = party.quotedMinutes;
    final text = this.text;
    Widget button(_Do what, String key, IconData icon, String label, {bool strong = false}) {
      final child = Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 22),
          const SizedBox(height: 4),
          Text(label, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis),
        ],
      );
      final style = FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      );
      void pick() => Navigator.of(context).pop(what);
      return strong
          ? FilledButton(key: ValueKey('party-do:$key'), style: style, onPressed: pick, child: child)
          : FilledButton.tonal(key: ValueKey('party-do:$key'), style: style, onPressed: pick, child: child);
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(party.label, style: theme.textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              [
                'Came at ${clockTime(party.atMs)}',
                'waited ${waitWords(waited)}',
                quoted == null ? 'no time told' : 'told ${waitWords(quoted)}',
                if (party.by.isNotEmpty) 'added by ${party.by}',
              ].join(' · '),
              style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
            if (party.phone.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  children: [
                    Icon(Icons.phone_outlined, size: 18, color: scheme.onSurfaceVariant),
                    const SizedBox(width: 6),
                    SelectableText(
                      party.phone,
                      key: const ValueKey('party-sheet-phone'),
                      style: theme.textTheme.titleMedium,
                    ),
                  ],
                ),
              ),
            if (partyTextLine(party, text, onTap: () => Navigator.of(context).pop(_Do.texts)) case final line?)
              Padding(padding: const EdgeInsets.only(top: 8), child: line),
            if (party.tags.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(
                  key: const ValueKey('party-sheet-tags'),
                  spacing: 6,
                  runSpacing: 4,
                  children: [for (final tag in party.tags) GuestTagMark(tag)],
                ),
              ),
            if (party.dueSaid case final due?)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: BonusDueLine(due, key: const ValueKey('party-sheet-due')),
              ),
            if (party.note.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(party.note, key: const ValueKey('party-sheet-note'), style: theme.textTheme.bodyLarge),
              ),
            const SizedBox(height: 14),
            // The same grid of buttons a dish's choices are, three across: each tall enough for its picture
            // and two lines of words at the size the person reads at.
            GridView(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                mainAxisExtent: 44 + MediaQuery.textScalerOf(context).scale(40),
              ),
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                button(_Do.seat, 'seat', Icons.event_seat_outlined, 'Seat', strong: true),
                button(
                  _Do.called,
                  'called',
                  party.calledMs == null ? Icons.campaign_outlined : Icons.undo,
                  party.calledMs == null ? 'Called' : 'Not called',
                ),
                button(_Do.change, 'change', Icons.edit_outlined, 'Change'),
                button(_Do.left, 'left', Icons.directions_walk, 'Left'),
                button(_Do.noShow, 'no_show', Icons.person_off_outlined, 'No-show'),
                if (tags) button(_Do.tags, 'tags', Icons.sell_outlined, 'Tags'),
                // (after all the others: it is there for some parties alone, and no other moves for it)
                if (text != null && text.can && !text.stopped)
                  button(
                    _Do.ready,
                    'ready',
                    Icons.send_to_mobile_outlined,
                    text.told ? 'Text again' : PartyTextButton.ready,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
