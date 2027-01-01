import 'package:material_ui/material_ui.dart';

import '../table_timers.dart' show TimerLevel;
import 'bar_note.dart';
import 'compact.dart';
import 'expressive.dart';
import 'home_menu.dart';
import 'theme.dart';

/// Where a way out of the home screen stands in its menu (docs/home-screen.md): the groups, in the order
/// the menu lists them.
enum HomeSection {
  service('Guests & orders'),
  shift('Shift'),
  manage('Manager'),
  device('This device');

  const HomeSection(this.label);

  /// The words over the group in the menu.
  final String label;
}

/// One way out of the home screen: a screen or a dialog it opens, or something it switches. Every one of
/// them is a tile of the menu behind **More**, under its [section]. A [quick] one also stands in the bar of
/// a tablet or a Mac while the bar has the room.
///
/// A new feature adds one of these to the list in `orders/view.dart` (the `build` of `orders_screen.dart`)
/// and nothing else: the bar and the menu lay themselves out.
@immutable
class HomeEntry {
  const HomeEntry(
    this.id,
    this.label,
    this.icon,
    this.onTap, {
    this.section = HomeSection.service,
    this.note,
    this.briefer = const [],
    this.count = 0,
    this.level = TimerLevel.ok,
    this.on = false,
    this.attention = false,
    this.trouble = false,
    this.quick = false,
    this.yields = false,
  });

  /// What the tests and the keys call it ("ahead"): it stays when the words change.
  final String id;
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final HomeSection section;

  /// A few words under the label on its tile: what is going on behind it ("3 waiting").
  final String? note;

  /// The same in fewer words, longest first, for a [note] that is wider than a tile on a phone: the first that
  /// fits is said (`firstThatFits`).
  final List<String> briefer;

  /// A number on its tile (parties waiting), in the colour of its [level]; 0 shows none.
  final int count;
  final TimerLevel level;

  /// It is a switch, and it is on: its tile is filled.
  final bool on;

  /// Something behind it wants a look: a dot on its tile, and on **More** while it is not in the bar. In the
  /// bar its button carries the dot, or its [count] where it has one.
  final bool attention;

  /// What is behind it is not working: its button in the bar is in the colour of trouble for as long as that
  /// lasts. The button is as wide as ever and stands where it stood.
  final bool trouble;

  /// It may stand in the bar where the bar is wide enough.
  final bool quick;

  /// In the bar it gives up its word before the others do: where they do not all fit with their words, it is
  /// its icon alone and the rest keep theirs. For a button that is there for its mark (the online orders'
  /// count), so that its standing in the bar never costs the other buttons their words.
  final bool yields;
}

/// The waitlist's button as the bar shows it: the icon with its counts, what it says when pointed at, and
/// where it leads. The orders screen draws the icon, since the counts and their colours are its to know;
/// it is asked whether the icon stands beside its word in an outline, where the counts keep inside it.
@immutable
class HomeWaitlist {
  const HomeWaitlist({required this.icon, required this.tooltip, required this.onTap});

  final Widget Function({required bool worded}) icon;
  final String tooltip;
  final VoidCallback onTap;
}

/// What a phone's bar says under the name of the person signed in, where it has no button to say it on: a
/// few words, longest first, of which the first that fits the room under the name is said. They stand in room
/// the bar always has, so their coming and going moves nothing (docs/nothing-shifts.md).
@immutable
class HomeNotice {
  const HomeNotice(this.words, {this.trouble = false});

  final List<String> words;

  /// Said in the colour of trouble.
  final bool trouble;
}

