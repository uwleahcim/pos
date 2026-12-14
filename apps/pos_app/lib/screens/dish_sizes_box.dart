import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../menu_admin.dart';
import 'compact.dart';
import 'expressive.dart';
import 'menu_costs.dart';

/// A box of Dishes sold that types one amount for each size the menu has of a dish: what the size costs to
/// make (`dish_cost_dialog.dart`) or what it sells for (`dish_price_dialog.dart`). Either goes the same way.
/// The menu is read as the box opens, a line stands for each size with the row the page of every cost has
/// ([CostRow]), and Save is the menu editor's own save of the sizes typed in and nothing else: the hub
/// holds it to the same rules, writes it in the menu's history under the manager's name, and refuses it
/// where somebody saved the menu meanwhile. What the two differ in is said by their states
/// ([DishSizesBoxState]).
abstract class DishSizesBox extends StatefulWidget {
  const DishSizesBox({
    super.key,
    required this.api,
    required this.token,
    required this.dish,
    required this.name,
    this.held,
    this.typed,
    this.soldIn = const [],
  });

  final PosApi api;

  /// A manager's session: the hub takes the menu from nobody who may not edit it.
  final String token;

  /// The dish's code on the menu, and its name.
  final String dish;
  final String name;

  /// The food cost the dish is held to, whole percent: its own, its category's, else the restaurant's. Null
  /// where nothing is aimed for: no line then says what price would meet it.
  final int? held;

  /// What the boxes hold as they come, by size, where that is not what the menu says: what was typed before
  /// the hub asked for a manager's PIN again.
  final Map<String, String?>? typed;

  /// The sizes the dish is known to have before the menu is read, by name: the sizes it sold in. The box
  /// keeps the room of a line for each while it reads (of one line where there is none), so it stands as it
  /// stood once the lines are there.
  final List<String> soldIn;

  /// What the line under the boxes says where somebody saved the menu while the box was open.
  static const stale = 'Somebody saved the menu meanwhile. It is read again: look, then save once more.';

  static const reading = 'Reading the menu';
  static const gone = 'The menu has no such dish any more.';
  static const noHub = 'No hub answered, so the menu is not read.';
}

/// What a [DishSizesBox] does, whichever amount it types: it reads the menu, lays out the lines, keeps the
/// room of everything that comes later, and saves. The members without a body are what the two boxes differ
/// in.
abstract class DishSizesBoxState<W extends DishSizesBox> extends State<W> {
  /// The menu as the hub had it when the box read it, the dish and its sizes; nothing until then.
  MenuCatalog? catalog;
  Map<String, dynamic>? item;
  List<Map<String, dynamic>> sizes = const [];

  /// What the menu said for each size as it was read, by size: before anything typed stood in its box.
  final was = <String, String?>{};

  /// Why there are no boxes (the menu was not read, or has no such dish), and whether asking again may help.
  String? _trouble;
  bool _again = false;

  /// What each box holds since it was typed in, by size: an amount or not.
  final _texts = <String, String>{};

  String? _wrong; // why nothing was saved
  bool _busy = false;

  /// What was typed before the menu was last asked for, by size: it stands in its boxes once the menu is read.
  late Map<String, String?>? _keep = widget.typed;

  /// What every key in the box begins with: "dish-cost".
  String get keys;

  /// What the box is called, what it says under the dish's name, and what the line under the boxes says
  /// while nothing is wrong ([says]) and where Save was pressed over a box that holds no amount ([noAmount]).
  String get title;
  String get about;
  String get says;
  String get noAmount;

  /// What of a size the boxes hold ("cost"), what an empty box says it is for, what was typed as the menu
  /// keeps it ([notAnAmount] for what is not kept), and what the line beside a box says of that.
  String get field;
  String get hint;
  Object? reads(String typed);
  String get bad;

  /// Whether what a box holds is selected as the box is entered, so that typing takes its place.
  bool get selects => false;

  /// Why a dish the menu has gets no boxes all the same; nothing where it gets them.
  String? unfit(MenuCatalog catalog, Map<String, dynamic> item);

  /// What the line of a size says after its name, what it says beside the box, what it says after that in
  /// amber of a size over the food cost the dish is held to (null where no line is held to one), and the
  /// longest that line can come to say, which it keeps room for from the start. They are asked of [toCome]
  /// too, before the menu is read.
  String priceWords(Map<String, dynamic> size);
  String leaves(Map<String, dynamic> size);
  String Function(Map<String, dynamic> size)? get meets;
  String longest(Map<String, dynamic> size);

  /// Other sentences that line can come to say, which may break into more lines than [longest] where the
  /// box is narrow: room is kept for the tallest.
  List<String> alsoLong(Map<String, dynamic> size) => const [];

