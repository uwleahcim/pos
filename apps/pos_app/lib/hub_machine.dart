import 'shift_notes.dart' show whenWords;

/// How the machine under the hub is, as the hub tells a manager (`GET /hub/machine`, docs/hub-operations.md,
/// "What a manager sees of it in the app"): the last backup, the last copy on another computer, the disk, when
/// the hub was started again. The hub judges what is old and what is full; this is its answer read into names,
/// and the words the status card says of it ([machineRows]).

int? _i(Object? value) => value is num && value.isFinite ? value.toInt() : null;

/// A time the hub was away and came back by itself.
class HubStart {
  const HubStart({required this.atMs, required this.awayMin, required this.why});

  factory HubStart.fromJson(Map<String, dynamic> json) => HubStart(
    atMs: _i(json['at_ms']) ?? 0,
    awayMin: _i(json['away_min']) ?? 0,
    why: json['why'] is String ? json['why'] as String : '',
  );

  /// When it answered again.
  final int atMs;
  final int awayMin;

  /// `stopped`, `mute` (it ran and said nothing), `trouble` (it said it could not work), `machine` (all of
  /// the machine was started again, after a power cut say) or `asleep` (the hub is a virtual machine, and the
  /// computer it runs on slept).
  final String why;
}

class HubMachine {
  const HubMachine({
    this.known = false,
    this.watched = false,
    this.diskUsed,
    this.nightly = false,
    this.backupMs,
    this.copies,
    this.copyMs,
    this.again = const [],
    this.trouble = const [],
  });

  factory HubMachine.fromJson(Map<String, dynamic> json) => HubMachine(
    known: json['known'] == true,
    watched: json['watched'] == true,
    diskUsed: _i(json['disk_used']),
    nightly: json['nightly'] == true,
    backupMs: _i(json['backup_ms']),
    copies: _i(json['copies']),
    copyMs: _i(json['copy_ms']),
    again: [
      if (json['again'] is List)
        for (final row in json['again'] as List)
          if (row is Map) HubStart.fromJson(row.cast<String, dynamic>()),
    ],
    trouble: [
      if (json['trouble'] is List)
        for (final kind in json['trouble'] as List)
          if (kind is String) kind,
    ],
  );

  /// False for a backend no machine is watched under (the cloud): there is nothing to say of it.
  final bool known;

  /// False when nothing looks after the hub just now, and nothing else here is known.
  final bool watched;

  /// Percent.
  final int? diskUsed;

  /// The hub makes a backup every night by itself.
  final bool nightly;

  /// When the newest backup was made; null when there is none.
  final int? backupMs;

  /// How many other computers take a copy of the whole hub (docs/hub-copies.md); null from a hub that cannot say.
  final int? copies;

  /// When one of them last got it; null when none did yet.
  final int? copyMs;

  /// The last seven days, the newest first.
  final List<HubStart> again;

  /// What somebody should do something about, by the hub's names for it.
  final List<String> trouble;

  /// Of [again], the times the hub was away because the computer it runs on slept.
  List<HubStart> get sleeps => [
    for (final start in again)
      if (start.why == 'asleep') start,
  ];

  /// Whether the cloud is marked for it: something is wrong that this app has words for. What a newer hub
  /// calls by a name of its own is not marked, since the card behind the mark could not say what it is.
  bool get wantsALook => known && watched && trouble.any(_troubles.containsKey);
}

/// A row of the status card about the hub's machine: what it is, and what to do. [wrong] for one that wants
/// something done.
class MachineRow {
  const MachineRow(this.of, this.title, this.words, {this.wrong = false});

  /// Which row it is, for its key: the hub's name for a trouble, `unwatched`, or `machine`.
  final String of;
  final String title;
  final String words;
  final bool wrong;
}

typedef _Say = (String, String) Function(HubMachine machine, DateTime now);

