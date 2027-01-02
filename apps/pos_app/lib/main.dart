import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'asset_chime.dart';
import 'asset_ringer.dart';
import 'cache.dart';
import 'call_screen.dart';
import 'camera.dart';
import 'desk_phone_watcher.dart';
import 'device_name.dart';
import 'dish_names.dart';
import 'face_signin.dart';
import 'frames.dart';
import 'hub_by_name.dart';
import 'hub_finder.dart';
import 'idle_lock.dart';
import 'kitchen_bell.dart';
import 'mishaps.dart';
import 'outbox.dart';
import 'phone.dart';
import 'photos.dart';
import 'print_relay.dart';
import 'push.dart';
import 'queue_store.dart';
import 'ringer.dart';
import 'screen_light.dart';
import 'screens/between_the_sides.dart';
import 'screens/compact.dart';
import 'screens/lock_layer.dart';
import 'screens/not_read.dart';
import 'screens/one_of_each.dart';
import 'screens/opened_from.dart';
import 'screens/orders_screen.dart';
import 'screens/phone_bar.dart';
import 'screens/reader_keys.dart';
import 'screens/second_touch.dart';
import 'screens/settings_screen.dart';
import 'screens/signin_screen.dart';
import 'screens/standing_gate.dart';
import 'screens/tap_focus.dart';
import 'screens/text_arrows.dart';
import 'screens/theme.dart';
import 'screens/typed_in_sight.dart';
import 'screens/wheel.dart';
import 'session.dart';
import 'settings.dart';
import 'sip_ua_stack.dart';
import 'start.dart';
import 'switching.dart';
import 'tags.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The net under everything, before anything is waited for: what goes wrong that nobody wrote for is kept
  // (Settings shows it under What went wrong) and a part of a screen that cannot be drawn says so
  // (lib/mishaps.dart).
  Mishaps.shared.install();
  FrameWatch.shared.start(); // counts the frames drawn late: Settings shows them under Smoothness
  // A start that fails or never ends says which step it stopped at and can be tried again, in place of a
  // blank window (lib/start.dart).
  await startGuarded(_start);
}

/// What the app reads from this device before its first screen: a named step each, so that one that fails
/// or never ends is said in words, and one that went well is not done twice when the start is tried again.
/// Nothing is waited for in here but a step (test/start_test.dart holds it to that).
Future<void> _start(StartSteps steps) async {
  final settings = await steps.once("reading this terminal's settings", Settings.load);
  // A terminal that is being set up starts with the device's own name in the box of its name. A terminal
  // that has a name keeps it, so its device is not asked.
  final ownName = await steps.once('asking this device its name', () => _ownName(settings));
  // The last menu, dishes, floor and tax rates read stay on disk, so the screen can still take orders when
  // no backend answers (ADR 6).
  final cache = await steps.once('opening what was saved from the hub', ReadCache.load);
  // The taps and the audit photos not sent yet are files too, beside the saved reads: a tap costs the same
  // however many are waiting. What an older build left in the preference store is taken over on the way.
  final prefs = await steps.once('opening what this terminal keeps', SharedPreferences.getInstance);
  final support = await steps.once("finding the app's own folder", _supportFolder);
  // What runs for as long as the app does (the queues, the phone, the printing, the timers) is made once: a
  // second one of any of it would send, print or ring twice. A failure in there says to close the app and
  // open it again, with no Try again.
  await steps.once(
    'putting the app together',
    () => _assemble(settings, ownName: ownName, cache: cache, prefs: prefs, support: support),
    again: false,
  );
}

