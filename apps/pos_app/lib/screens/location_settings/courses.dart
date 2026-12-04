part of '../location_settings_screen.dart';

/// One course as the screen edits it: its id once the hub has it, a key for the row either way.
class _Row {
  _Row(this.key, {this.id, required String name}) : controller = TextEditingController(text: name);
  final String key;
  final String? id;
  final TextEditingController controller;
  String get name => controller.text.trim();
}

/// The courses' card: whether dishes are coursed, the courses by name in the order the kitchen serves them,
/// where a new dish goes, and under them whether a table has seats. They wait for the screen's Save.
mixin _LocationCourses on _LocationSettingsCore, _LocationWaiting {
  int _added = 0;

  /// The screen as the hub has it; rows get the ids the hub gave them.
  void _apply(Coursing coursing) {
    for (final row in _rows) {
      row.controller.dispose();
    }
    _coursing = coursing;
    _enabled = coursing.enabled;
    _rows = [for (final c in coursing.courses) _course(c.id, id: c.id, name: c.name)];
    _defaultKey = coursing.defaultCourse;
  }

  /// A course's row, whose typing the Save bar follows.
  _Row _course(String key, {String? id, required String name}) {
    final row = _Row(key, id: id, name: name);
    row.controller.addListener(_typed);
    return row;
  }

  void _add() => setState(() {
    final row = _course('new-${++_added}', name: '');
    _rows.add(row);
    _defaultKey ??= row.key;
  });

  void _remove(_Row row) => setState(() {
    _rows.remove(row);
    row.controller.dispose();
    if (_defaultKey == row.key) _defaultKey = _rows.firstOrNull?.key;
  });

  void _reorder(int from, int to) => setState(() => _rows.insert(to, _rows.removeAt(from)));

  /// The courses as Save sends them: a course from the hub keeps its id; a new one gets one from its name,
  /// unique among the rest.
  Coursing get _coursingEdited {
    final taken = {for (final r in _rows) ?r.id};
    final courses = <Course>[];
    String? defaultId;
    for (final row in _rows) {
      final id = row.id ?? newCourseId(row.name, taken);
      taken.add(id);
      courses.add(Course(id, row.name));
      if (row.key == _defaultKey) defaultId = id;
    }
    return Coursing(enabled: _enabled, defaultCourse: defaultId ?? courses.firstOrNull?.id, courses: courses);
  }

  /// Whether a table's guests are counted and its dishes rung in on seats, under the courses: the other half
  /// of how a table's order is taken. On as it always was; off for a house that opens a table with no
  /// question and rings every dish in for the table (the owner's words: nothing about the number of guests
  /// or the seats is then asked or shown). It waits for Save. A hub older than the setting counts and has
  /// seats, and no way to turn them off.
  Widget _seatsSwitch() {
    final seats = _seatsDraft ?? _seats;
    return SwitchListTile(
      key: const ValueKey('seats-enabled'),
      value: seats ?? true,
      onChanged: seats == null || _saving ? null : (on) => setState(() => _seatsDraft = on),
      title: const Text('Guests and seats'),
      subtitle: Text(
        seats == null
            ? 'The hub has not answered about the guests and seats (an older hub: update it)'
            : seats
            ? 'Opening a table asks how many guests; each dish is rung in for a seat, or for the whole table'
            : 'A table opens without asking how many guests; its order shows no guest count and no seats',
      ),
    );
  }

  /// A course: the handle to move it, its name, the star for the default, and the bin.
  Widget _courseRow(BuildContext context, int i) {
    final row = _rows[i];
    final scheme = Theme.of(context).colorScheme;
    final isDefault = row.key == _defaultKey;
    return Padding(
      key: ValueKey('course:${row.key}'),
      padding: const EdgeInsets.fromLTRB(8, 2, 8, 2),
      child: Row(
        children: [
          ReorderableDragStartListener(
            index: i,
            child: Padding(
              key: ValueKey('course-handle:${row.key}'),
              padding: const EdgeInsets.all(10),
              child: Icon(Icons.drag_handle, color: scheme.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: TextField(
              key: ValueKey('course-name:${row.key}'),
              controller: row.controller,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                hintText: 'Course name',
              ),
            ),
          ),
          IconButton(
            key: ValueKey('course-default:${row.key}'),
            tooltip: 'Where a new dish goes',
            icon: Icon(isDefault ? Icons.star : Icons.star_border, color: isDefault ? scheme.primary : null),
            onPressed: () => setState(() => _defaultKey = row.key),
          ),
          IconButton(
            key: ValueKey('course-delete:${row.key}'),
            tooltip: 'Remove',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _remove(row),
          ),
        ],
      ),
    );
  }
}
