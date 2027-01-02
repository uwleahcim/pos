part of '../api.dart';

/// How a screen stands with its backends: green on the usual one, amber on a backup, red when nothing
/// answers. Red splits in two: capturing only (ADR 6: a menu is saved here, so orders can still be taken and
/// queued) and lost (no menu saved: nothing can be done until a backend answers).
enum ConnectionLevel { usual, backup, capturing, lost }

/// What the status icon shows: which address answers, whether it is the usual one, or none, and since when.
class Connection {
  const Connection({this.endpoint, this.error, this.cause, this.capturing = false, this.since});
  final String? endpoint;

  /// Why nothing answers, in words for the staff ([hubAway], [noHubAddress]).
  final String? error;

  /// What the system said of the last address asked (a refused connection, no answer in time, a page that
  /// is not the hub's): for whoever looks into the outage, under the words in the status details.
  final Object? cause;

  /// No backend answers, but the menu saved on this device still lets it take orders (ADR 6).
  final bool capturing;

  /// When this state began.
  final DateTime? since;

  bool get isOnline => endpoint != null;

  /// Which backend answers: `usual` is the first on the list, anything else is a backup.
  ConnectionLevel levelWith(List<String> endpoints) {
    if (endpoint == null) return capturing ? ConnectionLevel.capturing : ConnectionLevel.lost;
    return endpoint == endpoints.firstOrNull ? ConnectionLevel.usual : ConnectionLevel.backup;
  }

  Connection _since(DateTime? at) =>
      Connection(endpoint: endpoint, error: error, cause: cause, capturing: capturing, since: at);
}

/// What a call says when no backend answered it, as the staff read it. Never the system's own words for
/// why ("SocketException: Connection refused…"): those are the call's [ApiException.cause].
const hubAway = 'The hub is not answering';

/// What a call says when a backend's certificate was turned away for its dates alone: it is good, and not at
/// the date and time this device has ([datedOut]). The hub is there, and it is this device's clock that
/// somebody can set right; "the hub is not answering" would send them to the hub.
const clockLooksWrong = 'This device\'s date or time looks wrong';

/// What a call says that a hub which is there read and failed on ([ApiException.faulted]). Whoever reads that
/// the hub is not answering goes to look at a hub that works.
const hubFailed = 'Something went wrong on the hub';

/// What a call that does something says when a hub took it and no answer came back ([ApiException.unsure]). It may
/// have been done all the same: a screen that can say what may have happened says that ([tookTooLong]).
const hubTookTooLong = 'The hub took too long to answer';

/// What a call says on a device that keeps no address to ask.
const noHubAddress = 'No hub address is set in Settings';

/// What a call says when a backend answered and this app could make nothing of the answer: the hub and this
/// screen are of different versions, or something that is not the hub answers at its address.
const hubUnreadable = "The hub's answer could not be read";

class ApiException implements Exception {
  ApiException(
    this.message, {
    this.status,
    this.detail,
    this.said,
    this.unsure = false,
    this.again = false,
    this.faulted = false,
    this.cause,
  });

  /// What went wrong, in words a screen can show: [hubAway] when nothing answered, [hubFailed] and
  /// [hubTookTooLong] of a hub that is there, [hubUnreadable] for an answer the app could not read. For a
  /// refusal it is the program's word, and no screen shows that as it is (`whyNot`, `lib/why_not.dart`).
  final String message;
  final int? status;

  /// What lay behind it, where the words are the app's own: the system's error for a call nothing answered,
  /// what the app tripped over in an answer it could not read. For whoever looks into it (the status
  /// details, Settings); never shown to the staff in place of [message].
  final Object? cause;

  /// A call that does something (a save, a print, a text) went to a backend that was there, and no answer came
  /// back: it may have been done all the same, so no screen may say that nothing happened ([tookTooLong],
  /// `notDone` in `lib/why_not.dart`).
  final bool unsure;

  /// Whether such a call ([unsure]) may simply be sent again: what it does it does once, however often it is
  /// sent. That is every call but the ones that are sent once (a print, a text), which are done a second time.
  final bool again;

  /// A hub that is there read this call and failed on it by a fault of its own (it answered 500, and
  /// answers its health): the hub is not away, it could not do this one thing. No other backend did it
  /// either, so the call failed like one nothing answered ([status] is null), but the terminal is not said
  /// to be cut off for it, and whoever sent it can go on with the next thing (the outbox does: a check a
  /// hub fails on does not hold the others back, docs/outbox.md).
  final bool faulted;

  /// The backend's `detail` object, when it sent one: the menu editor lists its `errors`.
  final Map<String, dynamic>? detail;

  /// The `detail` of the answer whatever its shape (an object, the list of what the API could not read, a
  /// line of text), or null when the answer had none: then it was not written by the backend's API (a
  /// proxy's page, another server at the address), whatever its status.
  final Object? said;

  /// The one word the hub refused with (`detail.error`), where it said one. The words the app tells apart
  /// have names ([Refusal]), and the hub lists every word it says (docs/refusals.md).
  String? get word => switch (detail?['error']) {
    final String word => word,
    _ => null,
  };

  /// No hub answered the call: it was lost on its way. (One that [faulted] is there, and failed on it.)
  bool get away => status == null && !faulted;

  @override
  String toString() => status == null ? message : '$message ($status)';
}

/// What a screen says of a call that is sent once and got no answer ([ApiException.unsure]): [may] is what
/// may have happened all the same ("The bill may still have printed"), [again] what not to do blindly
/// ("printing"). Null for any other failure, which has words of its own.
String? tookTooLong(ApiException err, {required String may, required String again}) =>
    err.unsure ? '${err.message}. $may: look before $again again.' : null;

/// What a backend answered a call with, before anything is read of it. It is read with [read] and in no other way: an
/// answer this app can make nothing of is then a failure of the call like any other, whichever call it was
/// (docs/hub-reliability.md, "An answer this app does not know").
class _Answer {
  const _Answer(this._json, this._status, {this.did = false, this.again = false});

  final Map<String, dynamic> _json;
  final int _status;

  /// The call was one that does something, and the backend said yes: what cannot be read then is said of something
  /// that was done ([ApiException.unsure]), and [again] whether it may be sent a second time ([ApiException.again]).
  final bool did, again;

  /// What [parse] makes of it.
  T read<T>(T Function(Map<String, dynamic> json) parse) =>
      PosTransport._read(_json, parse, _status, did: did, again: again);
}

extension _AnswerToCome on Future<_Answer> {
  /// What [parse] makes of the answer, once it is here ([_Answer.read]).
  Future<T> read<T>(T Function(Map<String, dynamic> json) parse) async => (await this).read(parse);
}

/// Sends who is at the screen with every call (docs/security.md, "Who is acting"): the token the hub gave
/// at sign-in, on each request that carries no token of its own (the back office's calls carry the
/// manager's session). When the hub answers such a call that the sign-in holds no more (401 with
/// `x-pos-signed-out`), [PosTransport.onSignedOut] is told which token the call went out with, before the
/// caller reads the answer: null when it went out with none, as from a screen that signed in while the hub
/// was older than the token and stayed signed in through the hub's update.
///
/// And it sends this screen's own key (docs/screens.md): the one a manager enrolled it with
/// ([Settings.screenKey]), as `x-pos-screen`. When the hub turns a call away for want of a good one (401
/// with `x-pos-enroll`), [PosTransport._turnedAway] is told why, before the caller reads the answer. When the
/// hub made the key again (an answer with `x-pos-screen-renewed`: the key was in its last week), the new key
/// is kept and goes out from the next call on ([PosTransport._renewed]).
class _SignedIn extends http.BaseClient {
  _SignedIn(this._inner, this._transport);

