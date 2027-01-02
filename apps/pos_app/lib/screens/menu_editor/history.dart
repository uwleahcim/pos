part of '../menu_editor.dart';

/// The menu's history: each save of the menu, newest first, with what it changed in the hub's words
/// (docs/menu-editor-look.md, "The history says what was changed").
mixin _MenuEditorHistory on _MenuEditorCore {
  Future<void> _history() => _oneTap('history', () async {
    final token = _token!;
    try {
      final newest = await widget.api.menuHistory(token);
      if (!mounted || !inFront(context)) return;
      await showDialog<void>(
        context: context,
        builder: (_) => _HistoryBox(
          newest,
          now: widget.now?.call() ?? DateTime.now(),
          older: (before) => widget.api.menuHistory(token, before: before),
        ),
      );
    } on ApiException catch (err) {
      final said = _historyNotRead(err, 'The history of the menu').words;
      if (mounted) ScaffoldMessenger.of(context).say(SnackBar(content: Text(said)));
    }
  });
}

Unread _historyNotRead(ApiException err, String what) => unread(
  err,
  what,
  hour: 'the menu editor',
  older: "This hub is older than the menu's history: update it (sudo hubctl update)",
);

/// The box of the history, on the [newest] page of it. It goes on to the older saves where the list ends, at a press.
class _HistoryBox extends StatefulWidget {
  const _HistoryBox(this.newest, {required this.older, required this.now});

  final MenuHistory newest;

  /// Asks the hub for the page before a save, by the number of that save.
  final Future<MenuHistory> Function(int before) older;

  /// What time it is as the box comes up: its days are "Today" and "Yesterday" beside it.
  final DateTime now;

  @override
  State<_HistoryBox> createState() => _HistoryBoxState();
}

class _HistoryBoxState extends State<_HistoryBox> {
  late final List<MenuSave> _saves = [...widget.newest.saves];
  late bool _older = widget.newest.older;
  bool _reading = false;
  Unread? _notRead; // why the older ones did not come

  Future<void> _goOn() async {
    if (_reading) return;
    setState(() => _reading = true);
    Unread? notRead;
    try {
      final page = await widget.older(_saves.last.save);
      _saves.addAll(page.saves);
      _older = page.older;
    } on ApiException catch (err) {
      notRead = _historyNotRead(err, 'The older saves');
    }
    if (!mounted) return;
    setState(() {
      _reading = false;
      _notRead = notRead;
    });
  }

  /// The list from the top down: each save's heading and what it changed, and at the end the way to the older ones.
  List<Widget Function(ThemeData theme)> _rows() => [
    for (final (n, save) in _saves.indexed) ...[
      (theme) => _heading(theme, save, first: n == 0),
      for (final (n, line) in save.lines.indexed)
        (theme) => _line(theme, line, ValueKey('history-line:${save.save}:$n')),
      if (save.more > 0)
        (theme) => Padding(
          padding: const EdgeInsets.fromLTRB(_in, 4, 0, 4),
          child: Text('and ${save.more} more', style: _small(theme)),
        ),
    ],
    if (_older) (_) => _further(),
  ];

  /// How far what a save changed stands in: clear of the sign before it.
  static const _in = 32.0;

  static TextStyle? _small(ThemeData theme) =>
      theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);

  Widget _heading(ThemeData theme, MenuSave save, {required bool first}) => Column(
    key: ValueKey('history-save:${save.save}'),
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (!first) const Divider(height: 25),
      UnbrokenText(savedWhenWords(save, widget.now), style: theme.textTheme.titleMedium),
      UnbrokenText(savedByWords(save, widget.now), style: _small(theme)),
      const SizedBox(height: 4),
    ],
  );

  Widget _line(ThemeData theme, MenuSaveLine line, Key key) => Padding(
    key: key,
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: _in,
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Icon(
              switch (line.did) {
                'added' => Icons.add_circle_outline,
                'removed' => Icons.remove_circle_outline,
                _ => Icons.edit_outlined,
              },
              size: 20,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(line.what, style: theme.textTheme.bodyMedium),
              for (final words in line.says) UnbrokenText(words, style: _small(theme)),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _further() => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Center(
      child: switch (_notRead) {
        final why? when !_reading => NotRead.line(why, onAgain: _goOn),
        _ => TextButton.icon(
          key: const ValueKey('history-older'),
          onPressed: _reading ? null : _goOn,
          icon: _reading
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.expand_more),
          label: const Text('Older saves'),
        ),
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), rows = _rows();
    return AlertDialog(
      constraints: roomyBox,
      title: const Text('Menu history'),
      content: SizedBox(
        key: const ValueKey('menu-history'),
        width: roomyWidth(context),
        height: 480,
        child: rows.isEmpty
            ? const Center(child: Text('No saved changes yet.'))
            : ListView.builder(itemCount: rows.length, itemBuilder: (_, n) => rows[n](theme)),
      ),
      actions: [FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close'))],
    );
  }
}
