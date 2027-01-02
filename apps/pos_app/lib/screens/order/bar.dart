part of '../order_screen.dart';

/// An app bar button: icon and label on wide screens, or the icon alone below 720dp.
class _Action extends StatelessWidget {
  const _Action(this.label, this.icon, this.onPressed);

  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => MediaQuery.sizeOf(context).width < 720
      ? IconButton(tooltip: label, onPressed: onPressed, icon: Icon(icon))
      : TextButton.icon(onPressed: onPressed, icon: Icon(icon), label: Text(label));
}

/// A bar's title in the longest of its forms that fits the room the bar has for it; the last of them, cut
/// short, where none does.
class _FitTitle extends StatelessWidget {
  const _FitTitle(this.forms);

  final List<String> forms;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final style = DefaultTextStyle.of(context).style;
      return Text(
        forms.firstWhere((words) => wordsWide(context, words, style) <= box.maxWidth, orElse: () => forms.last),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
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
        PopupMenuItem(value: ('*', false), child: Text(everything)),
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

/// "#42 Linda · 18:05" for the app bar of a to-go order; the hub gives the number when the create lands.
/// [readyAt] is when it will be ready as the screen works it out (a big order not sent yet takes longer).
/// An order the customer named a time for says its day too, when that is not today ("Sat 21 Nov 12:00").
String _takeoutTitle(Order order, int? readyAt) => [
  '#${order.orderNo ?? '…'} ${order.customerName.isEmpty ? 'To go' : order.customerName}',
  if (readyAt != null) order.forLater ? whenFor(readyAt, DateTime.now()) : clockTime(readyAt),
  if (!order.isOpen) order.status,
].join(' · ');