  final http.Client _inner;
  final PosTransport _transport;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    // Once this screen holds the location's authority, a call to an address of the restaurant's own network
    // goes over https, trusting that authority and nothing else (hub_tls.dart; docs/tls.md). Never in the
    // clear: a call that cannot be sent encrypted is not sent.
    final authority = _transport.settings.hubAuthority;
    final encryptedTo = authority == null ? null : overTls(request.url, authority.port);
    if (encryptedTo != null) request = copiedTo(request, encryptedTo);
    // Nothing goes out in the clear to an address that is not on the restaurant's own network: not the call,
    // and not who is signed in (local_network.dart).
    if (!plainHttpAllowed(request.url)) throw NotLocalException(request.url);
    // And it goes to the address it was sent to, no further. An answer that says "go there instead" is not
    // the hub's (it sends nobody anywhere): a guest network's sign-in page or a proxy stands at the address,
    // and followed, the call would leave for an address nobody typed and nothing above looked at.
    request.followRedirects = false;
    final token = _transport.signedInToken;
    // A call that brought a token of its own is not about who is at the screen, whatever the hub says of it.
    final explicitAuth = request.headers.keys.any((name) => name.toLowerCase() == 'authorization');
    if (!explicitAuth && token != null) request.headers['authorization'] = 'Bearer $token';
    final key = _transport.settings.screenKey;
    if (key != null && !request.headers.containsKey(screenHeader)) request.headers[screenHeader] = key;
    final http.StreamedResponse response;
    if (encryptedTo == null) {
      response = await _inner.send(request);
    } else {
      try {
        response = await _transport._encrypted(authority!).send(request);
      } on HandshakeException catch (err) {
        // (the doubt first: whoever hears of the host reads it)
        final at = _transport._clock();
        final deviceSays = datedOut(err, url: request.url, now: at) ? at : null;
        _transport.clockDoubted.value = deviceSays;
        _transport.notTrusted.value = request.url.host;
        throw NotTrustedException(request.url, handshakeWords(err), deviceSays: deviceSays);
      }
      if (_transport.clockDoubted.value != null) _transport.clockDoubted.value = null;
      if (_transport.notTrusted.value != null) _transport.notTrusted.value = null;
    }
    if (authority == null && response.statusCode < 500) _transport._learnAuthority();
    final signedOut = response.statusCode == 401 && response.headers.containsKey('x-pos-signed-out');
    if (!explicitAuth && signedOut) _transport.onSignedOut?.call(token);
    final turnedAway = response.statusCode == 401 ? response.headers[enrollHeader] : null;
    if (turnedAway != null) {
      _transport._turnedAway(turnedAway, key);
    } else if (_transport.enrollment.value != null && response.statusCode < 500) {
      _transport.enrollment.value = null; // a call got through: whatever kept this screen out is over
    }
    final renewed = response.headers[renewedHeader];
    if (renewed != null && renewed.isNotEmpty && key != null) _transport._renewed(key, renewed);
    return response;
  }

  @override
  void close() => _inner.close();
}

/// How the app reaches its backends: what every call of [PosApi] goes out through, with failover between
/// addresses.
///
/// Every call tries the address the terminal is on, then the others in the configured order. A call that
/// reaches a backend but is refused (4xx) is not retried elsewhere: the answer would be the same. With a
/// [ReadCache], the reads a screen needs to take an order (menu, dishes, floor, tax rates) are saved as they
/// come and served from disk when nothing answers at all (ADR 6).
///
/// Which address the terminal is on ([connection]) changes for a reason, not with every answer:
///
/// - It leaves a backend when a call to it fails and that backend has answered nothing since the call was
///   sent. One read it is slow with, while it answers the others, moves nothing (and with a single hub is
///   not shown as an outage); an answer that comes late from a backend already left does not pull it back.
/// - With no backend to move to, one lost call is not an outage: the terminal says that none answers at
///   the [awayAfter]th call in a row that none answered, each sent after the one before it was lost. On a
///   patchy network every lost call used to turn the bar red and the next answer turned it back, and what
///   was rung in between was written down as taken offline (shift test of 2026-12-25, finding 5). That
///   is for a call that got no answer at all. A backend in use that says it is not there (it turns the
///   call away outright, a page or a door answers at its address) is believed: with no other answering
///   either, that is said at once, as before.
/// - A hub that read a call and failed on it (500) while it answers its health is there: the call fails
///   ([ApiException.faulted]) and the terminal stays where it is.
/// - A hub that takes nothing down just now while it answers what is read (503 `not_written`) is there too: the
///   call is refused with that word, and the terminal stays where it is, unless a backup takes the call.
/// - An answer that took longer than [timeout] ends no outage: a hub that slow is not back for the
///   screens, whose reads would all run out. What is sent to it is taken all the same.
/// - On a backup, the addresses ahead of it in the list are asked for their health aside from the calls,
///   every [probeEvery] at most, and the terminal goes back to one that answered [failbackAfter] times in
///   a row and takes orders (not a hub that came back as the standby).
/// - What puts paper out, sends a text or dispatches a driver is sent once: when a backend takes such a
///   call and does not answer in time, no other backend is asked, since the first may well have done it.
///
/// The reads a screen repeats (the open orders, the floor, the open check, the menu) say which answer they
/// already have, and a backend with nothing new says so in a few bytes: the call then returns the very same
/// object as last time, so a screen can tell with [identical] that there is nothing to redraw.
///
/// The calls themselves are written in the other files of `lib/api/`, as mixins on this class; none of them
/// reaches the network any other way than through [_client] and the calls here that use it.
abstract class PosTransport {
  /// [clock] is the time the asking of the backends ahead is paced by ([probeEvery]); a test moves it.
  /// [random] spreads the change feed's waits ([LiveFeed]); a test fixes it.
  PosTransport(
    this.settings, {
    http.Client? client,
    this.timeout = const Duration(seconds: 2),
    this.cache,
    DateTime Function()? clock,
    this.random,
    http.Client Function(String ca)? encrypted,
    this.learnAuthority = false,
  }) : _plain = client ?? http.Client(),
       _trusting = encrypted ?? trustingClient,
       _clock = clock ?? DateTime.now;

  /// Makes the client a call over https to the restaurant's own network goes out through: one that trusts the
  /// location's authority and nothing else ([trustingClient]); a test hands its own.
  final http.Client Function(String ca) _trusting;
  http.Client? _trusted;
  String? _trustedCa;

  http.Client _encrypted(HubAuthority authority) {
    if (_trusted == null || _trustedCa != authority.ca) {
      _trusted?.close();
      _trusted = _trusting(authority.ca);
      _trustedCa = authority.ca;
    }
    return _trusted!;
  }

  /// Whether this screen asks its hub for the location's authority by itself, once a call got through and it
  /// holds none (docs/tls.md): the app does, so a screen enrolled before the hub served https takes it with
  /// nothing done at the screen. A test need not.
  final bool learnAuthority;
  DateTime? _askedAuthority;

  /// Asks the hub for the location's authority (`GET /screens/me`, the `tls` in it), at most every ten
  /// minutes while none is held.
  void _learnAuthority() {
    if (!learnAuthority || settings.hubAuthority != null) return;
    final now = _clock();
    final asked = _askedAuthority;
    if (asked != null && now.difference(asked) < const Duration(minutes: 10)) return;
    _askedAuthority = now;
    unawaited(() async {
      try {
        told(await _get('/screens/me').read((json) => json['tls']));
      } catch (_) {
        // an older hub, or none that answers: asked again later
      }
    }());
  }

