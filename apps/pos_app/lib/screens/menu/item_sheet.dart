part of '../menu_panel.dart';

/// Size, choices, quantity and a note for one dish, with the backend's price shown as they change.
/// With [initial] it reopens a line already on the order, to change it.
class ItemSheet extends StatefulWidget {
  const ItemSheet({
    super.key,
    required this.api,
    required this.entry,
    this.initial,
    this.warning,
    this.onEightySix,
    this.by,
  });

  final PosApi api;
  final MenuEntry entry;
  final ChosenLine? initial;

  /// Shown above the buttons, e.g. that changing a fired dish voids it.
  final String? warning;
  final VoidCallback? onEightySix;

  /// Who is at the screen, by name: the 86 board says who marked a choice that is held here.
  final String? by;

  @override
  State<ItemSheet> createState() => _ItemSheetState();
}

class _ItemSheetState extends State<ItemSheet> with _HearsMarks {
  @override
  PosApi get _hub => widget.api;

  ItemDetail? _detail;
  late List<VariantOffer> _sizes = widget.entry.variants;
  late final LineRequest _request;
  LineRequest? _opened; // a line reopened: how it was made before anything was tapped here
  Priced? _priced;
  late int _qty = widget.initial?.qty ?? 1;
  late final _note = TextEditingController(text: widget.initial?.note ?? '');

  /// The location's one-tap notes, as last read: the buttons over the note. Read again as the sheet opens.
  late List<String> _kitchenNotes = widget.api.kitchenNotesKnown;

  /// What is typed for a dish that asks: its price, and what it is for an off-menu dish. A line reopened
  /// comes with what was typed for it.
  late final _typedName = TextEditingController(text: _request.name ?? '');
  late final _typedPrice = TextEditingController(text: _request.price ?? '');
  Timer? _debounce;
  String? _error;

  /// What the sheet said of a dish that could not be read, kept while the dish is asked for again: the
  /// sheet stays as tall as it was with those words, and nothing moves under the finger that pressed.
  String? _saidBefore;

