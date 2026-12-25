part of '../order_screen.dart';

/// Which seat and course the next dish goes to, and the seats at the table: + adds one, − takes the last
/// one away once nothing is on it. With coursing off ([courses] empty) the row is the seats alone. Where
/// the menu serves dishes in courses of their own ([auto]), "Auto" leads the courses and is the one picked
/// while no course is: each dish then goes to its own (docs/own-course.md). The
/// Allergy chip leads the row, where a phone shows it without scrolling, and a seat with an allergy noted
/// carries a warning mark. A to-go order has no seats ([seated] false): its bar is that chip, the one that
/// says how it leaves ([leaving]) and its bags ([bags]). Where the location turned **Guests and seats** off ([bySeat] false)
/// nothing stands in the seats' place, not the party's size either: every dish is the table's, the bar is
/// "Allergy", "Guest" and the courses, and with nothing else to hold it is one line on every screen. A bar
/// tab has no seats either, whatever the tables have: "Seat at a table" is its way to them ([onSeatTab]).
class _SeatCourseBar extends StatelessWidget {
  const _SeatCourseBar({
    this.seated = true,
    this.bySeat = true,
    this.waiting = false,
    this.onSeatTab,
    this.allergy,
    this.guest,
    this.leaving,
    this.bags,
    this.allergic = const {},
    required this.seats,
    required this.seat,
    required this.course,
    required this.courses,
    this.auto = false,
    required this.onSeat,
    required this.onAddSeat,
    required this.onRemoveSeat,
    required this.onCourse,
  });

  final bool seated;

  /// Whether a table has seats here; false where the location turned **Guests and seats** off: the bar
  /// then shows no seat and no count of the guests, and [seats] is not read.
  final bool bySeat;

  /// A to-go order or a bar tab that is still being read: the bar keeps the room of its line and offers
  /// nothing in it. What such a check has here comes with the check, and it is never the seats or the
  /// courses, so they are not shown for the moment before (docs/nothing-shifts.md).
  final bool waiting;

  /// A bar tab, which has no seats: the bar starts with "Seat at a table" in their place, and this is
  /// what it does. Null for any other check.
  final VoidCallback? onSeatTab;

  /// The Allergy chip, when the hub takes allergies.
  final Widget? allergy;

  /// "Guest": the number of a guest who left one, on a table's check and a bar tab. Beside "Allergy" on
  /// one line; under it where the seats and the courses have a line each.
  final Widget? guest;

  /// Pickup or Delivery, on a to-go order whose hub knows of deliveries (docs/delivery.md).
  final Widget? leaving;

  /// The bags of a to-go order (docs/bags.md): "Bags", or a chip for each bag it leaves in. After [leaving].
  final Widget? bags;

  /// The seats with an allergy noted (0: the table).
  final Set<int> allergic;
  final int seats;
  final int? seat;

  /// The course picked for the next dishes; null where none is: "Auto" is then the chip that is lit, where
  /// there is one ([auto]).
  final String? course;
  final List<Course> courses;

  /// Whether the menu serves dishes in courses of their own (`Coursing.byDish`): "Auto" then leads the
  /// courses, as "Table" leads the seats, and picking it hands [onCourse] no course. Where it is false the
  /// row is the courses alone, as it always was.
  final bool auto;
  final ValueChanged<int?> onSeat;
  final VoidCallback onAddSeat;
  final VoidCallback onRemoveSeat;

