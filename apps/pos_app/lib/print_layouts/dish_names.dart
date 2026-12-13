// A dish's two names for its kitchen ticket, as a layout's Dishes field prints them (docs/kitchen-names.md).
//
// A dish has a name for its ticket in English and one in Chinese (the menu editor's two boxes;
// pos.menu.kitchen_names on the hub). The Dishes field of a ticket and of a pack sheet says which of them a
// paper prints and, for both, how they are arranged. The hub lays out what prints; what is here is what the
// editor's switches do and what the sample the editor draws by itself goes by (preview.dart), held to the
// hub's by golden_layouts_test.dart.

/// The two switches of a Dishes field for the languages a paper names its dishes in, and what each says: a
/// dish has a name for its ticket in each (the menu editor's two boxes; pos.menu.kitchen_names on the hub).
/// Both on is both names, arranged as [dishNamesStacked] and [dishEnglishFirst] say.
const dishLanguageLabels = {'show_english': 'Show English names', 'show_chinese': 'Show Chinese names'};

/// The two choices of a Dishes field for a paper that prints both names of a dish, by the option each is
/// kept under: one name above the other where a field starts with them side by side on a line, and the
/// English before the Chinese where it starts with the Chinese first. A field that prints one language
/// keeps both and prints by neither.
const dishNamesStacked = 'names_stacked', dishEnglishFirst = 'english_first';

/// What a dish's other name begins with where it stands under the first ([dishNamesStacked]): the two spaces
/// a line too long for the paper goes on with (`UNDER` in the hub's printing/layouts/render.py).
const dishNameUnder = '  ';

/// What each side of those two choices says, the side a field starts on first (the option off).
const dishArrangementLabels = {
  dishNamesStacked: ('Side by side', 'Above and below'),
  dishEnglishFirst: ('Chinese first', 'English first'),
};

/// The options of a Dishes field with the switch of one language ([language], a key of
/// [dishLanguageLabels]) turned [on] or off. A paper never names a dish in no language: turning off the
/// only one that is on turns the other on, so the tap changes the paper from one language to the other.
Map<String, dynamic> withDishLanguage(Map<String, dynamic> options, String language, bool on) {
  final out = {...options, language: on};
  if (dishLanguageLabels.keys.every((key) => out[key] == false)) {
    for (final key in dishLanguageLabels.keys) {
      out[key] = key != language;
    }
  }
  return out;
}

/// The one language a Dishes field with these options names its dishes in, `en` or `zh`; null is both, which
/// neither switch on is too (the hub keeps no layout that way).
String? dishLanguage(Map<String, dynamic> options) {
  final english = options['show_english'] != false, chinese = options['show_chinese'] != false;
  return english == chinese ? null : (english ? 'en' : 'zh');
}

/// What a paper whose Dishes field has these options calls a dish with these two names for its ticket, each
/// with what stands after the name ([tail]: its size, ` (Qt)`): the name on the dish's own line, and the
/// name that stands under it on a line of its own (null: none). As the hub arranges them (`arranged` in
/// printing/ticket.py):
///
///  * one language ([dishLanguage]) is that name alone;
///  * both, side by side, is both on the line, the Chinese first unless [dishEnglishFirst];
///  * both, [dishNamesStacked], is each as it prints alone, the first over the second ([dishNameUnder]).
///
/// A dish with no [chinese] name is called the same on every paper. [both] false is a dish whose ticket was
/// given a Chinese name alone: that is its line however two names are arranged, and its English (the dish's
/// name on the menu) is for a paper in English.
(String, String?) dishNames(
  Map<String, dynamic> options,
  String english,
  String chinese, {
  String tail = '',
  bool both = true,
}) {
  final language = dishLanguage(options);
  if (chinese.isEmpty || language == 'en') return ('$english$tail', null);
  if (language == 'zh' || !both) return ('$chinese$tail', null);
  final englishFirst = options[dishEnglishFirst] == true;
  if (options[dishNamesStacked] == true) {
    return englishFirst ? ('$english$tail', '$chinese$tail') : ('$chinese$tail', '$english$tail');
  }
  return (englishFirst ? '$english $chinese$tail' : '$chinese $english$tail', null);
}
