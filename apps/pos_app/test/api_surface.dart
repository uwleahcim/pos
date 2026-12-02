// What `package:pos_app/api.dart` offers, read from its source: `lib/api.dart` and the files it is made of
// (its `part`s). api_surface_test.dart holds the list this gives against test/api_surface.txt.
//
// The files are read as text, a line at a time, which the formatter makes possible (CI refuses a file that
// `dart format` would change): a declaration starts at the margin, a member of a class two spaces in, and
// nothing else does.

import 'dart:io';

/// A line for every public name of the library and for every public member of its public types:
///
///     PosApi.listOrders: Future<List<Order>> listOrders({String? status, Duration? within, DateTime? day})
///
/// A type also lists what it gets from the types of this library it extends or mixes in, under its own name:
/// that is what a screen can call on it, whichever file the member is written in. What makes an object (a
/// constructor) is listed by the names it takes, since `this.name` and `super.name` say no type.
List<String> apiSurface({String library = 'lib/api.dart'}) {
  final (types, out) = _library(library);
  for (final type in types.values.where((type) => !type.name.startsWith('_'))) {
    out[type.name] = type.words;
    for (final member in _has(type, types).where((member) => !member.name.startsWith('_'))) {
      out['${type.name}.${member.name}'] = member.words;
    }
  }
  return [for (final name in out.keys.toList()..sort()) '$name: ${out[name]}'];
}

/// The code of every member [type] has, the private ones too, by name: the lines from where the member
/// starts to where the next one does, without the comments. For a test that holds what a call says (that it
/// is sent once, say), whichever file it is written in.
Map<String, String> apiCode({String library = 'lib/api.dart', String type = 'PosApi'}) {
  final (types, _) = _library(library);
  return {for (final member in _has(types[type]!, types)) member.name: member.code};
}

/// The files of the library, [library] itself first: what it names as its `part`s.
List<String> apiFiles({String library = 'lib/api.dart'}) {
  final folder = File(library).parent.path;
  final parts = RegExp(r"^part '([^']+)';", multiLine: true).allMatches(File(library).readAsStringSync());
  return [library, for (final part in parts) '$folder/${part[1]}'];
}

(Map<String, _Type>, Map<String, String>) _library(String library) {
  final types = <String, _Type>{};
  final out = <String, String>{};
  for (final file in apiFiles(library: library)) {
    _read(File(file).readAsStringSync().split('\n'), types, out);
  }
  return (types, out);
}

/// What [type] has: its own members, and those handed down by the types of this library it extends or mixes
/// in. Where a name comes twice, its own word wins.
Iterable<_Member> _has(_Type type, Map<String, _Type> types) {
  final members = <String, _Member>{};
  void take(_Type from, {required bool own}) {
    for (final parent in from.parents) {
      if (types[parent] case final _Type found) take(found, own: false);
    }
    for (final member in from.members) {
      if (own || member.handedDown) members[member.name] = member;
    }
  }

  take(type, own: true);
  return members.values;
}

class _Type {
  _Type(this.name, this.words, this.parents);
  final String name;
  final String words;

  /// What it extends and mixes in.
  final List<String> parents;
  final members = <_Member>[];
}

class _Member {
  _Member(this.name, this.words, {required this.handedDown});
  final String name;
  final String words;

  /// Whether a type that extends or mixes in this one has it too: not what is static, not a constructor.
  final bool handedDown;

  /// Its lines, up to the next member's, without the comments.
  String code = '';
}

final _typeHead = RegExp(
  r'^((?:(?:abstract|base|final|sealed|interface|mixin) )*(?:class|mixin|enum|extension)) (\w+)',
);
final _modifiers = RegExp(r'^(?:(?:external|static|final|const|late|var|abstract|covariant|factory) )*');
final _word = RegExp(r'\w+$');