/// Everything that runs for as long as the app does, and the first screen.
Future<void> _assemble(
  Settings settings, {
  required String ownName,
  required ReadCache cache,
  required SharedPreferences prefs,
  required String support,
}) async {
  // Every terminal's Settings look for the hubs on its network while they are open, and ask the network for
  // a hub by name, which finds one on another network too (docs/finding-hubs.md).
  final finder = withNames(HubFinder.forPlatform());
  // learnAuthority: a screen takes the location's authority from its hub by itself (docs/tls.md)
  final api = PosApi(settings, cache: cache, learnAuthority: true);
  final session = Session(api);
  // Every step taken on a check says who was signed in when it was taken: a check's history names them.
  // It is stamped by the hub's clock as this device last heard it, not by its own: a hub refuses a stamp
  // more than five minutes ahead of its time. What a hub says it can never take is kept in the second
  // file, not thrown away, and what one of its rules refused in the third, until somebody has read it
  // (docs/outbox.md).
  final outbox = Outbox(
    api,
    settings,
    // (what the queue's file holds and cannot be read is kept and said, not dropped: docs/outbox.md)
    store: JournalStore(File('$support/outbox.log'), id: Outbox.idField, saysUnread: true),
    aside: JournalStore(File('$support/${Outbox.asideFile}'), id: Outbox.idField),
    notAddedLog: JournalStore(File('$support/${Outbox.notAddedFile}'), id: Outbox.idField),
    who: () => session.staff,
    now: api.nowMs,
  );
  await outbox.restore(legacy: prefs);
  final camera = EventCamera.forPlatform();
  final photos = PhotoQueue(
    api,
    settings,
    camera,
    session,
    store: FolderStore(Directory('$support/photo_queue'), id: PhotoQueue.idField),
  );
  await photos.restore(legacy: prefs);
  // Builds before 2026-11-12 kept the saved reads in the preference store as well, over ten megabytes of it,
  // which the store rewrote whole on every write: they are taken out, slowly, once the app is up.
  unawaited(ReadCache.forgetLegacy(prefs));
  final relay = PrintRelay(api, settings)..bind();
  // The hub tells this screen what changed, the moment it does, over one connection held open: the screens
  // stop asking every two seconds while it is up, and go back to asking whenever it is not.
  api.live.start();
  // A few connections to the hub are kept open, so the first tap after a pause waits for none to be made.
  api.keepWarm();
  // Which order is open here, told to the hub as it is opened and left: a guest display linked to this
  // screen shows it (docs/guest-display.md). Nothing while nobody is signed in.
  api.showing.start(session: session);
  // Who is at this screen, for as long as the app runs: the camera signs people in and switches between them
  // hands-free (docs/face-signin.md), and a badge reader on the keyboard does the same by tag.
  final faces = FaceSignIn(api, settings, camera, session);
  if (camera is! NoCamera) faces.start();
  final tags = WedgeTagReader(onTag: faces.tag)..install();
  // A screen nobody touches for the minutes this device was given locks itself (docs/idle-lock.md).
  final idleLock = IdleLock(settings, session)..start();
  // The screen kept on, and its brightness left to follow the room, as this device's Settings say
  // (docs/screen-light.md).
  final awake = ScreenAwake(settings, NativeScreenLight.shared)..start();
  // The device's own part in calls (docs/push-relay.md): the system's call screen on iOS, the service that
  // keeps the app alive with the screen off on Android, the sleep hold on a Mac.
  final screen = NativeCallScreen.forPlatform();
  // The phone follows the settings: registered with the PBX while switched on and filled in, off otherwise.
  final phone = PhoneClient(
    SipUaStack(),
    screen: screen,
    callState: api.callState,
    isForeground: () => WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
  );
  unawaited(phone.apply(settings.phone));
  settings.addListener(() => unawaited(phone.apply(settings.phone)));
  // The ring, on every platform, for as long as the banner shows and the device's screen does not ring itself.
  CallRinger(phone, AssetRinger());
  // A kitchen screen's chime when a ticket comes in (docs/kitchen-screens.md), for as long as the app runs.
  // Not during a call on this device: the call has the speaker.
  final bell = KitchenBell(AssetChime(), quiet: () => phone.onCall);
  // Desk phones: a call taken on one linked to this device opens the caller's order here, as the app does
  // when it picks up a call itself. The hub is asked for as long as the app runs.
  final deskPhones = DeskPhoneWatcher(api, settings)..start();
  // The hub wakes a locked screen with a push: it holds this screen's tokens, for as long as the app runs.
  final push = PushRegistrar(api, settings)..start();
  screen.events = _ScreenEvents(phone, push, deskPhones);
  screen.ready();
  // Awake and alive for calls while the phone is on, or a desk phone is linked to this screen.
  void keepAwake() => screen.keepAwake(settings.phone.active || deskPhones.linked);
  settings.addListener(keepAwake);
  deskPhones.addListener(keepAwake);
  keepAwake();
  // A pick-up while the app is not in front: the device lights up and says so (the orders screen underneath
  // opens the order meanwhile, so it is there when the app comes up).
  deskPhones.addListener(() {
    final call = deskPhones.pending;
    if (call == null || WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) return;
    screen.wake(title: 'Phone ${call.extension} picked up', body: call.caller.formatted);
  });
  // Back in front after a sleep: the phone's connection is started over when it is likely dead, and the
  // hub is asked for a pick-up that happened meanwhile.
  AppLifecycleListener(
    onPause: phone.paused,
    onResume: () {
      phone.resumed();
      deskPhones.wakeUp();
      idleLock.check(); // a device that slept through its minutes comes back locked
      awake.resumed(); // an iPhone can let go of a screen kept on while the app was away
    },
    // Back from the background (not a Mac window regaining focus): the connection the feed slept on is not
    // trusted, it is opened afresh.
    onRestart: api.live.wake,
  );
  runApp(
    PosApp(
      settings: settings,
      api: api,
      outbox: outbox,
      session: session,
      camera: camera,
      photos: photos,
      relay: relay,
      phone: phone,
      deskPhones: deskPhones,
      push: push,
      callScreen: screen,
      faces: faces,
      tags: tags,
      idleLock: idleLock,
      bell: bell,
      finder: finder,
      ownName: ownName,
    ),
  );
}

