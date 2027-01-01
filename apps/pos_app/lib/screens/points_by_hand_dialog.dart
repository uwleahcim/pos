import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../guests_report.dart';
import '../phone.dart' show formatPhoneNumber;
import '../points.dart';
import 'compact.dart';
import 'expressive.dart';
import 'middle_words.dart';
import 'not_read.dart';
import 'pin_prompt.dart';
import 'theme.dart';

/// Points given or taken by hand (docs/points.md, "By hand"): a manager gives a guest points, or takes some
/// away, with a reason. The box says how many the guest has, takes how many to give or take and why, and
/// then asks for a manager's PIN: the hub keeps the change under that manager's name, for good. It pops the
/// guest as the hub reads them after the change, or nothing where nothing was changed.
///
/// What the hub refuses is said in its own words. A wrong PIN is typed again in the PIN's box; anything else
/// (more taken than the guest has, by the hub's count) is said here, with what was typed still in the boxes.
class PointsByHandDialog extends StatefulWidget {
  const PointsByHandDialog({
    super.key,
    required this.api,
    required this.device,
    required this.guest,
    required this.rules,
  });

  final PosApi api;

  /// This terminal, as the hub counts wrong PINs by.
  final String device;
  final Guest guest;

  /// What one change is held to, as the hub said it.
  final HandRules rules;

  /// A reason is typed; these are a tap in place of the typing, and can be typed over.
  static const giving = ['Sorry for a problem', 'A visit that was not counted', 'Thank you'];
  static const taking = ['Rung on the wrong number', 'Given by mistake'];

  @override
  State<PointsByHandDialog> createState() => _PointsByHandDialogState();
}

class _PointsByHandDialogState extends State<PointsByHandDialog> {
  final _points = TextEditingController();
  final _reason = TextEditingController();
  bool _give = true;

  /// What the hub refused the change with, until something is typed again.
  String? _refused;

  /// What the hub knows this change by, for as long as nothing in the box is changed: a change that is sent
  /// again (the PIN typed twice, or once more after no answer came) is made once.
  String? _id;

  @override
  void dispose() {
    _points.dispose();
    _reason.dispose();
    super.dispose();
  }

  int get _has => widget.guest.points;
  int? get _typed => int.tryParse(_points.text.trim());
  String get _why => _reason.text.trim().replaceAll(RegExp(r'\s+'), ' ');
  String get _who => widget.guest.called;

  /// Why the count typed is none to send, or null where it is one.
  String? get _problem {
    final typed = _typed;
    if (typed == null || typed <= 0) return 'Say how many points';
    if (typed > widget.rules.most) return '${manyWords(widget.rules.most)} at most in one change';
    if (!_give && typed > _has) {
      return _has <= 0 ? 'They have no points to take' : 'They have ${pointsWords(_has)}: no more can be taken';
    }
    return null;
  }

  bool get _ready => _problem == null && _why.isNotEmpty;

  void _edited() => setState(() {
    _refused = null;
    _id = null;
  });

