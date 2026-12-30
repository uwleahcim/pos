import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../customers.dart' show customerDigits, phoneDigits;
import '../guests_report.dart';
import '../takeout.dart' show oneLine;
import 'address_fields.dart';
import 'compact.dart';

/// What the restaurant keeps about a guest, written from the guest list (docs/guest-list.md, "Tags and the
/// note"): their tags, a button each, and the one line of the note. A tag is put on or taken off with a
/// tap; one that is not among the buttons yet is typed once and is a button from then on. The hub keeps
/// both by the guest's number with who wrote them, and hands back what it kept ([GuestKept]), which is what
/// this closes with. Both are shown where that guest's call and order are taken, and the box says so.
///
/// Where the hub keeps what is typed about the guest themselves (docs/guest-list.md, "A guest's name, e-mail
/// and address"), the box has their name, their e-mail address and their address over the tags, each as
/// the hub has it now ([GuestEditDialog.new] with `reached`). A box that is changed is written, and what
/// was typed stands from then on, whatever an order says; a box that is emptied is taken off. One that is
/// left as it was is not written at all: what an order said stays an order's word.
///
/// [GuestEditDialog.add] is the same box for a guest who is not in the list: with a box for their number
/// first, and everything else empty. A number and a name make a guest. A number the list has already is
/// said under its box, and is not written over from here.
///
/// [GuestEditDialog.tags] is the same box with the tags alone, for a guest tagged from their reservation
/// or their line of the waitlist (`tag_guest.dart`): the note there is the reservation's own, so the
/// customer's line is neither shown nor written.
class GuestEditDialog extends StatefulWidget {
  GuestEditDialog({
    super.key,
    required this.api,
    required this.token,
    required Guest guest,
    required this.offered,
    this.noteMax = 120,
    this.tagMax = 24,
    this.tagsMost = 6,
    GuestReached? reached,
    this.nameMax = 60,
    this.emailMax = 254,
  }) : called = guest.called,
       phone = guest.phone,
       tags = guest.tags,
       note = guest.note,
       name = null,
       withNote = true,
       themselves = reached == null ? null : (name: guest.name, email: reached.email, address: reached.address),
       adding = false,
       known = null;

  const GuestEditDialog.add({
    super.key,
    required this.api,
    required this.token,
    required this.offered,
    this.known,
    this.noteMax = 120,
    this.tagMax = 24,
    this.tagsMost = 6,
    this.nameMax = 60,
    this.emailMax = 254,
  }) : called = 'Add a guest',
       phone = '',
       tags = const [],
       note = '',
       name = null,
       withNote = true,
       themselves = (name: '', email: '', address: ''),
       adding = true;

  const GuestEditDialog.tags({
    super.key,
    required this.api,
    required this.token,
    required this.called,
    required this.phone,
    required this.tags,
    required this.offered,
    this.name,
    this.tagMax = 24,
    this.tagsMost = 6,
  }) : note = '',
       noteMax = 120,
       withNote = false,
       themselves = null,
       adding = false,
       known = null,
       nameMax = 60,
       emailMax = 254;

  final PosApi api;

  /// The session of whoever opened the guest list, or gave their PIN to tag a guest: the hub writes their
  /// name beside what they keep.
  final String token;

  /// The guest, as the box's title calls them, their number, and what the restaurant keeps about them now.
  final String called;
  final String phone;
  final List<String> tags;
  final String note;

  /// What the guest is called on the reservation or the party they are tagged from; null in the guest
  /// list. It goes to the hub with the tags, which keeps it while the number carries one: a guest who
  /// never ordered has no other name for the guest list to call them.
  final String? name;

  /// Whether the note is shown and written with the tags (the guest list), or the tags alone.
  final bool withNote;

  /// The guest's name, their e-mail address and their address as the hub has them now, each in a box of
  /// its own; null where those are not written from here (a hub that keeps none, the tags alone).
  final ({String name, String email, String address})? themselves;

  /// Whether this is a guest who is not in the list yet: the box asks for their number too.
  final bool adding;

  /// The guest the list has at a number already, for the box of a new guest to say so; null where it is
  /// not asked.
  final Guest? Function(String digits)? known;

  /// What the hub holds a name and an e-mail address to.
  final int nameMax;
  final int emailMax;

  /// Every tag there is to offer, in the order the buttons show: the ones guests carry and the standard
  /// ones.
  final List<String> offered;
  final int noteMax;
  final int tagMax;
  final int tagsMost;

