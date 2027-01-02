part of '../hub_keys_screen.dart';

/// The restaurant's accounts with GloriaFood on a hub that can hold several: another one added, one named or
/// marked for testing, and a further one taken away whole.
mixin _HubKeysAccounts on _HubKeysCore, _HubKeysSaying {
  /// Another account with GloriaFood: its name, its key and whether it is for testing, typed in one dialog.
  Future<void> _addAccount() async {
    final saved = await showDialog<HubKeys>(
      context: context,
      barrierDismissible: false,
      builder: (_) => OnlineAccountDialog(api: widget.api, token: widget.token),
    );
    if (saved == null || !mounted) return;
    setState(() => _said.remove(_accountsSaid));
    final added = saved.added;
    _stand(
      saved,
      added == null ? _accountsSaid : OnlineAccount.slotOf(added),
      'Added. The hub asks it every minute from now on.',
    );
  }

  /// An account's name, and whether it is the one for testing.
  Future<void> _editAccount(OnlineAccount account) async {
    final saved = await showDialog<HubKeys>(
      context: context,
      barrierDismissible: false,
      builder: (_) => OnlineAccountDialog(api: widget.api, token: widget.token, was: account),
    );
    if (saved == null || !mounted) return;
    _stand(saved, account.key.name, 'Saved. Orders that come from now on say so.');
  }

  /// A further account is taken away whole, its key with it.
  Future<void> _removeAccount(OnlineAccount account) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove this account?'),
        scrollable: true,
        content: Text(
          '${account.called}. The hub stops asking GloriaFood for its orders, and its key is forgotten. The orders '
          'already on the POS stay as they are. It can be added again at any time.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Keep it')),
          FilledButton(
            key: const ValueKey('key-remove-sure'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    final name = account.key.name;
    setState(() {
      _busy = name;
      _said.remove(name);
    });
    try {
      final saved = await widget.api.removeOnlineAccount(widget.token, account.id);
      if (mounted) _stand(saved, _accountsSaid, 'Removed ${account.called}. The hub no longer asks it.');
    } on ApiException catch (err) {
      if (mounted) setState(() => _said[name] = (words: 'Not removed. ${_refusal(err)}', bad: true));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }
}