  /// A hub said the location's authority (`tls` in `GET /screens/me`, `GET /screens/tls` or an enrollment's
  /// answer). Kept where this screen holds none; one it holds already is not replaced by a hub's word in the
  /// clear: Settings forgets it, by hand ([Settings.forgetHubAuthority]).
  void told(Object? tls) {
    final authority = HubAuthority.fromJson(tls);
    if (authority != null && settings.hubAuthority == null) unawaited(settings.saveHubAuthority(authority));
  }

  /// The host whose certificate this screen did not trust at the last call over https to it (not the
  /// location's authority's, or not for that address), or null while the calls go through. Settings says so.
  final ValueNotifier<String?> notTrusted = ValueNotifier(null);

  /// The date and time this device had at the last call over https that was turned away for the
  /// certificate's dates alone ([datedOut]): the hub's certificate is good, and not at that moment. Null
  /// while the calls go through, and when one was turned away for anything else. Settings says so.
  final ValueNotifier<DateTime?> clockDoubted = ValueNotifier(null);

  final DateTime Function() _clock;

  /// What spreads the change feed's waits; the device's own luck when not given.
  final Random? random;

  final Settings settings;
  final http.Client _plain;

  /// Every call goes out through this: the client the app was given, with who is at the screen added.
  late final http.Client _client = _SignedIn(_plain, this);

  /// The token the hub gave when the person at this screen signed in (PIN, tag, face, the time clock), sent
  /// with every call that has no token of its own: the hub takes who is acting from it, not from the id a
  /// call carries. Null while nobody is signed in, and on a hub older than the token. [Session] keeps it.
  String? signedInToken;

  /// The hub turned a call away because the sign-in sent with it holds no more: the token ran out, the hub
  /// restarted with another key, the person was taken off the staff, or the call went out with no token at
  /// all (null: the screen signed in before the hub was updated). Told which token it was, since by then
  /// somebody else may have signed in. [Session] locks the screen on it.
  void Function(String? token)? onSignedOut;

  /// Why the hub last turned a call away for want of this screen's key (docs/screens.md), as the header
  /// `x-pos-enroll` said it: `none` (the screen has no key and the hub takes enrolled screens only),
  /// `unknown` (a key this hub did not sign), `revoked` (a manager took it back) or `expired` (the key ran
  /// out, at a hub that has no list to make it again from). Null while the calls get through. The sign-in
  /// screen says so, and Settings has the button that puts it right.
  final ValueNotifier<String?> enrollment = ValueNotifier(null);

  /// The hub turned a call away for want of a good key ([enrollment]). A key a manager took back is
  /// forgotten on the spot, so the screen says "not enrolled" rather than sending it again and again; one
  /// the hub did not sign, or that ran out where the hub has no list for it, is kept, since the other hub
  /// of the location may still take it (and makes it again), and said. Not for an answer about a key this
  /// screen holds no more.
  void _turnedAway(String why, String? key) {
    if (key != settings.screenKey) return;
    enrollment.value = why;
    if (why == 'revoked' && key != null) unawaited(settings.forgetScreenKey());
  }

  /// The hub made this screen's key again ([renewedHeader]): the same screen, with two more weeks. Kept in
  /// place of the key the call went out with, unless that is no longer the key this screen holds (a manager
  /// enrolled it again while the call was out).
  void _renewed(String sent, String fresh) {
    if (sent != settings.screenKey || fresh == sent) return;
    unawaited(settings.renewScreenKey(fresh));
  }

  final Duration timeout;
  final ReadCache? cache;

  /// What the hub said it does beside what every hub does, kept on the device by a name of its own ([PosApi.checksDo],
  /// [PosApi.recordsCalls]).
  Object? _keptOffer(String what) => cache?.peek('offers')?[what];
  Future<void> _keepOffer(String what, Object does) async =>
      await cache?.put('offers', {...?cache?.peek('offers'), what: does});

  final ValueNotifier<Connection> connection = ValueNotifier(const Connection());

  /// Whether the hub answers. What it says of itself is handed over as it came: whatever that is, it is there.
  Future<Map<String, dynamic>> health() => _get('/health').read((json) => json);

  /// Opens the change feed of the backend at [base] (`GET /live`, server-sent events) and hands back the
  /// answer with its body still arriving; [LiveFeed] reads it. Not a call with failover: the feed follows
  /// the backend the other calls found. Asked for uncompressed, since a compressed stream holds a line back
  /// until the next ones fill its block.
  Future<http.StreamedResponse> openLive(String base) {
    final request = http.Request('GET', Uri.parse('$base/live').replace(queryParameters: {'device': settings.device}))
      ..headers['accept'] = 'text/event-stream'
      ..headers['accept-encoding'] = 'identity'
      ..headers['cache-control'] = 'no-store';
    final sent = _client.send(request);
    return sent.timeout(
      timeout,
      onTimeout: () {
        // Whatever still answers later is closed, not left open with nobody reading it.
        unawaited(
          sent.then((late) => late.stream.listen(null, onError: (Object _) {}).cancel(), onError: (Object _) {}),
        );
        throw TimeoutException('no answer from $base');
      },
    );
  }

  /// The time now, in wall-clock ms, by the hub's clock as near as its answers tell it: what the countdowns
  /// on the floor map are measured with, so two screens whose own clocks disagree draw the same ring. Every
  /// answer says when the backend sent it, to the second; a device within two seconds of that is taken to be
  /// right, and one further off is corrected by the difference.
  int nowMs() => DateTime.now().millisecondsSinceEpoch + _hubAheadMs;
  int _hubAheadMs = 0;

  /// [askedMs]: when the call left, by this device's own clock. The backend stamped its answer at some moment
  /// between then and now, so the answer says how far ahead the hub is only to within the second the header
  /// drops and the time the call took. What is held is kept for as long as an answer could agree with it:
  /// a slow answer, or the second the header rounds to, moves no countdown.
  void _hearClock(String? date, int askedMs) {
    final hub = httpDateMs(date);
    if (hub == null) return;
    final least = hub - DateTime.now().millisecondsSinceEpoch, most = hub + 1000 - askedMs;
    if (_hubAheadMs >= least - 500 && _hubAheadMs <= most + 500) return;
    final ahead = (least + most) ~/ 2;
    _hubAheadMs = ahead.abs() < 2000 ? 0 : ahead;
  }

  /// The last answer of each read a screen repeats: the name the backend gave it (its `ETag`) and what it
  /// was parsed into. The most recently used [_keep] are kept (each open check is two of them).
  final _answers = <String, (String, Object)>{};
  static const _keep = 64;

  /// The answer to the repeated read of [path] as this device last had it, without asking anybody: null
  /// until it was read since the app started, and from a backend that names no answers.
  T? _held<T extends Object>(String path) => switch (_answers[path]) {
    (_, final T value) => value,
    _ => null,
  };

  /// When a backend last gave the answer [_held] hands out for [path], or said it still stands (304): how
  /// old a screen is that shows it while nothing answers. By [_clock], this device's own.
  DateTime? _heldAt(String path) => _answers.containsKey(path) ? _answeredAt[path] : null;
  final _answeredAt = <String, DateTime>{};

