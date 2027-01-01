import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../made_once.dart';
import '../phone_list.dart';
import '../waitlist.dart';
import 'compact.dart';
import 'guests_picker.dart';
import 'phone_box.dart';
import 'under_a_box.dart';

/// A party for the waitlist (docs/waitlist.md): asked when one is put on the list, and again to put right
/// what it told the host. A name and how many they are; the wait they were told, a phone number and a note
/// when there is one. The hub keeps it and says what it does not take. Pops the list as the hub has it
/// afterwards; nothing when it was closed.
///
/// For a new party the hub is asked what wait to tell (docs/waitlist.md, "A suggested wait"): that wait's
/// button is outlined and a line under the buttons says why. It marks and does not pick: the wait told is
/// the one the host taps.
class PartyDialog extends StatefulWidget {
  const PartyDialog({
    super.key,
    required this.api,
    required this.staffId,
    this.list = const Waitlist(),
    this.party,
    this.nowMs,
  });

  final PosApi api;

  /// Who is at the screen: the list keeps who put a party on it.
  final String staffId;

  /// The list as it was last read: the waits it offers, and how long a name and a note may be.
  final Waitlist list;

  /// The party being put right; null for a new one.
  final WaitParty? party;

  /// The hub's clock, for how long a party being put right has waited; the app's reading of it when null.
  final int Function()? nowMs;

  @override
  State<PartyDialog> createState() => _PartyDialogState();
}

class _PartyDialogState extends State<PartyDialog> {
  late final _name = TextEditingController(text: widget.party?.name ?? '');
  late final _phone = TextEditingController(text: widget.party?.phone ?? '');
  late final _note = TextEditingController(text: widget.party?.note ?? '');
  // the name of the guest at the number goes into an empty name box (docs/customers.md, "A list of
  // numbers while typing")
  late final _named = NameFromNumber(_name, most: widget.list.nameMax);
  late int _size = widget.party?.size ?? 2;
  late int? _quoted = widget.party?.quotedMinutes;
  bool _busy = false;
  String? _message;
  // A new party goes under an id of this box's making: Add tapped again after no answer came is the same
  // party, and the list has it once.
  final _once = MadeOnce<(String, int, String, int?, String)>();
  // What the hub suggests telling a party that comes now; nothing until it has answered, and for a party
  // that is only being put right.
  WaitSuggestions _suggested = WaitSuggestions.none;

  @override
  void initState() {
    super.initState();
    if (widget.party == null) _askSuggested();
  }

  Future<void> _askSuggested() async {
    final suggested = await widget.api.waitSuggestions();
    if (mounted && suggested.rows.isNotEmpty) setState(() => _suggested = suggested);
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _note.dispose();
    super.dispose();
  }

  String get _typedName => _name.text.trim().replaceAll(RegExp(r'\s+'), ' ');

  /// The hub says who is at the number in the phone box: a line of its list was tapped, or the number was
  /// typed to its end.
  void _whose(PhoneMatch guest) {
    if (_named.take(guest)) setState(() {}); // Add may be pressed now
  }