/// The bar of the home screen, one row (docs/home-screen.md).
///
/// From the left: the camera's picture (the sign that the person at the screen may be photographed, and it
/// must be on the screen for the camera to run) with who is signed in; the switch between the floor map
/// and the list of checks, which shows the one that is up; then, pushed to the right, the buttons a
/// service needs in one tap, the connection, and **More**, behind which is everything else as a menu of
/// tiles ([showHomeMenu]).
///
/// A phone keeps to icons: the waitlist's button (while [waitlist] is given), the connection and More. A
/// tablet or a Mac also names the device under the person, has **Sign out** beside them, and puts the
/// [HomeEntry.quick] entries in the bar: with their words while all of them fit, as icons while they do not,
/// and the last of them only in the menu when even the icons do not. So the bar never runs off the screen,
/// however many entries there are.
class HomeBar extends StatelessWidget implements PreferredSizeWidget {
  const HomeBar({
    super.key,
    required this.name,
    required this.role,
    required this.device,
    required this.camera,
    required this.floor,
    required this.onFloor,
    required this.status,
    required this.entries,
    required this.onSignOut,
    this.waitlist,
    this.capturing = false,
    this.notice,
  });

  /// What a phone's bar says under the name while all is well with the hub: see [HomeNotice]. A tablet or a
  /// Mac says it on the button it belongs to.
  final HomeNotice? notice;

  /// No backend answers and orders are only taken down (ADR 6): the bar is the colour of trouble for as
  /// long as it lasts, and where the device is named under the person, it says "Orders only" there. The
  /// bar is as tall and its buttons are where they were: nothing on the screen moves for it.
  final bool capturing;

  /// Who is signed in, their role as the staff list names it ("Manager"), and this device's name.
  final String name;
  final String role;
  final String device;

  /// The camera's live picture.
  final Widget camera;

  /// Whether the floor map is up (the list of checks otherwise), and what a tap on the other one calls.
  final bool floor;
  final ValueChanged<bool> onFloor;

  /// The connection's icon.
  final Widget status;

  /// Every way out of the screen, in the order the menu lists them within each group.
  final List<HomeEntry> entries;
  final VoidCallback onSignOut;

  /// The waitlist's button, while it stands in the bar.
  final HomeWaitlist? waitlist;

  static const _gap = 6.0;
  static const _nameAtLeast = 56.0;
  static const _nameAtMost = 150.0;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  Future<void> _more(BuildContext context) async {
    final action = await showHomeMenu(
      context,
      name: name,
      role: role,
      device: device,
      entries: entries,
      onSignOut: onSignOut,
    );
    action?.call();
  }

  @override
  Widget build(BuildContext context) => AppBar(
    automaticallyImplyLeading: false,
    titleSpacing: 0,
    backgroundColor: awayBarColor(context, away: capturing),
    // the row is the whole of the bar: nothing of it is the bar's own title or actions
    title: SizedBox(
      height: kToolbarHeight,
      child: LayoutBuilder(builder: (context, constraints) => _row(context, constraints.maxWidth)),
    ),
  );

