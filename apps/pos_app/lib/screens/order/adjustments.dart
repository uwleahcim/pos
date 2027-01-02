part of '../order_screen.dart';

/// What changes what a check costs, besides its dishes: a discount or a charge from the location's rules, a
/// comp on one dish, a guest's points, the tax taken off, and each of them taken back.
mixin _OrderAdjustments on _OrderCore, _OrderSending, _OrderCustomer {
  /// A discount or a charge from the location's rules. The hub refuses what its rules do not allow, so the
  /// sheet shows them first; a reason that needs a manager asks for the PIN before anything is sent.
  Future<void> _discount() => _oneTap('discount', () async {
    if (!widget.api.connection.value.isOnline) {
      _say('Discounts need a hub or the cloud, and none answers now.');
      return;
    }
    final PricingRules rules;
    SpendOffer? points;
    // Asked together: the sheet used to wait for one answer, then for the other.
    final asked = widget.api.pricingRules();
    // whether a guest's points can be spent here, where the hub knows of spending at all
    final spending = widget.api.spendable(widget.orderId, soon: true)..ignore(); // (heard below, or not at all)
    try {
      rules = await asked;
      points = await spending;
    } on ApiException catch (err) {
      _say(notRead(err, 'The discounts'));
      return;
    }
    if (!mounted || !inFront(context)) return;
    // the check as the screen shows it, like a dish's comp menu: a dish this screen just took off is not
    // offered, and a discount that was on it holds nothing back, though the hub has not answered yet
    final order = _order;
    final check = order == null ? _readCheck : _checkOf(order);
    final choice = await showDialog<Adjustment>(
      context: context,
      builder: (_) => DiscountSheet(
        rules: rules,
        lines: check?.lines ?? const [],
        existing: check?.discounts ?? const [],
        // offered by a hub that knows of it, on a check that pays its tax now
        taxExempt: (check?.does.exempts ?? false) && check?.exempt == null,
        // offered once the owner set what points are worth, or listed a dish to be had for them: until
        // then nothing here says points
        points: points?.any ?? false,
        pointsPin: points?.spend.pin ?? true,
      ),
    );
    if (choice == null || !mounted) return;
    await _apply(choice);
  });

  /// A guest's points spent on the check (docs/points.md, "Spending points"): the hub says whose points
  /// (the number on the check), how many they have and the most this check takes; the box asks how many;
  /// a manager's PIN where the owner wants one; and the hub says what they take off, as a discount called
  /// Points. Where nothing can be spent the box says why.
  Future<void> _spendPoints() async {
    if (!widget.api.connection.value.isOnline) {
      _say('Spending points needs a hub or the cloud, and none answers now.');
      return;
    }
    final SpendOffer? offer;
    try {
      offer = await widget.api.spendable(widget.orderId);
    } on ApiException catch (err) {
      _say(notRead(err, 'The points'));
      return;
    }
    if (!mounted || !inFront(context)) return;
    if (offer == null) {
      _say('This hub cannot spend points yet: update it.');
      return;
    }
    final order = _order;
    final picked = await showDialog<Object>(
      context: context,
      builder: (_) => SpendPointsDialog(
        offer: offer!,
        // a table's check and a to-go order say the name typed for them; a tab the name the hub knows
        guest: order == null ? '' : (order.isTab ? _customerName : order.customerName.trim()),
      ),
    );
    if (picked == null || !mounted) return;
    if (picked is RewardLine) {
      // a dish for points (docs/points.md, "A free dish for points"): the screen says which reward and
      // which dish, and the hub says the rest
      String? approval;
      if (offer.rewards.pin) {
        approval = await _approve('Trading points for a dish');
        if (approval == null) return;
      }
      await _append(
        rewardOp(
          discountId: widget.outbox.newId(),
          reward: picked.reward,
          lineId: picked.lineId,
          appliedBy: _staffName,
          approval: approval,
        ),
      );
      return;
    }
    if (picked is! int) return;
    final points = picked;
    String? approval;
    if (offer.spend.pin) {
      approval = await _approve('Spending points');
      if (approval == null) return;
    }
    await _append(
      pointsOp(discountId: widget.outbox.newId(), points: points, appliedBy: _staffName, approval: approval),
    );
  }

  /// A comp on one dish, from a hold on its price: the menu at the price offers the reasons the rules allow
  /// on an item (and takes off one already there); a reason that needs a manager asks for the PIN first.
  Future<void> _compLine(Line line, BuildContext anchor) => _oneTap('comp', () async {
    if (!widget.api.connection.value.isOnline) {
      _say('Comps need a hub or the cloud, and none answers now.');
      return;
    }
    final PricingRules rules;
    try {
      rules = await widget.api.pricingRules();
    } on ApiException catch (err) {
      _say(notRead(err, 'The comps'));
      return;
    }
    if (!mounted || !anchor.mounted || !inFront(context)) return;
    // the check as the screen shows it: a comp that followed an edited dish counts on the new line
    final order = _order;
    final check = order == null ? _readCheck : _checkOf(order);
    final priced = check?.line(line.lineId);
    final choice = await showCompMenu(
      anchor,
      dish: priced?.name ?? line.item,
      price: priced?.total ?? '',
      lineId: line.lineId,
      rules: rules,
      existing: check?.discounts ?? const [],
    );
    if (choice == null || !mounted) return;
    await _apply(choice);
  });

  /// Does what was chosen from the sheet or the comp menu. A discount or a charge is sent; a removal goes
  /// as it is; tax exempt and points are asked more about first.
  Future<void> _apply(Adjustment choice) async {
    switch (choice) {
      case DiscountTakenOff(:final discountId):
        return _append(removeDiscountOp(discountId));
      case TaxExemptChosen():
        return _markExempt();
      case PointsChosen():
        return _spendPoints();
      case DiscountChosen(:final said):
        return _putOn(choice, (id, approval) => discountOp(said, id: id, appliedBy: _staffName, approval: approval));
      case ChargeChosen(:final code):
        return _putOn(choice, (id, approval) => chargeOp(code, id: id, appliedBy: _staffName, approval: approval));
    }
  }

  /// Sends what [made] makes of a new id, after the manager's PIN when the choice needs one.
  Future<void> _putOn(Adjustment choice, Op Function(String id, String? approval) made) async {
    String? approval;
    if (choice.needsManager) {
      approval = await _approve(choice.label);
      if (approval == null) return;
    }
    await _append(made(widget.outbox.newId(), approval));
  }

  Future<void> _removeDiscount(CheckDiscount discount) => _append(removeDiscountOp(discount.discountId));

  /// Marks the check exempt from sales tax (docs/tax-exempt.md): who it is for and the number of their
  /// certificate, typed, then a manager's PIN. The hub keeps all three with the check and takes the tax
  /// off; the sale stays in every report. What was paid was paid with the tax in it, so it comes first.
  Future<void> _markExempt() async {
    if (_order?.payments.isNotEmpty ?? false) {
      _say('Money has been taken on this check. A check is marked tax exempt before it is paid.');
      return;
    }
    final who = await showDialog<({String organisation, String certificate})>(
      context: context,
      builder: (_) => const TaxExemptDialog(),
    );
    if (who == null || !mounted) return;
    final approval = await _approve('Marking this check tax exempt', purpose: 'exempt');
    if (approval == null) return;
    await _append(
      taxExemptOp(
        organisation: who.organisation,
        certificate: who.certificate,
        approval: approval,
        by: _staffName,
        byId: _staffId,
      ),
    );
  }

  /// Puts the sales tax back on a check marked exempt, after a word that it will be charged again. Anyone
  /// with the check open may: it only ever adds tax, and the check's history keeps who.
  Future<void> _removeExempt() async {
    final exempt = _readCheck?.exempt;
    if (exempt == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Charge sales tax again?'),
        scrollable: true,
        content: Text(
          'This check is tax exempt for ${exempt.organisation}. Taking that off puts the sales tax back on it. '
          'Marking it exempt again needs a manager.',
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep it exempt'),
          ),
          FilledButton(
            key: const ValueKey('exempt-remove'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Charge tax'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _append(taxedAgainOp(by: _staffName, byId: _staffId));
  }

  /// An automatic charge (the gratuity on a large party) comes off only with a manager when the rules say
  /// so; one that staff put on comes off freely. A delivery's fee is no such charge: it was picked with how
  /// the order leaves, and a tap opens that again ("No fee" is among its buttons).
  Future<void> _removeCharge(CheckCharge charge) => _oneTap('charge', () async {
    if (charge.isDeliveryFee) {
      _details.currentState?.open();
      return;
    }
    String? approval;
    if (charge.automatic) {
      final bool needsManager;
      try {
        needsManager = (await widget.api.pricingRules()).charge(charge.chargeId)?.needsManagerToRemove ?? true;
      } on ApiException catch (err) {
        _say(notRead(err, 'Who may take off ${charge.name}'));
        return;
      }
      if (!mounted || !inFront(context)) return;
      if (needsManager) {
        approval = await _approve('Taking off ${charge.name}');
        if (approval == null) return;
      }
    }
    await _append(removeChargeOp(charge.chargeId, approval: approval));
  });
}