/// What is said of each trouble: a title, and what to do about it on the hub.
final Map<String, _Say> _troubles = {
  'no_backup': (machine, now) => (
    'The hub has no backup',
    'One is to be made every night by itself, and none was. On the hub, sudo hubctl backup makes one now.',
  ),
  'backup_old': (machine, now) => (
    machine.backupMs == null ? 'The last backup is old' : 'No backup since ${whenWords(machine.backupMs!, now)}',
    'One is to be made every night by itself. On the hub, sudo hubctl backup makes one now, and sudo hubctl '
        'backup nightly status says why none was made.',
  ),
  'backup_unreadable': (machine, now) => (
    'The last backup tried could not be read back',
    'It would not bring the hub back. On the hub, sudo hubctl backup makes a new one, and sudo hubctl backup '
        'try tries it.',
  ),
  'copy_old': (machine, now) => (
    machine.copyMs == null
        ? 'No copy of the hub has got to another computer'
        : 'No copy of the hub since ${whenWords(machine.copyMs!, now)}',
    'One is to go to another computer every hour. Is that computer on and awake? On the hub, sudo hubctl copies '
        'says what is wrong.',
  ),
  'disk_full': (machine, now) => (
    machine.diskUsed == null ? 'The hub\'s disk is nearly full' : 'The hub\'s disk is ${machine.diskUsed}% full',
    'A full disk stops the hub. On the hub, sudo hubctl watch says what to look at.',
  ),
  'often': (machine, now) => (
    'The hub was started again ${machine.again.length - machine.sleeps.length} times in a week',
    'It came back by itself each time. On the hub, sudo hubctl watch says when and why.',
  ),
  'asleep': (machine, now) => (
    'The computer the hub runs on was asleep',
    '${_slept(machine.sleeps, now)}That computer must never sleep. On a Mac, turn this on in System Settings, '
        'Energy: "Prevent automatic sleeping when the display is off". The mark goes after two days awake.',
  ),
};

/// How often the hub was away because its computer slept, and the last time: a sentence and its space, or
/// nothing where the hub says that it was and not when.
String _slept(List<HubStart> sleeps, DateTime now) => switch (sleeps) {
  [] => '',
  [final last] => 'The hub was away with it for ${_until(last, now)}. ',
  [final last, ...] =>
    'The hub was away with it ${sleeps.length} times this week, the last time for ${_until(last, now)}. ',
};

String _until(HubStart start, DateTime now) => '${_minutes(start.awayMin)}, until ${whenWords(start.atMs, now)}';

/// Why the hub was away, after "Started again by itself": in the restaurant's words.
String _why(HubStart start) => switch (start.why) {
  'stopped' => 'the hub had stopped',
  'mute' => 'the hub ran and did not answer',
  'trouble' => 'the hub could not reach its database',
  'machine' => 'its machine was started again',
  _ => 'the hub did not answer',
};

String _minutes(int minutes) => switch (minutes) {
  < 1 => 'less than a minute',
  1 => '1 minute',
  < 120 => '$minutes minutes',
  < 48 * 60 => '${minutes ~/ 60} hours',
  _ => '${minutes ~/ (24 * 60)} days',
};

/// What the status card says to a manager of the hub's machine, at [now]: a row for each trouble, then one
/// with the rest (the backup, the copy, the disk, the last start), which says nothing a row above it has said and
/// is not there when nothing is left. None from a hub older than this, and none where nothing is watched.
List<MachineRow> machineRows(HubMachine? machine, DateTime now) {
  if (machine == null || !machine.known) return const [];
  if (!machine.watched) {
    return const [
      MachineRow(
        'unwatched',
        'Nothing starts the hub again if it stops',
        'Its watch is off. On the hub, sudo hubctl watch on turns it on.',
      ),
    ];
  }
  final wrong = machine.trouble.toSet();
  final last = [
    for (final start in machine.again)
      if (start.why != 'asleep' || !wrong.contains('asleep')) start,
  ].firstOrNull;
  final stands = [
    if (!wrong.contains('no_backup') && !wrong.contains('backup_old'))
      if (machine.backupMs case final at?) 'Last backup ${whenWords(at, now)}' else 'No backup',
    if (!wrong.contains('copy_old'))
      if (machine.copyMs case final at?) 'copied to another computer ${whenWords(at, now)}',
    if (!wrong.contains('disk_full'))
      if (machine.diskUsed case final used?) 'disk $used% full',
  ].join(', ');
  final rest = [
    if (stands.isNotEmpty) '${stands[0].toUpperCase()}${stands.substring(1)}',
    if (!machine.nightly) 'No backup is made by itself: on the hub, sudo hubctl backup nightly on.',
    if (machine.copies == 0) 'No copy is kept on another computer: on the hub, sudo hubctl copies.',
    if (last != null)
      last.why == 'asleep'
          ? 'Away for ${_minutes(last.awayMin)} until ${whenWords(last.atMs, now)}: the computer it runs on was asleep.'
          : 'Started again by itself ${whenWords(last.atMs, now)}, after ${_minutes(last.awayMin)}: ${_why(last)}.',
  ];
  return [
    for (final kind in machine.trouble)
      if (_troubles[kind] case final say?)
        switch (say(machine, now)) {
          (final title, final words) => MachineRow(kind, title, words, wrong: true),
        },
    if (rest.isNotEmpty) MachineRow('machine', 'The hub itself', rest.join('\n')),
  ];
}