  /// A course was picked, by its id; null for "Auto".
  final ValueChanged<String?> onCourse;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget chip(String label, bool selected, VoidCallback onTap, {bool alert = false, Key? key}) => Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        key: key,
        label: !alert
            ? Text(label)
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(label),
                  const SizedBox(width: 3),
                  Icon(Icons.warning_amber_rounded, size: 15, color: scheme.error, semanticLabel: 'allergy'),
                ],
              ),
        selected: selected,
        onSelected: (_) => onTap(),
        visualDensity: VisualDensity.compact,
      ),
    );
    final courseChips = [
      if (seated && courses.isNotEmpty) const Text('Course  '),
      // each dish to its own course, as the menu says: the chip that is lit while no course is picked
      if (seated && courses.isNotEmpty && auto)
        chip('Auto', course == null, () => onCourse(null), key: const ValueKey('course-auto')),
      if (seated)
        for (final c in courses) chip(c.name, course == c.id, () => onCourse(c.id)),
    ];
    // a phone, a menu with no courses, and a table with no seats: one line. Else two, the seats over the
    // courses.
    final oneLine = compact(context) || courseChips.isEmpty || (seated && onSeatTab == null && !bySeat);
    // On two lines "Guest" stands under "Allergy", in front of the courses: the seats keep the whole of
    // their line, so a table of six still has its last seat and the two round buttons in reach.
    final guestBelow = guest != null && !oneLine && onSeatTab == null;
    final seatChips = !seated
        ? [
            if (allergy != null) Padding(padding: const EdgeInsets.only(right: 10), child: allergy),
            // the bags before how it leaves: a phone shows them without scrolling the bar
            if (bags != null) Padding(padding: const EdgeInsets.only(right: 10), child: bags),
            ?leaving,
          ]
        : onSeatTab != null
        ? [
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: ActionChip(
                key: const ValueKey('seat-tab'),
                avatar: const Icon(Icons.table_restaurant_outlined, size: 18),
                label: const Text('Seat at a table'),
                tooltip: 'The party sits down: pick their table on the floor map',
                visualDensity: VisualDensity.compact,
                onPressed: onSeatTab,
              ),
            ),
            if (allergy != null) Padding(padding: const EdgeInsets.only(right: 10), child: allergy),
            ?guest,
          ]
        : [
            if (allergy != null) Padding(padding: const EdgeInsets.only(right: 10), child: allergy),
            if (guest != null && !guestBelow) Padding(padding: const EdgeInsets.only(right: 10), child: guest),
            if (bySeat) ...[
              const Text('Seat  '),
              chip('Table', seat == null, () => onSeat(null), alert: allergic.contains(0)),
              for (var i = 1; i <= seats; i++) chip('$i', seat == i, () => onSeat(i), alert: allergic.contains(i)),
              IconButton(
                tooltip: 'Remove seat $seats',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: seats > 0 ? onRemoveSeat : null,
              ),
              IconButton(
                tooltip: 'Add a seat',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.add_circle_outline),
                onPressed: onAddSeat,
              ),
            ],
          ];
    Widget row(List<Widget> children) => SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: children),
    );
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: waiting
          // the room of a chip, which nobody sees, reads or can press
          ? row([
              Visibility(
                visible: false,
                maintainSize: true,
                maintainAnimation: true,
                maintainState: true,
                child: ActionChip(label: const Text(''), visualDensity: VisualDensity.compact, onPressed: () {}),
              ),
            ])
          : oneLine
          // a phone: both on one line that scrolls, to leave the screen to the menu
          ? row([...seatChips, if (courseChips.isNotEmpty) const SizedBox(width: 8), ...courseChips])
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                row(seatChips),
                row([if (guestBelow) Padding(padding: const EdgeInsets.only(right: 10), child: guest), ...courseChips]),
              ],
            ),
    );
  }
}

/// "Allergy": opens the allergies told at the table. Red once one is noted.
class _AllergyChip extends StatelessWidget {
  const _AllergyChip({required this.noted, required this.onTap, this.bySeat = true});

  final bool noted;
  final VoidCallback onTap;

  /// Whether an allergy can be a seat's: false where the location's tables have no seats.
  final bool bySeat;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ActionChip(
      key: const ValueKey('allergy-chip'),
      avatar: Icon(Icons.warning_amber_rounded, size: 18, color: noted ? scheme.onError : scheme.error),
      label: const Text('Allergy'),
      labelStyle: noted ? TextStyle(color: scheme.onError, fontWeight: FontWeight.w700) : null,
      backgroundColor: noted ? scheme.error : null,
      side: noted ? BorderSide(color: scheme.error) : null,
      tooltip: noted
          ? 'Change the allergies noted'
          : bySeat
          ? 'Note an allergy for the table or a seat'
          : 'Note an allergy',
      visualDensity: VisualDensity.compact,
      onPressed: onTap,
    );
  }
}

/// The way to the number of a guest who left one, on a table's check and a bar tab (docs/guest-list.md, "A
/// walk-in's number"): filled once the check carries a number. A phone shows the sign alone, so the seats
/// beside it stay in reach without scrolling.
class _GuestChip extends StatelessWidget {
  const _GuestChip({required this.has, required this.onTap});

