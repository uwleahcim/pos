part of '../deliveries_screen.dart';

// A delivery on the Deliveries screen (docs/delivery.md): the card of one that is a check on the POS, and of one
// that only Shipday has.

/// A delivery that is a check on the POS: its number and name, where it goes, what is to pay, and the
/// arrow that opens the order. One that has not left says how far the kitchen is, and where [selects] a tap
/// picks it to leave with the POS's own staff (or lets it go again). One that is [out] says when it left and
/// has the two things that can become of it: Delivered and Came back.
///
/// Where the hub reads Shipday ([shipdayOn]), the card says how the delivery stands there: who has it and
/// what happened last, with the buttons that change it in Shipday ([taps]); or that it is not in Shipday,
/// with **Send to Shipday** where it can be sent ([onSend]) and what it lacks where it cannot.
class _CheckCard extends StatelessWidget {
  const _CheckCard({
    super.key,
    required this.row,
    required this.now,
    required this.out,
    required this.selects,
    required this.leaving,
    required this.busy,
    required this.shipdayOn,
    required this.taps,
    required this.sending,
    required this.onSend,
    required this.onTap,
    required this.onDelivered,
    required this.onBack,
    required this.onOpen,
  });

  final DeliveryRow row;
  final DateTime now;
  final bool out;
  final bool selects;
  final bool leaving;

  /// A tap on a check is being written: nothing else is taken meanwhile.
  final bool busy;
  final bool shipdayOn;
  final _ShipdayTaps? taps;

  /// It is being sent to Shipday: the hub is asking.
  final bool sending;
  final VoidCallback? onSend;
  final VoidCallback? onTap;
  final VoidCallback onDelivered;
  final VoidCallback onBack;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final soft = scheme.onSurfaceVariant;
    final small = theme.textTheme.bodySmall?.copyWith(color: soft);
    final order = row.order!;
    final theirs = row.shipday;
    final unsent = row.unsent;
    final stage = waitingStage(order, now);
    final promised = order.promisedAt;
    final left = order.outAt;
    final told = theirs?.toldReady;
    // the restaurant's own name and address are said once, under the heading: not on every card
    final lacks = unsent == null || unsent.why == 'no_pickup' ? null : unsent.lacks;
    final check = theirs?.check;
    final buttons = <Widget>[
      if (out) ...[
        FilledButton.tonal(
          key: ValueKey('delivered-${order.orderId}'),
          onPressed: busy ? null : onDelivered,
          child: const Text('Delivered'),
        ),
        // one the POS never sent out (Shipday says a driver picked it up) has nowhere to come back to here
        if (order.isOut)
          TextButton(
            key: ValueKey('back-${order.orderId}'),
            onPressed: busy ? null : onBack,
            child: const Text('Came back'),
          ),
      ],
      // beside Delivered, what is done in Shipday alone is the quiet one
      if (theirs != null && taps != null) ..._shipdayButtons(context, theirs, taps!, quiet: out),
      if (sending)
        Padding(
          key: ValueKey('shipday-sending-${order.orderId}'),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
              const SizedBox(width: 8),
              Flexible(
                child: Text('Sending to Shipday…', style: theme.textTheme.labelLarge?.copyWith(color: soft)),
              ),
            ],
          ),
        )
      else if (onSend != null)
        TextButton.icon(
          key: ValueKey('shipday-send-${order.orderId}'),
          style: _plain(),
          onPressed: onSend,
          icon: const Icon(Icons.send_outlined, size: 18),
          label: const Text('Send to Shipday'),
        ),
      if (theirs != null && (theirs.number.isNotEmpty || check?.how != null))
        Text([if (theirs.number.isNotEmpty) 'Shipday no. ${theirs.number}', ?check?.how].join(' · '), style: small)
      else if (theirs == null && shipdayOn && !out)
        Padding(
          padding: EdgeInsets.symmetric(vertical: onSend == null && !sending ? 2 : 0),
          child: Text('Not in Shipday', key: ValueKey('shipday-not-${order.orderId}'), style: small),
        ),
    ];
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(_title(order), style: theme.textTheme.titleMedium),
            if (!out)
              Text(
                waitingWords(order, now),
                style: theme.textTheme.labelLarge?.copyWith(
                  color: stage == Waiting.ready ? scheme.primary : soft,
                  fontWeight: stage == Waiting.ready ? FontWeight.w800 : null,
                ),
              ),
          ],
        ),
        ..._whereTo(theme, order),
        UnbrokenText(
          [
            if (out && order.phone.trim().isNotEmpty) order.phone.trim(),
            if (out && left != null) 'left ${clockTime(left)}',
            if (!out && promised != null && !order.forLater) 'there ${clockTime(promised)}',
            moneyWords(order),
          ].join(' · '),
          style: small,
        ),
        // what Shipday says now is under it where the delivery is still there; else what it last said
        if (theirs == null) ..._shipdaySays(theme, order),
      ],
    );
    // what Shipday says of it and what can be done about it: under the rest, across the card, where the
    // buttons have the room the arrow would take
    final under = <Widget>[
      if (theirs != null) _shipdayProgress(theme, theirs, lead: 'Shipday: '),
      if (told != null)
        Text(
          told,
          key: ValueKey('shipday-ready-told-${theirs!.id}'),
          style: theme.textTheme.bodyMedium?.copyWith(color: scheme.primary, fontWeight: FontWeight.w700),
        ),
      if (lacks != null)
        Text(
          lacks,
          key: ValueKey('shipday-unsent-lacks-${order.orderId}'),
          style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
        ),
      // buttons that wrap: side by side they do not fit the narrowest phone with large type
      if (buttons.isNotEmpty) Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: buttons),
    ];
    // A bag picked to leave is lit, with no tick and no ring to tick (docs/one-look.md); one the kitchen has
    // not got says so in its words.
    final card = Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      color: leaving ? scheme.secondaryContainer : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: leaving ? scheme.secondary : scheme.outlineVariant, width: leaving ? 2 : 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.fromLTRB(12, 8, 4, buttons.isEmpty ? 8 : 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: words),
                  IconButton(
                    key: ValueKey('open-${order.orderId}'),
                    tooltip: 'Open the order',
                    onPressed: onOpen,
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
              if (under.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: under),
                ),
            ],
          ),
        ),
      ),
    );
    return selects ? Semantics(checked: leaving, child: card) : card;
  }
}