  // The `...Held` getters beside the reads (`staffHeld`, `quotesHeld`, `waitlistHeld`, `reservationsHeld`,
  // `onlineStatusHeld`, `shipdayHeld`) hand these out. They are what the home screen starts from when
  // somebody signs in: the answers the last person at this screen had, so that the buttons and marks that
  // follow from them are there from its first frame and do not pop in, moving their neighbours, when the
  // hub answers a moment later (docs/nothing-shifts.md). Each is read again at once as before; none of
  // them is anything only the last person was allowed to see.

  /// A read a screen repeats, parsed by [parse]. The request names the answer this device already has
  /// (`If-None-Match`); a backend with nothing newer answers 304 with no body, and the object parsed last
  /// time comes back as it is: nothing is downloaded, decoded, parsed or saved, and the caller can tell by
  /// [identical] that nothing changed. A backend that names nothing (one older than 2026-11-12) is simply
  /// read in full every time, as before.
  ///
  /// A new answer goes to [fresh] first. With [remember], it is also saved under that name in the
  /// [ReadCache], as the text it came as, and read back from there when no backend answers (a backend that
  /// answers and refuses is not papered over: the saved answer would be wrong). A copy that is to be read
  /// otherwise than an answer, because time has gone on since it was saved, is parsed by [parseSaved].
  ///
  /// In an outage that is already known (the last call found no backend, and the bar says so), a read with
  /// a saved copy is answered from it at once, and the backends are asked behind the answer ([_behind]).
  /// The copy is what the caller would be handed anyway, once every backend had been waited for in turn: on
  /// a tap, that was the whole timeout of each, at every dish, for as long as the outage lasted (audit of
  /// 2026-12-24, part 3). The call behind it is how the outage ends: a backend that answers it is the one
  /// the terminal is on again, the screens that follow the connection read anew, and what it said is kept.
  /// Before any call has said anything of the backends (a device just started), they are asked first.
  ///
  /// [soon] is for a box that a tap opens: where the backend takes longer than a tap waits ([tapPatience]), the
  /// box is drawn with what this device read last, and the next one with what the backend says meanwhile
  /// (docs/taps-do-not-wait.md). Never for a page that keeps what it shows: it would keep what is old.
  Future<T> _repeated<T extends Object>(
    String path,
    T Function(Map<String, dynamic> json) parse, {
    Map<String, String>? query,
    String? remember,
    T Function(Map<String, dynamic> json)? parseSaved,
    Future<void> Function(Map<String, dynamic> json)? fresh,
    bool soon = false,
  }) async {
    if (remember != null && _outage != null) {
      final saved = await _savedAs(remember, parseSaved ?? parse);
      final why = _outage; // (a hub that came back while the copy was read off the disk is there to be asked itself)
      if (saved != null && why != null) {
        _copied[remember] = ApiException(why);
        if (_behind.add(remember)) {
          unawaited(
            _asked(path, parse, query: query, remember: remember, parseSaved: parseSaved, fresh: fresh)
                .then<void>((_) {}, onError: (Object _) {}) // still away, or it refuses: the next read hears it
                .whenComplete(() => _behind.remove(remember)),
          );
        }
        return saved;
      }
    }
    final asked = _asked(path, parse, query: query, remember: remember, parseSaved: parseSaved, fresh: fresh);
    if (!soon) return asked;
    return soonest(asked, () async => _held<T>(_named(path, query)) ?? await _savedAs(remember, parseSaved ?? parse));
  }

  /// Why no backend answers, where that is known already: null while one does, and before any call has told.
  String? get _outage => connection.value.endpoint == null ? connection.value.error : null;

  /// The answer saved under [remember] as [parse] reads it. Null where there is none, and where this app can make
  /// nothing of it: a copy like that is no copy.
  Future<T?> _savedAs<T extends Object>(String? remember, T Function(Map<String, dynamic> json) parse) async {
    final saved = remember == null ? null : await cache?.get(remember);
    if (saved == null) return null;
    try {
      return parse(saved);
    } on Object {
      return null;
    }
  }

  /// How long a tap waits for the hub before it is answered with what this device has ([soonest]): too short to be
  /// seen, and longer than a hub on the restaurant's own network takes.
  static const tapPatience = Duration(milliseconds: 150);

  /// What the hub says ([asked]), or what this device [had] where that takes longer than [tapPatience]. Where it
  /// had nothing, the hub is waited for.
  static Future<T> soonest<T>(Future<T> asked, Future<T?> Function() had) {
    final first = Completer<T>();
    final patience = Timer(tapPatience, () async {
      final value = await had();
      if (value != null && !first.isCompleted) first.complete(value);
    });
    unawaited(
      asked
          .then<void>(
            (value) {
              if (!first.isCompleted) first.complete(value);
            },
            onError: (Object err, StackTrace trace) {
              if (!first.isCompleted) first.completeError(err, trace);
            },
          )
          .whenComplete(patience.cancel),
    );
    return first.future;
  }

  /// What [ask] gives, asked once more where its answer was lost on its way with the hub there. For what a screen reads
  /// only once, as it comes up or after a save, and would do without from then on with nobody missing it, and for what
  /// opens with a tap, which nobody should have to make twice. A page that says itself what could not be read asks
  /// again itself (`AsksAgain`, docs/one-look.md).
  Future<T> orOnceMore<T>(Future<T> Function() ask) async {
    try {
      return await ask();
    } on ApiException catch (err) {
      if (!err.away || !connection.value.isOnline) rethrow;
    }
    return ask();
  }

  /// What the answer to [path], asked with [query], is held under.
  static String _named(String path, Map<String, String>? query) =>
      query == null || query.isEmpty ? path : '$path?${Uri(queryParameters: query).query}';

  /// The saved reads a backend is being asked for behind an answer from the saved copy: one call each at a
  /// time, however often the read is repeated meanwhile.
  final _behind = <String>{};

  /// Why the last answer to the read saved as [name] was this device's copy, as old as the device's last use: no
  /// backend has given it since. Null where a backend did.
  ///
  /// Whoever asks for something only once looks here as it is answered, and asks again once a backend is there; a
  /// page that stands on a copy says that it may be behind (docs/through-an-outage.md, "When the hub is back").
  ApiException? whyCopied(String name) => _copied[name];
  final _copied = <String, ApiException>{};

  /// [_repeated], asking the backends.
  ///
  /// What the device keeps a copy of ([remember]) is asked for once more at once where its answer was lost on its way
  /// with the backend there ([again] is that second time). The copy would pass for what the backend says now, and
  /// nobody would ask before the screen's next turn, half a minute later: a table booked a moment ago stood on no
  /// floor. Lost a second time it is an outage, and the copy is what there is.
  Future<T> _asked<T extends Object>(
    String path,
    T Function(Map<String, dynamic> json) parse, {
    Map<String, String>? query,
    String? remember,
    T Function(Map<String, dynamic> json)? parseSaved,
    Future<void> Function(Map<String, dynamic> json)? fresh,
    bool again = false,
  }) async {
    final key = _named(path, query);
    final had = _answers[key];
    final http.Response response;
    try {
      response = await _send(
        (base) => _client.get(
          Uri.parse('$base$path').replace(queryParameters: query),
          headers: had == null ? null : {'if-none-match': had.$1},
        ),
      );
    } on ApiException catch (err) {
      final saved = await _savedAs(remember, parseSaved ?? parse);
      if (saved == null) rethrow;
      if (again || !err.away || !connection.value.isOnline) {
        _copied[remember!] = err; // (nothing is saved under no name)
        return saved;
      }
      return _asked(path, parse, query: query, remember: remember, parseSaved: parseSaved, fresh: fresh, again: true);
    }
    _copied.remove(remember); // a backend answers, whatever it says
    if (response.statusCode == 304 && had != null && had.$2 is T) {
      _answers
        ..remove(key)
        ..[key] = had; // used last: the last to go
      _answeredAt[key] = _clock();
      if (remember != null) await cache?.touch(remember); // still what a backend says: the saved copy is as new
      return had.$2 as T;
    }
    if (response.statusCode >= 400) throw _refused(response);
    final json = _decoded(response);
    // Read before it is kept: an answer this app cannot make anything of is never saved over the last one
    // it could, which is what the device falls back on when nothing answers.
    final value = _read(json, parse, response.statusCode);
    await fresh?.call(json);
    // Kept without waiting for the disk: the screen that asked has its answer first ([ReadCache.keepText]).
    if (remember != null) cache?.keepText(remember, response.body);
    final etag = response.headers['etag'];
    _answers.remove(key);
    _answeredAt.remove(key);
    if (etag != null) {
      _answers[key] = (etag, value);
      _answeredAt[key] = _clock();
      if (_answers.length > _keep) {
        final oldest = _answers.keys.first;
        _answers.remove(oldest);
        _answeredAt.remove(oldest);
      }
    }
    return value;
  }

