part of '../order_screen.dart';

/// What the restaurant keeps about the customer at the order's number, in a slim strip under the app bar:
/// the tags a manager put on them, each a small label ("VIP"), then the line of the note ("no MSG, side
/// door"). A table's check has no number: its strip says who the host seated on it, from their reservation
/// or the waitlist: each party on a line of its own, by its name, with the tags its number carries and the
/// note written on the reservation or the party ("Window table, birthday"), and, where the owner set a rate
/// (docs/points.md), the points that party's guest has ("99 pts"). It is for whoever takes the
/// order; none of it prints, in the kitchen or on the bill. One line where it all fits, as the note alone
/// always was; on a narrow screen a note goes under the labels, so neither hides the other. The strip is
/// never more than a quarter of the screen's height, so the check and the menu keep their room: many
/// labels and a long note on a small phone are a scroll away inside it, and a bar at its side says so.
class _CustomerStrip extends StatefulWidget {
  const _CustomerStrip({
    required this.note,
    this.tags = const [],
    this.parties = const [],
    this.onPays,
    this.asksWho = false,
    this.guest,
    this.guestPoints,
    this.guestBackDue = 0,
    this.guestFirstDue = 0,
    this.onGuest,
  });

  final String note;
  final List<String> tags;

  /// The guest whose number is typed on a table's check or a bar tab (docs/guest-list.md, "A walk-in's
  /// number"), by the name typed with it, empty for one who gave none; on a tab, which is called by its
  /// own name, the name the hub knows the number by, empty for one it does not know. Null for a check
  /// with no such number: the strip is then the strip it was.
  final String? guest;

  /// The points that guest has (docs/points.md); null where no rate was ever set.
  final int? guestPoints;

  /// The bonus for coming back that a check of today would earn that guest (docs/points.md, "The bonus on
  /// the order"); 0 where none is due.
  final int guestBackDue;

  /// The bonus for a first visit that a check of today would earn that guest's number (docs/points.md,
  /// "The first-visit bonus on the order"); 0 where none is due. Never beside [guestBackDue].
  final int guestFirstDue;

  /// Opens the number to change it or take it off; null on a check that is closed.
  final VoidCallback? onGuest;

  /// The parties seated on a table's check, the first to sit first.
  final List<SeatedParty> parties;

  /// Says that this party pays the check (true) or takes the word back (false). With it, the name of every
  /// party that left a number opens a small menu, and the one who pays carries a "Pays" label. Null where
  /// there is nothing to say: a check with one guest, a hub that takes no such word, nobody signed in.
  final void Function(SeatedParty party, bool pays)? onPays;

  /// The check's money counts for nobody yet: the strip asks who pays, in one short line.
  final bool asksWho;

  @override
  State<_CustomerStrip> createState() => _CustomerStripState();
}