  /// What the hub said when it would not price the dish as it stands (`notRead`); null once it does. The
  /// sheet says it under the total, and nothing is added at the price of what was picked before.
  String? _priceNotRead;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    if (initial != null) {
      _request = initial.request.copy();
    } else {
      final first = widget.entry.variants.firstWhere((v) => v.available, orElse: () => widget.entry.variants.first);
      _request = LineRequest(variantId: first.variantId, entryId: widget.entry.entryId);
    }
    _load();
    unawaited(_readKitchenNotes());
  }

  Future<void> _readKitchenNotes() async {
    try {
      final read = await widget.api.kitchenNotes();
      final notes = read?.notes ?? const <String>[];
      if (mounted && !listEquals(notes, _kitchenNotes)) setState(() => _kitchenNotes = notes);
    } on ApiException {
      // nothing answers and nothing was saved: the note is typed, as before
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _note.dispose();
    _typedName.dispose();
    _typedPrice.dispose();
    super.dispose();
  }

  /// Everything the dish asks to be typed is there: nothing for a dish with a price of its own.
  bool get _typed =>
      !widget.entry.asksPrice || (_request.price != null && (!widget.entry.asksName || _request.name != null));

  /// Takes what the two boxes hold into the request: a price the hub would take, a name with something in it.
  void _readTyped() {
    final name = _typedName.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    setState(() {
      _request.price = typedPrice(_typedPrice.text);
      _request.name = widget.entry.asksName && name.isNotEmpty ? name : null;
    });
    _reprice();
  }

  Future<void> _load() async {
    try {
      final entryId = widget.entry.entryId.isEmpty ? null : widget.entry.entryId;
      final detail = await widget.api.item(widget.entry.item, entryId: entryId);
      if (widget.initial == null) {
        fillDefaults(detail.groups, _request);
      } else {
        _fillInside(detail.groups, _request); // a line reopened: the dishes it chose come with their defaults
        _opened = _request.copy();
      }
      if (mounted) setState(() => _detail = detail);
      _reprice();
    } on ApiException catch (err) {
      if (mounted) setState(() => _error = notRead(err, 'This dish'));
    }
  }

  @override
  void _stand(Map<String, bool> onSale) {
    final detail = _detail;
    setState(() {
      _sizes = [for (final size in _sizes) markedSize(size, onSale)];
      if (detail != null) _detail = markedDish(detail, onSale);
    });
    if (detail != null) _reprice(); // (one that is still on its way comes marked, and is priced then)
  }

  void _reprice() {
    _debounce?.cancel();
    if (!_typed) {
      // nothing to ask the hub yet: it would only say that the price is missing, which the empty box says
      if (_priced != null || _priceNotRead != null) {
        setState(() {
          _priced = null;
          _priceNotRead = null;
        });
      }
      return;
    }
    final asked = _request.copy();
    _debounce = Timer(const Duration(milliseconds: 150), () async {
      try {
        final priced = await widget.api.price(_request);
        // an answer for a price typed over since is not this dish's price
        if (mounted && asked.price == _request.price && _typed) {
          setState(() {
            _priced = priced;
            _priceNotRead = null;
          });
        }
      } on ApiException catch (err) {
        if (!mounted || !_typed) return;
        if (err.status == null) {
          // No backend answers (ADR 6): the menu's own prices, marked estimated, so the dish still goes on.
          setState(() {
            _priced = localPrice(_lineName, widget.entry.variants, _detail, _request);
            _priceNotRead = null;
          });
        } else {
          // The hub answered and would not price it. It was kept to itself, and Add still stood at the
          // price of what was picked before: now it is said, and there is no price to add at.
          setState(() {
            _priced = null;
            _priceNotRead = notRead(err, 'The price');
          });
        }
      }
    });
  }

  /// The defaults of every chosen dish that has no choices on it yet, down through the levels.
  void _fillInside(List<GroupDetail> groups, Choices choices) {
    for (final g in groups) {
      for (final o in g.options) {
        if (o.groups.isEmpty || !choices.picked(g.groupId, o.optionId)) continue;
        final inside = choices.inside(o.optionId);
        if (inside.selections.isEmpty) fillDefaults(o.groups, inside);
        _fillInside(o.groups, inside);
      }
    }
  }

  /// The choices that differ from the menu's defaults, as the check lists them, each with its price; a
  /// marked choice is listed with its word even when it is the default ("No white rice"), and a choice left
  /// off ("no") is free, as the backend makes it. The choices on a chosen dish follow it one level deeper.
  List<CheckModifier> get _picked => pickedModifiers(_detail?.groups ?? const <GroupDetail>[], _request);

  String get _lineName {
    final typed = _request.name;
    if (widget.entry.asksName && typed != null) return typed; // an off-menu dish is called what was typed
    final variant = widget.entry.variants.firstWhere((v) => v.variantId == _request.variantId);
    return widget.entry.variants.length > 1 ? '${widget.entry.name} (${variant.name})' : widget.entry.name;
  }

  /// The same in Chinese, for the check of a person who reads the names that way; null where the menu has
  /// no Chinese name for the dish, and for a dish whose name was typed.
  String? get _zhLineName {
    final entry = widget.entry;
    if (entry.asksName && _request.name != null) return null;
    if (namesShown(entry.name, entry.secondName, chineseFirst: true).$2 == null) return null;
    final variant = entry.variants.firstWhere((v) => v.variantId == _request.variantId);
    return entry.variants.length > 1 ? '${entry.secondName} (${variant.name})' : entry.secondName;
  }

  /// A line reopened with something on it that was sold out since: it is on the check and the kitchen makes it, so
  /// made the same way, and no more of it, it stands at the price it was sold at. Its note can change, and how many
  /// of it there are can go down; the hub takes both (docs/eighty-six.md). Null where it cannot: then it is what
  /// the hub says of it ([_priced]).
  Priced? get _stands {
    final priced = _priced, line = widget.initial, opened = _opened;
    final was = line?.unitPrice;
    if (priced == null || priced.ok || was == null || opened == null) return null;
    if (_qty > line!.qty || !sameDish(opened, _request)) return null;
    return Priced(name: priced.name, unitPrice: was, problems: const [], taxClass: priced.taxClass);
  }

  /// The line as it stands, handed back to whoever opened the sheet; nothing while it cannot be sold.
  void _done() {
    final stands = _stands;
    final priced = stands ?? _priced;
    if (priced == null || !priced.ok || !_typed) return;
    Navigator.of(context).pop(
      ChosenLine(
        name: _lineName,
        zhName: _zhLineName,
        request: stands == null ? _request : widget.initial!.request,
        qty: _qty,
        note: _note.text.trim(),
        unitPrice: priced.unitPrice,
        modifiers: _picked,
        itemId: widget.entry.item,
        taxClass: priced.taxClass ?? _detail?.taxClass ?? widget.entry.taxClass,
        course: widget.entry.course ?? _detail?.course,
      ),
    );
  }

  /// The boxes of a dish that asks: what it is (an off-menu dish only) and its price. Side by side where
  /// the sheet is wide enough for a name to be read in its box; on a phone the name has the sheet's width
  /// and the price goes under it.
  Widget _typedBoxes() {
    final entry = widget.entry;
    final said = _typedPrice.text.trim();
    final name = TextField(
      key: const ValueKey('typed-name'),
      controller: _typedName,
      autofocus: widget.initial == null,
      maxLength: typedNameMax,
      textCapitalization: TextCapitalization.sentences,
      textInputAction: TextInputAction.next,
      decoration: const InputDecoration(labelText: 'What is it', isDense: true, counterText: ''),
      onChanged: (_) => _readTyped(),
    );
    final price = TextField(
      key: const ValueKey('typed-price'),
      controller: _typedPrice,
      autofocus: widget.initial == null && !entry.asksName,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
      textInputAction: TextInputAction.done,
      // Said only once something is typed that is no price: an empty box says it by itself. And said on the
      // box's own edge, in place of its label: a line under the box would push the choices under it down
      // and pull them up again with the next digit (docs/nothing-shifts.md, "Under a box").
      decoration: const InputDecoration(
        labelText: 'Price',
        prefixText: '\$ ',
        isDense: true,
      ).saying(said.isNotEmpty && _request.price == null ? 'Price, like 18.50' : null),
      onChanged: (_) => _readTyped(),
      onSubmitted: (_) => _done(),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: LayoutBuilder(
        builder: (context, box) {
          if (!entry.asksName) return SizedBox(width: 160, child: price);
          if (box.maxWidth < 340) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                name,
                const SizedBox(height: 10),
                SizedBox(width: 160, child: price),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: name),
              const SizedBox(width: 10),
              SizedBox(width: 116, child: price),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final detail = _detail;
    final priced = _stands ?? _priced;
    final total = priced == null ? null : money(cents(priced.unitPrice) * _qty);
    final (name, second) = namesShown(
      widget.entry.name,
      widget.entry.secondName,
      chineseFirst: DishLanguage.chineseOf(context),
    );
    // A dish the hub could not give: said the house way, with the way out under it (docs/one-look.md). It
    // was a line of the program's words, and the only way on was to close the sheet and tap the dish again.
    Widget notReadLook(String words, {Key? key}) => NotRead(
      key: key,
      words: words,
      snug: true,
      onAgain: () {
        setState(() {
          _saidBefore = _error;
          _error = null; // reading again, and it shows
        });
        unawaited(_load());
      },
    );
    return AlertDialog(
      insetPadding: boxInset(context, vertical: 20),
      titlePadding: boxTitle(context),
      contentPadding: boxInside(context),
      title: Text(second == null ? name : '$name  $second'),
      content: SizedBox(
        width: adaptiveDialogWidth(context, compactWidth: 380, mediumWidth: 500, expandedWidth: 540),
        child: detail == null
            ? (_error != null
                  ? notReadLook(_error!, key: const ValueKey('dish-away'))
                  : _saidBefore == null
                  ? const Center(heightFactor: 2, child: ExpressiveLoadingIndicator())
                  // Asked for again: the reading mark, in a sheet as tall as the words it stands in for. The
                  // words keep their room and nothing else: not seen, not read out, not pressed.
                  : Stack(
                      alignment: Alignment.center,
                      children: [
                        Visibility(
                          visible: false,
                          maintainSize: true,
                          maintainAnimation: true,
                          maintainState: true,
                          child: notReadLook(_saidBefore!),
                        ),
                        const ExpressiveLoadingIndicator(),
                      ],
                    ))
            : SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.entry.asksPrice) _typedBoxes(),
                    if (widget.entry.variants.length > 1) ...[
                      Text('Size', style: theme.textTheme.titleSmall),
                      const SizedBox(height: 6),
                      ChoiceGrid(
                        children: [
                          for (final v in _sizes)
                            ChoiceTile(
                              key: ValueKey('size:${v.variantId}'),
                              groupLabel: sizeLabel(v),
                              name: v.name,
                              priceLabel: widget.entry.asksPrice ? null : v.price,
                              available: v.available,
                              selected: _request.variantId == v.variantId,
                              onTap: () {
                                setState(() => _request.variantId = v.variantId);
                                _reprice();
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                    ],
                    ChoicesEditor(
                      api: widget.api,
                      groups: detail.groups,
                      choices: _request,
                      kitchenNotes: _kitchenNotes,
                      by: widget.by,
                      onChanged: () {
                        setState(() {});
                        _reprice();
                      },
                      onMarked: (marks) {
                        if (mounted) _stand(marks); // (or the sheet was closed before the hub had answered)
                      },
                    ),
                    KitchenNoteChips(notes: _kitchenNotes, controller: _note),
                    TextField(
                      key: const ValueKey('line-note'),
                      controller: _note,
                      decoration: const InputDecoration(
                        labelText: 'Note to the kitchen',
                        prefixIcon: Icon(Icons.edit_note_outlined),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: scheme.outlineVariant),
                      ),
                      child: Row(
                        children: [
                          IconButton(
                            tooltip: 'One fewer',
                            onPressed: _qty > 1 ? () => setState(() => _qty--) : null,
                            icon: const Icon(Icons.remove),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Text(
                              '$_qty',
                              style: theme.textTheme.titleLarge?.copyWith(fontFeatures: PosTheme.tabular),
                            ),
                          ),
                          IconButton(
                            tooltip: 'One more',
                            onPressed: () => setState(() => _qty++),
                            icon: const Icon(Icons.add),
                          ),
                          // the total takes what the row has left: a long one (a typed price can run to
                          // thousands) is drawn smaller on a narrow phone, never off the sheet's edge
                          Expanded(
                            child: total == null
                                ? const SizedBox()
                                : Align(
                                    alignment: Alignment.centerRight,
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      alignment: Alignment.centerRight,
                                      child: Padding(
                                        padding: const EdgeInsets.only(left: 4, right: 6),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.end,
                                          children: [
                                            Text(
                                              '\$$total',
                                              style: theme.textTheme.titleLarge?.copyWith(
                                                fontWeight: FontWeight.w800,
                                                color: scheme.primary,
                                                fontFeatures: PosTheme.tabular,
                                              ),
                                            ),
                                            if (priced!.estimated)
                                              Text(
                                                'estimated',
                                                key: const ValueKey('price-estimated'),
                                                style: theme.textTheme.labelSmall?.copyWith(color: scheme.error),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                          ),
                        ],
                      ),
                    ),
                    if (priced != null && !priced.ok)
                      for (final p in priced.problems)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(p, style: TextStyle(color: scheme.error)),
                        ),
                    if (_priceNotRead != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          _priceNotRead!,
                          key: const ValueKey('price-not-read'),
                          style: TextStyle(color: scheme.error),
                        ),
                      ),
                    if (widget.warning != null)
                      Container(
                        margin: const EdgeInsets.only(top: 10),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: scheme.errorContainer.withValues(alpha: 0.6),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.warning_amber_rounded, size: 18, color: scheme.error),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(widget.warning!, style: TextStyle(color: scheme.error)),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
      ),
      actions: [
        if (widget.onEightySix != null) _EightySixButton(widget.entry.name, widget.onEightySix!),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          onPressed: priced != null && priced.ok && _typed ? _done : null,
          child: Text(widget.initial == null ? 'Add' : 'Update'),
        ),
      ],
    );
  }
}
