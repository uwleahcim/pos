part of '../print_layouts_screen.dart';

/// The card over the editor's rows that says which profile is being edited: the default and the profiles
/// that take its place for specific orders, the rules such a profile is matched by (order types, stations,
/// kinds of ticket, paid or not, the bag's copy), a new profile, and the paper's width.
mixin _PrintLayoutsOrganizer on _PrintLayoutsCore, _PrintLayoutsChanges, _PrintLayoutsProfiles {
  List<LayoutProfile> _overridesOf(String docType) => [
    for (final p in _profiles)
      if (p.docType == docType && !p.isDefault) p,
  ];

  bool _isProfileCustomized(PrintLayoutsSettings loaded, LayoutProfile profile) {
    final matchedById = loaded.defaults.where((d) => d.id == profile.id).firstOrNull;
    if (matchedById == null && !profile.isDefault) return true;
    final std = matchedById ?? loaded.defaults.where((d) => d.docType == profile.docType && d.isDefault).firstOrNull;
    if (profile.paperWidth != (std?.paperWidth ?? '80mm')) return true;
    if (std == null) return false;
    final stdJson = jsonEncode([for (final e in std.elements) e.toJson()]);
    final curJson = jsonEncode([for (final e in profile.elements) e.toJson()]);
    return stdJson != curJson;
  }

  Widget _badgePill(BuildContext context, String label, {required Color bg, required Color fg}) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(color: fg, fontWeight: FontWeight.w700, fontSize: 10.5),
      ),
    );
  }

  Widget _profileOrganizerCard(BuildContext context, PrintLayoutsSettings loaded, LayoutProfile profile) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final defaultProfile = _defaultProfileOf(_selectedDocType);
    final overrides = _overridesOf(_selectedDocType);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // A. Default base layout (always listed first so the fallback hierarchy is obvious)
            if (defaultProfile != null) ...[
              Builder(
                builder: (context) {
                  final selected = defaultProfile.id == profile.id;
                  final customized = _isProfileCustomized(loaded, defaultProfile);
                  final baseDesc = defaultProfile.match.describe(
                    docType: defaultProfile.docType,
                    isDefault: true,
                    stationNames: loaded.stationNames,
                  );
                  return Material(
                    color: selected ? scheme.secondaryContainer.withAlpha(140) : scheme.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(
                      key: ValueKey('profile:${defaultProfile.id}'),
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => _selectProfile(defaultProfile),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: selected ? scheme.primary : scheme.outlineVariant,
                            width: selected ? 1.5 : 1.0,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                              size: 19,
                              color: selected ? scheme.primary : scheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        defaultProfile.name,
                                        style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                                      ),
                                      _badgePill(
                                        context,
                                        'DEFAULT',
                                        bg: scheme.primaryContainer,
                                        fg: scheme.onPrimaryContainer,
                                      ),
                                      if (customized)
                                        _badgePill(
                                          context,
                                          'Customized',
                                          bg: scheme.tertiaryContainer,
                                          fg: scheme.onTertiaryContainer,
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    overrides.isEmpty
                                        ? baseDesc
                                        : '$baseDesc · Used whenever no override below matches',
                                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 10),
            ],

            // B. Conditional overrides (evaluated #1, #2, … before falling back to Default)
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Overrides for specific orders', style: theme.textTheme.labelLarge),
                      Text(
                        overrides.isEmpty
                            ? 'Optional — add one if specific orders or stations need their own layout.'
                            : 'Checked in order (#1 first) before falling back to ${defaultProfile?.name ?? 'Default'}.',
                        style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                ActionChip(
                  key: const ValueKey('layout-profile-add'),
                  visualDensity: VisualDensity.compact,
                  avatar: const Icon(Icons.add, size: 17),
                  label: const Text('New profile'),
                  onPressed: _addProfile,
                ),
              ],
            ),
            if (overrides.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final (oi, ov) in overrides.indexed)
                Builder(
                  builder: (context) {
                    final selected = ov.id == profile.id;
                    final customized = _isProfileCustomized(loaded, ov);
                    final canEditRules = ov.docType == 'ticket' || ov.docType == 'bill';
                    return Container(
                      margin: EdgeInsets.only(top: oi == 0 ? 0 : 6),
                      decoration: BoxDecoration(
                        color: selected ? scheme.secondaryContainer.withAlpha(110) : scheme.surfaceContainerLowest,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: selected ? scheme.primary : scheme.outlineVariant,
                          width: selected ? 1.5 : 1.0,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          InkWell(
                            key: ValueKey('profile:${ov.id}'),
                            borderRadius: BorderRadius.vertical(
                              top: const Radius.circular(10),
                              bottom: Radius.circular(selected && canEditRules && _rulesExpanded ? 0 : 10),
                            ),
                            onTap: () => _selectProfile(ov),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(10, 7, 6, 7),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Icon(
                                        selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                                        size: 19,
                                        color: selected ? scheme.primary : scheme.onSurfaceVariant,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Wrap(
                                              spacing: 6,
                                              runSpacing: 4,
                                              crossAxisAlignment: WrapCrossAlignment.center,
                                              children: [
                                                _badgePill(
                                                  context,
                                                  '#${oi + 1}',
                                                  bg: scheme.surfaceContainerHighest,
                                                  fg: scheme.onSurfaceVariant,
                                                ),
                                                Text(
                                                  ov.name,
                                                  style: theme.textTheme.bodyMedium?.copyWith(
                                                    fontWeight: FontWeight.w600,
                                                    color: ov.enabled ? null : scheme.outline,
                                                  ),
                                                ),
                                                if (!ov.enabled)
                                                  _badgePill(
                                                    context,
                                                    'Off',
                                                    bg: scheme.surfaceContainerHighest,
                                                    fg: scheme.outline,
                                                  )
                                                else if (customized)
                                                  _badgePill(
                                                    context,
                                                    'Customized',
                                                    bg: scheme.tertiaryContainer,
                                                    fg: scheme.onTertiaryContainer,
                                                  )
                                                else
                                                  _badgePill(
                                                    context,
                                                    'Standard',
                                                    bg: scheme.surfaceContainerHighest,
                                                    fg: scheme.onSurfaceVariant,
                                                  ),
                                              ],
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              ov.match.describe(
                                                docType: ov.docType,
                                                isDefault: false,
                                                stationNames: loaded.stationNames,
                                              ),
                                              style: theme.textTheme.bodySmall?.copyWith(
                                                color: ov.enabled ? scheme.onSurfaceVariant : scheme.outline,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Switch(
                                        key: selected
                                            ? const ValueKey('profile-enabled')
                                            : ValueKey('override-enabled:${ov.id}'),
                                        value: ov.enabled,
                                        onChanged: (on) =>
                                            _updateProfileById(ov.id, (cur) => cur.copyWith(enabled: on)),
                                      ),
                                    ],
                                  ),
                                  // (under the row and not in it: beside the switch its words are cut on a small phone)
                                  if (selected && canEditRules)
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(27, 4, 0, 0),
                                      child: Turns(
                                        child: ActionChip(
                                          key: const ValueKey('toggle-match-rules'),
                                          visualDensity: VisualDensity.compact,
                                          avatar: const Icon(Icons.tune_outlined, size: 15),
                                          label: Text(_rulesExpanded ? 'Hide when used' : 'Edit when used'),
                                          onPressed: () => setState(() => _rulesExpanded = !_rulesExpanded),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          Unfold(
                            open: selected && canEditRules && _rulesExpanded,
                            builder: (context) => Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const Divider(height: 1),
                                Padding(
                                  padding: const EdgeInsets.all(10),
                                  child: _matchRulesEditor(context, loaded, ov),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
            ],

            // C. Paper roll width for the active profile
            const Divider(height: 18),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Paper width (${profile.name}):', style: theme.textTheme.labelLarge),
                Wrap(
                  key: const ValueKey('layout-paper-width'),
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      key: const ValueKey('paper-width:80mm'),
                      visualDensity: VisualDensity.compact,
                      label: const Text('80 mm (standard)'),
                      selected: profile.paperWidth == '80mm',
                      onSelected: (_) => _updateActiveProfile(profile.copyWith(paperWidth: '80mm')),
                    ),
                    ChoiceChip(
                      key: const ValueKey('paper-width:58mm'),
                      visualDensity: VisualDensity.compact,
                      label: const Text('58 mm (narrow)'),
                      selected: profile.paperWidth == '58mm',
                      onSelected: (_) => _updateActiveProfile(profile.copyWith(paperWidth: '58mm')),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _matchRulesEditor(BuildContext context, PrintLayoutsSettings loaded, LayoutProfile profile) {
    final theme = Theme.of(context);
    final match = profile.match;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (profile.docType == 'bill') ...[
          Text('Check status', style: theme.textTheme.labelLarge),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (val, label) in const [
                ('any', 'Any check'),
                ('unpaid', 'Unpaid bill'),
                ('paid', 'Paid receipt'),
              ])
                ChoiceChip(
                  key: ValueKey('match-pay:$val'),
                  label: Text(label),
                  selected: match.paymentState == val,
                  onSelected: (_) => _updateActiveProfile(profile.copyWith(match: match.copyWith(paymentState: val))),
                ),
            ],
          ),
          const SizedBox(height: 10),
        ],
        Text('Order types (none picked = any)', style: theme.textTheme.labelLarge),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final MapEntry(:key, :value) in orderTypeLabels.entries)
              FilterChip(
                key: ValueKey('match-order:$key'),
                label: Text(value),
                selected: match.orderTypes.contains(key),
                onSelected: (on) {
                  final next = [
                    for (final k in orderTypeLabels.keys)
                      if (k == key ? on : match.orderTypes.contains(k)) k,
                  ];
                  _updateActiveProfile(profile.copyWith(match: match.copyWith(orderTypes: next)));
                },
              ),
          ],
        ),
        if (profile.docType == 'ticket') ...[
          const SizedBox(height: 10),
          Text('Copy kind', style: theme.textTheme.labelLarge),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ChoiceChip(
                label: const Text('Any ticket'),
                selected: match.bagCopy == null,
                onSelected: (_) => _updateActiveProfile(profile.copyWith(match: match.copyWith(bagCopy: null))),
              ),
              ChoiceChip(
                label: const Text('Bag copy only'),
                selected: match.bagCopy == true,
                onSelected: (_) => _updateActiveProfile(profile.copyWith(match: match.copyWith(bagCopy: true))),
              ),
              ChoiceChip(
                label: const Text('Cooking stations only'),
                selected: match.bagCopy == false,
                onSelected: (_) => _updateActiveProfile(profile.copyWith(match: match.copyWith(bagCopy: false))),
              ),
            ],
          ),
          if (loaded.stations.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('Stations (none picked = all stations)', style: theme.textTheme.labelLarge),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final st in loaded.stations)
                  FilterChip(
                    key: ValueKey('match-station:${st.code}'),
                    label: Text(st.name),
                    selected: match.stations.contains(st.code),
                    onSelected: (on) {
                      final next = [
                        for (final s in loaded.stations)
                          if (s.code == st.code ? on : match.stations.contains(s.code)) s.code,
                      ];
                      _updateActiveProfile(profile.copyWith(match: match.copyWith(stations: next)));
                    },
                  ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Text('Ticket kinds (none picked = all)', style: theme.textTheme.labelLarge),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final MapEntry(:key, :value) in ticketKindLabels.entries)
                FilterChip(
                  key: ValueKey('match-kind:$key'),
                  label: Text(value),
                  selected: match.ticketKinds.contains(key),
                  onSelected: (on) {
                    final next = [
                      for (final k in ticketKindLabels.keys)
                        if (k == key ? on : match.ticketKinds.contains(k)) k,
                    ];
                    _updateActiveProfile(profile.copyWith(match: match.copyWith(ticketKinds: next)));
                  },
                ),
            ],
          ),
        ],
      ],
    );
  }
}