  Future<_Answer> _get(String path, {Map<String, String>? query, Map<String, String>? headers, Duration? timeout}) =>
      _withFailover(
        (base) => _client.get(Uri.parse('$base$path').replace(queryParameters: query), headers: headers),
        timeout: timeout,
        reading: true,
      );

  /// A read whose body is handed over as it came, undecoded, for an answer too big to decode on the UI
  /// thread (every dish's choices at once, the guests of a year).
  Future<String> _getText(
    String path, {
    Map<String, String>? query,
    Map<String, String>? headers,
    Duration? timeout,
  }) async {
    final response = await _send(
      (base) => _client.get(Uri.parse('$base$path').replace(queryParameters: query), headers: headers),
      timeout: timeout,
      reading: true,
    );
    if (response.statusCode >= 400) throw _refused(response);
    return response.body;
  }

  /// From this many characters on, an answer is read by a worker ([_readBig]). The guests of a year are a
  /// couple of megabytes: decoded and made into objects on the UI thread, they held the screen still for
  /// a tenth of a second on a Mac and half a second or more on a tablet (audit of 2026-12-24, part 4).
  static const bigAnswer = 200 * 1024;

  /// What runs a function off the UI thread: Flutter's own. A test counts the calls.
  @visibleForTesting
  ComputeImpl offThread = compute;

  /// [body] as [read] reads it, which must be a function that stands by itself (a worker is handed nothing
  /// else): by a worker when the answer is big, at once when it is not (starting a worker costs more than
  /// a small answer does). An answer [read] can make nothing of is a failure of the call like any other
  /// ([hubUnreadable]).
  Future<T> _readBig<T>(String body, T Function(String body) read) async {
    try {
      return body.length < bigAnswer ? read(body) : await offThread(read, body);
    } on Object catch (err) {
      throw ApiException(hubUnreadable, status: 200, cause: err);
    }
  }

  /// [once]: what the call does cannot be taken back or told apart from a second time (a print, a text):
  /// see [_send].
  Future<_Answer> _post(
    String path,
    Object body, {
    Map<String, String>? headers,
    Duration? timeout,
    bool once = false,
    bool follow = false,
  }) => _withFailover(
    (base) => _client.post(
      Uri.parse('$base$path'),
      headers: {'content-type': 'application/json', ...?headers},
      body: jsonEncode(body),
    ),
    timeout: timeout,
    once: once,
    follow: follow,
  );

  /// A request that is a help and no more (the list of addresses while typing): asked of the hub this
  /// terminal talks to, waited for briefly, and never a reason to turn away from a hub or to say that none
  /// answers. The status the hub answered with, and what it said when that was an answer; (null, null)
  /// when nothing came.
  Future<(int?, Map<String, dynamic>?)> _aside(
    String path,
    Object body, {
    Duration timeout = const Duration(seconds: 4),
  }) async {
    final endpoints = settings.endpoints;
    final base = connection.value.endpoint ?? (endpoints.isEmpty ? null : endpoints.first);
    if (base == null) return (null, null);
    try {
      final response = await _client
          .post(Uri.parse('$base$path'), headers: {'content-type': 'application/json'}, body: jsonEncode(body))
          .timeout(timeout);
      if (response.statusCode >= 400 || response.body.isEmpty) return (response.statusCode, null);
      final decoded = jsonDecode(response.body);
      return (response.statusCode, decoded is Map<String, dynamic> ? decoded : null);
    } on Object {
      return (null, null);
    }
  }

  Future<_Answer> _put(String path, Object body) => _withFailover(
    (base) =>
        _client.put(Uri.parse('$base$path'), headers: {'content-type': 'application/json'}, body: jsonEncode(body)),
  );

  Future<_Answer> _delete(String path) => _withFailover((base) => _client.delete(Uri.parse('$base$path')));

  List<String> _candidates() {
    final configured = settings.endpoints;
    final current = connection.value.endpoint;
    if (current == null || !configured.contains(current)) return configured;
    return [current, ...configured.where((e) => e != current)];
  }

  Future<_Answer> _withFailover(
    Future<http.Response> Function(String base) send, {
    Duration? timeout,
    bool once = false,
    bool follow = false,
    bool reading = false,
  }) async {
    final response = await _send(
      send,
      timeout: timeout,
      once: once,
      follow: follow,
      reading: reading,
      changes: !reading,
    );
    if (response.statusCode >= 400) throw _refused(response);
    final did = !reading, again = did && !once;
    final json = response.body.isEmpty ? <String, dynamic>{} : _decoded(response, did: did, again: again);
    return _Answer(json, response.statusCode, did: did, again: again);
  }

