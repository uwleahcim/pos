import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../voids.dart';
import 'compact.dart';

/// The most reasons a location lists, as the hub holds it: a screenful of buttons on a phone.
const maxVoidReasons = 12;

/// The void rules a manager sets for the location: whether voiding a dish the kitchen already has takes a
/// manager's PIN, and the reasons the person voiding picks from, in the order the buttons show. Under them
/// the reasons a check nobody paid is closed with, where the hub keeps any. Saved on the hub, which holds
/// every void and every close to them from the next one on.
class VoidRulesDialog extends StatefulWidget {
  const VoidRulesDialog({super.key, required this.api, required this.token, required this.rules});

  final PosApi api;
  final String token;
  final VoidRules rules;

  @override
  State<VoidRulesDialog> createState() => _VoidRulesDialogState();
}

/// One reason as the dialog edits it: its id once the hub has it, a key for the row either way.
class _Reason {
  _Reason(this.key, this.id, String name) : controller = TextEditingController(text: name);
  final int key;
  final String? id;
  final TextEditingController controller;
}

/// One of the dialog's lists of reasons, as it is edited. [keys] begins the keys of its rows.
class _Reasons {
  _Reasons(this.keys, List<VoidReason> reasons) {
    for (final reason in reasons) {
      add(reason.id, reason.name);
    }
  }

  final String keys;
  final rows = <_Reason>[];
  final _removed = <_Reason>[]; // off the list, their text boxes still leaving the screen
  int _added = 0; // rows made so far: the next row's key, never one a removed row had

  void add([String? id, String name = '']) => rows.add(_Reason(_added++, id, name));

  void remove(_Reason reason) {
    rows.remove(reason);
    _removed.add(reason);
  }

  void move(int from, int to) => rows.insert(to, rows.removeAt(from));

  /// What keeps the list from being saved, or null.
  String? get problem {
    final names = [for (final reason in rows) reason.controller.text.trim()];
    if (names.isEmpty) return 'List at least one reason to pick from';
    if (names.any((name) => name.isEmpty)) return 'Every reason needs a name';
    if (names.map((name) => name.toLowerCase()).toSet().length != names.length) return 'Two reasons have the same name';
    return null;
  }

  List<VoidReason> get said => [
    for (final reason in rows) VoidReason(id: reason.id, name: reason.controller.text.trim()),
  ];

  void dispose() {
    for (final reason in [...rows, ..._removed]) {
      reason.controller.dispose();
    }
  }
}

class _VoidRulesDialogState extends State<VoidRulesDialog> {
  late bool _needsManager = widget.rules.needsManager;
  late final _reasons = _Reasons('void-reason', widget.rules.reasons);
  late final _Reasons? _unpaid = switch (widget.rules.unpaidReasons) {
    null => null,
    final reasons => _Reasons('unpaid-reason', reasons),
  };
  String? _message;
  bool _busy = false;

  @override
  void dispose() {
    _reasons.dispose();
    _unpaid?.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final problem = _reasons.problem ?? _unpaid?.problem;
    if (problem != null) {
      setState(() => _message = problem);
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final saved = await widget.api.saveVoidRules(
        widget.token,
        VoidRules(needsManager: _needsManager, reasons: _reasons.said, unpaidReasons: _unpaid?.said),
      );
      if (mounted) Navigator.of(context).pop(saved);
    } on ApiException catch (err) {
      if (mounted) {
        setState(() {
          _busy = false;
          _message = err.detail?['message'] as String? ?? err.message;
        });
      }
    }
  }

  /// A list as it is edited: each reason a row to type in, drag and take off, and the button for one more.
  List<Widget> _list(_Reasons list, ColorScheme scheme) => [
    ReorderableListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      itemCount: list.rows.length,
      onReorderItem: (from, to) => setState(() => list.move(from, to)),
      itemBuilder: (context, index) {
        final reason = list.rows[index];
        return Padding(
          key: ValueKey('${list.keys}-row:${reason.key}'),
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            children: [
              if (list.rows.length > 1)
                ReorderableDragStartListener(
                  index: index,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Icon(Icons.drag_handle, size: 20, color: scheme.onSurfaceVariant),
                  ),
                ),
              Expanded(
                child: TextField(
                  key: ValueKey('${list.keys}-name:${reason.key}'),
                  controller: reason.controller,
                  maxLength: 40,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(isDense: true, counterText: '', hintText: 'Reason'),
                ),
              ),
              IconButton(
                key: ValueKey('${list.keys}-remove:${reason.key}'),
                tooltip: 'Remove this reason',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => setState(() => list.remove(reason)),
              ),
            ],
          ),
        );
      },
    ),
    Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        key: ValueKey('${list.keys}-add'),
        icon: const Icon(Icons.add),
        label: const Text('Add reason'),
        onPressed: list.rows.length >= maxVoidReasons ? null : () => setState(list.add),
      ),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return AlertDialog(
      title: const Text('Voids'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      content: SizedBox(
        width: adaptiveDialogWidth(context, compactWidth: 360, mediumWidth: 480, expandedWidth: 540),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SwitchListTile(
                key: const ValueKey('voids-manager'),
                contentPadding: EdgeInsets.zero,
                value: _needsManager,
                onChanged: (on) => setState(() => _needsManager = on),
                title: const Text('A manager approves each void'),
                subtitle: Text(
                  _needsManager
                      ? "A manager's PIN is typed for every dish voided after it went to the kitchen"
                      : 'Whoever is on the check voids a sent dish with a reason alone',
                ),
              ),
              const SizedBox(height: 8),
              Text('Reasons', style: theme.textTheme.titleSmall),
              Text(
                'The person voiding picks one. A dish the kitchen has not seen comes off with nothing asked.',
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
              ..._list(_reasons, scheme),
              if (_unpaid case final unpaid?) ...[
                const SizedBox(height: 16),
                Text('Closing a check nobody paid', style: theme.textTheme.titleSmall),
                Text(
                  "It takes a manager's PIN and one of these.",
                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
                ..._list(unpaid, scheme),
              ],
              if (_message != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(_message!, style: TextStyle(color: scheme.error)),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(key: const ValueKey('voids-save'), onPressed: _busy ? null : _save, child: const Text('Save')),
      ],
    );
  }
}
