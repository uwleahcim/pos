import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../camera.dart';
import '../face_signin.dart';
import '../live.dart';
import '../session.dart';
import '../settings.dart';
import '../staff_list.dart' show pinLength;
import '../tags.dart';
import '../timeclock.dart';
import 'compact.dart';
import 'expressive.dart';
import 'face_guide.dart';
import 'pad_keys.dart';
import 'text_arrows.dart';
import 'theme.dart';
import 'time_clock_card.dart';

/// PIN pad with the camera preview beside it. While the location signs staff in by face, the preview looks
/// for an enrolled face (the hub recognises it) and the pad works all the same; a tag held to the terminal's
/// reader signs in too. The looking itself runs for as long as the app does ([FaceSignIn]); this screen shows
/// what it says.
///
/// With auto-confirm on (the location's choice, `PosApi.pinAuto`, on to start) the PIN is sent the moment its
/// fourth digit is tapped. Off, an OK button stands under the pad and the PIN waits for it. A wrong PIN
/// empties the dots either way, and the next try is tapped at once.
///
/// A keyboard types the PIN as fingers tap it (the owner, 2026-12-01: "allow using keyboard and/or other
/// input device to enter pin on the login screen"): the digits of the row and of the number pad, Backspace
/// for one digit back, Escape for all of them, and Enter for OK where the PIN waits for it ([padKeyOf]). The
/// keys are heard wherever the keyboard's focus is, so nothing has to be clicked first; not while another
/// screen or a dialog lies over the pad, and not while a text box has the keyboard. A badge reader types
/// too, far faster than fingers: its digits are a tag's and never a PIN ([BurstDetector]).
///
/// Where the location uses the time clock (docs/time-clock.md) the bar has a Time clock button: the pad then
/// takes a PIN for the clock instead of signing in, and the person's card, with their punches, takes the
/// pad's place. It is drawn here and not as a dialog, so it works on a locked screen too.
class SignInScreen extends StatefulWidget {
  const SignInScreen({
    super.key,
    required this.session,
    required this.settings,
    required this.camera,
    this.onSettings,
    this.faces,
    this.lockedNote,
    this.onBoard,
  });

  final Session session;
  final Settings settings;
  final EventCamera camera;
  final VoidCallback? onSettings;

  /// The app's face sign-in, which runs on after this screen goes; the screen makes and runs its own when
  /// none is given.
  final FaceSignIn? faces;

  /// On a screen that locked itself for standing idle: why the pad is here and that nothing was closed,
  /// shown above the pad. Null on the plain sign-in screen.
  final String? lockedNote;

  /// On a device that is a pickup board (docs/pickup-board.md), a station's kitchen screen
  /// (docs/kitchen-screens.md) or a guest display (docs/guest-display.md): back to it, from the bar. Null on
  /// every other device.
  final VoidCallback? onBoard;

