import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../device_name.dart';
import '../hub_finder.dart';

/// What a terminal's Settings fill in by themselves on a device that is being set up (docs/finding-hubs.md):
///
/// - **The device's name.** A terminal with no name starts with the device's own in the box ([ownName]).
///   Once a hub is found it is asked which screens it hears from, and a name one of them has gets the first
///   free number after it (`iPad2`): the hub tells the screens apart by their names.
/// - **The hub's address.** A terminal with no address gets the hubs that are found written into the box, a
///   location's first hub before its standby.
///
/// Both only ever touch a box that holds what this class itself put there, and that nobody is typing in: a
/// name or an address a person typed, and one a terminal already keeps, is never changed by anything here.
/// And nothing is kept by any of it: the boxes are kept with Save, by the person.
class SetupDefaults {
  SetupDefaults({
    required this.name,
    required this.addresses,
    required this.nameFocus,
    required this.addressesFocus,
    String ownName = '',
    this.fillsAddresses = false,
    Future<List<String>?> Function(String base)? namesAt,
  }) : _namesAt = namesAt ?? namesHeardAt,
       _own = name.text.isEmpty ? ownName : '' {
    if (_own.isNotEmpty) {
      name.text = _own;
      _nameGiven = _own;
      _free = _own;
    }
    name.addListener(_nameTyped);
    nameFocus.addListener(_numbered);
  }

  /// The box of the device's name, and the box of the backend addresses.
  final TextEditingController name;
  final TextEditingController addresses;
  final FocusNode nameFocus;
  final FocusNode addressesFocus;

  /// Whether hubs that are found are written into the addresses: on a terminal that keeps none.
  final bool fillsAddresses;

  final Future<List<String>?> Function(String base) _namesAt;

  /// The device's own name as a terminal keeps one; empty when the terminal has a name, or the device says
  /// nothing of itself.
  final String _own;

  /// What the line under the name says in place of its usual words: that the name got a number, and why.
  /// Null while there is nothing to say.
  final ValueNotifier<String?> note = ValueNotifier(null);

  /// What [note] will say if the hub has a screen of this device's name, known before any hub is asked: the
  /// line under the name keeps the room of it from the start, so that nothing moves when it comes
  /// (docs/nothing-shifts.md, "Under a box"). Null on a terminal whose name is never given a number.
  String? get noteToCome => _own.isEmpty ? null : 'The hub already has a screen named $_own';

  String _nameGiven = ''; // the name this class put into the box; '' once the box is the person's
  String _free = ''; // the device's own name, with a number when the hub says another screen has it
  String _addressesGiven = ''; // the addresses this class put into the box
  final _filled = <FoundHub>{}; // the hubs those addresses are of
  bool _asking = false;
  bool _asked = false;
  bool _gone = false;

  /// The name to keep: what stands in the box, or the device's own for a box left empty.
  String get nameToKeep => name.text.trim().isEmpty ? _free : name.text;

  /// The search says something new: hubs came or went.
  void found(HubsFound found) {
    if (_gone || found.hubs.isEmpty) return;
    if (fillsAddresses && !addressesFocus.hasFocus && addresses.text.trim() == _addressesGiven) {
      // every hub found so far, the first hub before its standby whichever answered first; one that has
      // left the network since stays (it may only be restarting)
      _filled.addAll(found.hubs);
      final next = {for (final hub in inOrder(_filled)) hub.address}.join('\n');
      if (next != _addressesGiven) {
        _addressesGiven = next;
        addresses.text = next;
      }
    }
    if (_own.isNotEmpty && !_asked && !_asking) unawaited(_tellApart(found.hubs));
  }

  /// Asks the first hub that answers which screens it hears from, and gives the device's name a number when
  /// one of them has it. A hub that does not answer is asked again when the search next says something.
  Future<void> _tellApart(List<FoundHub> hubs) async {
    _asking = true;
    List<String>? names;
    for (final hub in hubs) {
      names = await _namesAt(hub.address);
      if (_gone) return;
      if (names != null) break;
    }
    _asking = false;
    if (names == null) return;
    _asked = true;
    _free = freeDeviceName(_own, names);
    _numbered();
  }

  /// Puts the number into the box, when the hub said the name needs one. Only into a box nobody touched:
  /// what a person typed is theirs, and no letter changes under a cursor (a box somebody stands in gets
  /// its number when they leave it without typing).
  void _numbered() {
    if (_gone || _free == _own || _nameGiven.isEmpty || _nameGiven == _free) return;
    if (name.text != _nameGiven || nameFocus.hasFocus) return;
    _nameGiven = _free;
    name.text = _free;
    note.value = noteToCome;
  }

  void _nameTyped() {
    if (_gone || name.text == _nameGiven) return;
    // the box is the person's from here on, and the line under it says its usual words again
    _nameGiven = '';
    note.value = null;
  }

  void dispose() {
    _gone = true;
    name.removeListener(_nameTyped);
    nameFocus.removeListener(_numbered);
    note.dispose();
  }
}
