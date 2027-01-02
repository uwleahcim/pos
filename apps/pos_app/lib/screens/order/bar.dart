part of '../order_screen.dart';

/// An app bar button: icon and label on wide screens, or the icon alone below 720dp. It goes by its label: Reopen
/// takes the place of Close, and the second tap of a double tap is not for it (docs/a-second-tap.md).
class _Action extends StatelessWidget {
  _Action(this.label, this.icon, this.onPressed) : super(key: ValueKey('action:$label'));

  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => MediaQuery.sizeOf(context).width < 720
      ? IconButton(tooltip: label, onPressed: onPressed, icon: Icon(icon))
      : TextButton.icon(onPressed: onPressed, icon: Icon(icon), label: Text(label));
}

/// The bar's own buttons, what is done to the check. They stand from the first frame as they will stay, and
/// answer a finger once the check was read ([answers]): nothing about them changes to the eye, and the moment
/// before is too short for one to look dead.
class _Offered extends StatelessWidget {
  const _Offered({required this.answers, required this.actions});

  final bool answers;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: !answers,
    child: ExcludeFocus(
      excluding: !answers,
      child: Row(mainAxisSize: MainAxisSize.min, children: actions),
    ),
  );
}

/// A phone's tab of the check: its sum, and how many dishes are on it. The count is known from the first frame and
/// the sum with the check, so the sum has the room of three digits from the start: the count beside it stands
/// where it was when the sum comes.
class _CheckTab extends StatelessWidget {
  const _CheckTab({required this.total, required this.dishes, required this.landing});

