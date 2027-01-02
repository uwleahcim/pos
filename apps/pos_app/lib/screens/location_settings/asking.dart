part of '../location_settings_screen.dart';

/// What the Location screen asks of the hub besides the courses, the quote times and the desk phones, each by
/// itself: one that is lost on its way, or that the hub fails on, is said in the row it is for and nowhere else.
/// How each is read, and what its answer is kept as, is in `loading.dart`.
enum _Ask {
  board('What is sold out', than: 'the list of what is sold out'),
  online('The online orders'),
  contests('The contests'),
  staff('The staff', than: 'the staff kept in the app'),
  pinAuto('Auto-confirm'),
  screens('The screens', than: 'screen keys'),
  powers('The table of who may do what'),
  seats('The switch for guests and seats'),
  timers('The table timers'),
  bag('The to-go question'),
  fees('The delivery fee'),
  live('Live traffic'),
  lookups('The order of the map services'),
  addresses('The address list'),
  shipday("Shipday's settings"),
  kitchen('The kitchen screens'),
  kitchenNotes('The kitchen notes'),
  voids('The void rules'),
  rounding('The rounding'),
  waste('The waste reasons'),
  aim('The food cost to aim for'),
  printers('The printers'),
  restaurant("The restaurant's details"),
  layouts('The layouts'),
  bill('The bill'),
  skips('The list of what each screen skips'),
  tickets('What the tickets say'),
  points('The points'),
  guestDisplay('The guest displays'),
  clock('The time clock'),
  pbx("The hub's link to the PBX"),
  extensions("The PBX's extensions"),
  devices('The names of the screens'),
  faces('Face sign-in'),
  handsFree('Hands-free switching'),
  keys('The keys', than: 'keys typed in the app'),
  texts('Links and maps in texts');

  const _Ask(this.words, {this._than});

  /// How a sentence about it begins: "The delivery fee could not be read."
  final String words;

  /// What a hub without it is older than, where [words] do not say it.
  final String? _than;

  /// What is said of a hub from before it.
  String get older => _olderThan(_than ?? '${words[0].toLowerCase()}${words.substring(1)}');
}

String _olderThan(String what) => 'This hub is older than $what: update it (sudo hubctl update)';

/// The asking, and what a row says while its setting is not there: why, and never that the hub is older than it
/// where the hub did not say so (docs/location-settings.md, "How the page opens").
mixin _LocationAsking on _LocationSettingsCore {
  /// What the hub did not give when it was asked last, and why: null where the hub is from before it.
  final _missing = <_Ask, ApiException?>{};

  /// What somebody asked for once more by hand, and has not come yet.
  final _pressed = <_Ask>{};

  /// How many calls are on their way at once. Each call beyond the connections that are open already makes one
  /// more, with its own handshake; and the hub does one thing at a time.
  static const _ways = 6;

  /// Asks the hub for one of them, and keeps what it says (`loading.dart`).
  Future<void> _ask(_Ask what);

  /// Asks for [all] of them, a few at a time.
  Future<void> _askAll(Iterable<_Ask> all) async {
    final next = [...all].iterator;
    Future<void> way() async {
      while (mounted && next.moveNext()) {
        await _ask(next.current);
      }
    }

    await Future.wait([for (var i = 0; i < _ways; i++) way()]);
  }

  /// [page], which asks by itself for what was not given and for nothing else: two seconds after an answer was lost,
  /// and when a hub answers again. What the hub refused or failed on is asked for by hand ([_without]).
  Widget _askingAgain({required Widget page}) => AsksAgain(
    onAgain: _missing.isEmpty ? null : () => unawaited(_askAll(_missing.keys)),
    lost: _missing.values.any((err) => err?.away ?? false),
    child: page,
  );

  Future<void> _askByHand(_Ask what) async {
    setState(() => _pressed.add(what));
    await _ask(what);
    if (mounted) setState(() => _pressed.remove(what));
  }

  /// Whether the hub said that it is from before [what].
  bool _lacks(_Ask what) => _missing.containsKey(what) && _missing[what] == null;

  /// What is said of a thing that is not there: that it is being asked for, or why the hub did not give it.
  String _notHere(_Ask what) => switch (_missing[what]) {
    final err? => unread(err, what.words, hour: 'Location').words,
    null => _missing.containsKey(what) ? what.older : 'Asking the hub…',
  };

  /// What a box says in the place of [what], a part of it that this page read and was not given; null where there is
  /// nothing to say: it was given, or the hub is from before it. It is asked for again as the box is left.
  String? _notInBox(_Ask what) => _missing[what] == null ? null : '${_notHere(what)} Open this box again to see it.';

  /// A row whose setting the hub has given: what it [says] of it, and the way to what sets it ([open]). Until the
  /// hub has, and where it did not, [_without].
  ///
  /// [always]: what it opens reads for itself, so the way there is open whatever became of this row's line.
  Widget _row<T extends Object>(
    _Ask what,
    T? value, {
    required String key,
    required IconData icon,
    required String title,
    required String Function(T value) says,
    required VoidCallback open,
    bool always = false,
  }) => value == null && !always
      ? _without(what, key: key, icon: icon, title: title)
      : ListTile(
          key: ValueKey(key),
          leading: Icon(icon),
          title: Text(title),
          subtitle: UnbrokenText(value == null ? _notHere(what) : says(value)),
          trailing: const Icon(Icons.chevron_right),
          onTap: open,
        );

  /// The row of a setting that is not there: why, and a button that asks once more where that can help. It opens
  /// nothing, and shows no switch: nobody knows how it stands.
  Widget _without(_Ask what, {required String key, IconData? icon, required String title}) {
    final pressed = _pressed.contains(what);
    final helps = _missing[what] != null;
    return ListTile(
      key: ValueKey(key),
      leading: icon == null ? null : Icon(icon),
      title: Text(title),
      subtitle: Text(_notHere(what)),
      trailing: helps
          ? IconButton(
              key: ValueKey('again:$key'),
              tooltip: 'Try again',
              icon: pressed
                  ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.refresh),
              onPressed: pressed ? null : () => unawaited(_askByHand(what)),
            )
          : null,
    );
  }
}
