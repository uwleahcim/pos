/// The sizes a line of a paper can be printed in, as the hub keeps them (`pos/printing/sizes.py`): ten steps
/// from small to four times a normal letter, and any step can be made tall, wide or both.
///
/// A size is one word: the step's name, then `-tall` and `-wide` where they are on (`large-tall`,
/// `size7-wide`). A normal letter leaves its step out (`tall`, `wide`, `tall-wide`), so the six words a
/// layout could say before the scale grew (`small`, `normal`, `medium`, `tall`, `large`, `xlarge`) still
/// mean what they meant.
library;

import 'package:flutter/foundation.dart';

/// One step of the scale.
@immutable
class TextStep {
  const TextStep(this.name, this.label, this.scale);

  /// The word the hub knows it by.
  final String name;
  final String label;

  /// How big its letters are beside a normal one, where a screen draws the paper.
  final double scale;
}

/// From the smallest to the biggest: the order the editor's slider goes in.
const textSteps = [
  TextStep('small', 'Small', 0.75),
  TextStep('normal', 'Normal', 1.0),
  TextStep('size3', 'Size 3', 1.2),
  TextStep('medium', 'Medium', 1.4),
  TextStep('size5', 'Size 5', 1.7),
  TextStep('large', 'Large', 2.0),
  TextStep('size7', 'Size 7', 2.4),
  TextStep('xlarge', 'Extra large', 2.8),
  TextStep('size9', 'Size 9', 3.3),
  TextStep('size10', 'Size 10', 3.8),
];

const _normal = 1;

/// How much higher a tall line is drawn, and how much wider a wide one: what the hub draws them by.
const tallDrawn = 1.65;
const wideDrawn = 2.0;

/// A step, and whether it is made tall, wide or both.
@immutable
class TextSize {
  const TextSize({this.place = _normal, this.tall = false, this.wide = false});

  /// The size a word says, or null where it says none.
  static TextSize? parse(String? word) {
    if (word == null || word.isEmpty) return null;
    final parts = word.split('-');
    var place = textSteps.indexWhere((step) => step.name == parts.first);
    final rest = place < 0 ? parts : parts.sublist(1);
    if (place < 0) place = _normal;
    if (rest.toSet().length != rest.length || rest.any((part) => part != 'tall' && part != 'wide')) return null;
    return TextSize(place: place, tall: rest.contains('tall'), wide: rest.contains('wide'));
  }

  /// What a line asks for: its [word] where that is a size, else large for [big] and normal otherwise.
  static TextSize of(String? word, {bool big = false}) =>
      parse(word) ?? TextSize(place: big ? textSteps.indexWhere((step) => step.name == 'large') : _normal);

  /// Where its step is on the scale, from 0.
  final int place;
  final bool tall;
  final bool wide;

  TextStep get step => textSteps[place];

  /// Neither tall nor wide.
  bool get plain => !tall && !wide;

  /// The one word the hub keeps this size as.
  String get word => [if (place != _normal || plain) step.name, if (tall) 'tall', if (wide) 'wide'].join('-');

  /// How the editor says it: "Large", "Large · Tall", and for a normal letter "Tall", "Wide", "Tall · Wide".
  String get label => [if (place != _normal || plain) step.label, if (tall) 'Tall', if (wide) 'Wide'].join(' · ');

  TextSize copyWith({int? place, bool? tall, bool? wide}) =>
      TextSize(place: place ?? this.place, tall: tall ?? this.tall, wide: wide ?? this.wide);

  @override
  bool operator ==(Object other) =>
      other is TextSize && other.place == place && other.tall == tall && other.wide == wide;

  @override
  int get hashCode => Object.hash(place, tall, wide);

  @override
  String toString() => 'TextSize($word)';
}

/// How the editor says a size's word; a word that is no size is said as it is.
String textSizeLabel(String word) => TextSize.parse(word)?.label ?? word;
