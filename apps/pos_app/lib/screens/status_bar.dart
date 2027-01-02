import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../clock.dart';
import '../hub_machine.dart';
import '../live.dart';
import '../not_added.dart';
import '../outbox.dart';
import '../phone.dart';
import '../why_not.dart';
import '../words.dart' show sentence;
import 'one_of_each.dart';
import 'row_card.dart';
import 'say.dart';
import 'sheet.dart';
import 'theme.dart';
import 'unbroken_text.dart';

/// Which backend answers and how many taps still wait to be sent, as one small icon for the app bar: green
/// on the usual backend, amber on a backup, red when nothing answers. A tap opens the details and the card
/// for what still works in that state. What a backend refused is said once as a message, whichever screens
/// are up, and keeps a red mark here until somebody has read it in the card and dismissed it
/// (docs/outbox.md, "What a hub did not add"). With a [phone], a red phone mark stands on the icon's
/// corner only while the phone is on but cannot register; the details list the phone whenever it is on.
/// While a manager is signed in a red dot stands there for a hub that wants something done (an old backup, a
/// full disk: docs/hub-operations.md), where nothing of this screen's own is marked, and the details say what.
/// A screen whose list a hub that is there does not give ([behind]) has the red mark too, and the card says so.
class StatusIcon extends StatefulWidget {
  const StatusIcon({super.key, required this.api, required this.outbox, this.phone, this.behind});

  final PosApi api;
  final Outbox outbox;
  final PhoneClient? phone;

  /// What the screen shows is older than it looks, and why; null while its list comes ([Behind]).
  final ValueListenable<Behind?>? behind;

  @override
  State<StatusIcon> createState() => _StatusIconState();
}

/// The checks a screen shows are as they were read [at], if they ever were: a hub that is there did not give them,
/// twice running, for the reason [why] (docs/offline-runbook.md, "This screen may be behind"). It is said behind
/// the cloud, which says "Connected" and is right.
class Behind {
  const Behind(this.at, this.why);

  final DateTime? at;
  final ApiException why;

  String get title => at == null ? 'The checks could not be read' : 'The checks may be behind';

  String get words => [
    if (at case final at?) 'As read at ${timeWords(at)}.',
    // (a list that is lost on its way each time, under a cloud that says "Connected" and is right)
    why.away ? sentence(hubTookTooLong) : because(why),
    'They are asked for again by themselves.',
  ].join(' ');
}

/// The words of the line that says what was not added. It knows whether it is on the screen ([up]),
/// whichever screen's icon said it, so a tap on any cloud can take it away. (A key would not do: a message
/// is drawn in every screen under it, the list of checks and the check over it.)
class _Line extends StatefulWidget {
  const _Line(this.words);

  final String words;

  /// How many of these are drawn just now.
  static int up = 0;

  /// What the newest of them says, by the ids of its steps on the list of what was not added; empty where
  /// something it says is not on that list.
  static Set<Object?> of = const {};

  @override
  State<_Line> createState() => _LineState();
}

class _LineState extends State<_Line> {
  @override
  void initState() {
    super.initState();
    _Line.up += 1;
  }

  @override
  void dispose() {
    _Line.up -= 1;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(widget.words);
}

class _StatusIconState extends State<StatusIcon> {
  @override
  void initState() {
    super.initState();
    widget.outbox.addListener(_onOutbox);
    // What was refused while no screen with this icon was up (the PIN pad, while what waited went) is said
    // by the first that comes up.
    WidgetsBinding.instance.addPostFrameCallback((_) => _onOutbox());
  }

  @override
  void dispose() {
    widget.outbox.removeListener(_onOutbox);
    super.dispose();
  }

