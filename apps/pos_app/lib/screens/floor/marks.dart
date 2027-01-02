part of '../floor_view.dart';

/// What a booked table says of its reservations at one moment: the one that comes next, how its time
/// stands, and how many more of today are still to come after it.
typedef _HoldLook = ({TableHold hold, TimerLevel level, int more});

/// The look of [holds] (one table's, the earliest first) at [nowMs]; null once none is still to come. A
/// table that is [seated] says nothing of a reservation hours away, whose party finds it free again: only
/// of one the table is being kept for by now.
_HoldLook? _holdLook(List<TableHold> holds, int nowMs, {bool seated = false}) {
  TableHold? next;
  var more = 0;
  for (final hold in holds) {
    if (nowMs >= hold.untilMs) continue;
    if (next == null) {
      next = hold;
    } else {
      more++;
    }
  }
  if (next == null || (seated && !next.keptAt(nowMs))) return null;
  return (hold: next, level: next.levelAt(nowMs), more: more);
}

/// On a table booked for today: the time it is booked for, plain while that is ahead, amber when it is near
/// and red when it is past with nobody seated; "here" once the party came in and waits. With [named], whose
/// it is and how many ("Chen 4p"), which a free table has the room for. "+1" says the table is booked once
/// more after this.
class _HoldMark extends StatelessWidget {
  const _HoldMark({
    super.key,
    required this.look,
    required this.named,
    required this.ink,
    required this.line,
    required this.size,
    this.brief = false,
    this.backing,
  });

  final _HoldLook look;
  final bool named;

  /// What is behind a mark that has no colour of its own, where it stands on a table's edge and not on
  /// the table.
  final Color? backing;

  /// On a table with no room for the time: the mark alone, in the colour the time would have.
  final bool brief;

  /// The colour the table writes in, and the colour of its edge: what a time still ahead is drawn in.
  final Color ink, line;

  /// The size of its words, in points.
  final double size;

  /// The most letters of a name a table has the room for.
  static const _letters = 9;

  /// A party's name as a table has the room for it.
  static String short(String name) =>
      name.characters.length > _letters ? '${name.characters.take(_letters - 1)}…' : name;

  @override
  Widget build(BuildContext context) {
    final (:hold, :level, :more) = look;
    final plain = !hold.isHere && level == TimerLevel.ok;
    final (fill, text) = plain ? (null, ink) : holdColors(context, here: hold.isHere, level: level);
    final inWords =
        'booked for ${hold.clock}, ${hold.label}'
        '${hold.isHere
            ? ', the party is here'
            : level == TimerLevel.late
            ? ', past its time'
            : level == TimerLevel.warn
            ? ', nearly its time'
            : ''}'
        '${more > 0 ? ', and booked $more more ${more == 1 ? 'time' : 'times'} today' : ''}';
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: EdgeInsets.symmetric(
            horizontal: size * (brief ? 0.3 : 0.42),
            vertical: size * (brief ? 0.14 : 0.06),
          ),
          decoration: BoxDecoration(
            color: fill ?? backing,
            borderRadius: BorderRadius.circular(size * 0.6),
            border: plain ? Border.all(color: line, width: 0.9) : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(bookedIcon, size: size * 0.98, color: text, semanticLabel: brief ? inWords : null),
              if (!brief) ...[
                SizedBox(width: size * 0.18),
                Text(
                  '${hold.isHere ? 'here' : hold.clockBrief}${more > 0 ? ' +$more' : ''}',
                  semanticsLabel: inWords,
                  style: TextStyle(
                    fontSize: size,
                    height: 1.15,
                    fontWeight: FontWeight.w800,
                    color: text,
                    fontFeatures: PosTheme.tabular,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (named)
          Text(
            '${short(hold.name)} ${hold.size}p',
            key: ValueKey('table-hold-name:${hold.id}'),
            style: TextStyle(fontSize: size * 1.03, height: 1.22, fontWeight: FontWeight.w600, color: ink),
          ),
      ],
    );
  }
}

/// The mark of a table that is booked, on the map and under it.
const bookedIcon = Icons.event_rounded;

/// The mark of a table where a guest sits who carries a tag in the guest list ("VIP").
const taggedIcon = Icons.star_rounded;

/// Who sits at a table, in words: "Linda P., tagged Catering client, VIP; Omar".
String guestsInWords(List<SeatedParty> guests) => [
  for (final party in guests)
    [if (party.name.isNotEmpty) party.name, if (party.tags.isNotEmpty) 'tagged ${party.tags.join(', ')}'].join(', '),
].join('; ');

/// On a table the host seated a party at, from its reservation or the waitlist: whose table it is, by the
/// party's name ("Chen"), with a star before it when a guest seated there carries a tag in the guest list.
/// "+1" says another party sits there too. The check itself says the rest: the tags by name and the note.
class _GuestMark extends StatelessWidget {
  const _GuestMark({
    super.key,
    required this.tableId,
    required this.guests,
    required this.ink,
    required this.size,
    this.letters = _GuestMark.most,
  });

  final String tableId;
  final List<SeatedParty> guests;

  /// How many letters of the party's name it writes at most: fewer on a table with less room.
  final int letters;

  /// The colour the table writes in.
  final Color ink;

  /// The size of its words, in points.
  final double size;

  /// The most letters of a name a table has the room for.
  static const most = 9;

  /// What it writes: the first party's name in [letters] letters at most, and how many more sit there.
  static String words(List<SeatedParty> guests, [int letters = most]) {
    final first = guests.firstWhere((party) => party.name.isNotEmpty, orElse: () => guests.first).name;
    final name = first.characters.length > letters ? '${first.characters.take(letters - 1)}…' : first;
    final more = guests.length - 1;
    return [if (name.isNotEmpty) name, if (more > 0) '+$more'].join(' ');
  }

  @override
  Widget build(BuildContext context) {
    final said = words(guests, letters);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (guests.any((party) => party.tags.isNotEmpty)) ...[
          Icon(taggedIcon, key: ValueKey('table-guest-tagged:$tableId'), size: size * 1.18, color: ink),
          if (said.isNotEmpty) SizedBox(width: size * 0.12),
        ],
        Text(
          said,
          semanticsLabel: 'seated here: ${guestsInWords(guests)}',
          style: TextStyle(fontSize: size, height: 1.22, fontWeight: FontWeight.w700, color: ink),
        ),
      ],
    );
  }
}