  /// The row for a bar [width] wide. What each thing takes is worked out here, from the screen's own type,
  /// so nothing is asked to fit that cannot: the name gives way first (it fades, then is its first letter,
  /// then is gone), then the words of the switch and of the buttons, then the last of the quick buttons.
  /// The waitlist, the connection and More give way to nothing; in the one case left (a phone 320 wide
  /// whose softphone also cannot register) they are drawn a little smaller.
  Widget _row(BuildContext context, double width) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = compact(context);
    final wait = waitlist;
    final quick = small
        ? const <HomeEntry>[]
        : [
            for (final entry in entries)
              if (entry.quick) entry,
          ];
    // how wide an icon's button is here: a finger's on a phone or a tablet, tighter under a mouse
    final button = theme.materialTapTargetSize == MaterialTapTargetSize.padded ? 48.0 : 40.0;
    final nameStyle = theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700, height: 1.15);
    final deviceStyle = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant, height: 1.15);

    // (told which entries have a button in the bar: something in the menu that wants a look, and that
    // nothing in the bar says so, puts a dot on More)
    Widget more(List<HomeEntry> inBar) => IconButton(
      key: const ValueKey('home-more'),
      tooltip: 'More',
      onPressed: () => _more(context),
      icon: Badge(
        isLabelVisible: entries.any((entry) => entry.attention && !inBar.contains(entry)),
        smallSize: 9,
        backgroundColor: scheme.error,
        child: const Icon(Icons.grid_view_rounded),
      ),
    );
    final side = small ? 36.0 : 40.0;
    final picture = Container(
      width: side,
      height: side,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: ClipRRect(borderRadius: BorderRadius.circular(10), child: camera),
    );
    // The name whole where it fits; fading out at the edge where most of it does; where there is room for
    // a letter or two (a small phone set to large type), its first letter alone; and with no room for
    // that, nothing: the menu behind More says who is signed in on every screen.
    final nameWide = _wide(context, name, nameStyle);
    bool named(double room) => room >= nameWide || room >= _nameAtLeast;
    Widget who(double room) => !named(room) && room < MediaQuery.textScalerOf(context).scale(nameStyle?.fontSize ?? 16)
        ? const SizedBox.shrink()
        : Text(
            named(room) || name.trim().isEmpty ? name : name.trim().characters.first,
            key: const ValueKey('home-name'),
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.fade,
            style: nameStyle,
          );
    // The end of the row, against its right edge. It is the one part that may be drawn smaller. With
    // [said], those words stand at its left, over the room the buttons leave free.
    Widget endWith(Widget? said, List<Widget> buttons, {List<HomeEntry> inBar = const []}) => Expanded(
      child: Stack(
        children: [
          Positioned.fill(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Row(mainAxisSize: MainAxisSize.min, children: [...buttons, status, more(inBar)]),
            ),
          ),
          if (said != null)
            Positioned.fill(
              child: IgnorePointer(
                child: Align(alignment: Alignment.centerLeft, child: said),
              ),
            ),
        ],
      ),
    );
    Widget end(List<Widget> buttons) => endWith(null, buttons);
    // what gives way to nothing: the waitlist while it is in the row, the connection, More
    final kept = (wait == null ? 2 : 3) * button;

    if (small) {
      final noteStyle = theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700);
      // what is said under the name: that orders are only taken down, before anything else
      final words = capturing ? const [captureShort] : notice?.words ?? const <String>[];
      // the waitlist's count of booked tables hangs off its icon's left: room for it
      final beforeEnd = wait == null ? 2.0 : 8.0;
      final lead = 12 + side + 8;
      final room = width - lead - _gap - ViewSwitch.widthOf(context, labeled: false) - beforeEnd - kept - 4;
      return Row(
        children: [
          const SizedBox(width: 12),
          picture,
          const SizedBox(width: 8),
          // (the name stands where it stood; while orders are only taken down that is said under it, in the
          // room the bar has there, where the words fit whole; and so is what a manager has to look at)
          SizedBox(
            width: room.clamp(0, double.infinity),
            child: BarTitle(
              title: who(room),
              note: !named(room) ? null : words.where((said) => _wide(context, said, noteStyle) <= room).firstOrNull,
              noteColor: capturing ? null : ((notice?.trouble ?? false) ? scheme.error : markedInk(context)),
              noteKey: ValueKey(capturing ? 'capture-note' : 'home-notice'),
            ),
          ),
          const SizedBox(width: _gap),
          ViewSwitch(floor: floor, onFloor: onFloor),
          SizedBox(width: beforeEnd),
          end([
            if (wait != null)
              IconButton(
                key: const ValueKey('waitlist-open'),
                tooltip: wait.tooltip,
                onPressed: wait.onTap,
                icon: wait.icon(worded: false),
              ),
          ]),
          const SizedBox(width: 4),
        ],
      );
    }

    // A tablet or a Mac. Everything but the name and the switch, up to the quick buttons:
    final lead = 12 + side + 10 + button + _gap + _gap + 4;
    final person = [
      nameWide,
      if (device.isNotEmpty) _wide(context, device, deviceStyle),
    ].fold<double>(0, (most, one) => one > most ? one : most).clamp(0.0, _nameAtMost);
    // The switch has its words while the name, what is kept and every quick button as an icon still fit.
    final worded = ViewSwitch.widthOf(context, labeled: true);
    final wordedSwitch = width - lead - worded - person - kept - quick.length * button >= 0;
    final view = wordedSwitch ? worded : ViewSwitch.widthOf(context, labeled: false);
    final nameRoom = (width - lead - view - kept).clamp(0.0, person);
    // What is left for the quick buttons and the waitlist's: with their words while all of them fit; then
    // with the ones that yield as icons and the rest still worded; as icons otherwise, and then the
    // waitlist first and as many of the others as fit, in their order.
    final room = width - lead - view - nameRoom - 2 * button;
    double asWords(Iterable<String> labels) =>
        labels.fold<double>(0, (sum, label) => sum + HomePill.widthOf(context, label) + _gap);
    final firm = [
      for (final entry in quick)
        if (!entry.yields) entry.label,
    ];
    final allWords = asWords([for (final entry in quick) entry.label, if (wait != null) 'Waitlist']);
    final firmWords = asWords([...firm, if (wait != null) 'Waitlist']) + (quick.length - firm.length) * button;
    final everyWord = allWords <= room;
    final labeled = (quick.isNotEmpty || wait != null) && (everyWord || firmWords <= room);
    bool words(HomeEntry entry) => labeled && (everyWord || !entry.yields);
    final most = labeled ? quick.length : ((room - (wait == null ? 0 : button)) / button).floor();
    final shown = quick.take(most.clamp(0, quick.length)).toList();
    final taken = !labeled
        ? shown.length * button + (wait == null ? 0 : button)
        : everyWord
        ? allWords
        : firmWords;
    // While orders are only taken down the bar says what that means, in the room it has free between the
    // switch and its buttons: in full, or in the fewest words that fit there, and in its colour alone
    // where nothing does (the red cloud beside it opens the whole card). The words stand over that room;
    // they take none, so no button moves for them. (An icon's width is kept clear of them: a softphone
    // that cannot register adds its own icon to the row.)
    final noteStyle = theme.textTheme.labelLarge?.copyWith(color: awayInk(context), fontWeight: FontWeight.w700);
    final free = room - taken - button - _gap;
    final note = capturing
        ? [captureWords, ...captureBriefer, captureShort].where((words) => _wide(context, words, noteStyle) <= free)
        : const <String>[];
    return Row(
      children: [
        const SizedBox(width: 12),
        picture,
        const SizedBox(width: 10),
        SizedBox(
          width: nameRoom,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              who(nameRoom),
              if (device.isNotEmpty && named(nameRoom))
                Text(device, maxLines: 1, softWrap: false, overflow: TextOverflow.fade, style: deviceStyle),
            ],
          ),
        ),
        IconButton(
          key: const ValueKey('home-sign-out'),
          tooltip: 'Sign out',
          onPressed: onSignOut,
          icon: const Icon(Icons.logout_rounded),
        ),
        const SizedBox(width: _gap),
        ViewSwitch(floor: floor, onFloor: onFloor, labeled: wordedSwitch),
        const SizedBox(width: _gap),
        endWith(
          note.firstOrNull == null ? null : Text(note.first, key: const ValueKey('capture-note'), style: noteStyle),
          [
            for (final entry in shown) ...[
              HomePill(
                key: ValueKey('home-quick:${entry.id}'),
                // what wants a look is counted on the button's own corner: it takes no room of the bar
                icon: Badge(
                  key: entry.attention ? ValueKey('home-quick-mark:${entry.id}') : null,
                  isLabelVisible: entry.attention,
                  label: entry.count > 0 ? Text(entry.count > 99 ? '99+' : '${entry.count}') : null,
                  smallSize: 9,
                  backgroundColor: scheme.error,
                  child: Icon(entry.icon, size: 22),
                ),
                label: entry.label,
                tooltip: entry.attention && entry.note != null ? '${entry.label}: ${entry.note}' : null,
                labeled: words(entry),
                trouble: entry.trouble,
                onTap: entry.onTap,
              ),
              if (words(entry)) const SizedBox(width: _gap),
            ],
            if (wait != null) ...[
              HomePill(
                key: const ValueKey('waitlist-open'),
                icon: wait.icon(worded: labeled),
                label: 'Waitlist',
                tooltip: wait.tooltip,
                labeled: labeled,
                onTap: wait.onTap,
              ),
              if (labeled) const SizedBox(width: _gap),
            ],
          ],
          inBar: shown,
        ),
        const SizedBox(width: 4),
      ],
    );
  }
}

