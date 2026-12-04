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
mixin _LocationDeskPhones on _LocationSettingsCore, _LocationWaiting {
  int _phonesAdded = 0;
  Map<String, dynamic>? _pbx; // how the hub stands with the PBX; null until it answers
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
  String get _pbxLine {
    final pbx = _pbx;
    if (pbx == null) return 'The hub has not said how it stands with the PBX';
    if (pbx['configured'] != true) return 'The hub is not linked to the PBX yet: see the hub guide (hubctl pbx)';
    final host = pbx['host'] ?? 'the PBX';
    if (pbx['connected'] == true) {
      return 'Hub watching $host · ${pbx['answers'] ?? 0} calls answered, ${pbx['pops'] ?? 0} opened on a screen';
    }
    return 'Hub cannot reach $host: ${pbx['last_error'] ?? 'not connected'}';
  }

  /// A desk phone: its extension, picked from the PBX's (typed when the hub lists none, or after "Other"),
  /// the screen it is linked to, picked from the ones the hub knows with this one first (or typed after
  /// "Other"), and the bin.
  Widget _phoneRow(BuildContext context, int i) {
    final phone = _phones[i];
    final narrow = MediaQuery.sizeOf(context).width < 380;
    return Padding(
      key: ValueKey('desk-phone:${phone.key}'),
      padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
      child: Row(
        children: [
          SizedBox(
            width: narrow ? 108 : 136,
            child: _extensions.isEmpty || phone.extensionTyped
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
                  ),
          ),
          SizedBox(width: narrow ? 8 : 12),
          Expanded(
            child: phone.deviceTyped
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
                  ),
          ),
          IconButton(
            key: ValueKey('desk-delete:$i'),
            tooltip: 'Remove',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _removePhone(phone),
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
  /// and a touch screen brings up its keyboard.
  Widget _pullDown({
    required Key key,
    required String label,
    required TextEditingController controller,
    required List<(String, String)> items,
    required VoidCallback onOther,
    required FocusNode typing,
  }) {
    final current = controller.text.trim();
    return InputDecorator(
      decoration: InputDecoration(isDense: true, labelText: label),
      isEmpty: current.isEmpty,
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          key: key,
          value: current.isEmpty ? null : current,
          isExpanded: true,
          isDense: true,
          items: [
            for (final (value, shown) in items)
              DropdownMenuItem(
                value: value,
                child: Text(shown, overflow: TextOverflow.ellipsis),
              ),
            const DropdownMenuItem(value: _other, child: Text('Other…')),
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
        ),
      ),
    );
  }

  /// Back from typing to the list (the typed text stays as the pick).
  Widget _backToList(Key key, VoidCallback back) => IconButton(
    key: key,
    tooltip: 'Pick from the list',
    icon: const Icon(Icons.arrow_drop_down),
    onPressed: () => setState(back),
  );

  /// The PBX's extensions, lowest first, an offline one marked, with [current] among them even when the PBX
  /// does not list it (it was typed, or the PBX has changed).
  List<(String, String)> _extensionItems(String current) {
    final known = {for (final ext in _extensions) ext.extension: ext.online};
    final numbers = [...known.keys, if (current.isNotEmpty && !known.containsKey(current)) current]
      ..sort((a, b) => (int.tryParse(a) ?? 1 << 30).compareTo(int.tryParse(b) ?? 1 << 30));
    return [for (final number in numbers) (number, known[number] == false ? '$number (offline)' : number)];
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
    return [if (here.isNotEmpty) (here, '$here (this device)'), for (final device in others) (device, device)];
  }
}