class _CustomerStripState extends State<_CustomerStrip> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final note = widget.note;
    final tags = widget.tags;
    final parties = widget.parties;
    return Material(
      key: const ValueKey('customer-note-strip'),
      color: scheme.surfaceContainerHighest, // plain: red is the allergy strip's
      child: Padding(
        padding: const EdgeInsets.only(left: 12, top: 4, bottom: 4),
        child: Row(
          children: [
            Icon(
              note.isNotEmpty
                  ? Icons.sticky_note_2_outlined
                  : widget.guest != null
                  ? Icons.person_outline
                  : parties.isNotEmpty
                  ? Icons.event_seat_outlined
                  : Icons.sell_outlined,
              size: 16,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height / 4 - 8),
                child: Scrollbar(
                  controller: _scroll,
                  thumbVisibility: true, // only when there is more than fits
                  child: SingleChildScrollView(
                    key: const ValueKey('customer-note-strip-scroll'),
                    controller: _scroll,
                    padding: const EdgeInsets.only(right: 12),
                    child: _words(theme, note, tags, parties),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _words(ThemeData theme, String note, List<String> tags, List<SeatedParty> parties) {
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 2,
      children: [
        if (widget.guest != null || tags.isNotEmpty || note.isNotEmpty)
          Wrap(
            spacing: 6,
            runSpacing: 2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              // the guest whose number the check carries, before what is kept about them
              if (widget.guest case final guest?) _guest(theme, guest),
              for (final tag in tags) GuestTagMark(tag, key: ValueKey('customer-tag:$tag')),
              if (note.isNotEmpty)
                Text(
                  'Customer note: $note',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurface, fontWeight: FontWeight.w600),
                ),
            ],
          ),
        if (widget.asksWho)
          Text(
            'Who pays? Tap a name.',
            key: const ValueKey('seated-who-pays'),
            style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        // who sits here: the name, the tags of that party's number, and the note it was booked
        // or listed with, whole (it is what the host wrote for the table)
        for (final (at, party) in parties.indexed)
          Wrap(
            key: ValueKey('seated-party:$at'),
            spacing: 6,
            runSpacing: 2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (widget.onPays != null && party.listed && party.key.isNotEmpty)
                _payer(theme, at, party)
              else if (party.name.isNotEmpty)
                Text(
                  party.name,
                  key: ValueKey('seated-name:$at'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurface, fontWeight: FontWeight.w700),
                ),
              // what the guest has earned (docs/points.md): a count, where the owner set a rate
              if (party.points case final points?) _points(theme, ValueKey('seated-points:$at'), points),
              // and the bonus that is due them for coming back, for whoever serves the table to say
              if (party.backDue > 0)
                _due(ValueKey('seated-back-due:$at'), party.backDue, _forComingBack)
              // or, for a party whose number is new, the bonus for a first visit
              else if (party.firstDue > 0)
                _due(ValueKey('seated-first-due:$at'), party.firstDue, _forAFirstVisit),
              for (final tag in party.tags) GuestTagMark(tag, key: ValueKey('seated-tag:$at:$tag')),
              if (party.note.isNotEmpty)
                Text(
                  party.note,
                  key: ValueKey('seated-note:$at'),
                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurface),
                ),
            ],
          ),
      ],
    );
  }

  /// The guest whose number is typed on the check: the name typed with it ("Guest" for none), their points,
  /// the bonus that is due them for coming back or for a first visit, and a small pencil where a tap
  /// changes the number (the box it opens says the bonus in full). The room above and under it is for a
  /// finger.
  Widget _guest(ThemeData theme, String guest) {
    final scheme = theme.colorScheme;
    // a guest who is back is not new: one bonus at most
    final back = widget.guestBackDue > 0;
    final due = back ? widget.guestBackDue : widget.guestFirstDue;
    final pencil = widget.onGuest == null ? null : Icon(Icons.edit_outlined, size: 13, color: scheme.onSurfaceVariant);
    final who = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        Flexible(
          child: Text(
            guest.isEmpty ? 'Guest' : guest,
            key: const ValueKey('check-guest-name'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurface, fontWeight: FontWeight.w700),
          ),
        ),
        if (widget.guestPoints case final points?) _points(theme, const ValueKey('check-guest-points'), points),
        // the pencil ends the words: after the bonus, where one is due
        if (due <= 0) ?pencil,
      ],
    );
    final words = Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: due <= 0
          ? who
          // the bonus for whoever serves them to say: after the name and the points, and on a line of its
          // own where the strip is too narrow for both
          : Wrap(
              spacing: 6,
              runSpacing: 2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                who,
                back
                    ? _due(const ValueKey('check-guest-back-due'), due, _forComingBack, then: pencil)
                    : _due(const ValueKey('check-guest-first-due'), due, _forAFirstVisit, then: pencil),
              ],
            ),
    );
    return widget.onGuest == null
        ? KeyedSubtree(key: const ValueKey('check-guest'), child: words)
        : Tooltip(
            message: "Change the guest's number, or take it off",
            child: InkWell(key: const ValueKey('check-guest'), onTap: widget.onGuest, child: words),
          );
  }

  /// A guest's points, small and quiet beside who they are: "1,240 pts".
  Widget _points(ThemeData theme, Key key, int points) => Row(
    key: key,
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(Icons.stars_outlined, size: 13, color: theme.colorScheme.onSurfaceVariant),
      const SizedBox(width: 2),
      Text(pointsShort(points), style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
    ],
  );

  static const _forComingBack = BonusDue.forComingBack;
  static const _forAFirstVisit = BonusDue.forAFirstVisit;

  /// The bonus that is due a guest, beside their points: "+50 pts for coming back", or "+50 pts for a
  /// first visit" where their number is new ([what] says which). It goes with the next check they pay, so
  /// whoever serves them can say it. [then] stands after the words and stays on their line.
  Widget _due(Key key, int points, String what, {Widget? then}) =>
      BonusDue(key: key, points: points, what: what, then: then);

  /// The name of a party that can be the one who pays: a tap opens a menu of one line that says what a tap
  /// on it does, "Linda Chen pays", or "Linda Chen does not pay" once they do. No tick stands for it
  /// (docs/one-look.md): the one who pays carries a "Pays" label beside the name. The little arrow says the
  /// name can be tapped; the room above and under it is for a finger.
  Widget _payer(ThemeData theme, int at, SeatedParty party) {
    final scheme = theme.colorScheme;
    final name = party.name.isEmpty ? 'This guest' : party.name;
    return PopupMenuButton<bool>(
      key: ValueKey('seated-payer:$at'),
      tooltip: party.pays ? '$name pays this check' : 'Say who pays this check',
      padding: EdgeInsets.zero,
      position: PopupMenuPosition.under,
      onSelected: (pays) => widget.onPays?.call(party, pays),
      itemBuilder: (context) => [
        PopupMenuItem<bool>(
          key: ValueKey('seated-pays-pick:$at'),
          value: !party.pays,
          child: Text(party.pays ? '$name does not pay' : '$name pays'),
        ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                name,
                key: ValueKey('seated-name:$at'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurface, fontWeight: FontWeight.w700),
              ),
            ),
            Icon(Icons.arrow_drop_down, size: 16, color: scheme.onSurfaceVariant),
            if (party.pays)
              Container(
                key: ValueKey('seated-pays:$at'),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(color: scheme.primary, borderRadius: BorderRadius.circular(4)),
                child: Text('Pays', style: theme.textTheme.labelSmall?.copyWith(color: scheme.onPrimary)),
              ),
          ],
        ),
      ),
    );
  }
}