/// How wide [words] are in [style], as this screen sets its type.
double _wide(BuildContext context, String words, TextStyle? style) {
  final painter = TextPainter(
    text: TextSpan(text: words, style: style),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width.ceilToDouble() + 1;
}

/// The switch between the floor map and the list of checks: two halves side by side, the one that is up
/// raised and in the restaurant's colour, so the bar says where the screen is and the other half is where
/// it goes. With [labeled] each half has its word; a phone has the icons alone.
class ViewSwitch extends StatelessWidget {
  const ViewSwitch({super.key, required this.floor, required this.onFloor, this.labeled = false});

  final bool floor;
  final ValueChanged<bool> onFloor;
  final bool labeled;

  static const _floorWord = 'Floor';
  static const _checksWord = 'Checks';
  static const _edge = 3.0; // around the two halves
  static const _between = 2.0;
  static const _icon = 22.0;

  static TextStyle? _style(BuildContext context) =>
      Theme.of(context).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700);

  /// How wide a half is: its icon, and with [word] the word, set in the weight of the half that is up so a
  /// tap does not move anything.
  static double _half(BuildContext context, String? word) =>
      word == null ? 2 + 2 * 9 + _icon : 2 + 2 * 12 + _icon + 6 + _wide(context, word, _style(context));

  /// How wide the switch is, with its words or without.
  static double widthOf(BuildContext context, {required bool labeled}) =>
      2 * _edge + _between + _half(context, labeled ? _floorWord : null) + _half(context, labeled ? _checksWord : null);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      key: const ValueKey('home-view'),
      height: 40,
      padding: const EdgeInsets.all(_edge),
      decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(22)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _side(context, forFloor: true, tooltip: 'Floor map', word: _floorWord, icon: Icons.table_restaurant_rounded),
          const SizedBox(width: _between),
          _side(context, forFloor: false, tooltip: 'List of checks', word: _checksWord, icon: Icons.list_alt_rounded),
        ],
      ),
    );
  }

  Widget _side(
    BuildContext context, {
    required bool forFloor,
    required String tooltip,
    required String word,
    required IconData icon,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final up = floor == forFloor;
    final ink = up ? scheme.onPrimary : scheme.onSurfaceVariant;
    final radius = up
        ? BorderRadius.circular(19)
        : (forFloor
              ? const BorderRadius.horizontal(left: Radius.circular(19), right: Radius.circular(6))
              : const BorderRadius.horizontal(left: Radius.circular(6), right: Radius.circular(19)));
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        selected: up,
        label: tooltip,
        excludeSemantics: true,
        // The half is as wide as it is at once: a screen turned on its side gains the words in one step,
        // with no moment in which they do not fit. Only its raising and corner morphing are animated.
        child: AnimatedContainer(
          duration: PosMotion.fastDuration,
          curve: PosMotion.fastSpatial,
          decoration: BoxDecoration(
            color: up ? scheme.primary : scheme.primary.withValues(alpha: 0),
            borderRadius: radius,
            border: Border.all(color: Colors.transparent),
          ),
          child: SizedBox(
            // less the outline, which is drawn inside it
            width: _half(context, labeled ? word : null) - 2,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                key: ValueKey(forFloor ? 'home-view:floor' : 'home-view:checks'),
                borderRadius: radius,
                // a tap on the half that is up changes nothing
                onTap: () => up ? null : onFloor(forFloor),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: _icon, color: ink),
                    if (labeled) ...[
                      const SizedBox(width: 6),
                      Text(
                        word,
                        maxLines: 1,
                        softWrap: false,
                        style: _style(context)
                            ?.copyWith(color: ink, fontWeight: up ? FontWeight.w700 : FontWeight.w600),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A button of the bar: an icon with its word beside it in a rounded tonal pill that morphs its corners on
/// touch, or, not [labeled], the icon alone, which says its word when pointed at. [tooltip] is said instead
/// where it says more than the word (the waitlist's counts).
class HomePill extends StatefulWidget {
  const HomePill({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.tooltip,
    this.labeled = true,
    this.trouble = false,
  });

  final Widget icon;
  final String label;
  final String? tooltip;
  final bool labeled;

  /// What it leads to is not working: the button is in the colour of trouble, and as wide as ever.
  final bool trouble;
  final VoidCallback onTap;

  static const _pad = 12.0;
  static const _iconRoom = 24.0;
  static const _iconGap = 8.0;

  static TextStyle? _style(BuildContext context) =>
      Theme.of(context).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600);

  /// How wide the button is with its word [label], as this screen sets its type.
  static double widthOf(BuildContext context, String label) =>
      _pad * 2 + _iconRoom + _iconGap + _wide(context, label, _style(context)) + 2; // and its outline

  @override
  State<HomePill> createState() => _HomePillState();
}

class _HomePillState extends State<HomePill> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (!widget.labeled) {
      return IconButton(
        tooltip: widget.tooltip ?? widget.label,
        onPressed: widget.onTap,
        style: widget.trouble
            ? IconButton.styleFrom(backgroundColor: scheme.errorContainer, foregroundColor: scheme.onErrorContainer)
            : null,
        icon: widget.icon,
      );
    }
    final radius = BorderRadius.circular(_down ? 10 : 20);
    final button = Listener(
      onPointerDown: (_) => setState(() => _down = true),
      onPointerUp: (_) {
        if (_down) setState(() => _down = false);
      },
      onPointerCancel: (_) {
        if (_down) setState(() => _down = false);
      },
      child: AnimatedContainer(
        duration: PosMotion.fastDuration,
        curve: PosMotion.fastSpatial,
        decoration: BoxDecoration(
          color: widget.trouble
              ? scheme.errorContainer
              : (_down ? scheme.secondaryContainer : scheme.surfaceContainerHigh),
          borderRadius: radius,
          border: Border.all(color: widget.trouble ? scheme.error : Colors.transparent),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: radius,
            onTap: widget.onTap,
            child: SizedBox(
              height: 40,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: HomePill._pad),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: HomePill._iconRoom,
                      child: IconTheme.merge(
                        data: IconThemeData(
                          color: widget.trouble
                              ? scheme.onErrorContainer
                              : (_down ? scheme.onSecondaryContainer : scheme.onSurfaceVariant),
                        ),
                        child: Center(child: widget.icon),
                      ),
                    ),
                    const SizedBox(width: HomePill._iconGap),
                    Text(
                      widget.label,
                      maxLines: 1,
                      softWrap: false,
                      style: HomePill._style(context)?.copyWith(
                        color: widget.trouble
                            ? scheme.onErrorContainer
                            : (_down ? scheme.onSecondaryContainer : scheme.onSurface),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return widget.tooltip == null ? button : Tooltip(message: widget.tooltip!, child: button);
  }
}

/// A count in the colour of its level, as the waitlist's badge has it: the restaurant's colour while all is
/// well, amber when something is near its time and red when it is past it.
(Color, Color) levelColors(BuildContext context, TimerLevel level) {
  final scheme = Theme.of(context).colorScheme;
  final pos = PosColors.of(context);
  return switch (level) {
    TimerLevel.ok => (scheme.primary, scheme.onPrimary),
    TimerLevel.warn => (pos.timerWarn, pos.timerWarnText),
    TimerLevel.late => (pos.timerLate, pos.timerLateText),
  };
}