  @override
  State<GuestEditDialog> createState() => _GuestEditDialogState();
}

class _GuestEditDialogState extends State<GuestEditDialog> {
  /// The buttons, and the ones that are on (by their small letters: a tag is the same whatever its
  /// capitals).
  late final List<String> _offered = tidyOffered();
  late final Set<String> _on = {for (final tag in widget.tags) tag.toLowerCase()};
  late final _note = TextEditingController(text: widget.note);
  final _another = TextEditingController();
  final _number = TextEditingController();
  late final _name = TextEditingController(text: widget.themselves?.name ?? '');
  late final _email = TextEditingController(text: widget.themselves?.email ?? '');
  late final _address = TextEditingController(text: widget.themselves?.address ?? '');
  String? _message;
  bool _busy = false;

  /// The number the box is about: the guest's, or the one typed for a new guest.
  String get _phone => widget.adding ? phoneDigits(_number.text) : widget.phone;

  /// The guest the list has at the number typed for a new one; null where it has none.
  Guest? get _there => widget.adding && _phone.length >= customerDigits ? widget.known?.call(_phone) : null;

  /// What the line under a new guest's number says: what it still lacks, or who the list has at it.
  String? get _numberSays {
    if (_number.text.trim().isEmpty) return null;
    if (_phone.length < customerDigits) return 'At least $customerDigits digits';
    final there = _there;
    if (there == null) return null;
    return there.name.isEmpty ? 'In the list already' : 'In the list already: ${there.name}';
  }

  /// A new guest is a number the list does not have, and a name.
  bool get _whole =>
      !widget.adding || (_phone.length >= customerDigits && _there == null && _name.text.trim().isNotEmpty);

  /// Of the guest's name, e-mail address and address, the ones that are not as the hub has them: what is
  /// written. A box left as it was is not, so what an order said of it stays an order's word.
  Map<String, String> get _changed {
    final was = widget.themselves;
    if (was == null) return const {};
    final name = oneLine(_name.text), email = _email.text.trim(), address = oneLine(_address.text);
    return {
      if (name != was.name) 'name': name,
      if (email != was.email) 'email': email,
      if (address != was.address) 'address': address,
    };
  }

  /// The tags offered and the guest's own, each once: one of theirs that is no button yet becomes one.
  List<String> tidyOffered() {
    final known = <String>[];
    for (final tag in [...widget.offered, ...widget.tags]) {
      if (known.every((one) => one.toLowerCase() != tag.toLowerCase())) known.add(tag);
    }
    return known;
  }

  @override
  void dispose() {
    _note.dispose();
    _another.dispose();
    _number.dispose();
    _name.dispose();
    _email.dispose();
    _address.dispose();
    super.dispose();
  }

  bool get _full => _on.length >= widget.tagsMost;

  List<String> get _picked => [
    for (final tag in _offered)
      if (_on.contains(tag.toLowerCase())) tag,
  ];

  void _toggle(String tag) => setState(() {
    final key = tag.toLowerCase();
    _message = null;
    if (!_on.remove(key)) _on.add(key);
  });

  /// Puts the tag typed on the guest: one of the buttons when it is one already, a new button otherwise.
  /// False when it could not be (the guest carries as many as one may).
  bool _add() {
    final words = tidyTags([_another.text]).firstOrNull;
    if (words == null) {
      _another.clear();
      return true;
    }
    final key = words.toLowerCase();
    if (!_on.contains(key) && _full) {
      setState(() => _message = 'A guest carries ${widget.tagsMost} tags at most. Take one off first.');
      return false;
    }
    setState(() {
      _message = null;
      if (_offered.every((tag) => tag.toLowerCase() != key)) _offered.add(words);
      _on.add(key);
      _another.clear();
    });
    return true;
  }

