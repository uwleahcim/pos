part of '../menu_panel.dart';

/// Size, choices, quantity and a note for one dish, with its price shown as they change: this screen's own from the
/// menu at once, and the hub's as soon as it says it. With [initial] it reopens a line already on the order, to change
/// it.
class ItemSheet extends StatefulWidget {
  const ItemSheet({
    super.key,
    required this.api,
    required this.entry,
    this.detail,
    this.initial,
    this.warning,
    this.onEightySix,
    this.by,
  });

  final PosApi api;
  final MenuEntry entry;

  /// The dish's sizes and choices, where whoever opens the sheet has read them; read here when null.
  final ItemDetail? detail;
  final ChosenLine? initial;

  /// Shown first of all, e.g. that changing a fired dish voids it.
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
  Unread? _error;

  /// What the hub said when it would not price the dish as it stands (`notRead`); null once it does. The
  /// sheet says it under the total, and nothing is added at the price of what was picked before.
  String? _priceNotRead;

  /// Whether the total is this screen's own because no hub answered: it says so beside it.
  bool _estimated = false;

  /// Moves with every change of what is to be priced: an answer to what was asked before is not this dish's price.
  int _turn = 0;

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
    if (widget.detail case final detail?) {
      _start(detail);
    } else {
      _load();
    }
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
    _request.price = typedPrice(_typedPrice.text);
    _request.name = widget.entry.asksName && name.isNotEmpty ? name : null;
    _reprice();
  }

  Future<void> _load() async {
    try {
      final entryId = widget.entry.entryId.isEmpty ? null : widget.entry.entryId;
      final detail = await widget.api.item(widget.entry.item, entryId: entryId);
      if (mounted) setState(() => _start(detail));
    } on ApiException catch (err) {
      if (mounted) setState(() => _error = unread(err, 'This dish'));
    }
  }

  @override
  void _stand(Map<String, bool> onSale) {
    final detail = _detail;
    _sizes = [for (final size in _sizes) markedSize(size, onSale)];
    if (detail == null) return; // (one that is still on its way comes marked, and is priced then)
    _detail = markedDish(detail, onSale);
    _reprice();
  }

  /// The dish is here: with the menu's defaults, or as the line has it, and priced.
  void _start(ItemDetail detail) {
    _detail = detail;
    if (widget.initial == null) {
      fillDefaults(detail.groups, _request);
    } else {
      fillUnsaid(detail.groups, _request); // a line reopened: what it does not say is made as the dish comes
      _opened = _request.copy();
    }
    _estimated = !widget.api.connection.value.isOnline; // no hub is in reach, and it is known
    _priceHere();
    if (_typed) unawaited(_askPrice()); // at once: nobody is typing yet
  }

  /// The price as this screen has it from the menu, the moment something is picked, until the hub says its own: the
  /// total followed a tap a sixth of a second later on a good day, and two seconds later on bad Wi-Fi, with Add
  /// standing there at the price of what was picked before. None while the price is still to be typed, and none over
  /// what the hub would not price: it is asked again first.
  void _priceHere() {
    _turn += 1;
    if (!_typed) {
      _priced = null;
      _priceNotRead = null;
    } else if (_priceNotRead == null) {
      _priced = _here;
    }
  }

  /// The dish as this screen prices it, and what is wrong with it as far as this screen knows.
  Priced get _here => _asPriced(rung: widget.initial != null);

  /// Of a dish of which the last one is sold the hub's price says nothing, since it may be priced for a line that has
  /// that one; whether there is one is settled when the line arrives. With [rung] it reads here as the hub has it.
  Priced _asPriced({required bool rung}) =>
      localPrice(_lineName, _sizes, _detail, _request, allSold: widget.api.allSold, rung: rung);

  /// Something was picked or typed: priced here at once, and by the hub a moment after the last of it.
  void _reprice() {
    setState(_priceHere);
    _debounce?.cancel();
    if (_typed) _debounce = Timer(const Duration(milliseconds: 150), () => unawaited(_askPrice()));
  }

  Future<void> _askPrice() async {
    final turn = _turn;
    Priced? priced;
    ApiException? not;
    try {
      priced = await widget.api.orOnceMore(() => widget.api.price(_request));
    } on ApiException catch (err) {
      not = err;
    }
    if (!mounted || turn != _turn) return;
    setState(() {
      // No backend answers (ADR 6), or one answers in a way of its own and refuses nothing: the menu's own prices,
      // marked estimated, so the dish still goes on.
      _estimated = not != null && (not.status == null || not.message == hubUnreadable);
      // The hub answered and would not price it. It was kept to itself, and Add still stood at the price of what was
      // picked before: now it is said, and there is no price to add at.
      _priceNotRead = not == null || _estimated ? null : notRead(not, 'The price');
      _priced = _estimated ? _here : _withWhatIsOpen(priced);
    });
  }

  /// What the hub said, and with what it says is wrong what it was not told, or leaves out: of a question whose answers
  /// were all taken off it is told nothing, and it priced the platter with the six things it comes with; and that the
  /// last one is sold is not in a price ([_asPriced]), so a new dish could be added here and was refused on the check.
  /// Both stand as this screen had them a moment before. What somebody marked is the hub's to say.
  Priced? _withWhatIsOpen(Priced? priced) {
    if (priced == null) return null;
    final open = choicesMissing(_detail?.groups ?? const <GroupDetail>[], _request);
    final said = priced.problems, inAPrice = _asPriced(rung: true).problems;
    final known = [
      for (final words in _here.problems)
        if (open.contains(words) || said.contains(words) || !inAPrice.contains(words)) words,
    ];
    return Priced(
      name: priced.name,
      unitPrice: priced.unitPrice,
      taxClass: priced.taxClass,
      problems: [...known, ...said.where((words) => !known.contains(words))],
    );
  }

  /// The choices that differ from the menu's defaults, as the check lists them, each with its price; a
  /// marked choice is listed with its word even when it is the default ("No white rice"), and a choice left
  /// off ("no") is free, as the backend makes it. The choices on a chosen dish follow it one level deeper.
  List<CheckModifier> get _picked => pickedModifiers(_detail?.groups ?? const <GroupDetail>[], _request);

  String get _lineName {
    final typed = _request.name;
    if (widget.entry.asksName && typed != null) return typed; // an off-menu dish is called what was typed
    return _sized(widget.entry.name);
  }

  /// [name] with the size picked beside it, where the dish comes in several.
  String _sized(String name) {
    final sizes = widget.entry.variants;
    // (a line reopened may be of a size that has left the menu since: the hub says so when it is asked its price)
    final size = sizes.length > 1 ? sizes.where((v) => v.variantId == _request.variantId).firstOrNull : null;
    return size == null ? name : '$name (${size.name})';
  }

  /// The same in Chinese, for the check of a person who reads the names that way; null where the menu has
  /// no Chinese name for the dish, and for a dish whose name was typed.
  String? get _zhLineName {
    final entry = widget.entry;
    if (entry.asksName && _request.name != null) return null;
    if (namesShown(entry.name, entry.secondName, chineseFirst: true).$2 == null) return null;
    return _sized(entry.secondName!);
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
      // (it is typed in from the start: its label stands on its edge at once, and does not climb there as the sheet
      // comes up)
      decoration: const InputDecoration(
        labelText: 'What is it',
        isDense: true,
        counterText: '',
        floatingLabelBehavior: FloatingLabelBehavior.always,
      ),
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
        floatingLabelBehavior: FloatingLabelBehavior.always,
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

  /// How many, and what they come to: what the sheet is closed with, so it stays in view ([FootInView]).
  Widget _howMany() {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final priced = _stands ?? _priced;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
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
                child: Text('$_qty', style: theme.textTheme.titleLarge?.copyWith(fontFeatures: PosTheme.tabular)),
              ),
              IconButton(tooltip: 'One more', onPressed: () => setState(() => _qty++), icon: const Icon(Icons.add)),
              Expanded(
                child: _Total(
                  total: priced == null ? null : money(cents(priced.unitPrice) * _qty),
                  estimated: _estimated,
                  missing: priced?.problems ?? const [],
                ),
              ),
            ],
          ),
        ),
        if (_priceNotRead case final said?)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              said,
              key: const ValueKey('price-not-read'),
              style: TextStyle(color: scheme.error),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final detail = _detail;
    final priced = _stands ?? _priced;
    final (name, second) = namesShown(
      widget.entry.name,
      widget.entry.secondName,
      chineseFirst: DishLanguage.chineseOf(context),
    );
    final box = AlertDialog(
      titlePadding: boxTitle(context),
      contentPadding: boxInside(context),
      title: Text(second == null ? name : '$name  $second'),
      content: SizedBox(
        width: boxWidth,
        child: detail == null
            // A dish the hub could not give: said the house way, with the way out under it (docs/one-look.md).
            ? BoxNotRead(
                why: _error,
                saidKey: const ValueKey('dish-away'),
                onAgain: () {
                  setState(() => _error = null); // reading again, and it shows
                  unawaited(_load());
                },
              )
            : FootInView(
                foot: _howMany(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.warning case final warning?)
                      Container(
                        margin: const EdgeInsets.only(bottom: 14),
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
                              child: Text(warning, style: TextStyle(color: scheme.error)),
                            ),
                          ],
                        ),
                      ),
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
                                _request.variantId = v.variantId;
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
                      onChanged: _reprice,
                      onMarked: (marks) {
                        if (mounted) _stand(marks); // (or the sheet was closed before the hub had answered)
                      },
                    ),
                    KitchenNoteChips(notes: _kitchenNotes, controller: _note),
                    TextField(key: const ValueKey('line-note'), controller: _note, decoration: _kitchenNote),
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
    return ComesUpWhole(ready: detail != null || _error != null, child: box);
  }
}