  Future<void> _save() async {
    final name = _typedName;
    if (name.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    final api = widget.api;
    final party = widget.party;
    final size = _size, phone = _phone.text.trim(), quoted = _quoted, note = _note.text.trim();
    try {
      final saved = party == null
          ? await _once.send(
              (name, size, phone, quoted, note),
              (id) => api.addParty(
                widget.staffId,
                name: name,
                size: size,
                phone: phone,
                quotedMinutes: quoted,
                note: note,
                id: id,
              ),
            )
          : await api.changeParty(
              widget.staffId,
              party.id,
              name: name,
              size: size,
              phone: phone,
              quotedMinutes: quoted,
              note: note,
            );
      if (mounted) Navigator.of(context).pop(saved);
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = err.status == null
            ? 'The hub cannot be reached, and the list is kept there. Try again in a moment.'
            : err.detail?['message'] as String? ?? err.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final party = widget.party;
    final list = widget.list;
    final label = theme.textTheme.labelLarge?.copyWith(color: scheme.onSurfaceVariant);
    final quotes = {...list.quotes, ?party?.quotedMinutes}.toList()..sort();
    final waited = party?.waitedAt((widget.nowMs ?? widget.api.nowMs)());
    final suggested = _suggested.forSize(_size);
    return AlertDialog(
      title: Text(party == null ? 'Add to the waitlist' : 'Change ${party.name}'),
      insetPadding: boxInset(context), // a phone keeps its width
      titlePadding: boxTitle(context),
      contentPadding: boxInside(context, const EdgeInsets.fromLTRB(20, 4, 20, 0)),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(top: 8), // the name's label stands above its box, and is not cut off
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                key: const ValueKey('party-name'),
                controller: _name,
                autofocus: party == null,
                maxLength: list.nameMax,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: 'Name', counterText: ''),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              GuestsPicker(
                prefix: 'party',
                size: _size,
                most: list.mostGuests,
                onChanged: (size) => setState(() => _size = size),
              ),
              const SizedBox(height: 14),
              Text('Wait told', style: label),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                children: [
                  ChoiceChip(
                    key: const ValueKey('party-quote:none'),
                    label: const Text('No time'),
                    visualDensity: VisualDensity.compact,
                    showCheckmark: false,
                    selected: _quoted == null,
                    onSelected: (_) => setState(() => _quoted = null),
                  ),
                  for (final minutes in quotes)
                    ChoiceChip(
                      key: ValueKey('party-quote:$minutes'),
                      label: Text(waitWords(minutes)),
                      visualDensity: VisualDensity.compact,
                      showCheckmark: false,
                      selected: _quoted == minutes,
                      // the wait the hub suggests is outlined; it is told only when it is tapped
                      side: suggested?.minutes == minutes ? BorderSide(color: scheme.primary, width: 2) : null,
                      tooltip: suggested?.minutes == minutes ? 'Suggested' : null,
                      onSelected: (_) => setState(() => _quoted = minutes),
                    ),
                ],
              ),
              // What the hub suggests comes a moment after the question opened, while a name is typed, and
              // goes with a tap on a size it suggests nothing for: its room is kept once it was needed, so
              // the boxes under it and the buttons stay where they are (docs/nothing-shifts.md, "Under a
              // box"). A party that is put right is suggested nothing, and keeps no room for it.
              if (party == null)
                KeptRoom(
                  name: 'party-suggested',
                  child: suggested == null
                      ? const SizedBox.shrink()
                      : Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: 'Suggested: ${suggested.words}. ',
                                  style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w700),
                                ),
                                TextSpan(text: suggested.why(most: list.mostGuests)),
                              ],
                            ),
                            key: ValueKey('party-suggested:${suggested.minutes}'),
                            style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ),
                ),
              if (waited != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Counted from when they came, ${waitWords(waited)} ago.',
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
              const SizedBox(height: 12),
              PhoneBox(
                fieldKey: const ValueKey('party-phone'),
                controller: _phone,
                source: widget.api.matchNumbers,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: 'Phone (if they give one)', isDense: true),
                onPicked: _whose,
                onKnown: _whose,
              ),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey('party-note'),
                controller: _note,
                maxLength: list.noteMax,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.done,
                decoration: const InputDecoration(
                  labelText: 'Note',
                  hintText: 'High chair, booth, birthday',
                  isDense: true,
                  counterText: '',
                ),
                onSubmitted: (_) => _save(),
              ),
              if (_message != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    _message!,
                    key: const ValueKey('party-problem'),
                    style: theme.textTheme.bodyMedium?.copyWith(color: scheme.error),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const ValueKey('party-save'),
          onPressed: _typedName.isEmpty || _busy ? null : _save,
          child: Text(party == null ? 'Add to the list' : 'Save'),
        ),
      ],
    );
  }
}
