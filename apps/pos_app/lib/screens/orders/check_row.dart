part of '../orders_screen.dart';

/// One check's row in the list of checks.
mixin _OrdersCheckRow on _OrdersCore, _OrdersRoster, _OrdersChecks {
  /// One check's row in the list: its number, table or glass, whose it is, what stands on it and how far a
  /// to-go order is, and the next step of one the kitchen has ([_setStage], [_sendOut]). [queued] is a check
  /// opened here that no backend has heard of yet; [finding] is the list while a check is being looked for,
  /// which says when each was opened and whose it is.
  Widget _checkRow((Order, bool) row, {required DateTime now, required bool finding}) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final posColors = PosColors.of(context);
    final (order, queued) = row;
    final lines = order.activeLines;
    final items = lines.fold<int>(0, (n, l) => n + l.qty);
    final isTakeout = order.isTakeout;
    final isTab = order.isTab;
    final stage = order.stage;
    // An order for later is marked as its time to start cooking nears, and when that
    // time has come and nobody sent it.
    final promisedAt = order.promisedAt;
    // brought to the customer (docs/delivery.md): the row says so and where to, and
    // its last step is that it was delivered
    final delivery = order.isDelivery;
    final address = delivery ? order.event.address : '';
    final later = !isTakeout || !order.isOpen || stage != 'new'
        ? LaterStage.none
        : laterStage(
            forLater: order.forLater,
            promisedAt: promisedAt,
            quotedMinutes: order.quotedMinutes,
            sent: order.isFired,
            now: now,
          );
    // Counter mode: the number the hub gave it, the name, the channel, when it is for,
    // whether it is paid, and the next step (Ready texts the customer; Picked up closes).
    // An order sent ahead for a later time has no step until its ticket prints: the
    // kitchen has seen nothing of it, and a slip of the thumb would text the customer.
    final Widget? step = !isTakeout || !order.isOpen || !order.isFired || waitsForItsTime(order, now)
        ? null
        : stage == 'new'
        ? FilledButton.tonal(
            key: ValueKey('ready-${order.orderId}'),
            onPressed: () => _setStage(order, 'ready'),
            child: const Text('Ready'),
          )
        // a delivery leaves with a driver before it is delivered, where the hub
        // says who delivers; a hub older than drivers goes from ready to delivered
        : stage == 'ready' && delivery && _roster.drivers.isNotEmpty
        ? FilledButton.tonal(
            key: ValueKey('out-${order.orderId}'),
            onPressed: () => _sendOut(order),
            child: const Text('Out'),
          )
        : stage == 'ready' || order.isOut
        ? FilledButton.tonal(
            key: ValueKey('picked-up-${order.orderId}'),
            onPressed: () => _setStage(order, 'picked_up'),
            child: Text(delivery ? 'Delivered' : 'Picked up'),
          )
        : null;
    final subtotalCents = lines.fold<int>(0, (sum, l) => sum + (l.unitPrice == null ? 0 : cents(l.unitPrice!) * l.qty));
    final String? dineInAmount = isTakeout
        ? null
        : (order.due != null && cents(order.due!) > 0)
        ? '\$${order.due}'
        : subtotalCents > 0
        ? '\$${money(subtotalCents)}'
        : null;
    return PressableScale(
      // Its own check's, wherever it stands in the list: the screen it opened goes back into this row, and
      // into no other that has taken its place by then (docs/motion.md).
      key: ValueKey('order-row:${order.orderId}'),
      pressedScale: 0.985,
      child: RowCard(
        leading: _marked(
          AnimatedContainer(
            duration: PosMotion.fastDuration,
            curve: PosMotion.fastSpatial,
            width: RowCard.badge,
            height: RowCard.badge,
            alignment: Alignment.center,
            decoration: ShapeDecoration(
              color: order.isFired ? posColors.fired : scheme.primaryContainer,
              shape: MorphPolygonBorder(order.isFired ? ExpressiveShape.cookie8 : ExpressiveShape.squircle),
            ),
            child: isTab
                // a tab has no table and no number: a glass, and the name beside it
                ? Icon(
                    Icons.local_bar,
                    size: 20,
                    color: order.isFired ? posColors.firedText : scheme.onPrimaryContainer,
                    semanticLabel: 'Bar tab',
                  )
                : Text(
                    isTakeout ? '${order.orderNo ?? '…'}' : order.table,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: order.isFired ? posColors.firedText : scheme.onPrimaryContainer,
                    ),
                  ),
          ),
          order,
          scheme,
        ),
        title: Text(
          isTakeout
              ? [
                  order.customerName.isEmpty ? 'To go' : order.customerName,
                  if (order.channel.isNotEmpty) channelLabel(order.channel).toLowerCase(),
                  if (delivery && order.channel != 'delivery') 'delivery',
                ].join(' · ')
              : isTab
              // (a tab nobody named yet says what it is, as its own screen does)
              ? (order.customerName.trim().isEmpty ? 'A tab' : '${order.customerName.trim()} · tab')
              // whose table it is, where the check or the host says: "Table A7 · Chen"
              : ['Table ${order.table}', ?_whose(order)].join(' · '),
          style: theme.textTheme.titleMedium,
        ),
        subtitle: Wrap(
          spacing: 6,
          runSpacing: 2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (promisedAt != null && (later == LaterStage.soon || later == LaterStage.unsent))
              LaterMark(
                key: ValueKey('later-${order.orderId}'),
                stage: later,
                sent: order.isFired,
                starts: startsAt(promisedAt, order.quotedMinutes),
                warn: (posColors.timerWarn, posColors.timerWarnText),
                late: (posColors.timerLate, posColors.timerLateText),
              ),
            // a check rung on the old DOS POS, which is read from there and changed there
            if (fromOldPos(order.fields))
              Semantics(
                label: 'from the old POS',
                child: Container(
                  key: ValueKey('old-pos-${order.orderId}'),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    border: Border.all(color: scheme.outline),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: ExcludeSemantics(
                    child: Text(
                      'DOS',
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: scheme.onSurfaceVariant,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                ),
              ),
            Text(
              [
                // Looked for, a check says when it was opened and whose it is.
                if (finding && order.openedMs != null) _opened(order.openedMs!, now),
                '$items items',
                order.status,
                if (order.isFired) 'fired',
                // a time the customer named says its day too, when that is not today
                if (isTakeout && promisedAt != null)
                  order.forLater
                      ? 'for ${whenFor(promisedAt, now)}'
                      : '${delivery ? 'there' : 'ready'} ${clockTime(promisedAt)}',
                // "$45.01 due" once a deposit was taken: not the whole of it
                if (isTakeout) moneyWords(order),
                if (isTakeout && stageLabel(stage, delivery: delivery).isNotEmpty)
                  stageLabel(stage, delivery: delivery).toUpperCase(),
                // who has it, and since when
                if (order.isOut && order.driver.isNotEmpty)
                  [
                    driverCalled(order.driver, order.driverId),
                    if (order.outAt != null) 'since ${clockTime(order.outAt!)}',
                  ].join(' '),
                // what Shipday said of it that the check does not say itself
                ?order.shipdaySays,
                if (address.isNotEmpty) address,
                if (finding && (order.fields['server']?.toString() ?? '').isNotEmpty)
                  order.fields['server'].toString()
                // a check that came from the old POS says whose it is there, looked for or not
                else
                  ?oldPosServer(order.fields),
                if (queued) 'waiting to send',
              ].join(' · '),
              style: theme.textTheme.bodySmall?.copyWith(color: queued ? scheme.error : scheme.onSurfaceVariant),
            ),
          ],
        ),
        trailing:
            step ??
            (dineInAmount == null
                ? const Icon(Icons.chevron_right)
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          dineInAmount,
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            fontFeatures: PosTheme.tabular,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Icon(Icons.chevron_right),
                    ],
                  )),
        onTap: () => _oneTap(() => _open(order.orderId)),
      ),
    );
  }

  /// The list of checks: one under the other on a phone, and two side by side where the screen is wide, read
  /// across and then down, so that a tablet shows twice as many. Two rows side by side are one height, the
  /// taller one's.
  Widget _checkRows(List<(Order, bool)> listed, {required DateTime now, required bool finding}) {
    final two = expandedOrUp(context);
    return ListView.separated(
      key: const ValueKey('orders-list'),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 88),
      itemCount: two ? (listed.length + 1) ~/ 2 : listed.length,
      separatorBuilder: (_, _) => const SizedBox(height: RowCard.gap),
      itemBuilder: (context, i) {
        if (!two) return _checkRow(listed[i], now: now, finding: finding);
        final second = 2 * i + 1 < listed.length ? listed[2 * i + 1] : null;
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _checkRow(listed[2 * i], now: now, finding: finding),
              ),
              const SizedBox(width: RowCard.gap),
              Expanded(
                child: second == null ? const SizedBox() : _checkRow(second, now: now, finding: finding),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// A row's number in the list of checks, with a small globe on its corner for an order that came from the
/// website by itself (docs/online-orders.md, "On the screens"): found at a glance, and it takes no room
/// from the name or the line under it on a phone. Any other order's number is as it was. An order from the
/// account for testing has its globe white on black, as its tickets print TEST ORDER ("Several accounts").
Widget _marked(Widget number, Order order, ColorScheme scheme) {
  final online = order.online;
  if (online == null) return number;
  return Stack(
    clipBehavior: Clip.none,
    children: [
      number,
      Positioned(
        right: -5,
        bottom: -5,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: online.test ? scheme.inverseSurface : scheme.surface,
            shape: BoxShape.circle,
          ),
          child: Padding(
            padding: const EdgeInsets.all(1),
            child: Icon(
              Icons.language,
              key: ValueKey('online-${order.orderId}'),
              size: 16,
              color: online.test ? scheme.onInverseSurface : scheme.onSurfaceVariant,
              semanticLabel: online.test ? '$testOrder, ${fromWhere(online)}' : fromWhere(online),
            ),
          ),
        ),
      ),
    ],
  );
}

/// When a check was opened, for the list a check is looked for in: the time, and the day before it when
/// that is not today ("19:42", "yesterday 19:42", "14 Nov 19:42").
String _opened(int ms, DateTime now) {
  final day = dayLabel(ms, now);
  return day == 'today' ? clockTime(ms) : '$day ${clockTime(ms)}';
}

/// Whose table a check is, for its row in the list: the name the check carries (a tab that sat down) and
/// the parties the host seated on it, the first two by name and the rest as a count ("Chen, Wu +1"). Null
/// for a walk-in's check, whose row says the table alone.
String? _whose(Order order) {
  final names = order.tableNames;
  if (names.isEmpty) return null;
  return [names.take(2).join(', '), if (names.length > 2) '+${names.length - 2}'].join(' ');
}