  /// A manager's PIN, and with it the change is sent. The PIN's box stays for a PIN the hub does not take;
  /// it closes with the guest as they are now, or with what the hub refused.
  Future<void> _send() async {
    final points = (_give ? 1 : -1) * _typed!;
    final reason = _why;
    final id = _id ??= 'hand-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-${Random().nextInt(1 << 31)}';
    final done = await showDialog<Object>(
      context: context,
      builder: (box) => PinPrompt(
        api: widget.api,
        title: 'Manager PIN',
        about:
            '${_give ? 'Giving' : 'Taking'} ${pointsWords(points.abs())} needs a manager. It is kept under their name.',
        action: _give ? 'Give' : 'Take',
        boxKey: const ValueKey('hand-pin'),
        actionKey: const ValueKey('hand-pin-go'),
        send: (pin) async {
          try {
            final now = await widget.api.changePoints(
              widget.guest.phone,
              points: points,
              reason: reason,
              pin: pin,
              device: widget.device,
              id: id,
            );
            if (box.mounted) Navigator.of(box).pop(now);
            return null;
          } on ApiException catch (err) {
            switch (err.status) {
              case 401:
                return 'Wrong PIN';
              case 403:
                return 'Only a manager can give or take points';
              case 423:
                return tooManyTries(err);
            }
            // not about the PIN: said in the box behind this one, where it can be put right
            final words = err.status == null
                ? 'The hub is not answering. Try again: sent again as it stands, the change is made once.'
                : (err.detail?['message'] as String?) ?? err.message;
            if (box.mounted) Navigator.of(box).pop(words);
            return null;
          }
        },
      ),
    );
    if (!mounted) return;
    if (done is GuestDetail) return Navigator.of(context).pop(done);
    if (done is String) setState(() => _refused = done);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final quiet = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final typed = _typed ?? 0;
    final problem = _problem;
    final after = _give ? _has + typed : _has - typed;
    final refused = _refused;
    return AlertDialog(
      title: const Text('Give or take points'),
      insetPadding: boxInset(context), // a phone keeps its width
      titlePadding: boxTitle(context),
      contentPadding: boxInside(context),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _has > 0 ? '$_who has ${pointsWords(_has)}.' : '$_who has no points now.',
                key: const ValueKey('hand-has'),
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: true, label: Text('Give', key: ValueKey('hand-give'))),
                    ButtonSegment(value: false, label: Text('Take away', key: ValueKey('hand-take'))),
                  ],
                  selected: {_give},
                  onSelectionChanged: (picked) => setState(() {
                    _give = picked.first;
                    _refused = null;
                    _id = null;
                  }),
                ),
              ),
              const SizedBox(height: 16), // clear of the box's own label, which stands on its upper edge
              TextField(
                key: const ValueKey('hand-points'),
                controller: _points,
                autofocus: true,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
                decoration: InputDecoration(
                  labelText: _give ? 'Points to give' : 'Points to take away',
                  border: const OutlineInputBorder(),
                  errorText: _points.text.trim().isEmpty ? null : problem,
                  errorMaxLines: 3,
                  // (an empty line while the box is empty: the first digit brings words into it, and what
                  // stands under the box stays where it is; docs/nothing-shifts.md, "Under a box")
                  helperText: problem == null
                      ? (after > 0 ? 'They will have ${pointsWords(after)}' : 'They will have no points')
                      : ' ',
                  helperMaxLines: 2,
                ),
                onChanged: (_) => _edited(),
              ),
              const SizedBox(height: 14),
              TextField(
                key: const ValueKey('hand-reason'),
                controller: _reason,
                textCapitalization: TextCapitalization.sentences,
                maxLength: widget.rules.reasonMax,
                decoration: const InputDecoration(
                  labelText: 'Why',
                  border: OutlineInputBorder(),
                  counterText: '', // the box stops at its length; a count under it is one more thing to read
                ),
                onChanged: (_) => _edited(),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final words in _give ? PointsByHandDialog.giving : PointsByHandDialog.taking)
                    // a button, not a chip: on a narrow phone with large type a reason runs onto a second
                    // line and stays whole, where a chip would cut it
                    OutlinedButton(
                      key: ValueKey('hand-why:$words'),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        foregroundColor: scheme.onSurface,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      onPressed: () {
                        _reason.text = words;
                        _edited();
                      },
                      child: Text(words),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                [
                  'It is kept for good, with the reason and the name of the manager whose PIN comes next.',
                  if (_give) 'Points given count like a check\'s of today, and are spent the same way.',
                  if (!_give) 'The oldest points go first.',
                  'A mistake is put right by the opposite change.',
                ].join(' '),
                key: const ValueKey('hand-says'),
                style: quiet,
              ),
              if (refused != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    refused,
                    key: const ValueKey('hand-problem'),
                    style: theme.textTheme.bodyMedium?.copyWith(color: scheme.error),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('hand-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('hand-go'),
          onPressed: _ready ? _send : null,
          child: const Text('Manager PIN'),
        ),
      ],
    );
  }
}

/// Every change the managers made by hand in the year the guest list reads, the newest first: whose points,
/// how many, why, whose PIN and when. Read only: nothing changes or takes out a change.
class PointsByHandScreen extends StatefulWidget {
  const PointsByHandScreen({super.key, required this.api, required this.token, this.names = const {}, this.last});

  final PosApi api;

  /// The session of whoever reads the guest list.
  final String token;

  /// What each number is called in the guest list, by its digits; a number it does not name is said as a
  /// number.
  final Map<String, String> names;