  /// What the line of a size says over that one of an amount that waits for its day ("$10.95 waits for Fri,
  /// Jan 1, 2027"; docs/prices-ahead.md, "What waits, where a price is typed"); nothing where none does,
  /// and of what waits for nothing here (a cost). [waitsToCome] is what those lines will say, known before
  /// the menu is read: the box keeps their room while it reads, so it stands as it stood once they are there.
  String waits(Map<String, dynamic> size) => '';
  List<String> get waitsToCome => const [];

  /// What the box closes with once the hub kept what was typed, and where the hub took the session for no
  /// manager's ([typed] is what was typed, by size: whoever opened the box asks for a manager's PIN and
  /// opens it again holding that).
  Object saved();
  Object noManager(Map<String, String?> typed);

  @override
  void initState() {
    super.initState();
    _read();
  }

  bool get _anyBad => _texts.values.any((text) => identical(reads(text), notAnAmount));

  /// What was typed here that the menu did not say, by size.
  Map<String, String?> get _typed => {
    for (final size in sizes)
      if (catalog!.isChanged('variant', size['id'] as String)) size['id'] as String: size[field]?.toString(),
  };

  /// Reads the menu. [typed] is what was typed since the last read, which stands in its boxes again.
  /// [quietly] leaves the boxes where they are meanwhile: for a second read, after the hub said the menu had
  /// changed. Whether the box is still there after it: not where the hub took the session for no manager's.
  Future<bool> _read({Map<String, String?>? typed, bool quietly = false}) async {
    if (typed != null) _keep = typed;
    final keep = _keep;
    if (!quietly && (catalog != null || _trouble != null)) {
      setState(() {
        catalog = null;
        _trouble = null;
      });
    }
    try {
      final read = MenuCatalog.fromJson(await widget.api.adminMenu(widget.token));
      if (!mounted) return false;
      final dish = read.get('item', widget.dish);
      final its = dish == null ? const <Map<String, dynamic>>[] : read.variantsOf(widget.dish);
      was.clear();
      for (final size in its) {
        was[size['id'] as String] = size[field]?.toString();
        if (keep?.containsKey(size['id']) ?? false) size[field] = keep![size['id']];
      }
      setState(() {
        catalog = read;
        item = dish;
        sizes = its;
        _texts.clear();
        _again = false;
        _trouble = its.isEmpty ? DishSizesBox.gone : unfit(read, dish!);
      });
    } on ApiException catch (err) {
      if (!mounted) return false;
      // (the session is no manager's, or its hour is over: whoever opened the box asks for the PIN)
      if (err.status == 401 || err.status == 403) {
        Navigator.of(context).pop<Object>(noManager(keep ?? const <String, String?>{}));
        return false;
      }
      setState(() {
        catalog = null;
        _again = true;
        _trouble = err.status == null ? DishSizesBox.noHub : 'The hub did not say the menu: ${err.message}';
      });
    }
    return true;
  }