/// The device's own name as a terminal keeps one, for a terminal that has no name yet; empty otherwise.
Future<String> _ownName(Settings settings) async => settings.device.isEmpty ? nameOf(await askOwnDevice()) : '';

Future<String> _supportFolder() async => (await getApplicationSupportDirectory()).path;

/// What the device's screen tells the app, handed to whoever it concerns.
class _ScreenEvents implements CallScreenEvents {
  _ScreenEvents(this.phone, this.push, this.deskPhones);

  final PhoneClient phone;
  final PushRegistrar push;
  final DeskPhoneWatcher deskPhones;

  @override
  void pushToken(String kind, String token) => push.token(kind, token);

  @override
  void pushed(String id, {String? number, String? name, bool test = false}) =>
      phone.pushed(id, number: number, name: name, test: test);

  @override
  void screenAnswered(String id) => phone.screenAnswered(id);

  @override
  void screenEnded(String id) => phone.screenEnded(id);

  @override
  void screenMuted(String id, bool on) => phone.screenMuted(id, on);

  @override
  void screenGone(String id) => phone.screenGone(id);

  @override
  void opened() => deskPhones.wakeUp();
}

class PosApp extends StatefulWidget {
  const PosApp({
    super.key,
    required this.settings,
    required this.api,
    required this.outbox,
    required this.session,
    required this.camera,
    required this.photos,
    required this.relay,
    required this.phone,
    required this.deskPhones,
    this.push,
    this.callScreen,
    this.faces,
    this.tags,
    this.idleLock,
    this.bell,
    this.finder,
    this.ownName = '',
  });

