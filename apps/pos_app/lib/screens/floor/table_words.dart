part of '../floor_view.dart';

/// One thing a table says of itself: a line of words, or two for a booking with its party's name.
class _Part {
  const _Part(this.rank, this.high, this.wide, this.child, {this.lesser});

  /// How soon it is left out when the table has not the room for everything: the highest first. The
  /// table's own name is never left out.
  final int rank;

  /// The room it takes: its height, and the width it is written at when nothing presses.
  final double high, wide;
  final Widget child;

  /// What takes its place before it is left out altogether: the minutes without the party's size, a
  /// booking's time without its name.
  final _Part? lesser;
}

/// What a table says ([_TableWords]): each line with the room it has where it stands, how far down from the
/// table's middle the lines stand together, and what found no room on the table at all.
typedef _Wording = ({List<(_Part, double)> said, double down, bool holdLeft, bool starLeft, bool whoseLeft});

/// What is written on a table, upright and centred on it: its name, and of a busy table whose it is, who
/// sits there, how many and for how long, what it has run up, and the booking it is wanted for next.
///
/// Every line is written at a size that reads, in points of the screen, a little larger on a larger table
/// and never smaller than the smallest type the map uses. A table that has not the room for every line says
/// less, not the same in smaller letters: what matters least at a glance is left out first (the total, then
/// the guest's name, the booking, the server, and last the party and its minutes), and a tap on the table
/// tells the rest. The table's shape decides the room: a round table and one turned on its corner are
/// widest across the middle, so their lines are fitted to where each one stands.
///
/// A reader who has type set larger has it larger here too, as far as a table can give it. Whose table it
/// is counts for more: a table that could name its server in smaller type, down to the size everyone else
/// reads, and not in the reader's, is written in the largest that still names the server.
class _TableWords extends StatelessWidget {
  const _TableWords({
    required this.place,
    required this.checks,
    required this.holds,
    required this.guests,
    required this.clock,
    this.ringed = false,
  });

  final TablePlace place;
  final List<TableCheck> checks;

  /// The table has a countdown ring, and with it a badge on its upper edge when the time runs out: the
  /// words keep clear of where that stands.
  final bool ringed;

  /// Dishes wait to be carried to the table, which a badge on its lower edge says.
  bool get ready => checks.any((check) => check.ready > 0);

  /// The table's reservations when one of them is to be shown now; none otherwise.
  final List<TableHold> holds;
  final List<SeatedParty> guests;
  final ValueListenable<int> clock;

  /// The size of the table's name and of its other words on a table whose shorter side is [side] points.
  static double nameSize(double side) => (side * 0.25).clamp(12.0, 22.0);
  static double wordSize(double side) => (side * 0.158).clamp(10.5, 13.5);

  /// How wide [text] is written at [size], near enough to tell what fits: by the letter, so the answer is
  /// the same on every device and takes no measuring.
  static double _wide(String text, double size, [double perLetter = 0.58]) => text.characters.length * size * perLetter;

  /// How much smaller than written a line may be drawn to fit before it is left out instead.
  static const _squeezed = 0.92;

  /// The room across the table for a line that stands from [top] down [high] points, measured from the
  /// table's middle: the width of the table where the letters are, which leave some of a line's height
  /// empty above and below them.
  double _room(double top, double high, double inset) =>
      place.roomAt(top + high * 0.16, top + high * 0.9, inset: inset);

  /// How near a name may come to the edge of a table that is too small for it as it is written.
  static const _air = 0.75;

  /// How wide the name of a table is drawn that stands on it alone and is too large for it, [high] and [wide] as it is
  /// written: letters that are drawn smaller are lower too, and stand where a round table and one turned on its corner
  /// are wider.
  double _alone(double high, double wide, double inset) {
    for (var size = 1.0; size > 0.4; size -= 0.02) {
      if (_room(-high * size / 2, high * size, inset) >= wide * size) return wide * size;
    }
    return 0;
  }

  /// How much larger than written the reader has type set: it counts, as far as a table can give it.
  static double larger(BuildContext context) => (MediaQuery.textScalerOf(context).scale(100) / 100).clamp(1.0, 1.3);