  /// The time, for telling a badge reader's typing from fingers on a keyboard. Tests set it.
  @visibleForTesting
  static DateTime Function() now = DateTime.now;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> with SingleTickerProviderStateMixin {
  String _pin = '';
  String? _message;
  bool _busy = false;
  late final AnimationController _shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  late final FaceSignIn _faces =
      widget.faces ?? FaceSignIn(widget.session.api, widget.settings, widget.camera, widget.session);
  // The time clock: whether the location uses it (null until the hub says, and from a hub older than it),
  // whether the pad is taking a PIN for it, and the person at it with the PIN they typed.
  ClockSetting? _clock;
  bool _clocking = false;
  (String, ClockStand)? _atClock;
  StreamSubscription<LiveChange>? _live;
  // A keyboard at the pad. A badge reader types a tag's id and Enter far faster than fingers (tags.dart):
  // what it types is a tag on its way to the sign-in, and none of its digits is a PIN's. [_took] is the key
  // the pad has just used, which then presses nothing else.
  final _pace = BurstDetector();
  KeyEvent? _took;
  ModalRoute<dynamic>? _route;

  @override
  void initState() {
    super.initState();
    // The pad is on the screen: on a device that stands as a kitchen screen or the pickup board, the camera
    // looks for a face only for as long as it is (somebody tapped Staff).
    _faces.padUp();
    _faces.addListener(_changed);
    // A phone's camera comes up after the first build: the ready dot (and the preview) follow it.
    widget.camera.addListener(_changed);
    if (widget.camera is! NoCamera) _faces.start();
    unawaited(_readClock());
    // Whether the PIN is sent on its last digit: as this app last heard, and as the hub says now.
    widget.session.api.pinAuto.addListener(_autoChanged);
    unawaited(widget.session.api.readPinAuto());
    // A manager turning the clock or auto-confirm on or off at another screen shows here without anybody
    // signing in.
    _live = widget.session.api.live.changes.listen((change) {
      if (change.settings || change.everything) {
        unawaited(_readClock());
        unawaited(widget.session.api.readPinAuto());
      }
    });
    // Every key of the keyboard, wherever the focus is: nobody clicks the pad before typing a PIN.
    HardwareKeyboard.instance.addHandler(_onHardwareKey);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // (none over a locked screen, where the pad lies over the navigator)
    _route = ModalRoute.of(context);
  }

  bool get _auto => widget.session.api.pinAuto.value;

  /// Auto-confirm was turned on or off at some screen: the OK button goes or comes. A whole PIN that stood
  /// waiting for OK is sent, as it would have been on its last digit (it has no button left to send it).
  void _autoChanged() {
    if (!mounted) return;
    setState(() {});
    if (_auto && _pin.length == pinLength) unawaited(_submit());
  }

  Future<void> _readClock() async {
    try {
      final clock = await widget.session.api.clockSetting();
      if (!mounted || (clock?.enabled ?? false) == (_clock?.enabled ?? false)) return;
      setState(() {
        _clock = clock;
        if (!(clock?.enabled ?? false)) {
          _clocking = false;
          _atClock = null;
        }
      });
    } on ApiException {
      // nothing answers: the pad stays as it was
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    unawaited(_live?.cancel());
    widget.session.api.pinAuto.removeListener(_autoChanged);
    widget.camera.removeListener(_changed);
    _faces.removeListener(_changed);
    _faces.padDown();
    if (widget.faces == null) _faces.dispose();
    _shake.dispose();
    super.dispose();
  }

  /// The guide's colour: how the face sign-in stands.
  Color _guideColor(ColorScheme scheme) => switch (_faces.state) {
    FaceState.holding => scheme.primary,
    FaceState.signedIn => scheme.tertiary,
    FaceState.unknown => _faces.unknownInARow >= 3 ? scheme.error : scheme.outline,
    _ => scheme.outline,
  };

  Future<void> _submit() async {
    if (_pin.length < pinLength || _busy) return;
    if (_clocking) return _submitClock();
    setState(() => _busy = true);
    final message = await widget.session.signInWithPin(widget.settings.device, _pin);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = message;
      _pin = '';
    });
    if (message != null) _shake.forward(from: 0);
    final guide = widget.session.guidePin;
    if (guide != null) await _sayGuidePin(guide);
  }