  /// The last day the guest list reads, by the hub: a change of another year than that one says its year, as the
  /// list does. Without one it goes by this device's own day.
  final DateTime? last;

  @override
  State<PointsByHandScreen> createState() => _PointsByHandScreenState();
}

class _PointsByHandScreenState extends State<PointsByHandScreen> {
  HandChanges? _changes;
  String? _error;

  /// The hub answered, and is older than this list: said with the sign of an update, not with the sign of
  /// a hub that is away (docs/one-look.md, "A place the hub could not fill").
  bool _older = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final changes = await widget.api.pointsByHand(widget.token);
      if (!mounted) return;
      setState(() {
        _changes = changes ?? const HandChanges();
        _older = changes == null;
        _error = _older ? 'This hub is older than points by hand. Update the hub to see them here.' : null;
      });
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() {
        _older = false;
        _error = switch (err.status) {
          401 || 403 => "The manager's hour here is over: go back and open Location again.",
          null => 'The hub is not answering',
          _ => (err.detail?['message'] as String?) ?? err.message,
        };
      });
    }
  }

  String _when(BuildContext context, int atMs) {
    final at = DateTime.fromMillisecondsSinceEpoch(atMs);
    final local = MaterialLocalizations.of(context);
    final thisYear = at.year == (widget.last ?? DateTime.now()).year;
    final day = thisYear ? local.formatShortMonthDay(at) : local.formatShortDate(at);
    return '$day, ${local.formatTimeOfDay(TimeOfDay.fromDateTime(at))}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final changes = _changes;
    final error = _error;
    final Widget body;
    if (error != null) {
      // asking a hub that is too old again changes nothing, so it has no Try again (the bar's button still
      // reads again, for the day the hub has been updated)
      body = NotRead(
        words: error,
        wordsKey: const ValueKey('hand-list-error'),
        older: _older,
        onAgain: _older ? null : _load,
      );
    } else if (changes == null) {
      body = const Center(child: ExpressiveLoadingIndicator());
    } else if (changes.changes.isEmpty) {
      // nothing in it: said in its middle under the sign of the button that opens it, as every empty list is
      // (docs/one-look.md, "A place with nothing in it says so in its middle")
      body = const MiddleWords(
        icon: Icons.edit_note,
        words: 'Nobody gave or took points by hand in the last 12 months.',
        wordsKey: ValueKey('hand-list-total'),
      );
    } else {
      final totals = HandTotals(changes: changes.changes.length, given: changes.given, taken: changes.taken);
      body = ListView.separated(
        key: const ValueKey('hand-list'),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        itemCount: changes.changes.length + 2,
        separatorBuilder: (_, index) => index == 0 ? const SizedBox(height: 4) : const Divider(height: 9),
        itemBuilder: (context, index) {
          if (index == 0) {
            return Text(totals.words, key: const ValueKey('hand-list-total'), style: theme.textTheme.titleSmall);
          }
          if (index > changes.changes.length) {
            return Text(
              [
                'Every time a manager gave a guest points or took some away, in the last 12 months, the newest '
                    'first. A change is never altered or taken out: a mistake is put right by the opposite change.',
                if (changes.more) 'Only the newest are shown.',
              ].join(' '),
              key: const ValueKey('hand-list-note'),
              style: small,
            );
          }
          final change = changes.changes[index - 1];
          final name = widget.names[change.phone] ?? '';
          final number = formatPhoneNumber(change.phone);
          return Padding(
            key: ValueKey('hand-change:${change.id}'),
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name.isEmpty ? number : name, style: theme.textTheme.bodyLarge),
                      Text(change.reason, style: theme.textTheme.bodyMedium),
                      Text(
                        [
                          if (name.isNotEmpty) number,
                          if (change.by.isNotEmpty) change.by,
                          _when(context, change.atMs),
                        ].join(' · '),
                        style: small,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  signedPoints(change.points),
                  // the sign says which way: a colour would call one of them wrong, and neither is
                  style: theme.textTheme.titleMedium?.copyWith(fontFeatures: PosTheme.tabular),
                ),
              ],
            ),
          );
        },
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Points by hand'),
        actions: [
          IconButton(
            key: const ValueKey('hand-list-refresh'),
            tooltip: 'Read again',
            icon: const Icon(Icons.refresh),
            onPressed: _load,
          ),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 640), child: body),
      ),
    );
  }
}