  /// Says what was refused since the last line, once: the news is taken by the first icon that hears of
  /// it ([Outbox.takeNews]), so a check open over the list of checks does not say it twice, one line
  /// behind the other. And only when nothing is waiting any more: what a queue was refused as it drained
  /// after an outage, check after check, is one line and not one a check. One step a rule refused is said
  /// whole, and Dismiss takes it off the list; anything more is a number, and Show opens the card that
  /// lists it by check. A closed check that something landed on is not in the card, so of nothing else the
  /// line has Dismiss too. The line stays until its button is tapped, as a message with a button does, or
  /// until somebody has dismissed all it says in another place: the box that says what goes back to a guest.
  void _onOutbox() {
    if (!mounted) return;
    final outbox = widget.outbox;
    if (_Line.up > 0 && _Line.of.isNotEmpty && !outbox.notAdded.any((e) => _Line.of.contains(e[Outbox.idField]))) {
      ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
    }
    // (what is held back with a check that was set aside is not on its way: the line does not wait for it)
    if (outbox.pending > outbox.heldBack) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    final news = outbox.takeNews();
    if (news.isEmpty) return;
    final whole = (news.length == 1 && outbox.notAdded.contains(news.single)) || news.every(landedOn);
    _Line.of = {if (news.every(outbox.notAdded.contains)) ...news.map((entry) => entry[Outbox.idField])};
    messenger.say(
      SnackBar(
        // It stays until it is tapped or the next message comes: the cloud's mark keeps the news after it.
        persist: true,
        content: _Line(newsWords(news)),
        action: whole
            ? SnackBarAction(
                label: 'Dismiss',
                onPressed: () => outbox.dismiss([for (final entry in news) entry[Outbox.idField]]),
              )
            : SnackBarAction(
                label: 'Show',
                onPressed: () {
                  if (mounted) _details();
                },
              ),
      ),
    );
  }

