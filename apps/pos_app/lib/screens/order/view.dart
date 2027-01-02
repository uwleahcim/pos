part of '../order_screen.dart';

/// What the order screen draws: the bar with its buttons, the strips under it, the menu and the check side
/// by side or one over the other, and what each of them calls when tapped.
mixin _OrderView
    on
        _OrderCore,
        _OrderSending,
        _OrderQuote,
        _OrderCustomer,
        _OrderAllergies,
        _OrderBags,
        _OrderAdjustments,
        _OrderKitchen,
        _OrderLines,
        _OrderLot,
        _OrderRounds,
        _OrderPapers,
        _OrderCheck,
        _OrderToGo,
        _OrderClosing,
        _OrderDetails,
        _OrderExit,
        _OrderOpening,
        _OrderReading {
  final _splitKey = GlobalKey(); // the check and the menu keep their state when the details come over them
  // ... and each keeps its own when a window is made narrower or wider than where they go from side by side
  // to two tabs: the category that was open stays open (docs/window-size.md)
  final _checkKey = GlobalKey();
  final _menuKey = GlobalKey();
  int _readyShown = 0; // how many dishes the bar names as ready, as drawn: the clock takes them off in time

  @override
  Widget build(BuildContext context) => RoomToType(builder: (typed) => _drawn(context, typed));

  /// The screen. Typed on in [Typed.tight] room, it is what is typed in and what that finds under the bar,
  /// and nothing else.
  Widget _drawn(BuildContext context, Typed typed) {
    final tight = typed == Typed.tight;
    final scheme = Theme.of(context).colorScheme;
    // The check as it was read or rung in here, and all this screen knows of it, which until it was read is what
    // the list of checks has of it. Its dishes and their sum are drawn from the first alone; its name, its
    // buttons and what stands over the menu from the second, so that they are there from the first frame and
    // nothing steps aside when the hub answers (docs/nothing-shifts.md, "How a screen opens").
    final order = _inPart ? null : _order, known = _known;
    // What it comes to, an estimate until a hub prices what was added here; and, for whatever takes money by it, the
    // same where its sums are known ([Check.withSums]).
    final check = order == null ? null : _checkOf(order), sums = check?.withSums;
    final open = known?.isOpen ?? true;
    final seats = _seats(known);
    final told = known?.allergies ?? const <Allergy>[];
    final ready = _readyLines(order);
    _readyShown = ready.length;
    final chinese = DishLanguage.chineseOf(context);
    // what the bar says of them under the check's name, longest first: the first that fits is said
    String readyName(Line line) {
      final name = (chinese ? line.zhName ?? _local[line.lineId]?.zhName : null) ?? line.item;
      return line.qty == 1 ? name : '${line.qty} × $name';
    }

    final readyCount = ready.fold(0, (n, line) => n + line.qty);
    final readyWords = ready.isEmpty
        ? const <String>[]
        : ['Ready: ${ready.map(readyName).join(', ')}', readyInWords(readyCount), '$readyCount ready'];
    // offered once the hub has said what the menu names (a hub older than allergies never does)
    final allergyChip = known == null || _allergens == null
        ? null
        : _AllergyChip(noted: told.isNotEmpty, bySeat: _bySeat, onTap: () => _noteAllergy(known));
    // a table's check and a bar tab take the number of a guest who left one (a walk-in earns points too)
    final guestChip = known == null || !open || known.isTakeout
        ? null
        : _GuestChip(has: _hasGuestNumber(known), onTap: () => _guestNumber(known));
    // how a to-go order leaves: the chip says it, and a tap changes it (a catering order says it on its
    // line under the bar, with the rest of its event)
    final leavingChip = known == null || !open || known.isCatering || !_asksHowItLeaves(known)
        ? null
        : _LeavingChip(delivery: known.isDelivery, onTap: () => _details.currentState?.open());
    // the bags of a to-go order (docs/bags.md), on a hub that knows of them: "Bags" until it leaves in
    // several, then a chip for each. An order already in bags shows them whatever the hub last said.
    final bags = _bags(known);
    final bagNames = known == null || bags == 0 ? const <int, String>{} : bagNamesOf(known.fields);
    final bagChips =
        known == null || !open || !takesBags(known) || (bags == 0 && !(check?.does ?? widget.api.checksDo).bags)
        ? null
        : _BagChips(
            bags: bags,
            bag: _bagNow(known),
            names: bagNames,
            onStart: () => _startBags(known),
            onBag: (bag) => _pickBag(known, bag),
            onAdd: () => _addBag(known),
            onRemove: () => _removeBag(known),
          );
    final ticket = _TicketPanel(
      order: order,
      check: check,
      notRead: _notRead,
      onAgain: () {
        setState(() => _notRead = null); // reading again, and it shows
        unawaited(_refresh());
      },
      open: open,
      bags: bags,
      bagNames: bagNames,
      // a bag's heading on the check picks the bag, as its chip on the bar does; its pencil names it
      bag: order == null || !open || bags == 0 ? null : _bagNow(order),
      onPickBag: order == null || !open ? null : (bag) => setState(() => _bag = bag),
      onNameBag: order == null || !open ? null : (bag) => _nameBag(order, bag),
      // and a course's heading picks the course, on the checks whose bar offers the courses: a table's
      course: order == null || !open || !_ofTable ? null : _course,
      onPickCourse: order == null || !open || !_ofTable ? null : (course) => setState(() => _course = course),
      allergenNames: _allergenNames,
      coursing: _coursing,
      ofTable: _ofTable,
      seats: _bySeat,
      lastAdded: _lastAdded,
      now: widget.now ?? widget.api.nowMs, // the hub's clock: "sent 6:42 PM, 23 min ago" counts from the hub's stamp
      zhNameOf: (line) => line.zhName ?? _local[line.lineId]?.zhName,
      onEdit: _edit,
      onQty: _setQty,
      onTypeQty: _typeQty,
      onComp: _compLine,
      onRemoveDiscount: _removeDiscount,
      onRemoveCharge: _removeCharge,
      onCounted: () => unawaited(_counted(order)),
      onRemoveExempt: _removeExempt,
      onBag: order == null ? null : () => _changeBag(order),
      onMove: _move,
      onLot: _lot,
      onBill: _billing ? null : _printBill,
      onBillPlace: _billPlace,
      onLabels: _labelling ? null : _printLabels,
      onSplit: _openSplit,
      // Money alone on a to-go order: a deposit on one for later before it is sent, or what is still due
      // on one the kitchen has. An order for now that was not sent is paid as it is sent ("Pay & send").
      onPay:
          order != null &&
              check != null &&
              open &&
              order.isTakeout &&
              check.lines.isNotEmpty &&
              _owing(order, sums) &&
              (order.heldCourses.isEmpty || order.forLater)
          ? () => _pay(order, sums)
          : null,
    );
    final menu = open
        ? Column(
            children: [
              // a table's seats and courses (the courses alone where the location counts no guests and has
              // no seats); a to-go order has neither, and its bar is the Allergy chip and how it leaves
              // (Pickup or Delivery); a bar tab has neither, and the way to a table instead
              if (known?.isTakeout != true || allergyChip != null || leavingChip != null || bagChips != null)
                Offstage(
                  offstage: tight,
                  child: _SeatCourseBar(
                    seated: known?.isTakeout != true,
                    bySeat: _bySeat,
                    onSeatTab: known != null && known.isTab ? () => _seatTab(known) : null,
                    allergy: allergyChip,
                    guest: guestChip,
                    leaving: leavingChip,
                    bags: bagChips,
                    allergic: {for (final a in told) a.seat ?? 0},
                    seats: seats,
                    seat: _seat,
                    course: _course,
                    courses: _coursing.active,
                    auto: _coursing.byDish,
                    onSeat: (seat) => setState(() => _seat = seat),
                    onAddSeat: () => _setSeats(known, seats + 1),
                    onRemoveSeat: () => _setSeats(known, seats - 1),
                    onCourse: (course) => setState(() => _course = course),
                  ),
                ),
              Expanded(
                child: MenuPanel(
                  api: widget.api,
                  onChosen: _add,
                  qtyOf: (entry) => _entryQty(order, entry),
                  onRemove: _takeOff,
                  by: _staffName,
                ),
              ),
            ],
          )
        : Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.lock_outline_rounded, size: 36, color: scheme.outline),
                const SizedBox(height: 12),
                Text(
                  known?.status == 'void'
                      ? 'This check was voided. Nothing more goes on it.'
                      : 'This check is closed. Reopen it to add items.',
                ),
              ],
            ),
          );
    // The check and the menu. They keep their place in the tree when the details come to stand over them.
    final activeItems = known?.activeLines.fold<int>(0, (n, l) => n + l.qty) ?? 0;
    final split = KeyedSubtree(
      key: _splitKey,
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= 720) {
            // Mac and iPad: the check on the left (clamped so tablets aren't squeezed and wide monitors
            // give extra room to the dish grid), the menu on the right.
            return Row(
              children: [
                Offstage(
                  offstage: tight, // the dishes that are found have the whole width
                  child: SizedBox(
                    width: (constraints.maxWidth * 0.38).clamp(310.0, 420.0),
                    child: KeyedSubtree(key: _checkKey, child: ticket),
                  ),
                ),
                if (!tight) const VerticalDivider(width: 1),
                Expanded(
                  child: KeyedSubtree(key: _menuKey, child: menu),
                ),
              ],
            );
          }
          // iPhone and narrow portrait: the check and the menu as two tabs, with tabular total & item pill.
          return DefaultTabController(
            length: 2,
            initialIndex: 1,
            child: Column(
              children: [
                Offstage(
                  offstage: tight,
                  child: TabBar(
                    tabs: [
                      Tab(
                        child: _CheckTab(total: sums?.total, dishes: activeItems, landing: _landing),
                      ),
                      const Tab(text: 'Menu'),
                    ],
                  ),
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      KeyedSubtree(key: _checkKey, child: ticket),
                      KeyedSubtree(key: _menuKey, child: menu),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    // What the bar says of a check no backend can be asked about, with its key: when this device last read
    // it, or that it never did and only what was added here shows (docs/through-an-outage.md).
    final held = _asRead;
    final asRead = held == null ? null : clockTime(held.at.millisecondsSinceEpoch);
    final unread = _notRead != null && order != null;
    (String, List<String>, String)? stale(bool capturing) => asRead != null
        ? (
            asReadWords(asRead, capturing: capturing, why: held!.why),
            asReadBriefer(asRead, capturing: capturing, why: held.why),
            'as-read-note',
          )
        : (unread ? (notReadWords(capturing: capturing), notReadBriefer(capturing: capturing), 'not-read-note') : null);
    // Leaving is noticed whichever way it happens, for a device that goes back to sign-in after sending.
    return PopScope(
      onPopInvokedWithResult: (didPop, result) => _left(didPop, result),
      child: Scaffold(
        resizeToAvoidBottomInset: typed != Typed.nothing,
        // (the bar is built again by itself when the hub drops out or comes back)
        appBar: WhileCapturing(
          api: widget.api,
          bar: (context, capturing) => AppBar(
            // The title held opens the check's history: a phone's bar has no room for one more button, and
            // would cut the check's name short to fit one.
            // A bar tab's title tapped puts the cursor in the name under it.
            // While no backend answers the bar is the colour of trouble and says what that means under the
            // title: nothing under the bar moves when the hub drops out or comes back.
            // Food the kitchen has made for this check is said the same way, in the green of a dish that
            // is ready: it comes when a cook ticks it and goes when it is carried or has waited too long,
            // and neither may move the check or the menu (docs/nothing-shifts.md).
            // A check that stands here as it was last read says when, for as long as no backend answers, and
            // one that was never read says that only what was added here shows.
            backgroundColor: capturing || stale(capturing) != null
                ? awayBarColor(context, away: true)
                : (ready.isEmpty ? null : PosColors.of(context).fired),
            // The word that the food went out stands at the end of the title's own room, just before the
            // bar's buttons: it takes its width from the title, which gives up words for it, and none of the
            // buttons moves when it comes or goes. Its words where that room has them to spare, the tick
            // alone on a phone.
            title: LayoutBuilder(
              builder: (context, box) => Row(
                children: [
                  Expanded(
                    child: BarTitle(
                      note: stale(capturing)?.$1 ?? (capturing ? captureWords : readyWords.firstOrNull),
                      briefer:
                          stale(capturing)?.$2 ??
                          (capturing ? [...captureBriefer, awayBriefer.last] : readyWords.skip(1).toList()),
                      noteColor: capturing || stale(capturing) != null ? null : PosColors.of(context).firedText,
                      noteKey: ValueKey(
                        stale(capturing)?.$3 ?? (capturing || ready.isEmpty ? 'capture-note' : 'ready-note'),
                      ),
                      title: GestureDetector(
                        key: const ValueKey('order-title'),
                        onTap: known != null && open && known.isTab ? () => _details.currentState?.editName() : null,
                        onLongPress: known == null ? null : _history,
                        // (a table's check gives up "· open", then "Table", and a to-go order its guest's last
                        // name, then the first, before anything is cut short: a phone's bar has four buttons
                        // and, while food waits, the one that says it went out)
                        child: _FitTitle([
                          // (a check nobody here knows has no name until it was read, or could not be)
                          if (known == null)
                            _notRead == null ? '' : 'Order'
                          else if (known.isTakeout)
                            ..._takeoutTitles(known, _readyAt(known))
                          else if (known.isTab) ...[
                            // an open tab is its name alone: a phone's bar cuts a long title short, and the
                            // name is what the tab is known by
                            open ? known.tabLabel : '${known.tabLabel} · ${known.status}',
                            // (nobody's yet: the bar is narrow on the smallest phone)
                            if (open && known.customerName.trim().isEmpty) 'Tab',
                          ] else ...[
                            // a check that came from the old POS says whose table it is there: nobody
                            // signed in here opened it, so no screen here knows
                            if (oldPosServer(known.fields) case final server?)
                              'Table ${known.table} · $server · ${known.status}',
                            'Table ${known.table} · ${known.status}',
                            if (open) ...['Table ${known.table}', known.table],
                          ],
                        ]),
                      ),
                    ),
                  ),
                  if (ready.isNotEmpty && !capturing)
                    _WentOut(
                      labeled: box.maxWidth - _WentOut.labeledWidth(context) >= 140,
                      onOut: () => unawaited(_wentOut(ready)),
                    ),
                ],
              ),
            ),
            actions: [
              StatusIcon(api: widget.api, outbox: widget.outbox, phone: widget.phone),
              // What is done to the check is offered from the first frame and answers a finger once the check was
              // read: money and the kitchen go by the check as it is, not as a list had it. Where it cannot be
              // read, and nothing was rung in here, there is nothing to do it to.
              if (known != null && (order != null || _notRead == null))
                _Offered(
                  answers: order != null,
                  actions: [
                    if (open && !known.isTakeout)
                      _FireMenu(
                        order: known,
                        coursing: _coursing,
                        onFire: _fire,
                        lastRound: _lastRound,
                        onRound: () => unawaited(_sameRound()),
                        onOpened: () => unawaited(_readMenus()),
                        signsOut: widget.api.settings.signOutAfterSend && (widget.session?.signedIn ?? false),
                      ),
                    // Counter mode: pay first, then everything goes to the kitchen at once and the screen comes back.
                    if (open && known.isTakeout && known.heldCourses.isNotEmpty)
                      _owing(known, sums)
                          ? _Action('Pay & send', Icons.point_of_sale, () => _payAndSend(known, sums))
                          : _Action('Send', Icons.send, () => _sendToGo(known)),
                    if (open) _Action('Discount', Icons.percent, _discount),
                    if (open) _Action('Close', Icons.check, () => _close(known, sums)),
                    if (known.status == 'closed') _Action('Reopen', Icons.undo, _reopen),
                    // Where the bar has room for it: narrow screens (< 720dp) hold the title instead.
                    if (MediaQuery.sizeOf(context).width >= 720) _Action('History', Icons.history, _history),
                  ],
                ),
            ],
          ),
        ),
        // (what is under the bar is built from the first frame, the menu read and its pictures fetched, and
        // drawn once its lines are there: _OrderOpening)
        body: Offstage(
          offstage: !_comeUp,
          child: Column(
            children: [
              Offstage(
                offstage: tight,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // what the guests cannot have, over the check and the menu alike: on a phone they are two tabs
                    if (known != null && told.isNotEmpty)
                      _AllergyStrip(
                        words: allergySummary(told, _allergenNames, seated: known.hasTable),
                        onTap: open && _allergens != null ? () => _noteAllergy(known) : null,
                      ),
                    if (known != null &&
                        (_customerNote.isNotEmpty ||
                            _guestTags.isNotEmpty ||
                            _table.parties.isNotEmpty ||
                            _hasGuestNumber(known)))
                      _CustomerStrip(
                        note: _customerNote,
                        tags: _guestTags,
                        parties: _table.parties,
                        // the guest whose number is typed on a table's check or a tab: their name, and their points
                        guest: _hasGuestNumber(known)
                            ? (known.isTab ? _customerName : known.customerName.trim())
                            : null,
                        guestPoints: _customerPoints,
                        guestBackDue: _customerBackDue,
                        guestFirstDue: _customerFirstDue,
                        onGuest: open ? () => _guestNumber(known) : null,
                        // two or more guests of the check left a number: a tap on a name says which of them pays
                        onPays: _asksPayer ? _sayPayer : null,
                        // nobody was said to pay and no number is typed on the check: its money waits for the word
                        asksWho: _asksPayer && !_table.parties.any((party) => party.pays) && known.phone.isEmpty,
                      ),
                    // an order from the website says so, with how it is paid and what the customer wrote for the
                    // whole of it (docs/online-orders.md, "On the screens")
                    if (known != null && OnlineStrip.shows(known)) OnlineStrip(order: known),
                    // the customer of a to-go order can be texted, and what they wrote is one tap away
                    // (docs/text-inbox.md); the phone calls recorded with the order's number can be listened to
                    // (docs/call-recordings.md). One line for both, there with the check: a call recorded or a text
                    // sent while the order is open fills its half of it (docs/nothing-shifts.md)
                    if (known != null &&
                        ContactStrip.shows(
                          thread: _texting,
                          ready: _readyText,
                          calls: _calls,
                          listens: _listens(known),
                        ))
                      ContactStrip(
                        name: known.customerName,
                        thread: _texting,
                        ready: _readyText,
                        calls: _calls,
                        noCalls: _noCalls(known),
                        listens: _listens(known),
                        onText: () => unawaited(_showTexts(known)),
                        onCalls: () => unawaited(_showCalls()),
                      ),
                    // an order for later says its day and time, a catering order what its event needs, and a
                    // delivery where it goes; a tap changes them
                    if (known != null &&
                        known.isTakeout &&
                        ((known.forLater && known.promisedAt != null) || known.isDelivery))
                      _WhenStrip(
                        order: known,
                        onTap: open ? () => _details.currentState?.editWhen() : null,
                        onPack: known.activeLines.isEmpty || _packing ? null : _printPack,
                      ),
                  ],
                ),
              ),
              Expanded(
                // a to-go order and a bar tab carry their details over the check and the menu: the name, the
                // number and the rest are said there, at any time (docs/order-details.md)
                child: known != null && open && (known.isTakeout || known.isTab)
                    ? OrderDetails(
                        key: _details,
                        order: known,
                        api: widget.api,
                        quotes: _quotes ?? const Quotes(),
                        fees: _fees,
                        fresh: _opening != null,
                        live: _liveFor(known),
                        readyAt: _readyAt(known),
                        by: _staffName,
                        onFields: _setDetails,
                        onLeaving: known.isTab ? null : _applyLeaving,
                        onAgain: (past) => unawaited(_sameAgain(past)),
                        // the call is about a table and not about food, while nothing is rung in
                        onBook: known.activeLines.isEmpty ? (who) => Navigator.of(context).pop(who) : null,
                        onBooking: (booking) => Navigator.of(context).pop(booking),
                        onCustomer: () {
                          _noteFor = null; // the note was changed: the strip over the check reads it again
                          final now = _known;
                          if (now != null) unawaited(_readCustomer(now));
                        },
                        child: split,
                      )
                    : split,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
