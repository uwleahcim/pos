part of '../printers_screen.dart';

/// The printers screen as it is drawn: the print log's row, the stations with no printer yet, a card for each
/// printer, the takeout station, and the printers found on the network.
mixin _PrintersView
    on
        _PrintersCore,
        _PrintersNames,
        _PrintersRows,
        _PrintersFinding,
        _PrintersKeeping,
        _PrintersPapers,
        _PrintersCard {
  bool _listShown = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final waits = _settings != null && _edited != _kept;
    // printers the hub was handed in its own settings are kept in the app by a Save, changed or not
    final fromHub = _settings?.source == 'env' && _rows.isNotEmpty;
    final Widget body;
    if (_loadError != null) {
      body = NotRead.because(_loadError!, wordsKey: const ValueKey('printers-error'), onAgain: _load);
    } else if (_settings == null) {
      body = const Center(child: ExpressiveLoadingIndicator());
    } else {
      final missing = _missing;
      // what a test print or a printer said, when no Save bar is up to say it
      final aside = waits || fromHub ? null : _message;
      body = ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                ListTile(
                  key: const ValueKey('printers-log'),
                  leading: const Icon(Icons.receipt_long_outlined),
                  title: const Text('Print log'),
                  subtitle: const Text('What was printed and how it went. See any paper on screen, or reprint it.'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _log,
                ),
                const Divider(height: 1),
                ListTile(
                  key: const ValueKey('printers-layouts'),
                  leading: const Icon(Icons.dashboard_customize_outlined),
                  title: const Text('Ticket and bill layouts'),
                  subtitle: const Text('Customize fields, sizes, 2D barcodes, logos and profiles per paper type.'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    PosPageRoute(
                      builder: (_) => PrintLayoutsScreen(api: widget.api, token: widget.token),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (missing.isNotEmpty) ...[_missingCard(context, missing), const SizedBox(height: 12)],
          if (_settings!.source == 'env' && _rows.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
              child: Text(
                'These printers come from the hub\'s POS_PRINTERS setting. Save to keep them here, where they can '
                'be changed from any screen.',
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          if (_rows.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
              child: Text(
                'No printer yet. Add one by its address, or find the printers on the network.',
                style: theme.textTheme.bodyMedium,
              ),
            ),
          for (var i = 0; i < _rows.length; i++) ...[_printerCard(context, i), const SizedBox(height: 12)],
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              TextButton.icon(
                key: const ValueKey('printer-add'),
                onPressed: () => _add(),
                icon: const Icon(Icons.add),
                label: const Text('Add printer'),
              ),
              TextButton.icon(
                key: const ValueKey('printer-scan'),
                onPressed: _scanning
                    ? null
                    : () async {
                        await _scan();
                        if (mounted) setState(() => _listShown = true);
                      },
                icon: _scanning
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.wifi_find_outlined),
                label: Text(_scanning ? 'Looking…' : 'Find printers on the network'),
              ),
            ],
          ),
          if (_scanMessage != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
              child: Text(_scanMessage!, style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
            ),
          if (_listShown && _found != null && _found!.isNotEmpty) ...[const SizedBox(height: 12), _foundCard(context)],
          const SizedBox(height: 12),
          _takeoutCard(context),
          if (aside != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
              child: Text(aside, style: TextStyle(color: scheme.error)),
            ),
        ],
      );
    }
    return SaveBarScaffold(
      appBar: AppBar(title: const OneLine('Printers')),
      changed: waits,
      always: fromHub,
      onSave: _busy ? null : _save,
      saveKey: const ValueKey('printers-save'),
      waiting: waits ? 'Changes not saved' : 'Not kept in the app yet',
      problems: [if (_message != null) (about: null, text: _message!)],
      unsaved: 'Your changes to the printers are not saved.',
      child: Center(
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 640), child: body),
      ),
    );
  }

  /// The stations the menu prints at with no printer: one tap adds the printer, the address to be typed.
  Widget _missingCard(BuildContext context, List<StationInfo> missing) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      color: scheme.errorContainer.withValues(alpha: 0.35),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: scheme.error),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    missing.length == 1
                        ? 'The menu prints at a station with no printer'
                        : 'The menu prints at ${missing.length} stations with no printer',
                    style: theme.textTheme.titleSmall,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Until each has a printer, its dishes print on the first printer in the list. Tap one to add its printer.',
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final station in missing)
                  ActionChip(
                    key: ValueKey('missing:${station.code}'),
                    avatar: const Icon(Icons.add, size: 18),
                    label: OnAChip(station.why.isEmpty ? station.name : '${station.name} · ${station.why}'),
                    onPressed: () => _add(station: station.code),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// What the hub found on the LAN: each receipt printer with an Add button (or the station it already
  /// prints for), and whatever else answers on the printer port by its name, so it is not a mystery.
  Widget _foundCard(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            leading: const Icon(Icons.print_outlined),
            title: Text('${_found!.length} ${_found!.length == 1 ? 'printer' : 'printers'} on the network'),
            trailing: IconButton(
              tooltip: 'Close the list',
              icon: const Icon(Icons.close),
              onPressed: () => setState(() => _listShown = false),
            ),
          ),
          for (final found in _found!)
            ListTile(
              key: ValueKey('found:${found.address}'),
              dense: true,
              title: Text(found.address),
              subtitle: Text(found.line, style: theme.textTheme.bodySmall),
              trailing: switch (_rows.where((r) => r.where == found.address).firstOrNull) {
                final row? => Text(row.stations.isEmpty ? 'Added' : _stationsOf(row)),
                null when found.other => null, // an office printer: listed so it is not a mystery, not offered
                null => TextButton(
                  key: ValueKey('found-add:${found.address}'),
                  onPressed: () => _add(address: found.address, identity: found),
                  child: const Text('Add'),
                ),
              },
            ),
        ],
      ),
    );
  }

  /// The station a to-go order prints whole at, besides each dish's own station.
  Widget _takeoutCard(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final choices = _stationChoices;
    final value = choices.any((s) => s.code == _takeout) ? _takeout : null;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('To-go orders', style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            Text(
              'A counter, phone, online, delivery or catering order prints whole at this station too, for the bag to '
              'be packed and checked; each dish still prints where it is cooked.',
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              key: const ValueKey('takeout-station'),
              initialValue: value,
              // as wide as its box, and a station of a long name cut with dots: it ran out of the box
              // (docs/how-much-fits.md, "A list that is picked from")
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Print whole at',
                isDense: true,
                border: OutlineInputBorder(),
              ),
              items: [
                const DropdownMenuItem(value: null, child: Text('Nowhere else', overflow: TextOverflow.ellipsis)),
                for (final s in choices)
                  DropdownMenuItem(
                    value: s.code,
                    child: Text(s.name, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (v) => setState(() => _takeout = v),
            ),
            if (_bagStations case final ticked?) ...[
              const SizedBox(height: 16),
              Text('A ticket for each bag', style: theme.textTheme.titleSmall),
              const SizedBox(height: 4),
              Text(
                'An order rung into bags prints a ticket for each bag at the station above. Tick the stations '
                "that pack several dishes together (a sushi bar's trays) to print one for each bag there too.",
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              Wrap(
                key: const ValueKey('bag-stations'),
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final s in choices)
                    if (s.code != _takeout)
                      FilterChip(
                        key: ValueKey('bag-station:${s.code}'),
                        label: OnAChip(s.name),
                        selected: ticked.contains(s.code),
                        onSelected: (on) => setState(() => on ? ticked.add(s.code) : ticked.remove(s.code)),
                      ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