  /// Opens the card. The line that says what was not added goes as it does: the card says all of it, and
  /// the line is not left standing behind the card, nor after it with what was dismissed there.
  void _details() {
    if (_Line.up > 0) ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
    // what the card says to a manager of the hub's machine is as it is now, not as it was five minutes ago
    if (widget.api.hubMachine.value != null) unawaited(widget.api.readHubMachine());
    showStatusDetails(context, api: widget.api, outbox: widget.outbox, phone: widget.phone, behind: widget.behind);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final posColors = PosColors.of(context);
    final phone = widget.phone;
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.api.connection,
        widget.api.hubMachine,
        widget.outbox,
        ?phone,
        ?widget.behind,
      ]),
      builder: (context, _) {
        final conn = widget.api.connection.value;
        final level = conn.levelWith(widget.api.settings.endpoints);
        final pending = widget.outbox.pending;
        final behind = conn.isOnline ? widget.behind?.value : null; // (an outage says it for all there is)
        // Something to look at in the card: steps a backend refused by a rule and nobody has dismissed,
        // steps it can never take and that are kept aside (both for as long as they are kept, after a
        // restart too), a disk that keeps nothing, or a list that does not come.
        final refused =
            behind != null ||
            widget.outbox.notAdded.isNotEmpty ||
            widget.outbox.setAside.isNotEmpty ||
            widget.outbox.diskTrouble != null ||
            widget.outbox.unreadable.isNotEmpty ||
            widget.outbox.held.isNotEmpty;
        final (icon, color) = switch (level) {
          ConnectionLevel.capturing || ConnectionLevel.lost => (Icons.cloud_off, scheme.error),
          ConnectionLevel.backup => (Icons.cloud_sync_outlined, posColors.waitingText),
          ConnectionLevel.usual when pending > 0 => (Icons.cloud_upload_outlined, scheme.onSurfaceVariant),
          ConnectionLevel.usual => (Icons.cloud_done_outlined, scheme.primary),
        };
        // The phone is on and cannot register: a red mark on the cloud's corner, for as long as it is so.
        // A mark on the button that is always there, and no button of its own: nothing comes into the bar
        // of the home screen or of a check when a phone drops (docs/nothing-shifts.md). It stands at the
        // other corner from the count, so an outage that takes the hub and the PBX together shows both.
        final noPhone = phone != null && phone.inTrouble;
        // Something about the hub's machine, for a manager: a dot without a sign, as on every button behind
        // which something wants a look. What is this screen's own to say (the count, the sign) goes before it.
        final look = conn.isOnline && (widget.api.hubMachine.value?.wantsALook ?? false);
        return IconButton(
          key: const ValueKey('status'),
          tooltip: [
            statusTitle(level),
            ?behind?.title,
            if (noPhone) 'Phone: ${phoneStatusLine(phone)}',
            if (look) 'The hub wants a look',
          ].join('. '),
          onPressed: _details,
          icon: Badge(
            isLabelVisible: refused || pending > 0 || look,
            backgroundColor: refused || pending == 0 ? scheme.error : scheme.secondary,
            smallSize: 9,
            label: refused || pending > 0 ? Text(refused ? '!' : '$pending') : null,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  layoutBuilder: oneOfEach(),
                  child: Icon(icon, key: ValueKey(icon), color: color),
                ),
                if (noPhone)
                  PositionedDirectional(
                    start: -8,
                    top: -6,
                    // A filled badge, as tall as the count's on the other corner: what the app puts on a
                    // button for news. A crossed phone drawn bare ran into the stroke of a cloud that is
                    // crossed out itself, and the two read as one scribble. The ring around it is the
                    // bar's own colour, whatever that is just now: it parts the badge from a cloud of the
                    // same red.
                    child: DecoratedBox(
                      key: const ValueKey('phone-status-disc'),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: scheme.error,
                        border: Border.all(
                          color: Material.maybeOf(context)?.color ?? scheme.surface,
                          width: 1.5,
                          strokeAlign: BorderSide.strokeAlignOutside,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(2.5),
                        child: Icon(
                          Icons.phone_disabled,
                          key: const ValueKey('phone-status'),
                          size: 11,
                          color: scheme.onError,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// How this screen learns that something changed elsewhere: told by the hub, or by asking.
String liveTitle(LiveState state) =>
    state == LiveState.live ? 'Changes arrive as they happen' : 'Asking for changes every 2 seconds';

String? liveNote(LiveState state) => switch (state) {
  LiveState.live => null,
  LiveState.connecting => 'Connecting to live updates',
  LiveState.unsupported => 'This hub has no live updates yet: update it',
  LiveState.off => null,
};

String statusTitle(ConnectionLevel level) => switch (level) {
  ConnectionLevel.usual => 'Connected',
  ConnectionLevel.backup => 'On a backup',
  ConnectionLevel.capturing => 'Capturing only',
  ConnectionLevel.lost => 'Not connected',
};

/// The connection, the queue, the saved menu's age, the phone while it is on, and the runbook card for this
/// state, as a bottom sheet.
Future<void> showStatusDetails(
  BuildContext context, {
  required PosApi api,
  required Outbox outbox,
  PhoneClient? phone,
  ValueListenable<Behind?>? behind,
}) => showSheet<void>(
  context,
  builder: (context) => ListenableBuilder(
    listenable: Listenable.merge([api.connection, api.live, api.hubMachine, outbox, ?phone, ?behind]),
    builder: (context, _) {
      final theme = Theme.of(context);
      final scheme = theme.colorScheme;
      final posColors = PosColors.of(context);
      final conn = api.connection.value;
      final endpoints = api.settings.endpoints;
      final level = conn.levelWith(endpoints);
      final old = conn.isOnline ? behind?.value : null;
      final notAdded = notAddedByCheck(outbox.notAdded);
      final held = outbox.setAside;
      final notSent = outbox.held;
      final unread = outbox.unreadable;
      // What waits and is on its way: the steps of a check that was set aside have a row of their own.
      final going = outbox.pending - notSent.fold(0, (count, check) => count + check.steps.length);
      final cache = api.cache;
      final now = DateTime.now();
      final (icon, color) = switch (level) {
        ConnectionLevel.usual => (Icons.cloud_done_outlined, scheme.primary),
        ConnectionLevel.backup => (Icons.cloud_sync_outlined, posColors.waitingText),
        _ => (Icons.cloud_off, scheme.error),
      };
      final long = conn.since == null ? '' : _forHowLong(now.difference(conn.since!));
      String away(String who) => long.isEmpty ? '$who is not answering' : '$who has not answered$long';
      // The hub is there and this device's own clock keeps it out (docs/tls.md, "A device with a wrong
      // date"): said as that, with what to do, and not as hubs and an internet that are down.
      final clock = conn.error == clockLooksWrong;
      final subtitle = switch (level) {
        ConnectionLevel.usual => null,
        ConnectionLevel.backup => away('The usual hub (${endpoints.firstOrNull})'),
        ConnectionLevel.capturing => '${clock ? clockLooksWrong : away('The hub')}; orders are kept on this screen',
        ConnectionLevel.lost => conn.error ?? 'connecting',
      };
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ListTile(
                      leading: Icon(icon, color: color),
                      title: Text(
                        level == ConnectionLevel.usual || level == ConnectionLevel.backup
                            ? '${statusTitle(level)}: ${conn.endpoint}'
                            : statusTitle(level),
                      ),
                      subtitle: subtitle == null ? null : UnbrokenText(subtitle),
                    ),
                    // What the system said of the last address asked, for whoever looks into the outage: the
                    // words above are for the staff, and no longer carry it.
                    if (!conn.isOnline && conn.cause != null) ...[
                      const Divider(height: 1),
                      ListTile(
                        key: const ValueKey('what-the-system-said'),
                        leading: const Icon(Icons.info_outline),
                        title: const Text('What the system said'),
                        subtitle: Text('${conn.cause}'),
                      ),
                    ],
                    if (conn.isOnline) ...[
                      const Divider(height: 1),
                      ListTile(
                        key: const ValueKey('live-updates'),
                        leading: Icon(api.live.isLive ? Icons.bolt : Icons.sync),
                        title: Text(liveTitle(api.live.state)),
                        subtitle: switch (liveNote(api.live.state)) {
                          final note? => Text(note),
                          null => null,
                        },
                      ),
                    ],
                    if (old != null) ...[
                      const Divider(height: 1),
                      ListTile(
                        key: const ValueKey('behind'),
                        leading: Icon(Icons.sync_problem, color: scheme.error),
                        title: Text(old.title),
                        subtitle: Text(old.words),
                      ),
                    ],
                    const Divider(height: 1),
                    ListTile(
                      key: const ValueKey('waiting'),
                      leading: const Icon(Icons.outbox_outlined),
                      title: Text(
                        going > 0
                            ? '$going waiting to send'
                            : notSent.isEmpty
                            ? 'Everything is sent'
                            : 'Everything else is sent',
                      ),
                      subtitle: going <= 0
                          ? null
                          : Text(switch (outbox.holdup) {
                              // a hub answers and has not taken them: why, and that nothing is lost
                              final why? => '$why It is asked again by itself.',
                              null => 'They go as soon as the hub answers.',
                            }),
                    ),
                    if (held.isNotEmpty) ...[
                      const Divider(height: 1),
                      _KeptRow(
                        of: 'set-aside',
                        icon: Icons.inventory_2_outlined,
                        title: '${held.length} the hub did not take, kept here',
                        words: '${_whyNot(held.last)}. Nothing is thrown away: try again after the hub is updated.',
                        button: TextButton(
                          key: const ValueKey('set-aside-again'),
                          onPressed: outbox.sendAgain,
                          child: const Text('Try again'),
                        ),
                      ),
                    ],
                    if (unread.isNotEmpty) ...[
                      const Divider(height: 1),
                      _KeptRow(
                        of: 'unreadable',
                        icon: Icons.inventory_2_outlined,
                        title: '${unread.length} could not be read back, kept here',
                        words: unreadWords(unread, checkOf: outbox.checkOf),
                        button: TextButton(
                          key: const ValueKey('unreadable-dismiss'),
                          onPressed: outbox.dismissUnreadable,
                          child: const Text('Dismiss'),
                        ),
                      ),
                    ],
                    if (outbox.diskTrouble case final trouble?) ...[
                      const Divider(height: 1),
                      ListTile(
                        key: const ValueKey('disk-trouble'),
                        leading: Icon(Icons.sd_card_alert_outlined, color: scheme.error),
                        title: const Text('This screen cannot save what it takes'),
                        subtitle: Text('$trouble. Keep the app open until everything is sent.'),
                      ),
                    ],
                    if (cache != null && level != ConnectionLevel.usual) ...[
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.save_outlined),
                        title: UnbrokenText(
                          cache.hasMenu ? 'Menu saved ${agoWords(cache.menuAt!, now)}' : 'No menu saved on this screen',
                        ),
                        subtitle: UnbrokenText(
                          cache.has('taxes')
                              ? 'Tax rates from ${agoWords(cache.readAt('taxes')!, now)}'
                              : 'Tax rates not saved yet: estimates show no tax',
                        ),
                      ),
                    ],
                    // A check a hub keeps failing on, and one that waits for it: a row a check, like what
                    // was not added, until the hub takes it. It is sent again by itself, and at a tap.
                    for (final check in notSent) ...[
                      const Divider(height: 1),
                      _KeptRow(
                        of: 'not-sent:${check.orderId}',
                        icon: Icons.cloud_upload_outlined,
                        title: notSentTitle(check.check),
                        words: notSentWords(
                          check.steps,
                          waits: check.behind != null,
                          behind: check.behind == null ? null : outbox.checkOf(check.behind!),
                        ),
                        button: TextButton(
                          key: ValueKey('not-sent-again:${check.orderId}'),
                          onPressed: () => outbox.tryAgain(check.behind ?? check.orderId),
                          child: const Text('Try again'),
                        ),
                      ),
                    ],
                    // What a hub refused by one of its rules, a row a check, until somebody dismisses it.
                    for (final check in notAdded) ...[
                      const Divider(height: 1),
                      _KeptRow(
                        of: 'not-added:${check.orderId}',
                        icon: Icons.block,
                        title: check.title,
                        words: check.lines.join('\n'),
                        button: TextButton(
                          key: ValueKey('not-added-dismiss:${check.orderId}'),
                          onPressed: () => outbox.dismiss(check.ids),
                          child: const Text('Dismiss'),
                        ),
                      ),
                    ],
                    if (phone != null && phone.settings.enabled) ...[
                      const Divider(height: 1),
                      ListTile(
                        leading: Icon(switch (phone.state) {
                          PhoneState.ringing || PhoneState.inCall => Icons.phone_in_talk,
                          PhoneState.registered => Icons.phone_outlined,
                          _ => Icons.phone_disabled,
                        }, color: phone.inTrouble ? scheme.error : null),
                        title: const Text('Phone'),
                        subtitle: Text(phoneStatusLine(phone)),
                      ),
                    ],
                    // The hub's machine, for a manager alone: what somebody should do something about, and
                    // the last backup, the disk and the last start (docs/hub-operations.md).
                    if (conn.isOnline)
                      for (final row in machineRows(api.hubMachine.value, now)) ...[
                        const Divider(height: 1),
                        ListTile(
                          key: ValueKey('hub-machine:${row.of}'),
                          leading: Icon(
                            row.wrong ? Icons.warning_amber_rounded : Icons.dns_outlined,
                            color: row.wrong ? scheme.error : null,
                          ),
                          title: Text(row.title),
                          subtitle: Text(row.words),
                        ),
                      ],
                    if (endpoints.length > 1) ...[
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.swap_vert),
                        title: const Text('Hubs, in the order they are tried'),
                        subtitle: Text(endpoints.join('\n')),
                      ),
                    ],
                  ],
                ),
              ),
              RunbookCard(
                level: level,
                endpoint: conn.endpoint,
                clock: clock,
                waits: outbox.held.isNotEmpty || (outbox.pending > 0 && outbox.holdup != null),
                behind: old != null,
                look: api.hubMachine.value?.wantsALook ?? false,
              ),
            ],
          ),
        ),
      );
    },
  ),
);

