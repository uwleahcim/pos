import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../restaurant.dart';
import 'expressive.dart';
import 'save_bar.dart';

/// What the restaurant says of itself on its papers (docs/restaurant-details.md): its name, address, phone
/// and fax numbers, email address, website and hours, each in a box of its own. A manager types them once
/// and saves with the bar that comes up at the bottom ([SaveBarScaffold]); the hub keeps them, and a bill
/// prints the name, the address and the phone number from the next one on. The rest prints where a layout
/// turns it on (Ticket and bill layouts).
///
/// Pops with the details as the hub saved them.
class RestaurantDetailsScreen extends StatefulWidget {
  const RestaurantDetailsScreen({super.key, required this.api, required this.token, this.details});

  final PosApi api;
  final String token;

  /// The details as the hub has them, where whoever opens the page has read them already; without them the
  /// page reads them itself.
  final RestaurantDetails? details;

  @override
  State<RestaurantDetailsScreen> createState() => _RestaurantDetailsScreenState();
}

class _RestaurantDetailsScreenState extends State<RestaurantDetailsScreen> {
  RestaurantDetails? _kept; // the details as the hub has them
  String? _unread; // why they could not be read
  final _name = TextEditingController();
  final _address = TextEditingController();
  final _phone = TextEditingController();
  final _fax = TextEditingController();
  final _email = TextEditingController();
  final _website = TextEditingController();
  final _hours = TextEditingController();
  String? _message;
  bool _busy = false;

  List<TextEditingController> get _boxes => [_name, _address, _phone, _fax, _email, _website, _hours];

  @override
  void initState() {
    super.initState();
    if (widget.details case final details?) {
      _show(details);
    } else {
      _read();
    }
  }

  @override
  void dispose() {
    for (final box in _boxes) {
      box.dispose();
    }
    super.dispose();
  }

  void _show(RestaurantDetails details) {
    _kept = details;
    _name.text = details.name;
    _address.text = details.address.join('\n');
    _phone.text = details.phone;
    _fax.text = details.fax;
    _email.text = details.email;
    _website.text = details.website;
    _hours.text = details.hours.join('\n');
  }

  Future<void> _read() async {
    setState(() => _unread = null);
    try {
      final details = await widget.api.restaurantDetails();
      if (!mounted) return;
      setState(() {
        if (details == null) {
          _unread = 'this hub is older than them. Update it first';
        } else {
          _show(details);
        }
      });
    } on ApiException catch (err) {
      if (mounted) setState(() => _unread = err.status == null ? 'no hub answered' : err.message);
    }
  }

  /// One line of one detail as the hub keeps it: no space at its ends, one between its words.
  static String _oneLine(String text) => text.trim().replaceAll(RegExp(r'\s+'), ' ');

  /// What stands in the boxes, as the hub would keep it.
  RestaurantDetails get _typed => RestaurantDetails(
    name: _oneLine(_name.text),
    address: restaurantLines(_address.text),
    phone: _oneLine(_phone.text),
    fax: _oneLine(_fax.text),
    email: _oneLine(_email.text),
    website: _oneLine(_website.text),
    hours: restaurantLines(_hours.text),
  );

  /// How many details stand differently from what the hub has.
  int get _changes {
    final kept = _kept;
    if (kept == null) return 0;
    final now = _typed.toJson(), was = kept.toJson();
    return now.keys.where((part) => now[part].toString() != was[part].toString()).length;
  }

  /// What is wrong with the lines as typed, in words; null when the hub will take them.
  String? _problem(RestaurantDetails typed) {
    for (final (what, takes, lines) in [('address', 'takes', typed.address), ('hours', 'take', typed.hours)]) {
      if (lines.length > maxRestaurantLines) return 'The $what $takes at most $maxRestaurantLines lines.';
      if (lines.any((line) => line.length > maxRestaurantLine)) {
        return 'A line of the $what is at most $maxRestaurantLine characters.';
      }
    }
    return null;
  }