/// A delivery Shipday has that is on no open check here: whose it is and where it goes, who has it and
/// what happened last, when it is expected, and the check it was on the POS, which a tap opens; or that it
/// is not on the POS. With the buttons that change it in Shipday ([taps]). One the hub said ready says so,
/// with when.
class _ShipdayCard extends StatelessWidget {
  const _ShipdayCard({super.key, required this.order, required this.taps, required this.onOpen});

  final ShipdayOrder order;
  final _ShipdayTaps taps;
  final Future<void> Function(ShipdayCheck check) onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final soft = scheme.onSurfaceVariant;
    final small = theme.textTheme.bodySmall?.copyWith(color: soft);
    final (pill, onPill) = switch (order.state) {
      'NOT_ASSIGNED' || 'FAILED_DELIVERY' || 'INCOMPLETE' => (scheme.errorContainer, scheme.onErrorContainer),
      'NOT_ACCEPTED' => (PosColors.of(context).waiting, PosColors.of(context).waitingText),
      'PICKED_UP' || 'READY_TO_DELIVER' => (scheme.primaryContainer, scheme.onPrimaryContainer),
      _ => (scheme.surfaceContainerHighest, scheme.onSurface),
    };
    final facts = order.facts;
    final check = order.check;
    final told = order.finished ? null : order.toldReady;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // the name and where it stands on one line, the second under the first where the two do not fit
            SizedBox(
              width: double.infinity,
              child: Wrap(
                spacing: 8,
                runSpacing: 2,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(order.title, style: theme.textTheme.titleMedium),
                  Container(
                    key: ValueKey('shipday-state-${order.id}'),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(color: pill, borderRadius: BorderRadius.circular(10)),
                    child: Text(
                      shipdayStateWords(order.state),
                      style: theme.textTheme.labelMedium?.copyWith(color: onPill, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
            Text(
              order.address.trim().isEmpty ? 'No address was given' : order.address.trim(),
              style: theme.textTheme.bodyMedium?.copyWith(color: order.address.trim().isEmpty ? scheme.error : null),
            ),
            if (order.progress.isNotEmpty || order.expected != null) _shipdayProgress(theme, order),
            if (told != null)
              Text(
                told,
                key: ValueKey('shipday-ready-told-${order.id}'),
                style: theme.textTheme.bodyMedium?.copyWith(color: scheme.primary, fontWeight: FontWeight.w700),
              ),
            // what a driver needs on the way; of one that finished, who had it and how it ended is enough
            if (facts.isNotEmpty && !order.finished) UnbrokenText(facts, style: small),
            if (order.note.trim().isNotEmpty && !order.finished) Text(order.note.trim(), style: small),
            // the check it is on the POS, which opens with a tap, and the number Shipday's apps show it by
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ..._shipdayButtons(context, order, taps),
                if (check != null)
                  TextButton.icon(
                    key: ValueKey('shipday-check-${order.id}'),
                    style: _plain(),
                    onPressed: () => onOpen(check),
                    icon: const Icon(Icons.receipt_long_outlined, size: 18),
                    label: Text(check.words),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      'Not on the POS',
                      key: ValueKey('shipday-nocheck-${order.id}'),
                      style: theme.textTheme.labelLarge?.copyWith(color: soft),
                    ),
                  ),
                Text(
                  [if (order.number.isNotEmpty) 'Shipday no. ${order.number}', ?check?.how].join(' · '),
                  style: small,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
