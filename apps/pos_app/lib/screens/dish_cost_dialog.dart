import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../menu_admin.dart';
import 'compact.dart';
import 'expressive.dart';
import 'menu_costs.dart';
import 'menu_editor.dart' show asksPrice, leavesOfAPriceTyped, leavesWords, longestLeavesWords, meetsAimWords;

/// What [DishCostDialog] closes with once the hub kept what was typed: how many sizes the dish has on the
/// menu, how many of them say a cost now, and where the dish has one size, what that costs ([only]; null
/// where its box was emptied).
typedef DishCostSaved = ({int sizes, int costed, String? only});

/// What it closes with where the hub took the session for no manager's (the hour ran out, or the session was
/// never one): nothing is saved, and whoever opened the box asks for a manager's PIN and opens it again
/// holding the [costs] that were typed, by size, so nobody types them twice.
typedef DishCostNoManager = ({Map<String, String?> costs});

/// What one dish costs to make, typed from under the dish in Dishes sold (docs/cost-per-dish.md, "A dish's
/// cost from Dishes sold"): a line for each size the menu has of it, with the box the page of every cost
/// has ([CostRow]), so a cost is typed into the same box wherever it is typed. The menu is read as the box
/// opens, and Save is the menu editor's own save of those sizes and nothing else: the hub holds it to the
/// same rules, writes it in the menu's history under the manager's name, and refuses it where somebody
/// saved the menu meanwhile. It changes no price and no sale.
class DishCostDialog extends StatefulWidget {
  const DishCostDialog({
    super.key,
    required this.api,
    required this.token,
    required this.dish,
    required this.name,
    this.held,
    this.costs,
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

  /// What the boxes hold as they come, by size, where that is not what the menu says ([DishCostNoManager]).
  final Map<String, String?>? costs;

  /// The sizes the dish is known to have before the menu is read, by name: the sizes it sold in. The box
  /// keeps the room of a line for each while it reads (of one line where there is none), so it stands as it
  /// stood once the lines are there.
  final List<String> soldIn;

  /// What the box is called: the name its box has in the menu editor.
  static const title = 'Cost to make';

  static const about =
      'What one of it costs you to make, in dollars and cents: the food in it, and whatever else you count. '
      'It changes no price.';

  /// What the line under the boxes says while nothing is wrong.
  static const says = 'Empty is not known: left out of the cost figures, never counted as free.';

  /// What that line says where Save was pressed over a box that holds no amount.
  static const noAmount = 'A box holds no amount. Put it right or empty it, then save.';

  /// What it says where somebody saved the menu while the box was open.
  static const stale = 'Somebody saved the menu meanwhile. It is read again: look, then save once more.';

  static const reading = 'Reading the menu';
  static const gone = 'The menu has no such dish any more.';
  static const olderHub = 'Update the hub first: it keeps no cost for a dish yet.';
  static const noHub = 'No hub answered, so the menu is not read.';

  @override
  State<DishCostDialog> createState() => _DishCostDialogState();
}

class _DishCostDialogState extends State<DishCostDialog> {
  /// The menu as the hub had it when the box read it; null until then.
  MenuCatalog? _catalog;
  Map<String, dynamic>? _item;
  List<Map<String, dynamic>> _sizes = const [];

  /// Why there are no boxes (the menu was not read, or has no such dish), and whether asking again may help.
  String? _trouble;
  bool _again = false;

  /// What each box holds since it was typed in, by size: an amount or not.
  final _texts = <String, String>{};

  String? _wrong; // why nothing was saved
  bool _busy = false;

  /// What was typed before the menu was last asked for, by size: it stands in its boxes once the menu is read.
  late Map<String, String?>? _keep = widget.costs;

  @override
  void initState() {
    super.initState();
    _read();
  }

  bool get _anyBad => _texts.values.any((text) => identical(costTyped(text), notAnAmount));

  /// The costs typed here that the menu did not say, by size.
  Map<String, String?> get _typed => {
    for (final size in _sizes)
      if (_catalog!.isChanged('variant', size['id'] as String)) size['id'] as String: size['cost']?.toString(),
  };

  /// Reads the menu. [typed] is what was typed since the last read, which stands in its boxes again.
  /// [quietly] leaves the boxes where they are meanwhile: for a second read, after the hub said the menu had
  /// changed. Whether the box is still there after it: not where the hub took the session for no manager's.
  Future<bool> _read({Map<String, String?>? typed, bool quietly = false}) async {
    if (typed != null) _keep = typed;
    final keep = _keep;
    if (!quietly && (_catalog != null || _trouble != null)) {
      setState(() {
        _catalog = null;
        _trouble = null;
      });
    }
    try {
      final catalog = MenuCatalog.fromJson(await widget.api.adminMenu(widget.token));
      if (!mounted) return false;
      final item = catalog.get('item', widget.dish);
      final sizes = item == null ? const <Map<String, dynamic>>[] : catalog.variantsOf(widget.dish);
      for (final size in sizes) {
        if (keep?.containsKey(size['id']) ?? false) size['cost'] = keep![size['id']];
      }
      setState(() {
        _catalog = catalog;
        _item = item;
        _sizes = sizes;
        _texts.clear();
        _again = false;
        _trouble = sizes.isEmpty
            ? DishCostDialog.gone
            : catalog.keepsCosts
            ? null
            : DishCostDialog.olderHub;
      });
    } on ApiException catch (err) {
      if (!mounted) return false;
      // (the session is no manager's, or its hour is over: whoever opened the box asks for the PIN)
      if (err.status == 401 || err.status == 403) {
        Navigator.of(context).pop<Object>((costs: keep ?? const <String, String?>{}));
        return false;
      }
      setState(() {
        _catalog = null;
        _again = true;
        _trouble = err.status == null ? DishCostDialog.noHub : 'The hub did not say the menu: ${err.message}';
      });
    }
    return true;
  }

  Future<void> _save() async {
    final catalog = _catalog;
    if (catalog == null || _trouble != null) return;
    if (_anyBad) {
      setState(() => _wrong = DishCostDialog.noAmount);
      return;
    }
    final changes = catalog.changes();
    if (changes.isEmpty) return Navigator.of(context).pop(); // nothing was typed, so there is nothing to keep
    setState(() {
      _busy = true;
      _wrong = null;
    });
    try {
      await widget.api.saveMenu(widget.token, changes, revision: catalog.revision);
      if (!mounted) return;
      Navigator.of(context).pop<Object>((
        sizes: _sizes.length,
        costed: _sizes.where(hasCost).length,
        only: _sizes.length == 1 ? _sizes.single['cost']?.toString() : null,
      ));
    } on ApiException catch (err) {
      if (!mounted) return;
      final typed = _typed;
      if (err.status == 401 || err.status == 403) return Navigator.of(context).pop<Object>((costs: typed));
      if (err.status == 409) {
        // Somebody saved the menu since the box read it. It is read again, with what was typed in its boxes:
        // a size somebody else costed meanwhile says their cost, unless one was typed for it here.
        if (!await _read(typed: typed, quietly: true) || !mounted) return;
        setState(() {
          _busy = false;
          if (_trouble == null) _wrong = DishCostDialog.stale;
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
    final item = _item;
    final asks = item != null && asksPrice(item);
    final held = widget.held;
    final boxes = _catalog != null && _trouble == null;
    // (as wide as the box is on this screen: what stands in it is that wide too)
    final wide = math.min(
      adaptiveDialogWidth(context, compactWidth: 340, mediumWidth: 460, expandedWidth: 520),
      MediaQuery.sizeOf(context).width - 2 * (16 + 20),
    );
    return AlertDialog(
      title: const Text(DishCostDialog.title),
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
                key: const ValueKey('dish-cost-name'),
                style: theme.textTheme.titleSmall,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 6),
              Text(
                DishCostDialog.about,
                key: const ValueKey('dish-cost-about'),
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
                                row: _toCome,
                                boxKey: ValueKey('dish-cost-room/$line'),
                                saidKey: ValueKey('dish-cost-room-leaves/$line'),
                                name: null,
                                struck: false,
                                what: name,
                                price: '\$${_toCome['base_price']}',
                                leaves: (size) => '',
                                meets: held == null ? null : (size) => '',
                                longest: held == null ? notAnAmountWords : longestLeavesWords(_toCome, held),
                                wide: false,
                                inset: 0,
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
                              key: const ValueKey('dish-cost-trouble'),
                              style: theme.textTheme.bodyMedium?.copyWith(color: scheme.error),
                            ),
                          ),
                          if (_again)
                            TextButton(
                              key: const ValueKey('dish-cost-again'),
                              onPressed: () => _read(),
                              child: const Text('Read it again'),
                            ),
                        ],
                      )
                    else
                      const Positioned.fill(
                        key: ValueKey('dish-cost-reading'),
                        child: Row(
                          children: [
                            SizedBox(width: 32, height: 32, child: ExpressiveLoadingIndicator()),
                            SizedBox(width: 12),
                            Expanded(child: Text(DishCostDialog.reading)),
                          ],
                        ),
                      ),
                  ],
                )
              else
                for (final (index, size) in _sizes.indexed)
                  CostRow(
                    key: ValueKey('dish-cost-row/${size['id']}'),
                    row: size,
                    boxKey: ValueKey('dish-cost-box/${size['id']}'),
                    saidKey: ValueKey('dish-cost-leaves/${size['id']}'),
                    name: null, // (the dish's name stands over its sizes)
                    struck: false,
                    what: nameOf(size) + (size['active'] == false ? ' (off sale)' : ''),
                    price: asks ? 'price typed when rung' : '\$${size['base_price']}',
                    leaves: (size) => leavesWords(size, asks: asks),
                    // over the food cost the dish is held to: the price that would meet it, after what it leaves
                    meets: held == null || asks ? null : (size) => meetsAimWords(size, held),
                    longest: asks
                        ? leavesOfAPriceTyped
                        : held == null
                        ? notAnAmountWords
                        : longestLeavesWords(size, held),
                    wide: false,
                    inset: 0,
                    autofocus: index == 0,
                    onChanged: () {},
                    onText: (text) {
                      _texts[size['id'] as String] = text;
                      // (the same room, words or none: nothing moves as the mistake is typed over)
                      if (_wrong == DishCostDialog.noAmount && !_anyBad) setState(() => _wrong = null);
                    },
                  ),
              // What is wrong, or what an empty box means. The room of the longest of its own sentences from the
              // start, so the buttons under it stay where they are whichever it says. What the hub said stays
              // until Save is pressed again.
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: [
                      for (final words in const [DishCostDialog.says, DishCostDialog.noAmount, DishCostDialog.stale])
                        _tall(context, words, small, wide),
                    ].reduce(math.max),
                  ),
                  child: Text(
                    _wrong ?? (boxes ? DishCostDialog.says : ''),
                    key: const ValueKey('dish-cost-said'),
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
        FilledButton(
          key: const ValueKey('dish-cost-save'),
          onPressed: _busy || !boxes ? null : _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// A size as the box takes one to be before the menu is read: the room its line is given is that of a size
/// at a price of the usual length.
const _toCome = <String, dynamic>{'id': '', 'base_price': '10.00', 'cost': null};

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