  /// The object a backend answered with. An answer that is not JSON, or is JSON and no object (a list, a
  /// word), is a failure of the call like any other ([hubUnreadable]): never an error of the program's own,
  /// which no screen is written for.
  static Map<String, dynamic> _decoded(http.Response response, {bool did = false, bool again = false}) {
    Object? cause;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) return decoded;
      cause = 'the answer is ${decoded.runtimeType}, not an object';
    } on FormatException catch (err) {
      cause = err;
    }
    throw ApiException(hubUnreadable, status: response.statusCode, unsure: did, again: again, cause: cause);
  }

  /// What [parse] makes of an answer that came with [status]. An answer it can make nothing of (a field
  /// that is not there, or holds something else than this app knows: the hub and this screen are of
  /// different versions) is a failure of the call too ([hubUnreadable]), with what it tripped over as the
  /// [ApiException.cause]. It was an error no screen expects: a kitchen screen went stale without a word,
  /// the outbox stopped sending, a pad stayed busy.
  static T _read<T>(
    Map<String, dynamic> json,
    T Function(Map<String, dynamic> json) parse,
    int status, {
    bool did = false,
    bool again = false,
  }) {
    try {
      return parse(json);
    } on Object catch (err) {
      throw ApiException(hubUnreadable, status: status, unsure: did, again: again, cause: err);
    }
  }

  /// How often the connections to the hub are kept warm ([keepWarm]): sooner than this screen lets go of an
  /// idle one (a minute, at a hub that keeps its own for 75 seconds: `keptFor` in hub_tls.dart).
  static const _warmEvery = Duration(seconds: 45);

  /// How many connections are kept warm: as many calls as opening a table sends at once.
  static const _warmed = 4;
  Timer? _warming;

  /// Keeps a few connections to the hub open for as long as the app runs, so that a tap after any pause,
  /// however long, goes out on a connection that is there already and waits for none to be made (over
  /// https, a new one is several trips to the hub and back before the call itself leaves). Every
  /// [_warmEvery], [_warmed] small calls (`GET /health`) leave at once: each takes a connection of its own,
  /// the idle ones first, and so each is kept from running out. A help and no more, as [_aside] is: a hub
  /// that does not answer one is never said to be away for it, and no terminal moves by it.
  ///
  /// Nothing until it is called: the app does, a test need not.
  void keepWarm() {
    if (_warming != null || _disposed) return;
    _warming = Timer.periodic(_warmEvery, (_) => _warm());
    _warm();
  }

  void _warm() {
    final endpoints = settings.endpoints;
    final base = _on ?? (endpoints.isEmpty ? null : endpoints.first);
    if (base == null || _disposed) return;
    // (the app starts this before its first frame: whatever was kept as an address, nothing here may throw)
    final health = Uri.tryParse('$base/health');
    if (health == null) return;
    for (var i = 0; i < _warmed; i++) {
      unawaited(_client.get(health).timeout(timeout).then((_) {}, onError: (Object _) {}));
    }
  }

  /// How often, on a backup, the backends ahead of it in the list are asked whether they are back.
  static const probeEvery = Duration(seconds: 10);

  /// How many times in a row a backend ahead must answer before the terminal goes back to it: a hub that
  /// is starting, or comes and goes, does not pull every screen over and drop it again.
  static const failbackAfter = 2;

  /// How many calls in a row no backend answered before the terminal says that none answers
  /// ([Connection.error]). Each counts only when it was sent after the one before it was lost: calls that
  /// were out together and lost together (one moment without Wi-Fi) are one. An answer in time starts the
  /// count over. A backend in use that says it is not there (a refused connection, a page, a door's 502)
  /// needs no second call, and a terminal that is on no backend says so at every call that fails.
  static const awayAfter = 2;

  /// How long the steps of a check are waited for (`POST /orders/{id}/ops`), where every other call has
  /// [timeout]. Nobody at the screen waits on that call, and a hub that takes it after the screen stopped
  /// listening is sent the same steps again, for as long as its answers take longer than the wait: on a
  /// road slower than 2 seconds one dish of ten reached the kitchen, and a check of a few hundred steps
  /// was sent for ever (shift test of 2026-12-25, findings 2 and 6).
  static const stepsTimeout = Duration(seconds: 15);

  final Map<String, int> _answered = {}; // address -> how many calls it has answered
  int _lost = 0; // calls in a row that no backend answered, each sent after the one before it was lost
  final Map<String, int> _back = {}; // address ahead of the one in use -> answers in a row to being asked
  DateTime? _askedAhead; // when the backends ahead were last asked, or the terminal last moved
  bool _askingAhead = false;
  bool _disposed = false;

  /// The answer of the first backend that answers at all (a refusal is an answer): the one the terminal is
  /// on first, then the others in the configured order.
  ///
  /// [once]: the call must not be done twice. A backend that took it and did not answer (in time, or because
  /// the connection was cut, or by the word of the door in front of it: 502, 504) may have done it, so no
  /// other is asked and the caller is told so ([ApiException.unsure]). A backend that could not be reached
  /// at all, or that answered with a failure of its own (500, 503), did not: the next is asked. Nor did one
  /// at whose address something sent the call on elsewhere (a redirect, which is never followed).
  ///
  /// [follow]: the call goes where the terminal goes. It is given longer than the usual wait ([timeout]),
  /// so a backend that says nothing would hold it for all of that: when the terminal moves to another
  /// backend meanwhile (a read found this one silent and that one answering), this one is waited for no
  /// longer and the next is asked. A step is known by its id, so one that both took is taken once.
  ///
  /// [asking]: whether a backend that failed the call by a fault of its own (500) is asked for its health
  /// before the call is counted as one nothing answered. Not for that asking itself.
  ///
  /// What is given longer than the usual wait (a report, which a hub adds up for some seconds; a PIN; a save of the
  /// menu) goes only where a hub is: a machine that is switched off says nothing at all, and a page would show its
  /// reading mark, or a button turn, for all of that time while the bar says that no hub answers. So in an outage
  /// that is known the backends are asked for their health first, and with none there the call is never sent:
  /// whoever pressed hears it after the usual wait, and hears for certain that nothing was done. Not so the steps of
  /// a check ([follow]), which nobody waits for.
  ///
  /// [reading]: nothing is changed by the call, and a screen waits for what it says. One that is given longer than
  /// the usual wait and is out when an outage begins is given up on [givenUpAfter] into it.
  ///
  /// [changes]: something is changed by the call, however often it is sent. Lost on its way to a backend while
  /// the terminal was on one, it may have been done, and the caller is told so ([ApiException.unsure], with
  /// [ApiException.again]). Not so in an outage that is known: there is no backend that could have it.
  Future<http.Response> _send(
    Future<http.Response> Function(String base) send, {
    Duration? timeout,
    bool once = false,
    bool follow = false,
    bool asking = true,
    bool reading = false,
    bool changes = false,
  }) async {
    final wait = timeout ?? this.timeout;
    final long = wait > this.timeout;
    final patient = reading && long;
    if (long && !follow && _on == null && connection.value.error != null && !await _there()) {
      throw ApiException(connection.value.error ?? hubAway, cause: connection.value.cause);
    }
    Object? lastError;
    var dated = false; // a backend's certificate was turned away for its dates: this device's clock, most likely
    var faulty = false; // a backend read the call and failed on it (500)
    final counts = changes && _on != null; // what it changes may be changed though nothing is answered
    var maybe = false; // a backend may have done it, and nobody here can tell
    http.Response? stuck; // what a backend said that takes nothing down just now, and answers what is read
    // Each backend that said in so many words that no hub serves at its address now: it turned the call
    // away outright, something else answered there, or its door answered for it (502, 503, 504).
    final gone = <String>{};
    final lostBefore = _lost;
    final failed = <String, int>{}; // each backend that failed this call -> what it had answered when asked
    final standby = <String>{}; // each backend that said it only reads now
    final bases = _candidates();
    // (with one address there is nowhere to go: the call is waited for like any other)
    final following = follow && bases.length > 1;
    for (final base in bases) {
      final had = _answered[base] ?? 0;
      final asked = DateTime.now().millisecondsSinceEpoch;
      final began = _clock();
      final http.Response response;
      try {
        response = await (following
            ? _whileOn(base, send(base), wait)
            : patient
            ? _whileThere(base, send(base), wait)
            : send(base).timeout(wait));
      } catch (err) {
        if (!neverReached(err)) {
          // It has the call (it ran out of time, or the connection was cut after it left): done or not,
          // nobody here can tell, and another backend would do it a second time.
          if (once) throw ApiException(hubTookTooLong, unsure: true, cause: 'no answer from $base: $err');
          maybe = counts;
        }
        lastError = err;
        if (err is NotTrustedException ? err.byDate : err is HandshakeException && datedOut(err)) dated = true;
        if (_refusedOutright(err)) gone.add(base);
        failed[base] = had;
        _back.remove(base);
        continue;
      }
      final status = response.statusCode;
      if (_sentElsewhere.contains(status)) {
        // Not the hub's word: it sends no call elsewhere, and none is followed ([_SignedIn]). Whatever
        // stands at the address did not pass the call on either, so the hub never had it and the next is
        // asked, even with a call that is sent once.
        final there = response.headers['location'] ?? 'another address';
        lastError = ApiException('$base is not the hub: it sent the call on to $there', status: status);
        gone.add(base);
        failed[base] = had;
        _back.remove(base);
        continue;
      }
      if (_aPage(response)) {
        // Not the hub's either: it never answers with a page. A guest network's sign-in page or a proxy
        // stands at the address and answered 200 itself, so the hub never had the call: the next is asked,
        // even with a call that is sent once, and with none left this is an outage like any other.
        lastError = ApiException('$base is not the hub: a page answers there', status: status);
        gone.add(base);
        failed[base] = had;
        _back.remove(base);
        continue;
      }
      if (status >= 500) {
        if (status == 502 || status == 504) {
          // Not the hub's word but its door's: the door passed the call on and the hub behind it said
          // nothing back, in time or at all. The hub may be doing it all the same.
          if (once) throw ApiException(hubTookTooLong, unsure: true, cause: 'no answer from $base ($status)');
          maybe = counts;
        }
        final word = status == 503 ? _wordOf(response) : null;
        if (word == Refusal.readOnly) standby.add(base);
        // 500 is a hub's own word that it failed on this call; its door says 502, 503 or 504 for a hub
        // that is not there, and the hub itself 503 for a database that is not. One that only takes nothing
        // down just now says so in a word of its own: it is there, and its answer is no lost call.
        if (status == 500) {
          faulty = true;
        } else if (word == Refusal.notWritten) {
          stuck = response;
          _lost = 0;
        } else {
          gone.add(base);
        }
        lastError = ApiException('server error at $base', status: status);
        failed[base] = had;
        _back.remove(base);
        continue;
      }
      _answered[base] = (_answered[base] ?? 0) + 1;
      // An answer that took longer than the usual wait says the hub is there and no more: the screens'
      // reads would all have run out on it. It ends no outage and starts no count over, or a road that
      // slow would turn the bar at every step it carries.
      final late = _clock().difference(began) > this.timeout;
      if (!late) _lost = 0;
      if (!late || connection.value.isOnline || connection.value.error == null) _answeredBy(base, failed, standby);
      _hearClock(response.headers['date'], asked);
      _askAhead();
      return response;
    }
    // In words for the staff. What the system said of the last address asked goes along as the cause, and
    // is never the message: "SocketException: Connection refused (OS Error…)" on the PIN pad helps nobody.
    // A backend that is there and whose certificate this device's clock turned away is said as the clock:
    // that is what somebody at the device can cure, whatever else did not answer.
    final message = settings.endpoints.isEmpty
        ? noHubAddress
        : dated
        ? clockLooksWrong
        : hubAway;
    // A hub that takes nothing down just now answered, and no other took the call: it is refused, with the
    // hub's word for it, and the terminal is cut off from nothing. Whoever sent it sends it again.
    if (stuck != null) throw _refused(stuck);
    // A backend that failed the call by a fault of its own is there, if it answered another call meanwhile
    // or answers its health now: the call failed, and the terminal is cut off from nothing.
    if (faulty && asking) {
      final current = _on;
      if ((current != null && _aliveSince(current, failed)) || await _there()) {
        throw ApiException(hubFailed, faulted: true, unsure: maybe, again: maybe, cause: lastError);
      }
    }
    // A call nothing answered is no outage while the backend in use answered another call meanwhile. Nor
    // is one that was lost on the way (it ran out of time, the connection was cut) an outage by itself: the
    // next call says whether the hub is gone. A backend in use that said it is not there is believed at once.
    final current = _on;
    if (current == null) {
      if (_lost == lostBefore) _lost += 1;
      _become(Connection(error: message, cause: lastError, capturing: cache?.hasMenu ?? false));
    } else if (!_aliveSince(current, failed)) {
      if (_lost == lostBefore) _lost += 1;
      if (_lost >= awayAfter || gone.contains(current)) {
        _become(Connection(error: message, cause: lastError, capturing: cache?.hasMenu ?? false));
      }
    }
    throw ApiException(maybe ? hubTookTooLong : message, unsure: maybe, again: maybe, cause: lastError);
  }

  /// Whether a backend answers just now: they are asked for their health, in turn, like any call.
  Future<bool> _there() async {
    try {
      await _send((base) => _client.get(Uri.parse('$base/health')), asking: false);
      return true;
    } on ApiException {
      return false;
    }
  }

  /// The answer of [base] to a call that goes where the terminal goes ([_send], `follow`), within [wait]:
  /// or no answer, as soon as the terminal has moved to another backend. Whatever [base] still answers
  /// after that is heard by nobody.
  Future<http.Response> _whileOn(String base, Future<http.Response> sent, Duration wait) {
    final done = Completer<http.Response>();
    void moved() {
      final on = _on;
      if (on == null || on == base || done.isCompleted) return;
      done.completeError(TimeoutException('no answer from $base, and $on answers'));
    }

    connection.addListener(moved);
    sent
        .timeout(wait)
        .then(
          (response) {
            if (!done.isCompleted) done.complete(response);
          },
          onError: (Object err, StackTrace trace) {
            if (!done.isCompleted) done.completeError(err, trace);
          },
        );
    return done.future.whenComplete(() => connection.removeListener(moved));
  }

  /// How long into an outage a read that is out is still waited for ([_whileThere]). Not from its first moment:
  /// a hub that is busy with that very read may miss a call or two, and is there again before this is over.
  static const givenUpAfter = Duration(seconds: 10);

  /// The answer of [base] to a read that is given more than the usual wait ([_send], `reading`), within [wait]:
  /// or no answer, once the terminal has had no hub for [givenUpAfter]. A hub that stopped cuts what is out; a
  /// machine that lost its power does not, and nobody would hear of it before the wait is over.
  Future<http.Response> _whileThere(String base, Future<http.Response> sent, Duration wait) {
    final done = Completer<http.Response>();
    Timer? without;
    void changed() {
      without?.cancel();
      without = connection.value.isOnline
          ? null
          : Timer(givenUpAfter, () {
              if (!done.isCompleted) done.completeError(TimeoutException('no answer from $base, and no hub answers'));
            });
    }

    connection.addListener(changed);
    sent
        .timeout(wait)
        .then(
          (response) {
            if (!done.isCompleted) done.complete(response);
          },
          onError: (Object err, StackTrace trace) {
            if (!done.isCompleted) done.completeError(err, trace);
          },
        );
    return done.future.whenComplete(() {
      without?.cancel();
      connection.removeListener(changed);
    });
  }

  /// Whether a call was turned away outright: the machine at the address is there and nothing listens on
  /// the hub's port (the hub is stopped, or starting). That is a hub that is gone, where a call that ran
  /// out of time or was cut may only have been lost on the way. By the error's words, and by the system's
  /// number for it where the error carries one.
  static bool _refusedOutright(Object err) {
    if (err.toString().toLowerCase().contains('refused')) return true;
    final number = err is SocketException ? err.osError?.errorCode : null;
    return number == 61 || number == 111;
  }

  /// Whether an answer that looks like success is a page (`text/html`): the hub answers the app with JSON,
  /// files and pictures, and never with a page, so whatever sent this is not the hub.
  static bool _aPage(http.Response response) {
    if (response.statusCode < 200 || response.statusCode >= 300) return false;
    return (response.headers['content-type'] ?? '').trimLeft().toLowerCase().startsWith('text/html');
  }

  /// The answers that send a call to another address. (304 is not one: it is the hub's "nothing new".)
  static const _sentElsewhere = {301, 302, 303, 307, 308};

  /// The word a backend's own answer refused with (`detail.error`), or null where it says none: `read_only`
  /// of a hub that is the standby, `not_written` of one whose order log takes no write just now. A door
  /// that answers 503 for a hub that is not there says a page, and no word.
  static String? _wordOf(http.Response response) {
    try {
      final said = jsonDecode(response.body);
      final detail = said is Map ? said['detail'] : null;
      final word = detail is Map ? detail['error'] : null;
      return word is String ? word : null;
    } on FormatException {
      return null; // a page that is not the hub's
    }
  }

  /// The backend the terminal is on, as far as the calls go: none once its address is off the list in
  /// Settings, since no call is sent there any more and nothing it once answered counts.
  String? get _on {
    final current = connection.value.endpoint;
    return current != null && settings.endpoints.contains(current) ? current : null;
  }

  /// The system's numbers for "nothing was reached": the network is down, the network or the host cannot be
  /// reached, the host is down (switched off: what a Mac or an iPad says of a hub on its own network that
  /// does not answer), the connection was refused. Apple's systems and Linux (Android) number them apart.
  static const _unreachedApple = {50, 51, 61, 64, 65};
  static const _unreachedLinux = {100, 101, 111, 112, 113};

  /// Whether a call failed before it could reach the backend at all: nothing listens at the address, or
  /// there is no way to it. Anything else (no answer in time, a connection cut) may have come after the
  /// backend read the call. Told by the error's words, and by the system's number for it where the error
  /// carries one ([apple]: whose numbers, this device's when not said).
  @visibleForTesting
  static bool neverReached(Object err, {bool? apple}) {
    final text = err.toString().toLowerCase();
    const words = [
      'refused',
      'unreachable',
      'no route to host',
      'host is down',
      'failed host lookup',
      'network is down',
    ];
    if (words.any(text.contains)) return true;
    final number = err is SocketException ? err.osError?.errorCode : null;
    if (number == null) return false;
    return (apple ?? (Platform.isMacOS || Platform.isIOS) ? _unreachedApple : _unreachedLinux).contains(number);
  }

  /// Whether [base], which failed a call, has answered another one since that call was sent to it (or was
  /// not asked by it at all): it is there, and slow with that one.
  bool _aliveSince(String base, Map<String, int> failed) {
    final had = failed[base];
    return had == null || (_answered[base] ?? 0) != had;
  }

  /// [base] answered a call that the backends in [failed] did not. The terminal moves to it when it is on
  /// none, or when the one it is on failed this call and has answered nothing since, or said of this call
  /// that it only reads now ([standby]): a hub made the standby goes on answering what the screens read,
  /// and would be stayed on, with every step sent to it first and refused.
  void _answeredBy(String base, Map<String, int> failed, Set<String> standby) {
    final current = _on;
    if (current == base) return;
    if (current != null && !standby.contains(current)) {
      if (!failed.containsKey(current) || _aliveSince(current, failed)) return;
    }
    _become(Connection(endpoint: base));
  }

  /// On a backup: asks the backends ahead of it for their health, aside from the call that just came back
  /// (which waits for none of it), once in [probeEvery] at most and not before the terminal has been where
  /// it is for that long.
  void _askAhead() {
    final endpoints = settings.endpoints;
    final at = endpoints.indexOf(connection.value.endpoint ?? '');
    if (at <= 0) {
      _back.clear();
      _askedAhead = null;
      return;
    }
    final now = _clock();
    final last = _askedAhead ??= now;
    if (_askingAhead || now.difference(last).abs() < probeEvery) return;
    _askedAhead = now;
    _askingAhead = true;
    unawaited(_goBack(endpoints.sublist(0, at)).whenComplete(() => _askingAhead = false));
  }

  Future<void> _goBack(List<String> ahead) async {
    for (final base in ahead) {
      var takesOrders = false;
      try {
        final response = await _client.get(Uri.parse('$base/health')).timeout(timeout);
        // A hub that came back as the standby answers too, and refuses every step: not one to go back to.
        // Nor is whatever stands at the address and sends the call on ([_sentElsewhere]): that is no hub.
        if (response.statusCode < 400 && !_sentElsewhere.contains(response.statusCode)) {
          final said = jsonDecode(response.body);
          takesOrders = said is! Map || said['role'] != 'replica';
        }
      } on Object {
        takesOrders = false;
      }
      if (_disposed) return;
      if (!takesOrders) {
        _back.remove(base);
        continue;
      }
      final times = (_back[base] ?? 0) + 1;
      _back[base] = times;
      if (times < failbackAfter) continue;
      final endpoints = settings.endpoints;
      final now = endpoints.indexOf(connection.value.endpoint ?? '');
      final then = endpoints.indexOf(base);
      if (then < 0 || (now >= 0 && now <= then)) return; // the list changed, or the terminal is ahead already
      _back.clear();
      _askedAhead = null;
      _become(Connection(endpoint: base));
      return;
    }
  }

  /// Moves to `next`, keeping `since` while the state is the same one (another failed poll, say).
  void _become(Connection next) {
    final was = connection.value;
    final endpoints = settings.endpoints;
    final same = was.endpoint == next.endpoint && was.levelWith(endpoints) == next.levelWith(endpoints);
    connection.value = next._since(same ? was.since : DateTime.now());
  }
}

