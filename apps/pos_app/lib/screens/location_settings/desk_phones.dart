part of '../location_settings_screen.dart';

/// One desk phone as the screen edits it: its extension and the device it is linked to, each picked from a
/// list or, after "Other", typed.
class _PhoneRow {
  _PhoneRow(this.key, {required String extension, required String device})
    : extension = TextEditingController(text: extension),
      device = TextEditingController(text: device);
  final String key;
  final TextEditingController extension;
  final TextEditingController device;
  bool extensionTyped = false;
  bool deviceTyped = false;
  final FocusNode extensionFocus = FocusNode();
  final FocusNode deviceFocus = FocusNode();

  DeskPhoneLink get link => DeskPhoneLink(extension: extension.text.trim(), device: device.text.trim());

  void dispose() {
    extension.dispose();
    device.dispose();
    extensionFocus.dispose();
    deviceFocus.dispose();
  }
}

/// The desk phones' card: which screen each desk phone is linked to, each picked from what the PBX and the
/// hub list or, after "Other", typed; and how the hub stands with the PBX. They wait for the screen's Save.
mixin _LocationDeskPhones on _LocationSettingsCore, _LocationAsking, _LocationWaiting {
  int _phonesAdded = 0;
  PbxLink? _pbx; // how the hub stands with the PBX; null until it answers
  List<PbxExtension> _extensions = []; // the PBX's extensions, as the hub lists them

  void _applyPhones(DeskPhoneLinks links) {
    for (final phone in _phones) {
      phone.dispose();
    }
    _phonesKept = links;
    _phones = [for (final link in links.links) _phone(link.extension, extension: link.extension, device: link.device)];
  }

  /// A desk phone's row, whose typing the Save bar follows.
  _PhoneRow _phone(String key, {required String extension, required String device}) {
    final row = _PhoneRow(key, extension: extension, device: device);
    row.extension.addListener(_typed);
    row.device.addListener(_typed);
    return row;
  }

  void _addPhone() => setState(() => _phones.add(_phone('new-${++_phonesAdded}', extension: '', device: '')));

  void _removePhone(_PhoneRow phone) => setState(() {
    _phones.remove(phone);
    phone.dispose();
  });

  /// One line on the hub's link to the PBX, which the desk phones depend on.
  String _pbxLine(PbxLink pbx) {
    if (!pbx.configured) return 'The hub is not linked to the PBX yet: see the hub guide (hubctl pbx)';
    final host = inParts(pbx.host ?? 'the PBX');
    if (pbx.connected) {
      final calls = pbx.answers == 1 ? 'call' : 'calls';
      return 'Hub watching $host · ${pbx.answers} $calls answered, ${pbx.pops} opened on a screen';
    }
    return 'Hub cannot reach $host: ${pbx.lastError ?? 'not connected'}';
  }

  /// What the frame of a pick list takes beside its words: its left side, and the arrow with the room around it.
  static const _pickSides = 58.0;

  /// The desk phones, one under the other. The screen a phone is linked to stands beside its extension where every name
  /// that can be picked is whole there, and under it where one is too long for that: for all phones alike, and by
  /// nothing that changes by itself (each extension counts as if its phone were offline) or that is being typed, so that
  /// no box moves under a finger.
  Widget _phoneRows(BuildContext context) {
    final words = Theme.of(context).textTheme.titleMedium; // (what a pick list is written in)
    final here = widget.device?.trim() ?? '';
    final extension = columnWide(context, _extensions.map((ext) => _offline(ext.extension)), words, least: 78);
    final names = [here, ..._devices, for (final link in _phonesKept.links) link.device];
    final name = columnWide(context, names, words);
    final marked =
        wordsWide(context, _thisDevice(here), words) - 8; // (an open list has 8 more for its words than a box)
    return LayoutBuilder(
      builder: (context, box) {
        final left = box.maxWidth - ExpressiveCardGroup.side - (extension + _pickSides) - 12 - 48 - 6;
        final beside = left >= math.max(name + _pickSides, marked);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < _phones.length; i++) _phoneRow(i, beside: beside ? extension + _pickSides : null),
          ],
        );
      },
    );
  }

  /// A desk phone: its extension, picked from the PBX's (typed when the hub lists none, or after "Other"),
  /// the screen it is linked to, picked from the ones the hub knows with this one first (or typed after
  /// "Other"), and the bin. The screen stands [beside] an extension that wide, or under it (null).
  Widget _phoneRow(int i, {required double? beside}) {
    final phone = _phones[i];
    final extension = _extensions.isEmpty || phone.extensionTyped
        ? TextField(
            key: ValueKey('desk-ext:$i'),
            controller: phone.extension,
            focusNode: phone.extensionFocus,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              isDense: true,
              labelText: 'Extension',
              hintText: '200',
              suffixIcon: _extensions.isEmpty
                  ? null
                  : _backToList(ValueKey('desk-ext-list:$i'), () => phone.extensionTyped = false),
            ),
          )
        : _pullDown(
            key: ValueKey('desk-ext-pick:$i'),
            label: 'Extension',
            controller: phone.extension,
            items: _extensionItems(phone.extension.text.trim()),
            onOther: () => phone.extensionTyped = true,
            typing: phone.extensionFocus,
          );
    final screen = phone.deviceTyped
        ? TextField(
            key: ValueKey('desk-dev:$i'),
            controller: phone.device,
            focusNode: phone.deviceFocus,
            autocorrect: false,
            decoration: InputDecoration(
              isDense: true,
              labelText: 'Device',
              hintText: 'tab1',
              suffixIcon: _backToList(ValueKey('desk-dev-list:$i'), () => phone.deviceTyped = false),
            ),
          )
        : _pullDown(
            key: ValueKey('desk-dev-pick:$i'),
            label: 'Device',
            controller: phone.device,
            items: _deviceItems(phone.device.text.trim()),
            onOther: () => phone.deviceTyped = true,
            typing: phone.deviceFocus,
          );
    final bin = IconButton(
      key: ValueKey('desk-delete:$i'),
      tooltip: 'Remove',
      icon: const Icon(Icons.delete_outline),
      onPressed: () => _removePhone(phone),
    );
    return Padding(
      key: ValueKey('desk-phone:${phone.key}'),
      padding: EdgeInsets.fromLTRB(ExpressiveCardGroup.side, beside == null ? 8 : 4, 6, beside == null ? 8 : 4),
      child: beside != null
          ? Row(
              children: [
                SizedBox(width: beside, child: extension),
                const SizedBox(width: 12),
                Expanded(child: screen),
                bin,
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: extension),
                    bin,
                  ],
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.only(right: ExpressiveCardGroup.side - 6),
                  child: screen,
                ),
              ],
            ),
    );
  }

  /// The value of the "Other…" entry at the end of each list; nothing a manager types can be it.
  static const _other = '\u0000other';

  /// A list to pick from, in the frame of a field: the pick goes to [controller] (whose text is the current
  /// pick, or nothing yet), and "Other…" at the end calls [onOther] with the text cleared, for typing: the
  /// field that takes the list's place gets the focus ([typing]) as soon as it is there, so one just types,
  /// and a touch screen brings up its keyboard. Closed, it says what was picked as the list does where that is whole,
  /// and else its name alone.
  Widget _pullDown({
    required Key key,
    required String label,
    required TextEditingController controller,
    required List<(String, String)> items,
    required VoidCallback onOther,
    required FocusNode typing,
  }) {
    final current = controller.text.trim();
    final all = [...items, (_other, 'Other…')];
    return DropdownButtonFormField<String>(
      key: key,
      initialValue: current.isEmpty ? null : current,
      isExpanded: true,
      decoration: InputDecoration(isDense: true, labelText: label),
      items: [
        for (final (value, shown) in all)
          DropdownMenuItem(
            value: value,
            child: Text(shown, overflow: TextOverflow.ellipsis),
          ),
      ],
      selectedItemBuilder: (context) => [
        for (final (value, shown) in all)
          LayoutBuilder(
            builder: (context, box) =>
                OneLine(firstThatFits(context, [shown, value], DefaultTextStyle.of(context).style, box.maxWidth)),
          ),
      ],
      onChanged: (picked) => setState(() {
        if (picked == _other) {
          controller.clear();
          onOther();
          WidgetsBinding.instance.addPostFrameCallback((_) => typing.requestFocus());
        } else if (picked != null) {
          controller.text = picked;
        }
      }),
    );
  }

  /// Back from typing to the list (the typed text stays as the pick).
  Widget _backToList(Key key, VoidCallback back) => IconButton(
    key: key,
    tooltip: 'Pick from the list',
    icon: const Icon(Icons.arrow_drop_down),
    onPressed: () => setState(back),
  );

  static String _offline(String extension) => '$extension (offline)';

  static String _thisDevice(String name) => '$name (this device)';

  /// The PBX's extensions, lowest first, an offline one marked, with [current] among them even when the PBX
  /// does not list it (it was typed, or the PBX has changed).
  List<(String, String)> _extensionItems(String current) {
    final known = {for (final ext in _extensions) ext.extension: ext.online};
    final numbers = [...known.keys, if (current.isNotEmpty && !known.containsKey(current)) current]
      ..sort((a, b) => (int.tryParse(a) ?? 1 << 30).compareTo(int.tryParse(b) ?? 1 << 30));
    return [for (final number in numbers) (number, known[number] == false ? _offline(number) : number)];
  }

  /// The screens: this one first, marked, then the ones the hub has heard from by name, with [current] among
  /// them even when the hub has not heard from it.
  List<(String, String)> _deviceItems(String current) {
    final here = widget.device?.trim() ?? '';
    final others = <String>{
      for (final device in _devices)
        if (device.toLowerCase() != here.toLowerCase()) device,
      if (current.isNotEmpty && current != here) current,
    }.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return [if (here.isNotEmpty) (here, _thisDevice(here)), for (final device in others) (device, device)];
  }
}