/// The offline runbook: for the state the screen is in, what still works, what to tell the guest, what not
/// to do, and who to call (architecture section 15; the capture-only card from ADR 6). The printed card at
/// every station says the same.
class RunbookCard extends StatelessWidget {
  const RunbookCard({
    super.key,
    required this.level,
    this.endpoint,
    this.clock = false,
    this.waits = false,
    this.behind = false,
    this.look = false,
  });

  final ConnectionLevel level;
  final String? endpoint;

  /// Nothing answers because this device's own date or time is wrong ([clockLooksWrong]): the card says
  /// that and how to cure it ([clockCards]) where it would say that hubs and internet are down.
  final bool clock;

  /// The hub answers and does not take something that was rung in here (a check it fails on, a log it cannot
  /// write in, a clock that is ahead): the card says that ([waitsCard]) where it would say that everything
  /// works. The kitchen has not got it, and no other screen knows.
  final bool waits;

  /// The hub answers and does not give this screen its checks ([Behind]): the card says what that means on the floor
  /// ([behindCard]) where it would say that everything works.
  final bool behind;

  /// The hub's machine wants something done, and the rows above say what, to a manager: the card says that the
  /// screens work ([lookCard]) and not, under those rows, that everything does.
  final bool look;

  /// The cards, by state: a title and its lines. Plain data so the printed version can be made from it.
  static const cards = <ConnectionLevel, (String, List<String>)>{
    ConnectionLevel.usual: (
      'Everything works',
      [
        'This screen is on its usual hub.',
        'If the icon turns amber or red, tap it: this card then says what still works.',
      ],
    ),
    ConnectionLevel.backup: (
      'Both hubs are down: working through a backup',
      [
        'Orders, checks and the menu work as usual through the backup.',
        'Kitchen tickets print through a screen set as print relay (Settings); printing may lag a little.',
        'Tell the manager so the hubs get looked at.',
      ],
    ),
    ConnectionLevel.capturing: (
      'Hubs and internet down: taking orders only',
      [
        'Take the order as usual: it is kept on this screen and sent the moment the hub answers.',
        'Prices and tax are estimates from the saved menu; the real check comes when the hub is back.',
        'Nothing prints: tell the kitchen by hand. Their tickets print, headed LATE, when the hub is back.',
        'Cash only: write the amount on the check. No cards, no receipts.',
        'Nothing is shared between screens: keep each table on the screen that took it.',
        'If it stays red for more than ten minutes, call the manager on duty.',
      ],
    ),
    ConnectionLevel.lost: (
      'Not connected, and no menu saved on this screen',
      [
        'This screen has never read the menu, so it cannot take orders until the hub answers.',
        'Use another screen, or check the addresses in Settings.',
      ],
    ),
  };