void _read(List<String> lines, Map<String, _Type> types, Map<String, String> out) {
  _Type? inside;
  var started = 0; // where the last member of `inside` starts
  void close(int at) {
    final code = lines.sublist(started, at).where((line) => !line.trimLeft().startsWith('//'));
    if (inside != null && inside.members.isNotEmpty) inside.members.last.code = code.join('\n').trimRight();
  }

  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (inside != null && line == '}') {
      close(i);
      inside = null;
      continue;
    }
    final start = inside == null ? line : (line.startsWith('  ') ? line.substring(2) : '');
    if (!start.startsWith(RegExp(r'[A-Za-z_(]')) || start.startsWith(RegExp(r'(import|export|part|library) '))) {
      continue;
    }
    final (text, ended, at) = _head(lines, i, inside == null ? 0 : 2);
    final words = _tidy(text);
    if (inside != null) {
      final name = _name(words, inside.name);
      final constructor = name.startsWith('new ');
      final static = words.startsWith('static ') || words.startsWith('external static ');
      close(i);
      started = i;
      inside.members.add(
        constructor
            ? _Member(name.substring(4), _made(words), handedDown: false)
            : _Member(name, words, handedDown: !static),
      );
      i = at;
      continue;
    }
    final head = _typeHead.firstMatch(words);
    if (head == null) {
      final name = words.startsWith('typedef ') ? words.split(' ')[1] : _name(words, null);
      if (!name.startsWith('_')) out[name] = words;
      i = at;
      continue;
    }
    final name = head[2]!;
    final from = [
      ...RegExp(r'\bextends (\w+)').allMatches(words).map((found) => found[1]!),
      for (final found in RegExp(r'\bwith (.+?)(?: implements\b|$)').allMatches(words))
        ...found[1]!.split(',').map((mixed) => mixed.trim().split('<').first),
    ];
    var said = '${head[1]} $name';
    i = at;
    var open = ended == '{';
    if (open && head[1]!.endsWith('enum')) {
      // an enum's values are part of what it offers: up to the `;` its members follow, or its last brace
      final rest = lines.sublist(at).join('\n');
      final brace = rest.indexOf('{');
      final values = RegExp(r'\{([^;}]*)([;}])').firstMatch(rest.substring(brace))!;
      said = _tidy('$said {${values[1]}}');
      i = at + '\n'.allMatches(rest.substring(0, brace + values.end)).length;
      open = values[2] == ';';
    } else if (open && lines[at].trimRight().endsWith('}')) {
      open = false; // `class Empty {}`
    }
    final type = types[name] = _Type(name, said, from);
    if (open) inside = type;
  }
}

/// The declaration that starts on line [i], up to where what it is ends and what it does or holds begins
/// (its body, its `=>`, its value, what a constructor sets): the text, what ended it, and the line that did.
(String, String, int) _head(List<String> lines, int i, int indent) {
  final text = StringBuffer();
  var depth = 0;
  String? quote;
  for (var at = i; at < lines.length; at++) {
    final line = at == i ? lines[at].substring(indent) : lines[at];
    for (var c = 0; c < line.length; c++) {
      final char = line[c];
      final next = c + 1 < line.length ? line[c + 1] : '';
      if (quote != null) {
        if (char == r'\') {
          text.write(char);
          text.write(next);
          c++;
          continue;
        }
        if (char == quote) quote = null;
      } else if (char == "'" || char == '"') {
        quote = char;
      } else if (char == '/' && next == '/') {
        break; // the rest of the line is a comment
      } else if (depth == 0 && (char == '{' || char == ';' || char == ':')) {
        return (text.toString(), char, at);
      } else if (depth == 0 && char == '=') {
        if (next == '=') {
          text.write('=='); // `operator ==`
          c++;
          continue;
        }
        return (text.toString(), next == '>' ? '=>' : '=', at);
      } else if ('([{'.contains(char)) {
        depth++;
      } else if (')]}'.contains(char)) {
        depth--;
      }
      text.write(char);
    }
    text.write(' ');
  }
  return (text.toString(), '', lines.length - 1);
}