  final bool has;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tooltip = has ? "Change the guest's number, or take it off" : "Type the guest's phone number";
    final icon = has ? Icons.person : Icons.person_add_alt_1_outlined;
    if (compact(context)) {
      return IconButton(
        key: const ValueKey('guest-chip'),
        tooltip: tooltip,
        visualDensity: VisualDensity.compact,
        style: has
            ? IconButton.styleFrom(
                backgroundColor: scheme.secondaryContainer,
                foregroundColor: scheme.onSecondaryContainer,
              )
            : null,
        icon: Icon(icon, size: 20),
        onPressed: onTap,
      );
    }
    return ActionChip(
      key: const ValueKey('guest-chip'),
      avatar: Icon(icon, size: 18, color: has ? scheme.onSecondaryContainer : null),
      label: const Text('Guest'),
      labelStyle: has ? TextStyle(color: scheme.onSecondaryContainer, fontWeight: FontWeight.w700) : null,
      backgroundColor: has ? scheme.secondaryContainer : null,
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      onPressed: onTap,
    );
  }
}

/// "Pickup" or "Delivery": how a to-go order leaves (docs/delivery.md). A tap changes it, and for a
/// delivery where it goes and the note for the driver. A delivery's chip is filled, so it is not missed.
class _LeavingChip extends StatelessWidget {
  const _LeavingChip({required this.delivery, required this.onTap});

  final bool delivery;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // the tap opens the details' sheet, or leaves it open: it is not a tap elsewhere, which puts the sheet away
    return TapRegion(
      groupId: OrderDetails.taps,
      child: ActionChip(
        key: const ValueKey('leaving-chip'),
        avatar: Icon(
          delivery ? Icons.delivery_dining_outlined : Icons.shopping_bag_outlined,
          size: 18,
          color: delivery ? scheme.onSecondaryContainer : null,
        ),
        label: Text(delivery ? 'Delivery' : 'Pickup'),
        labelStyle: delivery ? TextStyle(color: scheme.onSecondaryContainer, fontWeight: FontWeight.w700) : null,
        backgroundColor: delivery ? scheme.secondaryContainer : null,
        tooltip: delivery ? 'Change where it goes, or make it a pickup' : 'Make it a delivery',
        visualDensity: VisualDensity.compact,
        onPressed: onTap,
      ),
    );
  }
}

/// The bags of a to-go order on its bar (docs/bags.md). An order in no bags has "Bags": a tap and it leaves
/// in two. Then a chip for each bag, with its name when it has one ("2 · Office"): the filled one is where
/// the next dish goes, a tap picks another, and a tap on the filled one asks what the bag is called. + adds a
/// bag, − takes the last one away once nothing is in it.
class _BagChips extends StatelessWidget {
  const _BagChips({
    required this.bags,
    required this.bag,
    required this.names,
    required this.onStart,
    required this.onBag,
    required this.onAdd,
    required this.onRemove,
  });

  /// How many bags the order has; 0 while it is in none.
  final int bags;

  /// The bag the next dish goes in.
  final int? bag;
  final Map<int, String> names;
  final VoidCallback onStart;
  final ValueChanged<int> onBag;
  final VoidCallback onAdd;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    if (bags == 0) {
      return ActionChip(
        key: const ValueKey('bags-chip'),
        avatar: const Icon(Icons.local_mall_outlined, size: 18),
        label: const Text('Bags'),
        tooltip: 'The order leaves in more than one bag: say which dish goes in which',
        visualDensity: VisualDensity.compact,
        onPressed: onStart,
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // a phone has no room for the word: the sign of a bag stands for it
        if (compact(context))
          const Padding(
            padding: EdgeInsets.only(right: 6),
            child: Icon(Icons.local_mall_outlined, size: 18, semanticLabel: 'Bag'),
          )
        else
          const Text('Bag  '),
        for (var i = 1; i <= bags; i++)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: ChoiceChip(
              key: ValueKey('bag-chip:$i'),
              label: Text(names[i] == null ? '$i' : '$i · ${names[i]}'),
              tooltip: bag == i ? 'Dishes go in this bag. Tap again to name it' : 'Ring the next dishes into bag $i',
              selected: bag == i,
              onSelected: (_) => onBag(i),
              visualDensity: VisualDensity.compact,
            ),
          ),
        // + before −: one more bag is asked for more often than one fewer, and a phone shows it without
        // scrolling the bar
        IconButton(
          key: const ValueKey('bag-add'),
          tooltip: 'Add a bag',
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.add_circle_outline),
          onPressed: onAdd,
        ),
        IconButton(
          key: const ValueKey('bag-remove'),
          tooltip: bags <= 2 ? 'No bags: one order as it comes' : 'Remove bag $bags',
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.remove_circle_outline),
          onPressed: onRemove,
        ),
      ],
    );
  }
}
