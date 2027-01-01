part of '../print_layouts_screen.dart';

/// Save, with what the hub says is wrong when it refuses, and Print a sample on a printer of the hub's.
mixin _PrintLayoutsSaving on _PrintLayoutsCore, _PrintLayoutsLoading {
  Future<void> _save() async {
    if (_saving) return;
    final keepId = _activeProfile?.id;
    setState(() {
      _saving = true;
      _problems = const [];
    });
    try {
      final saved = await widget.api.savePrintLayouts(widget.token, profiles: _profiles, logos: _logos);
      if (!mounted) return;
      _applyLoaded(saved, keepProfileId: keepId);
      ScaffoldMessenger.of(context)
          .say(const SnackBar(content: Text('Layouts saved: the next ticket or bill prints by them')));
    } on ApiException catch (err) {
      if (!mounted) return;
      final text = err.detail?['message'] as String? ?? err.message;
      setState(() => _problems = [(about: null, text: text)]);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _printSample() async {
    final profile = _activeProfile;
    final loaded = _loaded;
    if (profile == null || loaded == null || _sampling) return;
    String? chosenPrinter;
    if (loaded.printers.length > 1) {
      chosenPrinter = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true, // as tall as its printers, on a phone held sideways too
        useSafeArea: true,
        builder: (context) => SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  title: Text(
                    'Print sample "${profile.name}" at…',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                const Divider(height: 1),
                for (final p in loaded.printers)
                  ListTile(
                    key: ValueKey('sample-printer:${p.id}'),
                    leading: const Icon(Icons.print_outlined),
                    title: Text(p.name),
                    onTap: () => Navigator.of(context).pop(p.id),
                  ),
              ],
            ),
          ),
        ),
      );
      if (chosenPrinter == null || !mounted) return;
    }

    setState(() => _sampling = true);
    try {
      final chosenOrderId = _selectedTicket?.orderId;
      final at = await widget.api.printLayoutSample(
        widget.token,
        profile: profile,
        logos: _logos,
        scenario: chosenOrderId == null ? _scenario : null,
        orderId: chosenOrderId,
        station: profile.docType == 'ticket' ? _selectedTicketStation : null,
        printer: chosenPrinter,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .say(SnackBar(content: Text('Sample "${profile.name}" is printing at ${at.isEmpty ? 'the printer' : at}')));
    } on ApiException catch (err) {
      if (!mounted) return;
      final msg = err.detail?['message'] as String? ?? err.message;
      ScaffoldMessenger.of(context).say(SnackBar(content: Text(msg)));
    } finally {
      if (mounted) setState(() => _sampling = false);
    }
  }
}