  @override
  Widget build(BuildContext context) {
    final wording = _wording(PosColors.of(context), larger(context));
    return MediaQuery.withNoTextScaling(
      child: Transform.translate(
        offset: Offset(0, wording.down),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (part, room) in wording.said)
              SizedBox(
                // (a table too small even for its name has it drawn as small as it takes)
                width: math.max(room, 6),
                height: part.high,
                child: FittedBox(fit: BoxFit.scaleDown, child: part.child),
              ),
          ],
        ),
      ),
    );
  }

  /// Whether the table is wanted for a booking, and whether a guest at it carries a tag, with no room to
  /// say so: not in a line of its own and not beside the table's name. The map then puts a small mark on
  /// the table's edge ([_EdgeMark]), so that neither is ever missing from it.
  (bool, bool) left(PosColors colors, double larger) {
    final wording = _wording(colors, larger);
    return (wording.holdLeft, wording.starLeft);
  }

  /// What the table says to a reader who has type set [larger]: in that type, or in the largest under it
  /// that leaves room for the server's name when that type leaves none.
  _Wording _wording(PosColors colors, double larger) {
    final asSet = _wordingAt(colors, larger);
    if (!asSet.whoseLeft || larger <= 1) return asSet;
    for (var less = larger - 0.1; less > 0.899; less -= 0.1) {
      final smaller = _wordingAt(colors, math.max(less, 1.0));
      if (!smaller.whoseLeft) return smaller;
    }
    return asSet;
  }

  /// What the table says in type [larger] than written: each line with the room it has where it stands,
  /// how far down from the table's middle they stand together, and what found no room.
  _Wording _wordingAt(PosColors colors, double larger) {
    final table = place.table;
    final check = checks.firstOrNull;
    final (fill, border, ink) = _stageStyle(colors, check?.stage);
    final name = nameSize(place.side) * larger, word = wordSize(place.side) * larger;
    final edge = check == null ? _TableTile.edge(place.side, busy: false) : _Ring.reach(place.side);
    final inset = edge + (check == null ? 2 : 1.5);
    final server = shortName(check?.server);
    final tagged = guests.any((party) => party.tags.isNotEmpty);
    final more = checks.length > 1 ? ' +${checks.length - 1}' : '';
    final look = holds.isEmpty ? null : _holdLook(holds, clock.value, seated: check != null);

    TextStyle words(FontWeight weight, {Color? color, double? size}) => TextStyle(
      fontSize: size ?? word,
      height: 1.2,
      fontWeight: weight,
      color: color ?? ink,
      fontFeatures: PosTheme.tabular,
    );

    // A booking, as much of it as there is room for: the time with whose it is, the time, the mark alone.
    Widget holdMark({required bool named, bool brief = false, double? size}) => _Ticking<_HoldLook?>(
      // It follows the clock only where its colour turns and where its time is long past.
      clock: clock,
      read: (now) => _holdLook(holds, now, seated: check != null),
      builder: (context, look) => look == null
          ? const SizedBox.shrink()
          : _HoldMark(
              key: ValueKey('table-hold:${table.id}'),
              look: look,
              named: named,
              brief: brief,
              ink: ink,
              line: border,
              size: size ?? word * 0.92,
            ),
    );
    _Part booking({required bool named, bool brief = false}) => _Part(
      3,
      word * (named ? 2.62 : 1.5),
      brief
          ? word * 1.7
          : math.max(
              _wide(
                    '${look!.hold.isHere ? 'here' : look.hold.clockBrief}${look.more > 0 ? ' +${look.more}' : ''}',
                    word * 0.92,
                  ) +
                  word * 1.9,
              named ? _wide('${_HoldMark.short(look.hold.name)} ${look.hold.size}p', word * 0.95, 0.6) : 0,
            ),
      holdMark(named: named, brief: brief),
      lesser: named
          ? booking(named: false)
          : brief
          ? null
          : booking(named: false, brief: true),
    );
    // Who sits here, by as many letters of the name as there is room for.
    _Part guest(int letters) => _Part(
      4,
      word * 1.3,
      _wide(_GuestMark.words(guests, letters), word * 0.95, 0.6) + (tagged ? word * 1.25 : 0),
      _GuestMark(
        key: ValueKey('table-guest:${table.id}'),
        tableId: table.id,
        guests: guests,
        letters: letters,
        ink: ink,
        size: word * 0.95,
      ),
      lesser: letters > 5 ? guest(letters - 2) : null,
    );

    // "4p " in front of the table's minutes; nothing for a check that counts no guests
    final party = switch (check?.guests) {
      final count? => '${count}p ',
      null => '',
    };

    // Everything the table could say under its name, from the top down.
    final parts = <_Part>[
      // whose table it is: the server who opened it, or the one it was given to
      if (server.isNotEmpty)
        _Part(
          2,
          word * 1.42,
          _wide(server, word * 0.95) + word * 0.9,
          Container(
            key: ValueKey('table-server:${table.id}'),
            padding: EdgeInsets.symmetric(horizontal: word * 0.45, vertical: word * 0.04),
            // on the colour the table's words are written in, not on its ring's: the ring's colour is
            // half way between light and dark, and no word on it can be read (2.9 to 1 in the light look)
            decoration: BoxDecoration(color: ink, borderRadius: BorderRadius.circular(word * 0.5)),
            child: Text(
              server,
              style: words(FontWeight.w800, color: fill, size: word * 0.95).copyWith(letterSpacing: 0.1),
            ),
          ),
        ),
      // who sits here: the party the host seated, by its name, with a star when a guest of it carries a
      // tag. It stands in the middle of the table, where a round table and one turned on its corner are
      // widest.
      if (check != null && guests.isNotEmpty) guest(_GuestMark.most),
      // how many, and the minutes since the table was sat: the one word here that follows the clock. A
      // check that counts no guests (the location turned **Guests and seats** off) says the minutes alone.
      if (check != null)
        _Part(
          1,
          word * 1.3,
          _wide('${party}88m$more', word),
          _Ticking<int>(
            clock: clock,
            read: check.minutesOpen,
            builder: (context, minutes) => Text('$party${minutes}m$more', style: words(FontWeight.w700)),
          ),
          lesser: _Part(
            1,
            word * 1.3,
            _wide('88m', word),
            _Ticking<int>(
              clock: clock,
              read: check.minutesOpen,
              builder: (context, minutes) =>
                  Text('${minutes}m', semanticsLabel: '$party${minutes}m$more', style: words(FontWeight.w700)),
            ),
          ),
        ),
      // what the table has run up, as a manager reads the room
      if (check?.total case final total?)
        _Part(
          5,
          word * 1.26,
          _wide(dollars(total), word * 0.95),
          Text(
            dollars(total),
            style: words(FontWeight.w600, color: ink.withValues(alpha: 0.86), size: word * 0.95),
          ),
        ),
      // booked for today: the time, and on a free table whose it is
      if (look != null) booking(named: check == null),
    ];

    final nameHigh = name * 1.14, nameWide = _wide(table.label, name, 0.64);
    var (shown, down) = _fitted(parts, nameHigh, nameWide, inset);
    final high = shown.fold(nameHigh, (high, part) => high + part.high);
    // What had to go keeps its mark beside the table's name, where the table is wide enough for it: the
    // mark of a booking the table is wanted for, and the star of a guest who carries a tag.
    final holdGone = look != null && !shown.any((part) => part.rank == 3);
    final starGone = tagged && check != null && !shown.any((part) => part.rank == 4);
    final holdWide = name * 0.95, starWide = name * 0.9;
    var holdOnName = false, starOnName = false;
    for (final (hold, star) in [(holdGone, starGone), (holdGone, false), (false, starGone)]) {
      if (!hold && !star) continue;
      final wide = nameWide + (hold ? holdWide : 0) + (star ? starWide : 0);
      if (_stands(shown, nameHigh, wide, inset) case final at?) {
        (holdOnName, starOnName, down) = (hold, star, at);
        break;
      }
    }
    final said = <(_Part, double)>[]; // each part with the width it has where it stands
    final stack = [
      _Part(
        0,
        nameHigh,
        nameWide + (starOnName ? starWide : 0) + (holdOnName ? holdWide : 0),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (starOnName) ...[
              Icon(
                taggedIcon,
                key: ValueKey('table-guest-tagged:${table.id}'),
                size: name * 0.82,
                color: ink,
                semanticLabel: 'seated here: ${guestsInWords(guests)}',
              ),
              SizedBox(width: name * 0.08),
            ],
            Text(
              table.label,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: name,
                color: ink,
                letterSpacing: -0.2,
                height: 1.14,
              ),
            ),
            if (holdOnName) ...[SizedBox(width: name * 0.14), holdMark(named: false, brief: true, size: name * 0.62)],
          ],
        ),
      ),
      ...shown,
    ];
    var y = down - high / 2;
    for (final part in stack) {
      said.add((part, _room(y, part.high, inset)));
      y += part.high;
    }
    if (said case [(final only, final room)] when room < only.wide) {
      said[0] = (only, math.max(room, _alone(only.high, only.wide, edge + _air)));
    }
    return (
      said: said,
      down: down,
      holdLeft: holdGone && !holdOnName,
      starLeft: starGone && !starOnName,
      whoseLeft: server.isNotEmpty && !shown.any((part) => part.rank == 2),
    );
  }

  /// The most of [parts] that fits on the table under its name ([nameHigh] high, [nameWide] wide), in
  /// their order, and how far down from the table's middle they stand to fit. A line too wide for the
  /// table even with nothing else under the name is said in fewer words, or not at all. Then, while a
  /// line would stand outside the table or be squeezed past reading, the part that matters least gives
  /// way to its lesser form, and is left out when it has none.
  (List<_Part>, double) _fitted(List<_Part> parts, double nameHigh, double nameWide, double inset) {
    var shown = <_Part>[];
    for (final part in parts) {
      _Part? said = part;
      while (said != null && (said.high <= 0 || _stands([said], nameHigh, nameWide, inset) == null)) {
        said = said.lesser;
      }
      if (said != null) shown.add(said);
    }
    while (shown.isNotEmpty) {
      if (_stands(shown, nameHigh, nameWide, inset) case final down?) return (shown, down);
      // the last of the least important
      var least = 0;
      for (var i = 1; i < shown.length; i++) {
        if (shown[i].rank >= shown[least].rank) least = i;
      }
      final lesser = shown[least].lesser;
      shown = [
        for (var i = 0; i < shown.length; i++)
          if (i != least) shown[i] else ?lesser,
      ];
    }
    return (shown, 0);
  }

  /// Where the name and [shown] under it stand so that every line has the room it needs: how far down
  /// from the table's middle, and null when nowhere on the table. In the middle where that will do. A
  /// round table and one turned on its corner are widest across the middle, so on those the lines move
  /// up or down until the widest of them stands where the table is wide enough. No line stands under a
  /// badge on the table's edge.
  double? _stands(List<_Part> shown, double nameHigh, double nameWide, double inset) {
    final high = shown.fold(nameHigh, (high, part) => high + part.high);
    final last = shown.isEmpty ? nameHigh : shown.last.high;
    final from = ringed ? _TimerBadge.covers(place) - place.above : double.negativeInfinity;
    final to = ready ? place.above - _ReadyBadge.covers(place) : double.infinity;
    bool at(double down) {
      var y = down - high / 2;
      if (y + nameHigh * 0.16 < from || y + high - last * 0.1 > to) return false;
      if (_room(y, nameHigh, inset) < nameWide * _squeezed) return false;
      y += nameHigh;
      for (final part in shown) {
        if (_room(y, part.high, inset) < part.wide * _squeezed) return false;
        y += part.high;
      }
      return true;
    }

    if (at(0)) return 0;
    final most = math.min(place.side * 0.24, place.reach.$2 - high / 2);
    for (var by = 0.75; by <= most; by += 0.75) {
      if (at(-by)) return -by;
      if (at(by)) return by;
    }
    return null;
  }
}