  Future<void> _save() async {
    final typed = _typed;
    final problem = _problem(typed);
    if (problem != null) {
      setState(() => _message = problem);
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final saved = await widget.api.saveRestaurantDetails(widget.token, typed);
      if (mounted) Navigator.of(context).pop(saved);
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = switch (err.status) {
          null => 'No hub answered, so it is not saved.',
          401 => 'The PIN has run out. Go back and open Location again.',
          403 => 'Only a manager or an owner sets the restaurant\'s details.',
          _ => err.detail?['message'] as String? ?? err.message,
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final kept = _kept;
    final changes = _changes;
    final quiet = theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant);
    return SaveBarScaffold(
      appBar: AppBar(title: const Text('Restaurant details')),
      changed: changes > 0,
      onSave: _busy ? null : _save,
      saveKey: const ValueKey('restaurant-save'),
      waiting: '$changes ${changes == 1 ? 'detail' : 'details'} not saved',
      problems: [if (_message != null) (about: null, text: _message!)],
      unsaved: 'Your changes to the restaurant\'s details are not saved.',
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: kept == null
              ? Center(
                  child: _unread == null
                      ? const ExpressiveLoadingIndicator()
                      : Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'The restaurant\'s details could not be read: $_unread.',
                                key: const ValueKey('restaurant-unread'),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 12),
                              OutlinedButton(onPressed: _read, child: const Text('Try again')),
                            ],
                          ),
                        ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  children: [
                    Text(
                      'A bill prints the name, the address and the phone number at its top. The fax number, '
                      'the email address, the website and the hours print where a layout turns them on '
                      '(Ticket and bill layouts). An empty box prints nothing.',
                      key: const ValueKey('restaurant-intro'),
                      style: quiet,
                    ),
                    // The lines once typed under The bill, carried over: said from the start, so nothing
                    // comes or goes while a box is typed in.
                    if (!kept.saved && !kept.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'The name and the address here are the lines that were typed at the top of the bill. '
                          'A phone number among them belongs in its own box.',
                          key: const ValueKey('restaurant-carried'),
                          style: quiet,
                        ),
                      ),
                    const SizedBox(height: 16),
                    _box('restaurant-name', _name, 'Name', capitals: TextCapitalization.words),
                    _box(
                      'restaurant-address',
                      _address,
                      'Address',
                      lines: true,
                      hint: 'Street\nTown, state and ZIP',
                      keyboard: TextInputType.streetAddress,
                      capitals: TextCapitalization.words,
                    ),
                    _box('restaurant-phone', _phone, 'Phone', keyboard: TextInputType.phone),
                    _box('restaurant-fax', _fax, 'Fax', keyboard: TextInputType.phone),
                    _box('restaurant-email', _email, 'Email', keyboard: TextInputType.emailAddress),
                    _box('restaurant-website', _website, 'Website', keyboard: TextInputType.url),
                    _box(
                      'restaurant-hours',
                      _hours,
                      'Hours',
                      lines: true,
                      hint: 'Mon-Thu 11:30 AM - 9:30 PM\nFri-Sat 11:30 AM - 10:30 PM',
                      last: true,
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  /// One detail's box. A box of [lines] takes one line of the paper for each line typed in it.
  Widget _box(
    String key,
    TextEditingController box,
    String label, {
    bool lines = false,
    bool last = false,
    String? hint,
    TextInputType? keyboard,
    TextCapitalization capitals = TextCapitalization.none,
  }) => Padding(
    padding: EdgeInsets.only(bottom: last ? 0 : 14),
    child: TextField(
      key: ValueKey(key),
      controller: box,
      enabled: !_busy,
      minLines: lines ? 2 : 1,
      maxLines: lines ? maxRestaurantLines : 1,
      keyboardType: lines ? TextInputType.multiline : keyboard,
      textInputAction: lines ? TextInputAction.newline : TextInputAction.next,
      textCapitalization: capitals,
      autocorrect: false,
      // (a line of the paper holds no more: a one-line box stops there, so nothing is said under it)
      inputFormatters: [if (!lines) LengthLimitingTextInputFormatter(maxRestaurantLine)],
      decoration: InputDecoration(
        labelText: label,
        alignLabelWithHint: lines,
        hintText: hint,
        // (a line that is always there, so that no box moves: docs/nothing-shifts.md, "Under a box")
        helperText: lines ? 'One line each, as it is to print.' : null,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
      // (the bar counts what differs; what it says of the last save stays until the next one)
      onChanged: (_) => setState(() {}),
    ),
  );
}