  final String? total;
  final int dishes;
  final Arrival? landing; // the tap that rang the last of them

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = DefaultTextStyle.of(context).style.copyWith(fontFeatures: PosTheme.tabular);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: LayoutBuilder(
            builder: (context, box) {
              final sum = total == null ? null : dollars(total!);
              // Drawn smaller where the tab has no room for it, and the sum alone where it would be too small to read:
              // the sum is what the tab is looked at for, and "Check $1,383…" says nothing.
              return ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: math.min(wordsWide(context, r'Check $000.00', style), box.maxWidth),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    sum == null
                        ? 'Check'
                        : firstThatFits(context, ['Check $sum', sum], style, box.maxWidth / OneLine.least),
                    semanticsLabel: sum == null ? null : 'Check $sum',
                    maxLines: 1,
                    style: style,
                  ),
                ),
              );
            },
          ),
        ),
        if (dishes > 0) ...[
          const SizedBox(width: 6),
          // The dish just rung is on the other tab: its count here jumps once to say so.
          Landed(
            landing: landing,
            id: 'check-tab',
            child: Container(
              key: const ValueKey('check-tab-count'),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(color: scheme.secondaryContainer, borderRadius: BorderRadius.circular(999)),
              child: Text(
                '$dishes',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSecondaryContainer,
                  fontFeatures: PosTheme.tabular,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// A bar's title in the longest of its forms that fits the room the bar has for it; the last of them, drawn
/// smaller ([OneLine]), where none does.
class _FitTitle extends StatelessWidget {
  const _FitTitle(this.forms);

  final List<String> forms;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final style = DefaultTextStyle.of(context).style;
      return OneLine(firstThatFits(context, forms, style, box.maxWidth));
    },
  );
}

/// The word that the dishes the kitchen has made for this check went out, as a button in the top bar while
/// any wait: the bar itself is green then and names them under the check's name. Its words where the bar
/// has room for them ([labeled]), the tick alone on a phone.
class _WentOut extends StatelessWidget {
  const _WentOut({required this.labeled, required this.onOut});

  final bool labeled;
  final VoidCallback onOut;

  /// How wide the button is with its words, at the size of type the device is set to.
  static double labeledWidth(BuildContext context) =>
      wordsWide(context, 'Went out', Theme.of(context).textTheme.labelLarge) + 18 + 8 + 24 + 8;

  @override
  Widget build(BuildContext context) {
    final (fill, ink) = readyColors(context);
    return Padding(
      padding: EdgeInsets.only(left: labeled ? 8 : 0),
      child: labeled
          ? FilledButton.icon(
              key: const ValueKey('went-out'),
              onPressed: onOut,
              style: FilledButton.styleFrom(
                backgroundColor: fill,
                foregroundColor: ink,
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              icon: const Icon(Icons.done_all_rounded, size: 18),
              label: const Text('Went out', maxLines: 1, softWrap: false),
            )
          : IconButton.filled(
              key: const ValueKey('went-out'),
              tooltip: 'Went out',
              onPressed: onOut,
              style: IconButton.styleFrom(backgroundColor: fill, foregroundColor: ink),
              icon: const Icon(Icons.done_all_rounded),
            ),
    );
  }
}

/// Fire one held course, or everything at once: and stay on the check, or leave it. With coursing off
/// (or dishes not coursed) only everything can go, and the button counts the dishes still to send. So it
/// is on a bar tab, which is never coursed: it is handed `Coursing.none`.
///
/// A dish kept back on hold (docs/hold.md) is none of them: no fire sends it, so it is not counted, a
/// course with nothing else to send is not offered, and the menu's first line says how many stay back.
/// Once the dishes on hold are all that is left, the button counts them and the menu sends them.
///
/// The menu's last line has the last round of drinks again (docs/round-again.md), and names them. It stands there
/// once drinks went out to the check.
class _FireMenu extends StatelessWidget {
  const _FireMenu({
    required this.order,
    required this.coursing,
    required this.onFire,
    required this.lastRound,
    required this.onRound,
    required this.onOpened,
    this.signsOut = false,
  });

  final Order order;
  final Coursing coursing;
  final void Function(String course, {bool leave, bool onHold}) onFire;

  /// The last round in words ("2 × Tsingtao, Mai Tai"), asked for as the menu opens; null while there was none.
  final String? Function() lastRound;
  final VoidCallback onRound;

  /// The menu is up: what its last line leads to is read again meanwhile.
  final VoidCallback onOpened;

  /// Whether leaving after a send signs the person out here (a shared screen): the last choice says so.
  final bool signsOut;

  @override
  Widget build(BuildContext context) {
    final posColors = PosColors.of(context);
    final narrow = MediaQuery.sizeOf(context).width < 720;
    final toSend = [
      for (final l in order.activeLines)
        if (!l.fired && !l.onHold) l,
    ];
    final kept = order.activeLines.where((l) => !l.fired && l.onHold).length;
    final waiting = {for (final l in toSend) l.course ?? ''};
    final held = [
      for (final c in coursing.courses)
        if (waiting.contains(c.id)) c,
    ];
    final unsent = toSend.length;
    final onlyKept = unsent == 0 && kept > 0; // nothing but dishes on hold: the menu sends those
    final anyHeld = unsent > 0 || kept > 0;
    final label = held.isNotEmpty
        ? 'Fire (${held.length} held)'
        : unsent > 0
        ? 'Fire ($unsent to send)'
        : kept > 0
        ? 'Fire ($kept on hold)'
        : 'Fire';
    final everything = onlyKept ? 'Fire the $kept on hold' : 'Fire everything';
    return PopupMenuButton<(String, bool)>(
      tooltip: 'Fire',
      onOpened: onOpened,
      onSelected: (choice) => onFire(choice.$1, leave: choice.$2, onHold: onlyKept),
      itemBuilder: (_) => [
        // said, not offered: the dishes on hold stay back from whatever is picked below
        if (kept > 0 && !onlyKept)
          PopupMenuItem(
            key: const ValueKey('fire-leaves-on-hold'),
            enabled: false,
            height: 36,
            child: Row(
              children: [
                Icon(Icons.pause_circle_outline, size: 18, color: posColors.waitingBorder),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    '$kept on hold ${kept == 1 ? 'stays' : 'stay'} back',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        for (final c in held)
          PopupMenuItem(
            value: (c.id, false),
            child: Row(
              children: [
                Icon(Icons.local_fire_department, size: 18, color: posColors.waitingBorder),
                const SizedBox(width: 8),
                Flexible(child: Text('Fire ${c.name}', overflow: TextOverflow.ellipsis)),
              ],
            ),
          ),
        if (held.isNotEmpty) const PopupMenuDivider(),
        PopupMenuItem(
          value: ('*', false),
          child: Row(
            children: [
              const Icon(Icons.local_fire_department, size: 18),
              const SizedBox(width: 8),
              Flexible(child: Text(everything, overflow: TextOverflow.ellipsis)),
            ],
          ),
        ),
        PopupMenuItem(
          key: const ValueKey('fire-and-leave'),
          value: ('*', true),
          child: Row(
            children: [
              const Icon(Icons.logout, size: 18),
              const SizedBox(width: 8),
              Flexible(
                child: Text('$everything and ${signsOut ? 'sign out' : 'leave'}', overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
        ),
        if (lastRound() case final round?) ...[
          const PopupMenuDivider(),
          PopupMenuItem(
            key: const ValueKey('round-again'),
            onTap: onRound,
            child: Row(
              children: [
                const Icon(Icons.replay, size: 18),
                const SizedBox(width: 8),
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('Same round again', overflow: TextOverflow.ellipsis),
                        Text(
                          round,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
      child: narrow
          ? ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              child: Center(
                child: Badge(
                  isLabelVisible: anyHeld,
                  label: Text(
                    '${held.isNotEmpty
                        ? held.length
                        : unsent > 0
                        ? unsent
                        : kept}',
                  ),
                  child: const Icon(Icons.local_fire_department),
                ),
              ),
            )
          : Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: anyHeld ? posColors.waiting : Colors.transparent,
                  borderRadius: BorderRadius.circular(20),
                  border: anyHeld ? Border.all(color: posColors.waitingBorder.withValues(alpha: 0.6)) : null,
                ),
                child: Row(
                  children: [
                    Icon(Icons.local_fire_department, size: 18, color: anyHeld ? posColors.waitingText : null),
                    const SizedBox(width: 4),
                    Text(
                      label,
                      style: anyHeld ? TextStyle(color: posColors.waitingText, fontWeight: FontWeight.w700) : null,
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

/// The bar of a to-go order in each of its forms, the longest first ([_FitTitle] takes the first that fits):
/// "#42 Linda Chen · 6:05 PM", then "#42 Linda C · 6:05 PM", then "#42 · 6:05 PM": the name stands in the line
/// under the bar, and the time nowhere else. The hub gives the number when the create lands; until then the order
/// is "To go" where a number would stand alone. [readyAt] is when it will be ready as the screen works it out (a
/// big order not sent yet takes longer).
///
/// An order the customer named a time for says its day too, when that is not today ("Sat, Nov 21, 12:00 PM"), and
/// gives that up before the name: the line under the bar says it. One that is closed says so in every form.
List<String> _takeoutTitles(Order order, int? readyAt) {
  final number = '#${order.orderNo ?? '…'}', alone = order.orderNo == null ? 'To go' : number;
  final status = order.isOpen ? '' : ' · ${order.status}';
  final names = order.customerName.isEmpty ? {'To go'} : {order.customerName, shortName(order.customerName)};
  final when = readyAt == null ? '' : ' · ${order.forLater ? whenFor(readyAt, DateTime.now()) : clockTime(readyAt)}';
  return [
    for (final name in names) '$number $name$when$status',
    if (when.isNotEmpty)
      if (order.isOpen && !order.forLater) '$alone$when' else for (final name in names) '$number $name$status',
    '$alone$status',
  ];
}
