part of '../printers_screen.dart';

/// One printer's card: its stations, how it prints a send for several of them (the groups that share a
/// ticket), its address (typed, or picked from the printers found), its language, and its fallbacks.
mixin _PrintersCard
    on _PrintersCore, _PrintersNames, _PrintersRows, _PrintersFinding, _PrintersFallbacks, _PrintersPapers {
  /// The words of the pick of a fallback, and of the button beside it.
  static const _addWords = 'Add fallback', _testWords = 'Test print';

  /// One printer: the stations it prints for, its address (typed, or picked from the printers found),
  /// language, fallbacks, test and bin.
  Widget _printerCard(BuildContext context, int i) {
    final row = _rows[i];
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final others = [
      for (final r in _rows)
        if (r != row && !row.fallbacks.contains(r.id)) r,
    ];
    final (note, alarming) = _languageNote(row);
    return Card(
      key: ValueKey('printer:${row.id}'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4, right: 8, bottom: 4),
                    child: Text(
                      row.stations.isEmpty ? 'New printer' : _title(row),
                      key: ValueKey('printer-title:${row.id}'),
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                ),
                if (i == 0 && _rows.length > 1)
                  Tooltip(
                    message: 'The first printer also takes every station that has no printer of its own',
                    child: Text('first', style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
                  ),
                IconButton(
                  key: ValueKey('printer-delete:${row.id}'),
                  tooltip: 'Remove this printer',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _remove(row),
                ),
              ],
            ),
            _stationsField(context, row),
            if (row.tickets != null && row.stations.length > 1) _ticketsField(context, row),
            const SizedBox(height: 12),
            Padding(padding: const EdgeInsets.only(right: 8), child: _addressField(context, row)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Language', style: theme.textTheme.labelLarge),
                ChoiceChip(
                  key: ValueKey('printer-dialect-auto:${row.id}'),
                  showCheckmark: false,
                  avatar: row.identifying
                      ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                      : null,
                  label: Text(row.detected == null ? 'Auto' : 'Auto: ${dialectShort[row.detected] ?? row.detected}'),
                  selected: row.dialect == autoDialect,
                  // a tap asks the printer, whether Auto was already picked or not
                  onSelected: (_) {
                    setState(() => row.dialect = autoDialect);
                    _identify(row);
                  },
                ),
                for (final language in dialectShort.entries)
                  ChoiceChip(
                    key: ValueKey('printer-dialect-${language.key}:${row.id}'),
                    showCheckmark: false,
                    label: Text(language.value),
                    selected: row.dialect == language.key,
                    onSelected: (_) => setState(() => row.dialect = language.key),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 6, 8, 0),
              child: Text(
                note,
                key: ValueKey('printer-identity:${row.id}'),
                style: theme.textTheme.bodySmall?.copyWith(color: alarming ? scheme.error : scheme.onSurfaceVariant),
              ),
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text('When it is down, print its tickets at', style: theme.textTheme.labelLarge),
            ),
            if (row.fallbacks.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 4, 8, 0),
                child: Text(
                  'No fallback: its tickets wait until it answers again.',
                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            // with two or more, where each stands is when it is tried: said once, and no number on a row
            if (row.fallbacks.length > 1)
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 4, 8, 0),
                child: Text(
                  'The top one is tried first. Drag one by its handle to put it earlier or later.',
                  key: ValueKey('printer-fallbacks-order:${row.id}'),
                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            ReorderableListView.builder(
              key: ValueKey('printer-fallbacks:${row.id}'),
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              itemCount: row.fallbacks.length,
              onReorderItem: (from, to) => setState(() => row.fallbacks.insert(to, row.fallbacks.removeAt(from))),
              itemBuilder: (context, j) => _fallbackRow(context, row, j),
            ),
            LayoutBuilder(
              builder: (context, box) {
                final add = others.isEmpty
                    ? null
                    : DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          key: ValueKey('fallback-add:${row.id}'),
                          isExpanded: true,
                          hint: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.add, size: 18),
                              SizedBox(width: 4),
                              Flexible(child: Text(_addWords, overflow: TextOverflow.ellipsis)),
                            ],
                          ),
                          items: [for (final other in others) _fallbackChoice(context, row, other)],
                          onChanged: (picked) => setState(() {
                            if (picked != null) row.fallbacks.add(picked);
                          }),
                        ),
                      );
                // what this printer printed; a printer not saved yet has printed nothing
                final logged = _settings!.printers.any((p) => p.id == row.id);
                final buttons = [
                  if (logged)
                    IconButton(
                      key: ValueKey('printer-log:${row.id}'),
                      tooltip: 'Print log of this printer',
                      icon: const Icon(Icons.receipt_long_outlined),
                      onPressed: () => _log(row),
                    ),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 170), // on two lines in very large type
                    child: TextButton.icon(
                      key: ValueKey('printer-test:${row.id}'),
                      onPressed: () => _test(row),
                      icon: const Icon(Icons.print_outlined, size: 18),
                      label: const Text(_testWords),
                    ),
                  ),
                ];
                // The buttons go under the pick where its words would be cut beside them: a phone with large type.
                final pick = 18 + 4 + wordsWide(context, _addWords, theme.textTheme.titleMedium) + 24;
                final press =
                    (logged ? 48 : 0) + 12 + 18 + 8 + wordsWide(context, _testWords, theme.textTheme.labelLarge) + 16;
                return add != null && pick + press > box.maxWidth
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          add,
                          Row(mainAxisAlignment: MainAxisAlignment.end, children: buttons),
                        ],
                      )
                    // as wide as the card allows, so the list under it has room to say why a printer cannot be picked
                    : Row(
                        children: [
                          if (add != null) Expanded(child: add) else const Spacer(),
                          ...buttons,
                        ],
                      );
              },
            ),
          ],
        ),
      ),
    );
  }

  /// The stations the printer prints for, each a chip with its own bin, and a list to add another from: the
  /// stations no printer has yet, or a new one by its code.
  Widget _stationsField(BuildContext context, _PrinterRow row) {
    final theme = Theme.of(context);
    final taken = {for (final r in _rows) ...r.stations};
    final free = [
      for (final s in _stationChoices)
        if (!taken.contains(s.code)) s,
    ];
    final typed = row.stationTyped || (_stationChoices.isEmpty && row.stations.isEmpty);
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Prints for', style: theme.textTheme.labelLarge),
              for (final code in row.stations)
                InputChip(
                  key: ValueKey('printer-station:${row.id}:$code'),
                  label: OnAChip(_nameOf(code)),
                  deleteButtonTooltipMessage: 'Take ${_nameOf(code)} off this printer',
                  onDeleted: () => setState(() {
                    row.stations.remove(code);
                    row.groups = keptGroups(row.stations, row.groups); // and out of the group it was in
                  }),
                ),
              if (!typed)
                // As wide as its longest name where that fits, and no wider than the card: a station of a
                // long name is cut with dots (docs/how-much-fits.md, "A list that is picked from").
                IntrinsicWidth(
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      key: ValueKey('printer-station-add:${row.id}'),
                      isExpanded: true,
                      hint: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.add, size: 18),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              row.stations.isEmpty ? 'Pick the station' : 'Add a station',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      items: [
                        for (final s in free)
                          DropdownMenuItem(
                            value: s.code,
                            child: Text(
                              s.known && s.dishes == 0 && s.choices == 0 && !s.takeout
                                  ? '${s.name} (nothing prints here yet)'
                                  : s.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        const DropdownMenuItem(
                          value: _other,
                          child: Text('A new station…', overflow: TextOverflow.ellipsis),
                        ),
                      ],
                      onChanged: (v) => setState(() {
                        if (v == _other) {
                          row.stationCode.clear();
                          row.stationTyped = true;
                        } else if (v != null) {
                          row.stations.add(v);
                        }
                      }),
                    ),
                  ),
                ),
            ],
          ),
          if (typed)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: TextField(
                key: ValueKey('printer-station-code:${row.id}'),
                controller: row.stationCode,
                autocorrect: false,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  isDense: true,
                  labelText: 'Station code',
                  hintText: 'dessert',
                  helperText: 'Letters and digits, as the menu editor will show it under Prints at',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    key: ValueKey('printer-station-commit:${row.id}'),
                    tooltip: 'Add this station',
                    icon: const Icon(Icons.check),
                    onPressed: () => setState(() => _commitStation(row)),
                  ),
                ),
                onChanged: (_) => setState(() {}), // a station being typed waits to be saved too
                onSubmitted: (_) => setState(() => _commitStation(row)),
              ),
            ),
        ],
      ),
    );
  }

  /// "Wok 1 + Wok 2", as a ticket for those stations is headed ("Wok 1 + 3 more" past three).
  String _head(List<String> stations) {
    final names = stations.map(_nameOf).toList();
    return names.length <= 3 ? names.join(' + ') : '${names.first} + ${names.length - 1} more';
  }

  /// How a printer for several stations prints one send: every dish on one ticket, or a ticket for each
  /// station. With a ticket each, the stations that share one all the same: each group a chip with its own
  /// bin (a tap changes it), and a button to group more.
  Widget _ticketsField(BuildContext context, _PrinterRow row) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final each = row.tickets == eachTicket;
    final groups = keptGroups(row.stations, row.groups);
    final loose = [
      for (final code in row.stations)
        if (!groups.any((g) => g.contains(code))) code,
    ];
    final sets = row.sets;
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 12, 8, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Tickets', style: theme.textTheme.labelLarge),
              ChoiceChip(
                key: ValueKey('printer-tickets-one:${row.id}'),
                showCheckmark: false,
                label: const Text('One for all'),
                selected: !each,
                onSelected: (_) => setState(() => row.tickets = oneTicket),
              ),
              ChoiceChip(
                key: ValueKey('printer-tickets-each:${row.id}'),
                showCheckmark: false,
                label: const Text('One per station'),
                selected: each,
                onSelected: (_) => setState(() => row.tickets = eachTicket),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              each
                  ? 'A ticket for each of: ${sets.map(_head).join(' · ')}'
                  : 'Their dishes come out on one ticket, headed ${_head(row.stations)}.',
              key: ValueKey('printer-tickets-note:${row.id}'),
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          // Two stations grouped are one ticket for all, which the choice above already says.
          if (each && row.stations.length > 2)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('Print together', style: theme.textTheme.labelLarge),
                  for (final group in groups)
                    InputChip(
                      key: ValueKey('printer-group:${row.id}:${group.first}'),
                      label: OnAChip(group.map(_nameOf).join(' + ')),
                      tooltip: 'Change which stations print together',
                      onPressed: () => _group(row, group),
                      deleteButtonTooltipMessage: 'Print ${group.map(_nameOf).join(' and ')} apart',
                      onDeleted: () => setState(() {
                        row.groups = [
                          for (final other in groups)
                            if (other.first != group.first) other,
                        ];
                      }),
                    ),
                  if (loose.length > 1)
                    ActionChip(
                      key: ValueKey('printer-group-add:${row.id}'),
                      avatar: const Icon(Icons.add, size: 18),
                      label: const Text('Group stations'),
                      onPressed: () => _group(row, null),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// Asks which of the printer's stations print together on one ticket: a new group, or [group] changed.
  /// The stations of its other groups are not offered; a station is on one ticket.
  Future<void> _group(_PrinterRow row, List<String>? group) async {
    final groups = keptGroups(row.stations, row.groups);
    // which group it is, by its first station: the lists themselves are made anew on every build
    final at = group == null ? -1 : groups.indexWhere((g) => g.first == group.first);
    final others = {
      for (var i = 0; i < groups.length; i++)
        if (i != at) ...groups[i],
    };
    final picked = await showDialog<List<String>>(
      context: context,
      builder: (context) => _GroupDialog(
        stations: [
          for (final code in row.stations)
            if (!others.contains(code)) code,
        ],
        picked: at < 0 ? const [] : groups[at],
        nameOf: _nameOf,
      ),
    );
    if (picked == null || !mounted || !_rows.contains(row)) return;
    setState(() {
      row.groups = keptGroups(row.stations, [
        for (var i = 0; i < groups.length; i++) i == at ? picked : groups[i],
        if (at < 0) picked,
      ]);
    });
  }

  /// The printer's address: typed, with the magnifier that turns the field into a list of the printers on
  /// the network; "Other" in that list turns it back.
  Widget _addressField(BuildContext context, _PrinterRow row) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (row.looking) {
      return InputDecorator(
        decoration: const InputDecoration(isDense: true, labelText: 'Printer', border: OutlineInputBorder()),
        child: Row(
          children: [
            const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
            const SizedBox(width: 12),
            Expanded(child: Text('Looking for printers on the network…', style: theme.textTheme.bodyMedium)),
          ],
        ),
      );
    }
    if (!row.picking) {
      return TextField(
        key: ValueKey('printer-address:${row.id}'),
        controller: row.address,
        focusNode: row.addressFocus,
        autocorrect: false,
        keyboardType: TextInputType.url,
        decoration: InputDecoration(
          isDense: true,
          labelText: 'IP address',
          hintText: '172.19.1.162',
          border: const OutlineInputBorder(),
          suffixIcon: IconButton(
            key: ValueKey('printer-detect:${row.id}'),
            tooltip: 'Pick from the printers on the network',
            icon: const Icon(Icons.search),
            onPressed: () => _pick(row),
          ),
        ),
        onChanged: (_) => setState(() {
          row.identity = null;
          row.detected = null;
        }),
        onSubmitted: (_) {
          if (row.dialect == autoDialect) _identify(row);
        },
      );
    }
    final found = _found ?? const <FoundPrinter>[];
    final here = row.where;
    final faint = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    // Each choice: what the list shows (two lines where there is more to say) and what the closed field shows.
    final choices = <(String, bool, String, String?)>[
      if (here.isNotEmpty && !found.any((f) => f.address == here)) (here, true, here, 'not found on the network'),
      for (final f in found) (f.address, !f.other, f.pick, _choiceNote(row, f)),
      (_again, true, 'Look again', null),
      (_other, true, 'Other: type the address', null),
    ];
    return KeyedSubtree(
      // a new list, or an address set from elsewhere, starts the field afresh on what stands now
      key: ValueKey('printer-pick-at:${row.id}:$here:$_scans'),
      child: DropdownButtonFormField<String>(
        key: ValueKey('printer-pick:${row.id}'),
        initialValue: here.isEmpty ? null : here,
        isExpanded: true,
        hint: Text(found.isEmpty ? 'No printer found' : 'Pick a printer'),
        decoration: const InputDecoration(isDense: true, labelText: 'Printer', border: OutlineInputBorder()),
        selectedItemBuilder: (context) => [
          for (final (_, _, line, _) in choices)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(line, overflow: TextOverflow.ellipsis),
            ),
        ],
        items: [
          for (final (value, enabled, line, note) in choices)
            DropdownMenuItem(
              value: value,
              enabled: enabled, // an office printer is named so it is not a mystery, and is not to be picked
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    line,
                    overflow: TextOverflow.ellipsis,
                    style: enabled ? null : TextStyle(color: scheme.onSurface.withValues(alpha: 0.38)),
                  ),
                  if (note != null) Text(note, overflow: TextOverflow.ellipsis, style: faint),
                ],
              ),
            ),
        ],
        onChanged: (value) => _picked(row, value),
      ),
    );
  }

  /// What a row's list says under a found printer: that it cannot print tickets, or the stations it prints
  /// for already when another card has it ("prints for Wok 1 + Wok 2").
  String? _choiceNote(_PrinterRow row, FoundPrinter found) {
    if (found.other) return 'not a receipt printer';
    final user = _rows.where((r) => r != row && r.where == found.address).firstOrNull;
    return user == null || user.stations.isEmpty ? null : 'prints for ${_stationsOf(user)}';
  }

  /// The line under the language: what the printer answered, or what to do; and whether it is a warning.
  (String, bool) _languageNote(_PrinterRow row) {
    final identity = row.identity;
    final auto = row.dialect == autoDialect;
    const untold = 'Until it answers, its tickets go out as ESC/POS.';
    if (row.identifying) return ('Asking the printer…', false);
    if (identity != null) {
      if (!identity.reachable) return ('Nothing answers at ${identity.address}.${auto ? ' $untold' : ''}', true);
      if (identity.other) return ('The printer says: ${identity.line}', true);
      final says = 'The printer says: ${identity.line}';
      if (identity.dialect == null) return (auto ? '$says. $untold' : says, auto);
      if (!auto && identity.dialect != row.dialect) {
        return ('$says, and ${dialectShort[row.dialect] ?? row.dialect} is set here.', true);
      }
      return (says, false);
    }
    if (!auto) return ('ESC/POS for an Epson and most others, Star for a Star printer in StarPRNT mode.', false);
    if (row.detected != null) {
      return ('Auto prints in the language the printer answered with. Tap Auto to ask it again.', false);
    }
    return ('Tap Auto to ask the printer which language it speaks. $untold', false);
  }
}