  /// The card of a screen that is connected and holds something the hub does not take ([waits]).
  static const waitsCard = (
    'Something rung in here is not on the hub yet',
    [
      'It is kept on this screen and sent again by itself. Do not ring it in twice.',
      'The kitchen has not got it: tell the kitchen by hand, and that its ticket may still come.',
      'Checks and the menu open as usual, and other tables can be rung in.',
      'If it stays for more than ten minutes, call the manager on duty.',
    ],
  );

  /// The card of a screen that is connected and stands on checks it read a while ago ([behind]).
  static const behindCard = (
    'This screen may be behind',
    [
      'What is rung in here goes to the hub and the kitchen as usual.',
      'A table that looks free may have a check. Tap it all the same: the check that is there opens.',
      'A new check from another screen may not show here yet. The mark goes by itself once the list comes again.',
      'If it stays for more than ten minutes, call the manager on duty.',
    ],
  );

  /// The card of a screen that is connected, for a manager whose hub wants something done ([look]).
  static const lookCard = (
    'The screens work, and the hub wants a look',
    [
      'Orders, the kitchen and the papers go on as usual.',
      'See to what is marked above on the hub, in a quiet moment. The red dot then goes by itself.',
      'If the icon turns amber or red, tap it: this card then says what still works.',
    ],
  );