  Future<void> _save() async {
    // a tag typed and not yet added is meant too
    if (_busy || !_whole || !_add()) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    final changed = _changed;
    try {
      final kept = await widget.api.keepGuest(
        widget.token,
        _phone,
        // the tags alone: the note stays as it is. And of a number the list did not have, only what was
        // typed is written: a line the to-go form kept about it is not wiped by a box left empty.
        note: !widget.withNote || (widget.adding && _note.text.trim().isEmpty) ? null : _note.text,
        tags: widget.adding && _picked.isEmpty ? null : _picked,
        name: (widget.name ?? '').trim().isEmpty ? null : widget.name!.trim(),
        details: changed.isEmpty ? null : changed,
      );
      if (mounted) Navigator.of(context).pop(kept);
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = switch (err.status) {
          null => 'The hub is not answering, so nothing was saved.',
          401 ||
          403 when !widget.withNote => "The manager's PIN is no longer good here: close this and tap Tags again.",
          401 || 403 => "The manager's hour here is over: go back and open Location again.",
          404 || 405 => 'This hub is older than tags. Update the hub, then save again.',
          _ => err.detail?['message'] as String? ?? err.message,
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final label = theme.textTheme.labelLarge?.copyWith(color: scheme.primary);
    return AlertDialog(
      title: Text(widget.called, key: const ValueKey('guest-edit-title')),
      insetPadding: boxInset(context), // a phone keeps its width
      titlePadding: boxTitle(context),
      contentPadding: boxInside(context, const EdgeInsets.fromLTRB(16, 12, 16, 0)),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.adding) ...[
                const SizedBox(height: 4),
                TextField(
                  key: const ValueKey('guest-add-number'),
                  controller: _number,
                  autofocus: true,
                  enabled: !_busy,
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    isDense: true,
                    labelText: 'Phone number',
                    // one line under the box that is there from the start, so nothing under it moves: it
                    // is empty, then says what the number still lacks, or who the list has at it already
                    helper: Text(
                      _numberSays ?? ' ',
                      key: const ValueKey('guest-add-says'),
                      style: small,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ],
              if (widget.themselves != null) ...[
                const SizedBox(height: 6),
                TextField(
                  key: const ValueKey('guest-name-words'),
                  controller: _name,
                  enabled: !_busy,
                  maxLength: widget.nameMax,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(isDense: true, labelText: 'Name', counterText: ''),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey('guest-email-words'),
                  controller: _email,
                  enabled: !_busy,
                  maxLength: widget.emailMax,
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(isDense: true, labelText: 'E-mail', counterText: ''),
                ),
                const SizedBox(height: 10),
                AddressFields(
                  label: 'Address',
                  address: _address,
                  source: (typed) => widget.api.suggestAddresses(typed, phone: _phone),
                  whole: widget.api.wholeAddress,
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 12),
                  child: Text(
                    widget.adding
                        ? 'A number and a name make a guest of the list.'
                        : 'What is typed here stands, whatever a later order says. An emptied box is taken off.',
                    key: const ValueKey('guest-themselves-says'),
                    style: small,
                  ),
                ),
              ],
              Text('Tags', style: label),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final tag in _offered)
                    FilterChip(
                      key: ValueKey('guest-tag:$tag'),
                      label: Text(tag),
                      selected: _on.contains(tag.toLowerCase()),
                      // as many as a guest may carry: the rest wait until one is taken off
                      onSelected: _busy || (_full && !_on.contains(tag.toLowerCase())) ? null : (_) => _toggle(tag),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('guest-tag-new'),
                      controller: _another,
                      maxLength: widget.tagMax,
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.done,
                      decoration: const InputDecoration(isDense: true, counterText: '', hintText: 'Another tag'),
                      onSubmitted: (_) => _add(),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('guest-tag-add'),
                    tooltip: 'Put this tag on',
                    icon: const Icon(Icons.add),
                    onPressed: _busy ? null : _add,
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  widget.withNote
                      ? 'Whoever takes this guest\'s call or order sees their tags, as they see the note.'
                      : 'Whoever takes this guest\'s call, order or table sees their tags.',
                  style: small,
                ),
              ),
              if (widget.withNote) ...[
                const SizedBox(height: 12),
                Text('Note', style: label),
                TextField(
                  key: const ValueKey('guest-note-words'),
                  controller: _note,
                  maxLength: widget.noteMax,
                  minLines: 1,
                  maxLines: 3,
                  // one line, however it wraps here: Enter saves and starts no new one
                  keyboardType: TextInputType.text,
                  textInputAction: TextInputAction.done,
                  textCapitalization: TextCapitalization.sentences,
                  // the hint stays one line on a narrow phone, so the empty box is no taller than a full one
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: 'One line: "No MSG, side door"',
                    hintMaxLines: 1,
                  ),
                  onSubmitted: (_) => _save(),
                ),
                Text('The to-go form shows this line to whoever takes their call.', style: small),
              ],
              if (_message != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    _message!,
                    key: const ValueKey('guest-edit-problem'),
                    style: TextStyle(color: scheme.error),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const ValueKey('guest-edit-save'),
          // a new guest: once there is a number the list does not have, and a name
          onPressed: _busy || !_whole ? null : _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
