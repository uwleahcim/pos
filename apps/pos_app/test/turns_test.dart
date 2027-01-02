import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// What a tap turns one way and the next one back says so: a double tap turns it once, as if it had been touched once
/// (docs/a-second-tap.md). Some thirty things in the app did not until 29 December 2026: Hold on a call, pressed twice,
/// took the caller off hold again.
///
/// What the guard does with one that says so is held by `second_touch_screens_test.dart`. This looks for the next one,
/// in the code itself: whoever adds a button that turns something is told here, not by a caller who heard every word.
void main() {
  test('whatever a tap turns, and the next tap back, says that it does', () {
    final found = turning({
      for (final file in Directory('lib').listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.dart')) file.path: file.readAsStringSync(),
    });
    expect(found.length, greaterThan(45), reason: 'the search itself has to find them');
    bool left(Turning it) => _left.keys.any((one) => it.where.contains(one.$1) && it.does == one.$2);
    expect(
      [
        for (final it in found)
          if (!it.says && !left(it)) '${it.where}: ${it.does}',
      ],
      isEmpty,
      reason:
          'A double tap turns each of these and turns it back. A control the app draws itself says in its Semantics '
          'whether it is picked, open or on (selected, expanded, checked, toggled); a button that says it by its name '
          'stands in Turns (lib/screens/second_touch.dart). See docs/a-second-tap.md.',
    );
    expect(
      [
        for (final (where, does) in _left.keys)
          if (!found.any((it) => !it.says && it.where.contains(where) && it.does == does)) '$where: $does',
      ],
      isEmpty,
      reason: 'It says so by now, or is gone: take it off the list.',
    );
  });

  group('the search', () {
    /// What it finds in the build of a screen that ends in [button], [more] beside it in the same screen: null for
    /// nothing, else whether that says so.
    bool? says(String button, {String more = ''}) => turning({
      'lib/one.dart':
          '''
class One extends State<Screen> {
  bool _open = false;
  final _picked = <String>{};
$more
  @override
  Widget build(BuildContext context) {
    // (a word's own brackets, :-) and (, are none of the code's)
    return Column(children: [Text("it's \${_open ? 'open :)' : 'shut ('}"), $button]);
  }
}
''',
    }).firstOrNull?.says;

    for (final (what, button, more) in const [
      ('on or off', 'IconButton(onPressed: () => setState(() => _open = !_open), icon: sign)', ''),
      (
        'in or out',
        'InkWell(onTap: () => setState(() => _picked.contains(id) ? _picked.remove(id) : _picked.add(id)), child: name)',
        '',
      ),
      (
        'what a method of the screen turns',
        'InkWell(onTap: () => _pick(id), child: name)',
        '  void _pick(String id) {\n    if (!_picked.remove(id)) _picked.add(id);\n    setState(() {});\n  }\n',
      ),
      (
        'what a method of the screen puts away again',
        'InkWell(onTap: () => _ask(dish), child: name)',
        '  Future<void> _ask(Dish dish) async {\n    if (_asked == dish) {\n      _close();\n      return;\n    }\n  }\n',
      ),
      ('what turns itself', 'IconButton(onPressed: call.toggleHold, icon: sign)', ''),
      ('one of a pair of words', "TextButton(onPressed: _play, child: Text(_on ? 'Pause' : 'Play'))", ''),
    ]) {
      test('finds $what', () {
        expect(says(button, more: more), false);
        expect(says('Turns(child: $button)', more: more), true);
        expect(says('Semantics(expanded: _open, child: Material(child: $button))', more: more), true);
      });
    }

    test('passes over what a tap does and no tap undoes', () {
      expect(says("TextButton(onPressed: _save, child: Text(_new ? 'Add' : 'Save'))"), null);
      expect(says('IconButton(onPressed: () { if (!mounted) return; _count++; }, icon: sign)'), null);
    });

    test('asks a control of the app itself, and not what it is handed', () {
      const button = 'Tile(selected: _open, onTap: () => setState(() => _open = !_open))';
      String tile(String build) =>
          '}\nclass Tile extends StatelessWidget {\n  Widget build(c) => $build;\n}\nclass Two {';
      expect(says(button, more: tile('InkWell(onTap: onTap, child: Text(name))')), false);
      expect(says(button, more: tile('Semantics(selected: selected, child: InkWell(onTap: onTap))')), true);
    });
  });
}

/// What does not say so and is right as it is: the file, what the tap does, and why.
const _left = {
  (
    'screens/order/ticket_panel.dart',
    '!changeable ? null : held ? () => drag.toggle(line.lineId) : () => widget.onEdit(line)',
  ): 'A dish that goes along with the one in hand: its row folds away under the finger, and what comes up there is '
      'too new for the second tap (second_touch_screens_test).',
  ('screens/order_details.dart', '_toggle'):
      "The strip under the arrow of a phone's slim line is there only while the details are away: it opens them, and "
      'never shuts them (second_touch_screens_test).',
};

/// A tap that turns something: the file and the line it is written in, what it does, and whether what is tapped
/// [says] that it is one way or the other.
typedef Turning = ({String where, String does, bool says});

/// On or off; in a set or out of it; what turns itself.
final _turns = RegExp(
  r'(\b\w+) = !\1\b'
  r'|\b(\w+)\.remove\([^)]*\)[^;]*\|\|[^;]*\b\2\.add\('
  r'|\? (\w+)\.remove\([^)]*\) : \3\.add\('
  r'|if \(!(\w+)\.remove\([^)]*\)\)\s*\{?\s*\4\.add\('
  r'|\b_?toggle\w*\b',
  dotAll: true,
);

/// A method that is told to turn it (`_search(!_searching)`), and one that puts away what is out for the same thing.
final _told = RegExp(r'\b\w+\(!(?!mounted|context)_?[\w.]+\)');
final _putsAway = RegExp(r' == \w+\)\s*\{?\s*(?:return )?_(?:close|shut|hide)\w*\(');

/// Two names of one button, by their first word.
const _pairs = [
  {'Show', 'Hide'},
  {'Hold', 'Resume'},
  {'Mute', 'Unmute'},
  {'Play', 'Pause'},
  {'Expand', 'Collapse'},
  {'Open', 'Close'},
];
final _twoNames = RegExp(r"\? '(\w+)[^'\n]*'\s*: '(\w+)");

/// What a screen reader is told of it, what tells it so by itself, and what says it for a button.
final _says = RegExp(r'\b(?:Turns|FoldArrow|Switch|Checkbox)\(|\b(?:selected|isSelected|expanded|toggled|checked):');

/// Every tap in [code] (its files by their paths) that turns something.
List<Turning> turning(Map<String, String> code) {
  final files = {for (final MapEntry(:key, :value) in code.entries) key: _File(value)};
  // a screen in parts is one screen: its methods may stand in any of them
  final screens = <String, List<String>>{};
  final controls = <String, String>{}; // each of the app's own, with the state it keeps
  for (final MapEntry(key: path, value: file) in files.entries) {
    final of = RegExp(r"^part of '([^']+)';", multiLine: true).firstMatch(file.text)?[1];
    (screens[of == null ? path : File(path).parent.uri.resolve(of).path] ??= []).add(path);
    for (final one in RegExp(r'^class (\w+)[^{]*\{', multiLine: true).allMatches(file.text)) {
      final body = file.text.substring(one.start, file.shut[one.end - 1] ?? one.end);
      final name = RegExp(r'^class \w+[^{]*? extends State<(\w+)').firstMatch(body)?[1] ?? one[1]!;
      controls[name] = '${controls[name] ?? ''}$body';
    }
  }
  final found = <Turning>[];
  for (final parts in screens.values) {
    final methods = <String, String>{};
    for (final part in parts) {
      for (final (name, body) in files[part]!.methods) {
        methods[name] = '${methods[name] ?? ''}$body';
      }
    }
    bool turned(String does) => _turns.hasMatch(does) || _putsAway.hasMatch(does);
    for (final part in parts) {
      final file = files[part]!;
      for (final tap in RegExp(r'\bon[A-Z]\w*:\s*').allMatches(file.text)) {
        final end = file.argument(tap.end);
        final does = file.text.substring(tap.end, end);
        final around = file.around(tap.start, end);
        final (button, itsOwn) = file.call(around.first);
        final pressed = const {'onTap', 'onPress', 'onPressed'}.contains(tap[0]!.split(':').first);
        if (!_turns.hasMatch(does) &&
            !_told.hasMatch(does) &&
            !RegExp(r'(?<![.\w])_\w+').allMatches(does).any((one) => turned(methods[one[0]] ?? '')) &&
            !(pressed &&
                _twoNames.allMatches(itsOwn).any((it) => _pairs.any((two) => two.containsAll([it[1], it[2]]))))) {
          continue;
        }
        bool tells(String name, String words) => _says.hasMatch(controls[name] ?? words) || _says.hasMatch('$name(');
        var says = tells(button, itsOwn);
        var out = 0;
        for (final open in around.skip(1)) {
          if (says || out == 5) break;
          final (name, _) = file.call(open);
          if (file.text[open] == '{') break; // (a method of its own, or what is built for each)
          if (!RegExp('^_?[A-Z]').hasMatch(name)) continue;
          says = tells(name, file.handed(open));
          out++;
        }
        found.add((
          where: '$part:${'\n'.allMatches(file.text.substring(0, tap.start)).length + 1}',
          does: does.replaceAll(RegExp(r'\s+'), ' ').trim(),
          says: says,
        ));
      }
    }
  }
  return found;
}

/// A file of the code, and where each of its brackets is shut: those in words and in remarks are none.
class _File {
  _File(this.text) {
    final open = <int>[];
    final within = <String>[]; // the quotes of the words we are in, and `{` for code within them
    for (var at = 0; at < text.length; at++) {
      final c = text[at];
      if (within.isNotEmpty && within.last != '{') {
        if (c == r'\') {
          at++;
        } else if (text.startsWith(r'${', at)) {
          within.add('{');
          open.add(++at);
        } else if (text.startsWith(within.last, at)) {
          at += within.removeLast().length - 1;
        }
      } else if (text.startsWith('//', at)) {
        at = text.indexOf('\n', at);
        if (at < 0) break;
      } else if (c == "'" || c == '"') {
        within.add(text.startsWith(c * 3, at) ? c * 3 : c);
        at += within.last.length - 1;
      } else if ('([{'.contains(c)) {
        open.add(at);
      } else if (')]}'.contains(c) && open.isNotEmpty) {
        final from = open.removeLast();
        shut[from] = at;
        if (c == '}' && within.isNotEmpty && from > 0 && text[from - 1] == r'$') within.removeLast();
      }
    }
  }

  final String text;
  final shut = <int, int>{};

  /// Where the argument that begins at [at] ends.
  int argument(int at) {
    while (at < text.length && !',)'.contains(text[at])) {
      at = (shut[at] ?? at) + 1;
    }
    return at;
  }

  /// The brackets that [from] to [to] stands in, the nearest first.
  List<int> around(int from, int to) => [
    for (final MapEntry(key: open, value: end) in shut.entries)
      if (open < from && end >= to) open,
  ]..sort((a, b) => b.compareTo(a));

  /// What is called with the bracket at [open], and all that stands in it.
  (String, String) call(int open) {
    var from = open;
    while (from > 0 && RegExp(r'[\w.]').hasMatch(text[from - 1])) {
      from--;
    }
    return (text.substring(from, open), text.substring(open, shut[open]! + 1));
  }

  /// What a call is handed itself, without what stands in further brackets.
  String handed(int open) {
    final words = StringBuffer();
    for (var at = open + 1; at < shut[open]!; at++) {
      words.write(text[at]);
      at = shut[at] ?? at;
    }
    return '$words';
  }

  /// The methods that give nothing back, or a promise of it: their names and what they do.
  Iterable<(String, String)> get methods sync* {
    for (final one in RegExp(
      r'^ +(?:static )?(?:Future<[^\n>]*>|void|bool) (\w+)\(',
      multiLine: true,
    ).allMatches(text)) {
      final after = (shut[one.end - 1] ?? text.length - 1) + 1;
      final body = RegExp(r'\s*(?:async\s*)?(\{|=>)').matchAsPrefix(text, after);
      if (body == null) continue;
      if (body[1] == '{') {
        yield (one[1]!, text.substring(body.end, shut[body.end - 1] ?? body.end));
      } else {
        var end = body.end;
        while (end < text.length && text[end] != ';') {
          end = (shut[end] ?? end) + 1;
        }
        yield (one[1]!, text.substring(body.end, end));
      }
    }
  }
}
