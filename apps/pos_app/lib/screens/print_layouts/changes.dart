part of '../print_layouts_screen.dart';

/// Every change to a layout goes through here: a profile put in the place of the one it was, an element
/// of the profile being edited changed, moved or taken out. Each asks for the paper again.
mixin _PrintLayoutsChanges on _PrintLayoutsCore, _PrintLayoutsPreview {
  void _updateProfileById(String profileId, LayoutProfile Function(LayoutProfile current) edit) {
    final idx = _profiles.indexWhere((p) => p.id == profileId);
    if (idx < 0) return;
    final next = edit(_profiles[idx]);
    setState(() {
      _profiles = [..._profiles]..[idx] = next;
      _problems = const [];
      if (profileId == _selectedProfileId && _selectedTicket == null) {
        _hubPreviewPages = null;
      }
    });
    if (profileId == _selectedProfileId) _scheduleHubPreview();
  }

  void _updateActiveProfile(LayoutProfile next, {String? focusElementId}) {
    final idx = _profiles.indexWhere((p) => p.id == next.id);
    if (idx < 0) return;
    setState(() {
      _profiles = [..._profiles]..[idx] = next;
      _problems = const [];
      if (focusElementId != null) _lastFocusedElementId = focusElementId;
      if (_selectedTicket == null) _hubPreviewPages = null;
    });
    _scheduleHubPreview();
  }

  void _updateElement(String elementId, LayoutElement Function(LayoutElement current) edit) {
    final profile = _activeProfile;
    if (profile == null) return;
    _updateActiveProfile(profile.updateElementById(elementId, edit), focusElementId: elementId);
  }

  void _moveElement(int from, int to) {
    final profile = _activeProfile;
    if (profile == null) return;
    if (from < 0 || from >= profile.elements.length || to < 0 || to >= profile.elements.length || from == to) return;
    final list = [...profile.elements];
    final moved = list.removeAt(from);
    list.insert(to, moved);
    _updateActiveProfile(profile.copyWith(elements: list), focusElementId: moved.id);
  }

  String? _neighborBeforeRemove(LayoutProfile profile, String elementId) {
    final topIdx = profile.elements.indexWhere((e) => e.id == elementId);
    if (topIdx >= 0) {
      if (topIdx > 0) return profile.elements[topIdx - 1].id;
      if (topIdx + 1 < profile.elements.length) return profile.elements[topIdx + 1].id;
      return null;
    }
    for (final el in profile.elements) {
      if (el.isBox) {
        final si = el.elements.indexWhere((s) => s.id == elementId);
        if (si >= 0) {
          if (si > 0) return el.elements[si - 1].id;
          if (si + 1 < el.elements.length) return el.elements[si + 1].id;
          return el.id;
        }
      } else if (el.isGrid) {
        if (el.cells.any((c) => c.elements.any((s) => s.id == elementId))) {
          return el.id;
        }
      }
    }
    return null;
  }

  void _removeElement(String elementId) {
    final profile = _activeProfile;
    if (profile == null) return;
    final fallbackFocus = _lastFocusedElementId == elementId
        ? _neighborBeforeRemove(profile, elementId)
        : _lastFocusedElementId;
    if (_expandedElementId == elementId) _expandedElementId = null;
    if (_justInsertedElementId == elementId) _justInsertedElementId = null;
    _lastFocusedElementId = fallbackFocus;
    _updateActiveProfile(profile.removeCustomElement(elementId));
  }
}
