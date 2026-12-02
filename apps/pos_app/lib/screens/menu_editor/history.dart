part of '../menu_editor.dart';

/// The menu's history: every saved change as the hub lists them, with who made it and what it changed.
mixin _MenuEditorHistory on _MenuEditorCore {
  Future<void> _history() async {
    try {
      final changes = await widget.api.menuAudit(_token!);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Menu history'),
          content: SizedBox(
            width: 640,
            height: 480,
            child: changes.isEmpty
                ? const Center(child: Text('No saved changes yet.'))
                : ListView(children: [for (final c in changes) _AuditTile(change: c)]),
          ),
          actions: [FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close'))],
        ),
      );
    } on ApiException catch (err) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err.message)));
    }
  }
}

class _AuditTile extends StatelessWidget {
  const _AuditTile({required this.change});
  final Map<String, dynamic> change;

  @override
  Widget build(BuildContext context) {
    final before = (change['before'] as Map?)?.cast<String, dynamic>();
    final after = (change['after'] as Map?)?.cast<String, dynamic>();
    final row = after ?? before ?? const {};
    final what = '${change['table_name']} ${row['code'] ?? row['names']?['en'] ?? ''}'.trim();
    final diffs = [
      if (before != null && after != null)
        for (final k in after.keys)
          if ('${before[k]}' != '${after[k]}' && k != 'id') '$k: ${before[k]} → ${after[k]}',
    ];
    return ListTile(
      dense: true,
      leading: Icon(switch (change['action']) {
        'insert' => Icons.add_circle_outline,
        'delete' => Icons.remove_circle_outline,
        _ => Icons.edit_outlined,
      }),
      title: Text('${change['actor'] ?? 'someone'} · ${change['action']} $what'),
      subtitle: Text([if (diffs.isNotEmpty) diffs.join('; '), '${change['at'] ?? ''}'].join('\n')),
    );
  }
}