  /// A PIN from the guide on a hub that takes none of those: what the hub says to do about it, whole. The
  /// line under the dots has room for three words, and "Wrong PIN" would have the staff typing it again.
  Future<void> _sayGuidePin(String words) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      key: const ValueKey('guide-pin'),
      scrollable: true,
      title: const Text('That PIN is from the guide'),
      content: Text(words),
      actions: [
        FilledButton(
          key: const ValueKey('guide-pin-ok'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('OK'),
        ),
      ],
    ),
  );

  /// The PIN was for the time clock: the hub says who it is and where they stand, and their card takes the
  /// pad's place. Nobody is signed in by it.
  Future<void> _submitClock() async {
    final pin = _pin;
    setState(() => _busy = true);
    ClockStand? stand;
    String? message;
    var off = false;
    try {
      stand = await widget.session.api.clockPunch(device: widget.settings.device, pin: pin);
    } on ApiException catch (err) {
      message = clockPinRefusal(err);
      off = err.status == 409 && err.message == 'off';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = message;
      _pin = '';
      if (stand != null) _atClock = (pin, stand);
      if (off) _clocking = false;
    });
    if (message != null) unawaited(_shake.forward(from: 0));
    if (off) unawaited(_readClock());
  }

  /// The card is done with: the pad signs in again. With [staff], the person asked to go on to the orders,
  /// and the hub's answer to their PIN at the clock is their sign-in.
  void _leaveClock(Map<String, dynamic>? staff) {
    setState(() {
      _atClock = null;
      _clocking = false;
      _message = null;
      _pin = '';
    });
    if (staff != null) widget.session.applySignIn(staff);
  }

  void _toggleClock() => setState(() {
    _clocking = !_clocking;
    _atClock = null;
    _message = null;
    _pin = '';
  });

  void _tap(String key) {
    final was = _pin.length;
    setState(() {
      _message = null;
      if (key == 'C') {
        _pin = '';
      } else if (key == '⌫') {
        if (_pin.isNotEmpty) _pin = _pin.substring(0, _pin.length - 1);
      } else if (_pin.length < pinLength) {
        _pin += key;
      }
    });
    // Auto-confirm: the digit that completes the PIN sends it. Without it the PIN waits for OK.
    if (_auto && was < pinLength && _pin.length == pinLength) unawaited(_submit());
  }

  /// Whether a key typed now is the pad's: the pad is what is on the screen (not the time clock's card, not
  /// under a dialog or another screen, not on its way out after a sign-in), and no text box has the keyboard.
  bool get _keysAreThePads =>
      mounted &&
      _atClock == null &&
      !widget.session.signedIn &&
      (_route?.isCurrent ?? true) &&
      ArrowsLeaveTextBoxes.focusedTextBox() == null;

  /// One key of a keyboard. True when the pad used it, as a tap on the pad's own key would have been.
  bool _onHardwareKey(KeyEvent event) {
    _took = null;
    // A fresh press only: a key held down counts once, and one the system made up is nobody's. (Shift is
    // no key of the pad, and no end of a reader's burst: tags.dart.)
    if (event is! KeyDownEvent || event.synthesized || typesNothing(event.logicalKey)) return false;
    final enter = event.logicalKey == LogicalKeyboardKey.enter || event.logicalKey == LogicalKeyboardKey.numpadEnter;
    final tag = _pace.feed(character: enter ? null : event.character, enter: enter, at: SignInScreen.now());
    if (!_keysAreThePads) return false;
    if (_pace.reading || tag != null) {
      // A reader is typing a tag, or has just ended one: its first digits looked like a PIN's, and go.
      if (_pin.isNotEmpty && !_busy) setState(() => _pin = '');
      return false;
    }
    final key = padKeyOf(event);
    if (key == null) return false;
    if (key == padEnter) {
      // Enter is OK where the pad has one and a whole PIN waits for it. Anywhere else it is left to what has
      // the keyboard's focus, as it always was.
      if (_auto || _busy || _pin.length < pinLength) return false;
      _took = event;
      unawaited(_submit());
      return true;
    }
    _took = event;
    if (!_busy) _tap(key); // (while a PIN is being checked the pad's own keys take nothing either)
    return true;
  }

  /// The key the pad has just used presses nothing else: Enter that sent the PIN does not also press the
  /// button clicked last, which has the keyboard's focus.
  KeyEventResult _usedByThePad(FocusNode node, KeyEvent event) =>
      identical(event, _took) ? KeyEventResult.handled : KeyEventResult.ignored;

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    includeSemantics: false,
    onKeyEvent: _usedByThePad,
    child: _screen(context),
  );

  Widget _screen(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final clockOn = _clock?.enabled ?? false;
    // On a narrow phone the pad's three keys need the width the card's own margins would take.
    final narrow = MediaQuery.sizeOf(context).width < 380;
    // what this screen stands as, left alone: its name and its mark, for the way back to it
    final (standsAs, standsIcon) = widget.settings.kitchen
        ? ('Kitchen screen', Icons.soup_kitchen_outlined)
        : widget.settings.guestDisplay
        ? ('Guest display', Icons.tv_outlined)
        : ('Pickup board', Icons.view_module_outlined);
    final atClock = _atClock;
    // The line under the camera's picture, and the room two lines of it take at this person's text size.
    final hintStyle = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final hintRoom =
        2 * MediaQuery.textScalerOf(context).scale(hintStyle?.fontSize ?? 12) * (hintStyle?.height ?? 1.33) + 2;
    final heading = _clocking || atClock != null
        ? 'Time clock'
        : widget.lockedNote == null
        ? 'Sign in'
        : 'Locked';
    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExpressiveIconBadge(
              icon: Icons.restaurant_rounded,
              shape: ExpressiveShape.cookie8,
              size: 32,
              iconSize: 17,
              backgroundColor: scheme.primaryContainer,
              foregroundColor: scheme.onPrimaryContainer,
            ),
            const SizedBox(width: 10),
            Flexible(child: Text('$heading · ${widget.settings.device}')),
          ],
        ),
        actions: [
          // The way to the time clock and back, where the location uses it. A phone keeps only the icon.
          if (clockOn && compact(context))
            // (no tooltip: over a locked screen the pad has no overlay for one to open in)
            IconButton(
              key: const ValueKey('time-clock'),
              icon: Icon(
                _clocking ? Icons.dialpad : Icons.punch_clock_outlined,
                semanticLabel: _clocking ? 'Back to sign in' : 'Time clock',
              ),
              onPressed: _busy ? null : _toggleClock,
            )
          else if (clockOn)
            TextButton.icon(
              key: const ValueKey('time-clock'),
              icon: Icon(_clocking ? Icons.dialpad : Icons.punch_clock_outlined),
              label: Text(_clocking ? 'Back to sign in' : 'Time clock'),
              onPressed: _busy ? null : _toggleClock,
            ),
          // On the shelf's screen, a station's or the one facing the guest: back to the pickup board, the
          // kitchen screen or the guest display (it comes back by itself too, left alone).
          if (widget.onBoard != null && compact(context))
            IconButton(
              key: const ValueKey('board-back'),
              icon: Icon(standsIcon, semanticLabel: standsAs),
              onPressed: widget.onBoard,
            )
          else if (widget.onBoard != null)
            TextButton.icon(
              key: const ValueKey('board-back'),
              icon: Icon(standsIcon),
              label: Text(standsAs),
              onPressed: widget.onBoard,
            ),
          if (widget.onSettings != null)
            IconButton(tooltip: 'Settings', icon: const Icon(Icons.settings_outlined), onPressed: widget.onSettings),
        ],
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(narrow ? 12 : 24),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 680),
            padding: EdgeInsets.all(narrow ? 12 : 28),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(36),
              border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.45)),
              boxShadow: [
                BoxShadow(color: scheme.primary.withValues(alpha: 0.07), blurRadius: 32, offset: const Offset(0, 12)),
              ],
            ),
            child: atClock != null
                ? ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 340),
                    child: TimeClockCard(
                      key: const ValueKey('clock-card'),
                      api: widget.session.api,
                      device: widget.settings.device,
                      pin: atClock.$1,
                      stand: atClock.$2,
                      offerOrders: true,
                      onClose: _leaveClock,
                    ),
                  )
                : _withNote(
                    theme,
                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 40,
                      runSpacing: 28,
                      children: [
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 280,
                              height: 210,
                              decoration: BoxDecoration(
                                color: scheme.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(24),
                                border: Border.all(color: scheme.outlineVariant, width: 1.5),
                              ),
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  ClipRRect(borderRadius: BorderRadius.circular(22.5), child: widget.camera.preview()),
                                  if (_faces.state != FaceState.off) FaceGuide(color: _guideColor(scheme)),
                                  Positioned(
                                    left: 10,
                                    bottom: 10,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: Colors.black.withValues(alpha: 0.58),
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Container(
                                            width: 7,
                                            height: 7,
                                            decoration: BoxDecoration(
                                              color: widget.camera.ready ? Colors.greenAccent : Colors.orangeAccent,
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            widget.settings.device,
                                            style: theme.textTheme.labelSmall?.copyWith(color: Colors.white),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            // The line under the picture has the height of two lines of it whatever it
                            // says, and starts at its top: what the camera says comes and goes (a face, a
                            // tag, a notice of four seconds), and the pad under it stays where it is.
                            SizedBox(
                              key: const ValueKey('sign-in-hint-room'),
                              width: 280,
                              height: hintRoom,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (_faces.state != FaceState.off) ...[
                                    Icon(
                                      _faces.state == FaceState.signedIn ? Icons.check_circle : Icons.face_outlined,
                                      size: 16,
                                      color: _faces.state == FaceState.signedIn
                                          ? scheme.tertiary
                                          : scheme.onSurfaceVariant,
                                    ),
                                    const SizedBox(width: 6),
                                  ],
                                  // (it wraps on a narrow phone rather than run off the card)
                                  Flexible(
                                    child: Text(
                                      _clocking
                                          ? 'Tap your PIN for the time clock'
                                          : _faces.notice ??
                                                (_faces.state == FaceState.off
                                                    ? (_auto
                                                          ? 'Tap your 4-digit staff PIN to unlock'
                                                          : 'Tap your 4-digit staff PIN, then OK')
                                                    : _faces.message ?? 'Look at the camera, or tap your PIN'),
                                      key: const ValueKey('sign-in-hint'),
                                      textAlign: TextAlign.center,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: hintStyle,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        SizedBox(
                          width: 268,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AnimatedBuilder(
                                animation: _shake,
                                builder: (context, child) {
                                  final t = _shake.value;
                                  final dx = math.sin(t * math.pi * 4) * (1 - t) * 10;
                                  return Transform.translate(offset: Offset(dx, 0), child: child);
                                },
                                child: Column(
                                  children: [
                                    // The words stay while the PIN is tapped in: the dots under them say
                                    // how far it is, and nothing on the pad moves for a digit.
                                    Text(
                                      'Enter your PIN',
                                      key: const ValueKey('pin-prompt'),
                                      style: theme.textTheme.titleMedium?.copyWith(color: scheme.onSurface),
                                    ),
                                    const SizedBox(height: 10),
                                    // (said for a screen reader, which the words over the dots no longer
                                    // tell how far the PIN is)
                                    Semantics(
                                      key: const ValueKey('pin-dots'),
                                      label: '${_pin.length} of $pinLength digits',
                                      child: Row(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [
                                          for (var i = 0; i < pinLength; i++)
                                            // A dot morphs from a soft circle into an expressive polygon as its
                                            // digit is tapped, inside a fixed 16x16 box so nothing shifts.
                                            Container(
                                              key: ValueKey('pin-dot:$i'),
                                              margin: const EdgeInsets.symmetric(horizontal: 7),
                                              width: 16,
                                              height: 16,
                                              alignment: Alignment.center,
                                              child: AnimatedContainer(
                                                duration: PosMotion.fastDuration,
                                                curve: PosMotion.fastSpatial,
                                                width: i < _pin.length ? 16 : 12,
                                                height: i < _pin.length ? 16 : 12,
                                                decoration: ShapeDecoration(
                                                  color: i < _pin.length
                                                      ? scheme.primary
                                                      : (_message != null
                                                            ? scheme.errorContainer
                                                            : scheme.surfaceContainerHighest),
                                                  shape: MorphPolygonBorder(
                                                    i < _pin.length ? ExpressiveShape.cookie8 : ExpressiveShape.circle,
                                                    side: BorderSide(
                                                      color: i < _pin.length
                                                          ? scheme.primary
                                                          : (_message != null ? scheme.error : scheme.outlineVariant),
                                                      width: 1.5,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 10),
                              SizedBox(
                                height: 28,
                                child: AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 180),
                                  child: _busy
                                      ? const ExpressiveLoadingIndicator(
                                          key: ValueKey('busy'),
                                          size: 22,
                                          contained: false,
                                        )
                                      : Text(
                                          _message ?? '',
                                          key: ValueKey(_message ?? ''),
                                          style: theme.textTheme.labelMedium?.copyWith(
                                            color: scheme.error,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              for (final row in const [
                                ['1', '2', '3'],
                                ['4', '5', '6'],
                                ['7', '8', '9'],
                                ['C', '0', '⌫'],
                              ])
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    for (final key in row)
                                      Padding(
                                        padding: const EdgeInsets.all(5),
                                        child: PressableScale(
                                          enabled: !_busy,
                                          pressedScale: 0.92,
                                          child: SizedBox(
                                            width: 76,
                                            height: 62,
                                            child: key == 'C' || key == '⌫'
                                                ? OutlinedButton(
                                                    style: ButtonStyle(
                                                      padding: const WidgetStatePropertyAll(EdgeInsets.zero),
                                                      backgroundColor: WidgetStatePropertyAll(
                                                        key == 'C'
                                                            ? scheme.errorContainer.withValues(alpha: 0.45)
                                                            : scheme.surfaceContainerHigh,
                                                      ),
                                                      foregroundColor: WidgetStatePropertyAll(
                                                        key == 'C' ? scheme.onErrorContainer : scheme.onSurfaceVariant,
                                                      ),
                                                      side: WidgetStatePropertyAll(
                                                        BorderSide(
                                                          color: key == 'C'
                                                              ? scheme.error.withValues(alpha: 0.35)
                                                              : scheme.outlineVariant.withValues(alpha: 0.6),
                                                        ),
                                                      ),
                                                      shape: WidgetStateProperty.resolveWith(
                                                        (states) => RoundedRectangleBorder(
                                                          borderRadius: BorderRadius.circular(
                                                            states.contains(WidgetState.pressed) ? 14 : 31,
                                                          ),
                                                        ),
                                                      ),
                                                      animationDuration: PosMotion.fastDuration,
                                                    ),
                                                    onPressed: _busy ? null : () => _tap(key),
                                                    child: Text(
                                                      key,
                                                      style: theme.textTheme.titleMedium?.copyWith(
                                                        fontWeight: FontWeight.w700,
                                                        color: key == 'C'
                                                            ? scheme.onErrorContainer
                                                            : scheme.onSurfaceVariant,
                                                      ),
                                                    ),
                                                  )
                                                : FilledButton.tonal(
                                                    style: ButtonStyle(
                                                      padding: const WidgetStatePropertyAll(EdgeInsets.zero),
                                                      backgroundColor: WidgetStateProperty.resolveWith(
                                                        (states) => states.contains(WidgetState.pressed)
                                                            ? scheme.primaryContainer
                                                            : scheme.secondaryContainer,
                                                      ),
                                                      foregroundColor: WidgetStateProperty.resolveWith(
                                                        (states) => states.contains(WidgetState.pressed)
                                                            ? scheme.onPrimaryContainer
                                                            : scheme.onSecondaryContainer,
                                                      ),
                                                      shape: WidgetStateProperty.resolveWith(
                                                        (states) => RoundedRectangleBorder(
                                                          borderRadius: BorderRadius.circular(
                                                            states.contains(WidgetState.pressed) ? 14 : 31,
                                                          ),
                                                        ),
                                                      ),
                                                      animationDuration: PosMotion.fastDuration,
                                                    ),
                                                    onPressed: _busy ? null : () => _tap(key),
                                                    child: Text(
                                                      key,
                                                      style: theme.textTheme.headlineSmall?.copyWith(
                                                        fontSize: 22,
                                                        fontWeight: FontWeight.w800,
                                                        color: scheme.onSecondaryContainer,
                                                        fontFeatures: PosTheme.tabular,
                                                      ),
                                                    ),
                                                  ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              // Auto-confirm off: the PIN waits for this (as wide as the pad's three keys).
                              if (!_auto)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(5, 5, 5, 0),
                                  child: SizedBox(
                                    width: double.infinity,
                                    height: 52,
                                    child: FilledButton(
                                      key: const ValueKey('pin-ok'),
                                      style: ButtonStyle(
                                        shape: WidgetStateProperty.resolveWith(
                                          (states) => RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              states.contains(WidgetState.pressed) ? 12 : 26,
                                            ),
                                          ),
                                        ),
                                        textStyle: WidgetStatePropertyAll(
                                          theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                                        ),
                                      ),
                                      onPressed: _busy || _pin.length < pinLength ? null : _submit,
                                      child: const Text('OK'),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  /// The pad with a note above it: that the PIN is for the time clock, while it is, or the lock's note on a
  /// locked screen. The pad alone otherwise.
  Widget _withNote(ThemeData theme, Widget pad) {
    final note = _clocking
        ? 'Time clock: your PIN shows your hours, where you clock in or out and start or end a break. '
              'It does not sign you in.'
        : widget.lockedNote;
    if (note == null) return pad;
    final scheme = theme.colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          key: ValueKey(_clocking ? 'clock-note' : 'locked-note'),
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(color: scheme.secondaryContainer, borderRadius: BorderRadius.circular(12)),
          child: Row(
            children: [
              Icon(
                _clocking ? Icons.punch_clock_outlined : Icons.lock_outline,
                size: 16,
                color: scheme.onSecondaryContainer,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(note, style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSecondaryContainer)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        pad,
      ],
    );
  }
}