/// What stands beside the count at the foot of a dish's sheet: the total, or what is [missing] before there is one
/// ("Choose rice"). It is as tall with the one as with the other, and with the word that the price is an estimate:
/// the sheet stands in the middle of the screen, and a line that came and went with a choice moved every button of
/// it under the finger that had just made the choice (docs/nothing-shifts.md).
class _Total extends StatelessWidget {
  const _Total({required this.total, required this.estimated, required this.missing});

  /// Null while there is no price to say.
  final String? total;
  final bool estimated;
  final List<String> missing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final sum = theme.textTheme.titleLarge?.copyWith(
      fontWeight: FontWeight.w800,
      color: scheme.primary,
      fontFeatures: PosTheme.tabular,
    );
    final small = theme.textTheme.labelSmall?.copyWith(color: scheme.error);
    final total = this.total;
    // It takes what the row has left: a long total (a typed price can run to thousands) and what is missing of a
    // dish that asks for much are drawn smaller on a narrow phone, never off the sheet's edge.
    return Padding(
      padding: const EdgeInsets.only(left: 4, right: 6),
      child: SizedBox(
        height: linesTall(context, 1, sum) + linesTall(context, 1, small),
        child: missing.isNotEmpty
            ? _WaitsFor(missing, saidKey: const ValueKey('price-waits-for'))
            : FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: total == null
                    ? const SizedBox()
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(dollars(total), style: sum),
                          if (estimated) Text('estimated', key: const ValueKey('price-estimated'), style: small),
                        ],
                      ),
              ),
      ),
    );
  }
}

/// What is [missing] of a dish before it can go on the check, a line for each ("Choose rice"), at the end of the room it
/// is given: over the button that waits for it, and smaller where there is more to say than room. Nothing where nothing
/// is missing.
class _WaitsFor extends StatelessWidget {
  const _WaitsFor(this.missing, {required this.saidKey});

  final List<String> missing;

  /// The words' own key.
  final Key saidKey;

  static TextStyle? styleOf(BuildContext context) =>
      Theme.of(context).textTheme.titleSmall?.copyWith(color: Theme.of(context).colorScheme.error);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, room) => FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerRight,
      child: missing.isEmpty
          ? const SizedBox()
          : ConstrainedBox(
              constraints: BoxConstraints(maxWidth: room.maxWidth),
              child: Text(missing.join('\n'), key: saidKey, textAlign: TextAlign.end, style: styleOf(context)),
            ),
    ),
  );
}