/// What a call with a token of its own carries (the back office's session): [_SignedIn] then leaves who is
/// at the screen out of it.
Map<String, String> _bearer(String token) => {'authorization': 'Bearer $token'};

/// The header this screen's own key goes out in (docs/screens.md).
const screenHeader = 'x-pos-screen';

/// The header on a hub's answer that turns a screen away for want of a key: `none`, `unknown`, `revoked` or
/// `expired`.
const enrollHeader = 'x-pos-enroll';

/// The header on a hub's answer that carries this screen's key made again (docs/screens.md): the key was in
/// its last week, or had run out, and the hub has the screen on its list. Kept, and sent from the next call on.
const renewedHeader = 'x-pos-screen-renewed';

/// What a backend that read a request and refused it (4xx) said.
ApiException _refused(http.Response response) {
  Object? decoded;
  try {
    decoded = response.body.isEmpty ? null : jsonDecode(response.body);
  } on FormatException {
    decoded = null;
  }
  final detail = decoded is Map ? decoded['detail'] : null;
  return ApiException(
    _detail(decoded),
    status: response.statusCode,
    detail: detail is Map ? detail.cast<String, dynamic>() : null,
    said: detail,
  );
}

/// The words of a refusal: the hub's `error` where it names one, else all it said.
String _detail(Object? decoded) {
  if (decoded is Map && decoded['detail'] != null) {
    final detail = decoded['detail'];
    if (detail is Map && detail['error'] != null) return detail['error'].toString();
    return detail.toString();
  }
  return 'refused';
}

/// A day as the hub takes one: `2026-11-14`.
String isoDay(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
final _httpDate = RegExp(r'^\w{3}, (\d{2}) (\w{3}) (\d{4}) (\d{2}):(\d{2}):(\d{2}) GMT$');

/// An HTTP `Date` header ("Fri, 13 Nov 2026 11:32:36 GMT") as wall-clock ms, or null when it is not one.
int? httpDateMs(String? header) {
  final found = header == null ? null : _httpDate.firstMatch(header.trim());
  if (found == null) return null;
  final month = _months.indexOf(found[2]!) + 1;
  if (month == 0) return null;
  int part(int i) => int.parse(found[i]!);
  return DateTime.utc(part(3), month, part(1), part(4), part(5), part(6)).millisecondsSinceEpoch;
}