  final Settings settings;
  final PosApi api;
  final Outbox outbox;
  final Session session;
  final EventCamera camera;
  final PhotoQueue photos;
  final PrintRelay relay;
  final PhoneClient phone;
  final DeskPhoneWatcher deskPhones;
  final PushRegistrar? push;
  final CallScreen? callScreen;

  /// The app-wide face sign-in, shown by the sign-in screen; the screen runs its own without one.
  final FaceSignIn? faces;

  /// The terminal's tag reader, for enrolling tags in Location settings.
  final TagReader? tags;

  /// Locks the screen when nobody has touched it for the device's minutes; it is told of every touch.
  final IdleLock? idleLock;

  /// What a kitchen screen sounds when a ticket comes in; a device that is none never hears it.
  final KitchenBell? bell;

  /// Looks for hubs on the network while a terminal's Settings are open; a system with no search has none.
  final HubFinder? finder;

  /// The device's own name as a terminal keeps one, for a terminal that has no name yet; empty otherwise.
  final String ownName;

  @override
  State<PosApp> createState() => _PosAppState();
}

class _PosAppState extends State<PosApp> {
  static final _navigator = GlobalKey<NavigatorState>();
  static final _messenger = GlobalKey<ScaffoldMessengerState>();
  late final SessionWatcher _switching;
  final _opened = NewBoxes();

  @override
  void initState() {
    super.initState();
    // A change of person, by face, tag or PIN, closes whatever the last person had open.
    _switching = SessionWatcher(widget.session, navigator: _navigator, messenger: _messenger);
  }

  @override
  void reassemble() {
    super.reassemble();
    PosTheme.forget(); // a hot reload: the looks are built again by the code as it is now
  }

  @override
  void dispose() {
    _switching.dispose();
    super.dispose();
  }

  /// To go on the call strip: back to the orders screen, which opens the to-go form for the caller.
  void _orderForCaller() {
    _navigator.currentState?.popUntil((route) => route.isFirst);
    widget.phone.startOrder();
  }

  /// Every screen and box stands on the app's way to its hubs: what could not be read asks again by itself when
  /// one answers (docs/one-look.md, "A place the hub could not fill"). And around all of it, before anything hears
  /// a touch: the second tap of a double tap is not for what the first one brought (docs/a-second-tap.md).
  @override
  Widget build(BuildContext context) => HubLink(
    api: widget.api,
    child: SecondTouch(opened: _opened, child: _app()),
  );

