part of '../orders_screen.dart';

/// The phone at the home screen: a call picked up on this terminal, or on a desk phone linked to it, opens
/// the caller's order.
mixin _OrdersCalls on _OrdersCore, _OrdersChecks {
  // The counts as they stood when this screen came up, so only what happens from now on opens anything (set
  // here, not lazily: the first notification may be the one that moves a count).
  int _orderRequests = 0;
  int _answers = 0;
  int _deskCalls = 0;

  /// The caller changed, a call was picked up, or To go was tapped on the call strip: the caller's order
  /// opens, or a new one for the caller, once.
  void _onPhone() {
    if (!mounted) return;
    final phone = widget.phone!;
    if (phone.answers != _answers) {
      _answers = phone.answers;
      unawaited(_callAnswered(phone.caller));
    }
    if (phone.orderRequests != _orderRequests) {
      _orderRequests = phone.orderRequests;
      if (!_ordering) unawaited(_newOrder());
    }
    setState(() {});
  }

  /// A call taken on a desk phone linked to this device: the same as picking up here. A call this terminal's
  /// own phone took is left to it, so one call opens one thing.
  void _onDeskPhone() {
    if (!mounted) return;
    final desk = widget.deskPhones!;
    if (desk.calls == _deskCalls) return;
    _deskCalls = desk.calls;
    _takeDeskCall();
  }

  void _takeDeskCall() {
    if (!mounted) return;
    final call = widget.deskPhones?.take();
    if (call == null) return;
    final own = widget.settings.phone;
    if (own.active && own.extension == call.extension) return;
    unawaited(_callAnswered(call.caller));
  }

  /// A call picked up on this terminal, or on a desk phone linked to it: the last order the number opened
  /// today comes up, so a customer calling back lands on their order; with none (or no number, or no hub
  /// answering) a new to-go order opens for the caller instead. Whatever screen was open stays underneath
  /// for afterwards.
  Future<void> _callAnswered(Caller? caller) async {
    final number = caller?.number?.trim() ?? '';
    Order? order;
    if (number.isNotEmpty) {
      try {
        order = await widget.api.lastOrder(phone: number);
      } on ApiException {
        order = null; // nothing answers, or the hub refused: a new order is the next best thing
      }
    }
    if (!mounted) return;
    if (order != null) return _open(order.orderId);
    if (!_ordering) await _newOrder(caller: caller);
  }
}