/// On one line, as the formatter would write it if it fitted: no space inside a bracket, no comma before one
/// closes, and without the `async` that says how the body runs.
String _tidy(String text) => text
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim()
    .replaceAllMapped(RegExp(r'([(\[{]) '), (found) => found[1]!)
    .replaceAllMapped(RegExp(r',? ?([)\]}])'), (found) => found[1]!)
    .replaceFirst(RegExp(r' (async\*?|sync\*)$'), '');

/// The name [words] declare: `new ` and the constructor's name (`new` itself for the one without) when it
/// makes a [type], `name=` for a setter.
String _name(String words, String? type) {
  final rest = words.replaceFirst(_modifiers, '');
  if (type != null) {
    final makes = RegExp('^$type(?:\\.(\\w+))?\\(').firstMatch(rest);
    if (makes != null) return 'new ${makes[1] ?? 'new'}';
  }
  final getter = RegExp(r'\bget (\w+)$').firstMatch(rest);
  if (getter != null) return getter[1]!;
  final setter = RegExp(r'\bset (\w+)\(').firstMatch(rest);
  if (setter != null) return '${setter[1]}=';
  final operator = RegExp(r'\boperator ?([^ (]+)').firstMatch(rest);
  if (operator != null) return 'operator${operator[1]}';
  // The name of a function stands before the bracket of what it takes: the first bracket outside any `<>`
  // that is neither a record's (nothing named before it) nor that of a `Function` type.
  var angles = 0;
  for (var c = 0; c < rest.length; c++) {
    final char = rest[c];
    if (char == '<') angles++;
    if (char == '>') angles--;
    if (char != '(' || angles != 0) continue;
    var before = rest.substring(0, c);
    if (before.endsWith('>')) before = before.substring(0, _opens(before, before.length - 1, '<', '>'));
    final name = _word.stringMatch(before);
    if (name != null && name != 'Function') return name;
    c = _closes(rest, c, '(', ')');
  }
  return _word.stringMatch(rest) ?? rest; // a field, a variable: the last word
}

/// Where the bracket that opens at [from] closes.
int _closes(String text, int from, String open, String close) {
  var depth = 0;
  for (var c = from; c < text.length; c++) {
    if (text[c] == open) depth++;
    if (text[c] == close && --depth == 0) return c;
  }
  return text.length - 1;
}

/// Where the bracket that closes at [from] opened.
int _opens(String text, int from, String open, String close) {
  var depth = 0;
  for (var c = from; c >= 0; c--) {
    if (text[c] == close) depth++;
    if (text[c] == open && --depth == 0) return c;
  }
  return 0;
}

/// A constructor by the names it takes: `const Connection({endpoint, error, capturing, since})`.
String _made(String words) {
  final from = words.indexOf('(');
  final to = _closes(words, from, '(', ')');
  String names(String list) {
    final out = <String>[];
    var depth = 0, start = 0;
    for (var c = 0; c <= list.length; c++) {
      final char = c < list.length ? list[c] : ',';
      if ('([{<'.contains(char)) depth++;
      if (')]}>'.contains(char)) depth--;
      if (char != ',' || depth != 0) continue;
      final one = list.substring(start, c).split(' = ').first.trim();
      start = c + 1;
      if (one.isEmpty) continue;
      out.add('${one.startsWith('required ') ? 'required ' : ''}${_word.stringMatch(one) ?? one}');
    }
    return out.join(', ');
  }

  final list = words.substring(from + 1, to);
  // what may be left out stands last, in braces (by name) or square brackets (by place)
  var group = -1;
  for (var c = 0, depth = 0; c < list.length; c++) {
    if (depth == 0 && '{['.contains(list[c]) && (c == 0 || list.substring(0, c).trimRight().endsWith(','))) group = c;
    if (group >= 0) break;
    if ('([{<'.contains(list[c])) depth++;
    if (')]}>'.contains(list[c])) depth--;
  }
  if (group < 0) return '${words.substring(0, from)}(${names(list)})';
  final first = names(list.substring(0, group));
  final open = list[group], close = open == '{' ? '}' : ']';
  final rest = names(list.substring(group + 1, list.lastIndexOf(close)));
  return '${words.substring(0, from)}(${first.isEmpty ? '' : '$first, '}$open$rest$close)';
}