  Widget _app() {
    final settings = widget.settings;
    final session = widget.session;
    final api = widget.api;
    final phone = widget.phone;
    final camera = widget.camera;
    final tags = widget.tags;
    return ListenableBuilder(
      listenable: Listenable.merge([settings, session]),
      builder: (context, _) {
        // The signed-in person's own text size and contrast, on every screen and dialog; back to normal
        // when they sign out, so the next person starts from the defaults or their own settings.
        final prefs = session.prefs;
        final canOrder = settings.isConfigured && session.signedIn;
        return MaterialApp(
          navigatorKey: _navigator,
          navigatorObservers: [_opened],
          scaffoldMessengerKey: _messenger,
          title: 'POS',
          debugShowCheckedModeBanner: false,
          theme: PosTheme.light(highContrast: prefs.highContrast, palette: settings.themePalette),
          darkTheme: PosTheme.dark(highContrast: prefs.highContrast, palette: settings.themePalette),
          // A mouse's wheel moves a row that runs sideways, on every screen (docs/window-size.md).
          scrollBehavior: const PosScrollBehavior(),
          // The call banner and strip sit over every screen and dialog. So do the rules of the keyboard's
          // focus: a touch or a click takes it to what was touched, a badge reader's keys press none of the
          // buttons, and the arrows leave a text box once the cursor can go no further.
          // Which name of a dish the signed-in person reads, English or Chinese: theirs like the text size.
          builder: (context, child) => DishLanguage(
            chinese: readsChinese(prefs.locale),
            child: MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(MediaQuery.textScalerOf(context).scale(prefs.textScale))),
              // Every touch tells the idle lock somebody is here. While the screen is locked the sign-in pad
              // lies over the screens, which stay as they were; the call banner stays above the pad, as it
              // is above the sign-in screen.
              child: Touches(
                lock: widget.idleLock,
                // What was touched last, for the screen it opens to come out of (docs/motion.md).
                child: OpenedFrom(
                  child: TapTakesFocus(
                    child: ReaderKeysPressNothing(
                      typed: tags is WedgeTagReader ? tags.typed : null,
                      child: ArrowsLeaveTextBoxes(
                        child: PhoneBar(
                          client: phone,
                          onOrder: canOrder ? _orderForCaller : null,
                          // somebody is signed in: they see the caller's tags while it rings
                          tagsOf: canOrder ? api.customerTags : null,
                          child: LockLayer(
                            session: session,
                            // (a pickup board, a kitchen screen or a guest display stands over the pad too:
                            // the screen on the wall locked itself)
                            pad: (context) => StandingGate(
                              settings: settings,
                              api: api,
                              outbox: widget.outbox,
                              bell: widget.bell,
                              pad: (context, toBoard) => SignInScreen(
                                session: session,
                                settings: settings,
                                camera: camera,
                                faces: widget.faces,
                                lockedNote: lockedNote(settings.lockMinutes, session.lockedFrom?.name ?? ''),
                                onBoard: toBoard,
                              ),
                            ),
                            // Every box over a screen takes less for itself on a phone held sideways, and what
                            // is typed in one stays in sight as the keyboard comes up under it.
                            child: SlimBoxes(child: TypedInSight(child: child ?? const SizedBox.shrink())),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          home: Builder(
            builder: (context) {
              final Widget screen;
              if (!settings.isConfigured) {
                screen = SettingsScreen(
                  key: const ValueKey('first-run-settings'),
                  settings: settings,
                  firstRun: true,
                  phone: phone,
                  push: widget.push,
                  screen: widget.callScreen,
                  finder: widget.finder,
                  ownName: widget.ownName,
                );
              } else if (!session.signedIn && !session.locked) {
                // (a screen locked for standing idle keeps what was open, under the pad the lock lays over it)
                // On a device that is a pickup board, a station's kitchen screen or a guest display, that
                // stands here, the pad one tap behind it.
                screen = StandingGate(
                  key: const ValueKey('sign-in'),
                  settings: settings,
                  api: api,
                  outbox: widget.outbox,
                  bell: widget.bell,
                  pad: (_, toBoard) => SignInScreen(
                    session: session,
                    settings: settings,
                    camera: camera,
                    faces: widget.faces,
                    onBoard: toBoard,
                    onSettings: () => Navigator.of(context).push(
                      PosPageRoute(
                        builder: (_) => SettingsScreen(
                          settings: settings,
                          api: api,
                          relay: widget.relay,
                          phone: phone,
                          push: widget.push,
                          screen: widget.callScreen,
                          camera: camera,
                          bell: widget.bell,
                          finder: widget.finder,
                        ),
                      ),
                    ),
                  ),
                );
              } else {
                screen = OrdersScreen(
                  key: const ValueKey('orders'),
                  api: api,
                  outbox: widget.outbox,
                  settings: settings,
                  session: session,
                  camera: camera,
                  photos: widget.photos,
                  relay: widget.relay,
                  phone: phone,
                  deskPhones: widget.deskPhones,
                  push: widget.push,
                  callScreen: widget.callScreen,
                  tags: widget.tags,
                  bell: widget.bell,
                  finder: widget.finder,
                );
              }
              // (the first screen is as every screen pushed over it: a wheel turned beside its list moves it,
              // and a phone's camera cuts nothing off it)
              return BetweenTheSides(
                child: WheelBesideAList(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 260),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    layoutBuilder: oneOfEach(),
                    child: screen,
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}
