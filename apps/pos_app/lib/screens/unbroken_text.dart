import 'package:material_ui/material_ui.dart';

import '../words.dart';

/// A [Text] whose times of day, dates and lengths of time stay in one piece where a line of it ends ([unbroken]): a row
/// that ended in "ready 7:34" went on with a line that said only "PM".
///
/// For a row or a sentence with one of them in it that may need more than a line (docs/one-look.md, "One clock, one way
/// to write a day"). What it was given stays as it was given, with plain spaces, so it is found and read by that; only
/// what is drawn has none to break at.
class UnbrokenText extends Text {
  const UnbrokenText(super.data, {super.key, super.style, super.textAlign, super.maxLines, super.overflow});

  /// The same for words in several styles.
  const UnbrokenText.rich(super.textSpan, {super.key, super.style}) : super.rich();

  @override
  Widget build(BuildContext context) => switch (data) {
    final words? => Text(
      unbroken(words),
      style: style,
      textAlign: textAlign,
      maxLines: maxLines,
      overflow: overflow,
    ).build(context),
    null => Text.rich(_whole(textSpan!), style: style).build(context),
  };

  static InlineSpan _whole(InlineSpan span) => span is! TextSpan
      ? span
      : TextSpan(
          text: span.text == null ? null : unbroken(span.text!),
          children: span.children?.map(_whole).toList(),
          style: span.style,
          recognizer: span.recognizer,
          semanticsLabel: span.semanticsLabel,
        );
}