  Future<void> _save() async {
    final read = catalog;
    if (read == null || _trouble != null) return;
    if (_anyBad) {
      setState(() => _wrong = noAmount);
      return;
    }
    final changes = read.changes();
    if (changes.isEmpty) return Navigator.of(context).pop(); // nothing was typed, so there is nothing to keep
    setState(() {
      _busy = true;
      _wrong = null;
    });
    try {
      await widget.api.saveMenu(widget.token, changes, revision: read.revision);
      if (!mounted) return;
      Navigator.of(context).pop<Object>(saved());
    } on ApiException catch (err) {
      if (!mounted) return;
      final typed = _typed;
      if (err.status == 401 || err.status == 403) return Navigator.of(context).pop<Object>(noManager(typed));
      if (err.status == 409) {
        // Somebody saved the menu since the box read it. It is read again, with what was typed in its boxes:
        // a size somebody else changed meanwhile says what they typed, unless something was typed for it here.
        if (!await _read(typed: typed, quietly: true) || !mounted) return;
        setState(() {
          _busy = false;
          if (_trouble == null) _wrong = DishSizesBox.stale;
        });
        return;
      }
      final mistakes = problemsFrom(err.detail?['errors']);
      setState(() {
        _busy = false;
        _wrong = err.status == null
            ? 'No hub answered, so it is not saved'
            : mistakes.isNotEmpty
            ? 'Not saved. The menu has a mistake: ${mistakes.first.message}'
            : 'Not saved: ${err.detail?['message'] as String? ?? err.message}';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodySmall!;
    final boxes = catalog != null && _trouble == null;
    final meets = this.meets;
    // (as wide as the box is on this screen: what stands in it is that wide too)
    final wide = math.min(
      adaptiveDialogWidth(context, compactWidth: 340, mediumWidth: 460, expandedWidth: 520),
      MediaQuery.sizeOf(context).width - 2 * (16 + 20),
    );
    return AlertDialog(
      title: Text(title),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      content: SizedBox(
        width: wide,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.name,
                key: ValueKey('$keys-name'),
                style: theme.textTheme.titleSmall,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 6),
              Text(
                about,
                key: ValueKey('$keys-about'),
                style: small.copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              if (!boxes)
                // The menu is being read, or was not. The room of the lines to come is kept meanwhile, as many
                // as the dish is known to have sizes, so the box stands as it stood once they are there.
                Stack(
                  children: [
                    ExcludeFocus(
                      child: Visibility(
                        visible: false,
                        maintainSize: true,
                        maintainAnimation: true,
                        maintainState: true,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final (line, name) in (widget.soldIn.isEmpty ? _oneSize : widget.soldIn).indexed)
                              CostRow(
                                row: toCome,
                                boxKey: ValueKey('$keys-room/$line'),
                                saidKey: ValueKey('$keys-room-leaves/$line'),
                                name: null,
                                struck: false,
                                what: name,
                                price: priceWords(toCome),
                                leaves: (size) => '',
                                meets: meets == null ? null : (size) => '',
                                longest: longest(toCome),
                                alsoLong: alsoLong(toCome),
                                waits: line < waitsToCome.length ? waitsToCome[line] : '',
                                wide: false,
                                inset: 0,
                                field: field,
                                hint: hint,
                                reads: reads,
                                bad: bad,
                                onChanged: () {},
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (_trouble case final trouble?)
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Text(
                              trouble,
                              key: ValueKey('$keys-trouble'),
                              style: theme.textTheme.bodyMedium?.copyWith(color: scheme.error),
                            ),
                          ),
                          if (_again)
                            TextButton(
                              key: ValueKey('$keys-again'),
                              onPressed: () => _read(),
                              child: const Text('Read it again'),
                            ),
                        ],
                      )
                    else
                      Positioned.fill(
                        key: ValueKey('$keys-reading'),
                        child: const Row(
                          children: [
                            SizedBox(width: 32, height: 32, child: ExpressiveLoadingIndicator()),
                            SizedBox(width: 12),
                            Expanded(child: Text(DishSizesBox.reading)),
                          ],
                        ),
                      ),
                  ],
                )
              else
                for (final (index, size) in sizes.indexed)
                  CostRow(
                    key: ValueKey('$keys-row/${size['id']}'),
                    row: size,
                    boxKey: ValueKey('$keys-box/${size['id']}'),
                    saidKey: ValueKey('$keys-leaves/${size['id']}'),
                    name: null, // (the dish's name stands over its sizes)
                    struck: false,
                    what: nameOf(size) + (size['active'] == false ? ' (off sale)' : ''),
                    price: priceWords(size),
                    leaves: leaves,
                    // over the food cost the dish is held to: the price that would meet it, after what it leaves
                    meets: meets,
                    longest: longest(size),
                    alsoLong: alsoLong(size),
                    // an amount that waits for its day, said over what the one in the box leaves
                    waits: waits(size),
                    waitsKey: ValueKey('$keys-waits/${size['id']}'),
                    wide: false,
                    inset: 0,
                    autofocus: index == 0,
                    field: field,
                    hint: hint,
                    reads: reads,
                    bad: bad,
                    selects: selects,
                    onChanged: () {},
                    onText: (text) {
                      _texts[size['id'] as String] = text;
                      // (the same room, words or none: nothing moves as the mistake is typed over)
                      if (_wrong == noAmount && !_anyBad) setState(() => _wrong = null);
                    },
                  ),
              // What is wrong, or what the box has to say of itself. The room of the longest of its own
              // sentences from the start, so the buttons under it stay where they are whichever it says. What
              // the hub said stays until Save is pressed again.
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: [
                      for (final words in [says, noAmount, DishSizesBox.stale]) _tall(context, words, small, wide),
                    ].reduce(math.max),
                  ),
                  child: Text(
                    _wrong ?? (boxes ? says : ''),
                    key: ValueKey('$keys-said'),
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: small.copyWith(color: _wrong == null ? scheme.onSurfaceVariant : scheme.error),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(key: ValueKey('$keys-save'), onPressed: _busy || !boxes ? null : _save, child: const Text('Save')),
      ],
    );
  }
}

/// A size as a box takes one to be before the menu is read: the room its line is given is that of a size
/// at a price of the usual length.
const toCome = <String, dynamic>{'id': '', 'base_price': '10.00', 'cost': null};

/// The sizes of a dish that is not known to have several, for the room that is kept: one, with a name of the
/// usual length. Nobody reads it.
const _oneSize = ['Regular'];

/// How tall [words] stand in [style] where they have [wide] to stand in, at the size of type the device is
/// set to: the room kept for a line that says one of several sentences.
double _tall(BuildContext context, String words, TextStyle style, double wide) {
  final painter = TextPainter(
    text: TextSpan(text: words, style: style),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
  )..layout(maxWidth: wide);
  final tall = painter.height;
  painter.dispose();
  return tall;
}