  /// The cards of a device whose own date or time is wrong, by state. The hub is there and the other
  /// screens work: what still works on this one is the same as in any outage, the cure is not to wait.
  static const clockCards = <ConnectionLevel, (String, List<String>)>{
    ConnectionLevel.capturing: (
      '$clockLooksWrong: taking orders only',
      [
        'Set the date and time in this device\'s own settings: it reaches the hub again by itself. The hub '
            'and the other screens are working.',
        'Take the order as usual: it is kept on this screen and sent the moment the hub answers.',
        'Prices and tax are estimates from the saved menu; the real check comes when the hub is back.',
        'Nothing prints: tell the kitchen by hand. Their tickets print, headed LATE, when the hub is back.',
        'Cash only: write the amount on the check. No cards, no receipts.',
        'Nothing is shared between screens: keep each table on the screen that took it.',
        'If you cannot set the date and time, call the manager on duty.',
      ],
    ),
    ConnectionLevel.lost: (
      clockLooksWrong,
      [
        'Set the date and time in this device\'s own settings: it reaches the hub again by itself. The hub '
            'and the other screens are working.',
        'This screen has never read the menu, so it cannot take orders until then. Use another screen.',
      ],
    ),
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (of, (title, lines)) = switch (level) {
      ConnectionLevel.usual when waits => ('waits', waitsCard),
      ConnectionLevel.usual when behind => ('behind', behindCard),
      ConnectionLevel.usual when look => ('look', lookCard),
      _ => (level.name, (clock ? clockCards[level] : null) ?? cards[level]!),
    };
    final red = level == ConnectionLevel.capturing || level == ConnectionLevel.lost;
    return Card(
      key: ValueKey('runbook:$of'),
      color: red ? scheme.errorContainer : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.menu_book_outlined, size: 18, color: red ? scheme.onErrorContainer : scheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(color: red ? scheme.onErrorContainer : null),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final line in lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('•  ', style: TextStyle(color: red ? scheme.onErrorContainer : scheme.onSurfaceVariant)),
                    Expanded(
                      child: Text(
                        line,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: red ? scheme.onErrorContainer : scheme.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

String _forHowLong(Duration gone) => gone.inMinutes < 1 ? '' : ' for ${lengthWords(gone.inMinutes)}';

/// Why a backend did not take an operation the outbox set aside, in its own words.
String _whyNot(Map<String, dynamic> op) {
  final refused = op['refused'];
  final reason = refused is Map ? refused['reason'] : null;
  return reason is String && reason.isNotEmpty ? reason : 'refused';
}

/// A row of the status card for something that is kept on this screen: what it is, why, and its one button
/// (Try again, Dismiss). Where the words would have less than the words of any row of a list
/// ([RowCard.leastWords]) beside the button (a small phone, more so with large type), the button stands
/// under them, at the row's end: beside it they had a word to a line.
class _KeptRow extends StatelessWidget {
  const _KeptRow({
    required this.of,
    required this.icon,
    required this.title,
    required this.words,
    required this.button,
  });

  /// The key of the row's tile.
  final String of;
  final IconData icon;
  final String title;
  final String words;
  final Widget button;

  /// What a row of the card keeps for its margins, its sign and the room beside the sign, whatever the type.
  static const _aside = 16.0 + 24 + 16 + 24;

  /// What the button takes beside the words, with the room before it, in type of the usual size.
  static const _button = 16.0 + 96;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final needs = MediaQuery.textScalerOf(context).scale(RowCard.leastWords + _button);
      final beside = box.maxWidth - _aside >= needs;
      final said = Text(words);
      return ListTile(
        key: ValueKey(of),
        leading: Icon(icon, color: Theme.of(context).colorScheme.error),
        title: Text(title),
        subtitle: beside
            ? said
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  said,
                  Align(alignment: AlignmentDirectional.centerEnd, child: button),
                ],
              ),
        trailing: beside ? button : null,
      );
    },
  );
}
