/// Conversations by text with customers, as the hub answers them (docs/text-inbox.md).
///
/// The hub keeps every text by the customer's number: what they wrote to the restaurant's number, what
/// somebody here answered, and the POS's own texts to an order. It reads the customers' texts from Twilio
/// and hands the answers to it. The hub makes every rule; this is its answers read into names, and the
/// words the screens say about them.
library;

import 'api.dart' show Refusal;
import 'clock.dart';
import 'phone.dart' show formatPhoneNumber;
import 'shift_notes.dart' show dayWords;
import 'text_files.dart';

String _s(Object? value, [String or = '']) => value is String ? value : or;
int _i(Object? value) => value is num ? value.toInt() : 0;
int? _ms(Object? value) => value is num ? value.toInt() : null;
Map<String, dynamic> _map(Object? value) => value is Map ? value.cast<String, dynamic>() : const {};
List<String> _strings(Object? value) => [
  if (value is List)
    for (final one in value)
      if (one is String) one,
];
List<Map<String, dynamic>> _rows(Object? value) => [
  if (value is List)
    for (final row in value)
      if (row is Map) row.cast<String, dynamic>(),
];

/// The longest text the hub takes, in characters.
const textMax = 1600;

/// A picture (or another file) a text carries. The hub hands it over by the text's id and [n].
class TextPicture {
  const TextPicture({
    required this.n,
    this.type = '',
    this.image = false,
    String? kind,
    this.name = '',
    this.link = false,
  }) : kind = kind ?? (image ? FileKind.picture : FileKind.file);

  factory TextPicture.fromJson(Map<String, dynamic> json) {
    final image = json['image'] == true;
    final kind = json['kind'];
    return TextPicture(
      n: _i(json['n']),
      type: _s(json['type']),
      image: image,
      // a hub from before the kinds says only whether it is a picture: anything else is then a file
      kind: kind is String && kind.isNotEmpty ? kind : null,
      name: _s(json['name']),
      link: json['link'] == true,
    );
  }

  final int n;

  /// What it is, as Twilio names it: `image/jpeg`, `video/mp4`, `text/vcard`.
  final String type;

  /// Whether it is a picture, which a screen shows as it is.
  final bool image;

  /// What it is to a screen ([FileKind]): a picture, a sound, a video, a card, an invitation, pages, words,
  /// a spreadsheet, a document, a presentation, or a file, which is named and not opened.
  final String kind;

  /// What a file the staff sent is called. Empty for a picture and for whatever a customer sent: the phone
  /// companies carry no names.
  final String name;

  /// The staff sent it as a link at the end of the text's words: no phone company carries it in a text.
  final bool link;
}

/// One text, in or out.
class TextMessage {
  const TextMessage({
    required this.id,
    this.phone = '',
    this.inbound = false,
    this.body = '',
    this.atMs = 0,
    this.state = 'waiting',
    this.channel = 'sms',
    this.pictures = const [],
    this.picturesN = 0,
    this.links = const [],
    this.code,
    this.said = '',
    this.kind = '',
    this.orderId = '',
    this.by = '',
  });

  factory TextMessage.fromJson(Map<String, dynamic> json) => TextMessage(
    id: _s(json['id']),
    phone: _s(json['phone']),
    inbound: json['inbound'] == true,
    body: _s(json['body']),
    atMs: _i(json['at_ms']),
    state: _s(json['state'], 'waiting'),
    channel: _s(json['channel'], 'sms'),
    pictures: [for (final row in _rows(json['pictures'])) TextPicture.fromJson(row)],
    picturesN: _i(json['pictures_n']),
    links: _strings(json['links']),
    code: _ms(json['code']),
    said: _s(json['said']),
    kind: _s(json['kind']),
    orderId: _s(json['order_id']),
    by: _s(json['by']),
  );

  final String id;
  final String phone;

  /// The customer wrote it; otherwise it went from the restaurant.
  final bool inbound;
  final String body;
  final int atMs;

  /// `received` for the customer's; for ours `waiting`, `sent`, `delivered`, `read` or `failed`.
  final String state;

  /// `sms`, `mms` or `rcs`.
  final String channel;

  /// The pictures the hub has learned of, and how many Twilio says there are.
  final List<TextPicture> pictures;
  final int picturesN;

  /// The links in its words that the hub looks at for a preview; none from a hub from before previews.
  final List<String> links;

  /// For one that failed: Twilio's number for why, and the hub's words for it.
  final int? code;
  final String said;

  /// Empty: a person typed it. `ready`, `out`, `delayed`: the POS's own text to an order. `table`: a host's
  /// tap told a waiting party that its table is ready. `elsewhere`: sent from the restaurant's number by
  /// something that is not the POS.
  final String kind;
  final String orderId;

  /// Who typed it.
  final String by;

  bool get failed => state == 'failed';
}

/// The newest text of a conversation, for its line in the list.
class TextLast {
  const TextLast({
    this.body = '',
    this.atMs = 0,
    this.inbound = false,
    this.state = '',
    this.picturesN = 0,
    this.kinds = const [],
  });

  factory TextLast.fromJson(Map<String, dynamic> json) => TextLast(
    body: _s(json['body']),
    atMs: _i(json['at_ms']),
    inbound: json['inbound'] == true,
    state: _s(json['state']),
    picturesN: _i(json['pictures_n']),
    kinds: _strings(json['kinds']),
  );

  final String body;
  final int atMs;
  final bool inbound;
  final String state;
  final int picturesN;

  /// What each of its files is ([FileKind]); none from a hub from before the kinds.
  final List<String> kinds;
}

/// Everything with one number.
class TextThread {
  const TextThread({
    required this.phone,
    this.digits = '',
    this.name = '',
    this.unread = 0,
    this.readBy = '',
    this.stoppedMs,
    this.last,
  });

  factory TextThread.fromJson(Map<String, dynamic> json) => TextThread(
    phone: _s(json['phone']),
    digits: _s(json['digits']),
    name: _s(json['name']),
    unread: _i(json['unread']),
    readBy: _s(json['read_by']),
    stoppedMs: _ms(json['stopped_ms']),
    last: json['last'] is Map ? TextLast.fromJson(_map(json['last'])) : null,
  );

  /// The number as the hub keeps conversations by: `+17815550142`.
  final String phone;

  /// The same number as the orders keep it: `7815550142`.
  final String digits;

  /// What the POS knows the customer by; empty for a number it has not met.
  final String name;

  /// How many of the customer's texts nobody has opened.
  final int unread;
  final String readBy;

  /// Since when the customer wants no more texts (they answered STOP); null while they take them.
  final int? stoppedMs;
  final TextLast? last;

  bool get stopped => stoppedMs != null;

  /// The number the way a screen says it: `781 555 0142`.
  String get number => formatPhoneNumber(phone);

  /// The name where there is one, the number otherwise.
  String get title => name.trim().isEmpty ? number : name.trim();
}

/// Whether the hub can hear Twilio.
class TextListening {
  const TextListening({this.ok, this.atMs, this.said = ''});

  factory TextListening.fromJson(Map<String, dynamic> json) => TextListening(
    ok: json['ok'] is bool ? json['ok'] as bool : null,
    atMs: _ms(json['at_ms']),
    said: _s(json['said']),
  );

  /// Whether Twilio answered the last time the hub asked; null before the first asking.
  final bool? ok;
  final int? atMs;

  /// Why not, in the hub's words.
  final String said;
}

/// What a text of the staff's can carry besides words (`send` of the hub's answers).
class TextSends {
  const TextSends({
    this.known = false,
    this.pictures = false,
    this.most = 5,
    this.bytes = 4500000,
    this.filesKnown = false,
    this.files = false,
    this.carried = const [],
    this.fileBytes = 600000,
    this.linkDays = 30,
  });

  factory TextSends.fromJson(Object? json) {
    if (json is! Map) return const TextSends();
    final most = _i(json['most']), bytes = _i(json['bytes']), fileBytes = _i(json['file_bytes']);
    final linkDays = _i(json['link_days']);
    return TextSends(
      known: true,
      pictures: json['pictures'] == true,
      most: most > 0 ? most : 5,
      bytes: bytes > 0 ? bytes : 4500000,
      filesKnown: json['files'] is bool,
      files: json['files'] == true,
      carried: _strings(json['carried']),
      fileBytes: fileBytes > 0 ? fileBytes : 600000,
      linkDays: linkDays > 0 ? linkDays : 30,
    );
  }

  /// The hub knows of pictures in the staff's texts at all. A hub from before them says nothing.
  final bool known;

  /// A picture can go now: Twilio can fetch it from this hub (docs/text-inbox.md, "Instant delivery and
  /// pictures"). False until a manager has set that up.
  final bool pictures;

  /// How many pictures and files one text carries at the most, and how many bytes they may be together.
  final int most;
  final int bytes;

  /// The hub knows of other files in the staff's texts (docs/text-inbox.md, "Files the staff send"). A hub
  /// from before them says nothing, and would send a text without its file: no file is offered there.
  final bool filesKnown;

  /// A file can go now: the hub can be reached from the internet, as for a picture.
  final bool files;

  /// The endings of the files that go in a text itself (`pdf`, `vcf`); any other goes as a link. And how
  /// many bytes a text's files that are no pictures may be together before one goes as a link all the same.
  final List<String> carried;
  final int fileBytes;

  /// For how many days a link to a file works: as long as the hub keeps the file.
  final int linkDays;
}

/// About how many letters a link to a file adds to a text's words: the hub's name, the link's token and
/// the file's name. The hub counts the real ones when the text is sent.
const linkLetters = 130;

/// What came of choosing files for a text, for the line over the box: which go as a link ([links], their
/// names) and why, and how many were left out: [heavy] too big for a text, [empty] with nothing in them,
/// [over] more than a text carries. Null where every file simply goes in the text.
String? filesChosenWords({
  required List<String> links,
  required int heavy,
  required int empty,
  required int over,
  required TextSends sends,
}) {
  final said = <String>[];
  if (links.isNotEmpty) {
    final one = links.length == 1;
    final which = one ? '${links.single} goes as a link' : '${links.length} files go as links';
    said.add(
      '$which at the end of the text: a text itself carries only pictures, small PDFs and contacts. '
      '${one ? 'The link works' : 'The links work'} for ${sends.linkDays} days.',
    );
  }
  if (over > 0) said.add('A text carries ${sends.most} pictures and files at the most: the others were left out.');
  if (heavy > 0) {
    final most = (sends.bytes / 1000000).toStringAsFixed(1);
    said.add(
      '${heavy == 1 ? 'One was' : '$heavy were'} left out: too big. A text\'s pictures and files are $most MB '
      'together at the most.',
    );
  }
  if (empty > 0) said.add('${empty == 1 ? 'One was' : '$empty were'} left out: there is nothing in it.');
  return said.isEmpty ? null : said.join(' ');
}

/// The list of conversations (`GET /texts`).
class TextInbox {
  const TextInbox({
    this.on = false,
    this.number = '',
    this.listening = const TextListening(),
    this.unread = 0,
    this.threads = const [],
    this.sends = const TextSends(),
  });

  factory TextInbox.fromJson(Map<String, dynamic> json) => TextInbox(
    on: json['on'] == true,
    number: _s(json['number']),
    listening: TextListening.fromJson(_map(json['listening'])),
    unread: _i(json['unread']),
    threads: [for (final row in _rows(json['threads'] as List)) TextThread.fromJson(row)],
    sends: TextSends.fromJson(json['send']),
  );

  /// The hub has a Twilio account. Without one nothing comes and nothing goes.
  final bool on;

  /// The number the restaurant texts from, where the account names one.
  final String number;
  final TextListening listening;

  /// How many conversations hold something nobody has opened.
  final int unread;

  /// The one with the newest text first.
  final List<TextThread> threads;
  final TextSends sends;
}

/// What a button's badge needs (`GET /texts/unread`).
class TextsUnread {
  const TextsUnread({this.on = false, this.unread = 0});

  factory TextsUnread.fromJson(Map<String, dynamic> json) =>
      TextsUnread(on: json['on'] == true, unread: _i(json['unread']));

  final bool on;
  final int unread;

  @override
  bool operator ==(Object other) => other is TextsUnread && other.on == on && other.unread == unread;

  @override
  int get hashCode => Object.hash(on, unread);
}

/// One conversation (`GET /texts/with/{number}`).
class TextPage {
  const TextPage({
    required this.thread,
    this.on = false,
    this.texts = const [],
    this.more = false,
    this.before = '',
    this.after = '',
    this.sends = const TextSends(),
    this.previews = const TextPreviews(),
  });

  factory TextPage.fromJson(Map<String, dynamic> json) {
    final wrap = _map(json['wrap']);
    return TextPage(
      on: json['on'] == true,
      thread: TextThread.fromJson(_map(json['thread'])),
      texts: [for (final row in _rows(json['texts'] as List)) TextMessage.fromJson(row)],
      more: json['more'] == true,
      before: _s(wrap['before']),
      after: _s(wrap['after']),
      sends: TextSends.fromJson(json['send']),
      previews: TextPreviews.fromJson(json['previews']),
    );
  }

  final bool on;
  final TextThread thread;

  /// The oldest first.
  final List<TextMessage> texts;

  /// There are older ones than these.
  final bool more;

  /// What the hub puts around the first text to a number that has no conversation yet: who it is from
  /// before it, how to stop the texts after it. Both empty once there is a conversation.
  final String before;
  final String after;

  /// What a text typed here can carry.
  final TextSends sends;

  /// Whether the hub looks at the links in a text and draws a place's small map.
  final TextPreviews previews;

  bool get wraps => before.isNotEmpty || after.isNotEmpty;

  /// This conversation with other [texts], and whether there are [more] before them.
  TextPage withTexts(List<TextMessage> texts, {bool? more}) => TextPage(
    on: on,
    thread: thread,
    texts: texts,
    more: more ?? this.more,
    before: before,
    after: after,
    sends: sends,
    previews: previews,
  );

  /// These texts with [older] ones in front (a page further back), each text once.
  TextPage withOlder(TextPage older) {
    final have = {for (final text in texts) text.id};
    return withTexts([
      for (final text in older.texts)
        if (!have.contains(text.id)) text,
      ...texts,
    ], more: older.more);
  }

  /// This page as newly read, keeping the [earlier] texts the screen had fetched from further back.
  TextPage keeping(TextPage? earlier) {
    if (earlier == null || texts.isEmpty || earlier.thread.phone != thread.phone) return this;
    final oldest = texts.first.atMs;
    final have = {for (final text in texts) text.id};
    final kept = [
      for (final text in earlier.texts)
        if (text.atMs <= oldest && !have.contains(text.id)) text,
    ];
    if (kept.isEmpty) return this;
    return withTexts([...kept, ...texts], more: earlier.more);
  }
}

/// A number as somebody typed it, the way the hub keeps conversations by (`+17815550142`); null for what
/// is no number a text can go to. Ten digits are a number of this country's.
String? textNumber(String typed) {
  final text = typed.trim();
  final digits = text.replaceAll(RegExp(r'\D'), '');
  if (text.startsWith('+')) return digits.length >= 8 && digits.length <= 15 ? '+$digits' : null;
  if (digits.length == 10 && !'01'.contains(digits[0])) return '+1$digits';
  if (digits.length == 11 && digits[0] == '1' && !'01'.contains(digits[1])) return '+$digits';
  return null;
}

/// The day that stands over a day's texts in a conversation: "Today", "Yesterday", "Sat, Nov 14".
String dayHeading(int atMs, DateTime now) {
  final day = dayWords(DateTime.fromMillisecondsSinceEpoch(atMs), now);
  return '${day[0].toUpperCase()}${day.substring(1)}';
}

/// Whether two texts are of the same day: one heading stands over both.
bool sameDay(int aMs, int bMs) {
  final a = DateTime.fromMillisecondsSinceEpoch(aMs), b = DateTime.fromMillisecondsSinceEpoch(bMs);
  return a.year == b.year && a.month == b.month && a.day == b.day;
}

/// How long after a text the next may come and still go on from it.
const goesOnWithin = Duration(minutes: 5);

/// Whether [next], the text after [text] in a conversation, goes on from it: the same side wrote both, on
/// the same day and within [goesOnWithin], and but for the minute the same would be said under both (who
/// sent it, how it travelled, what became of it). Such texts stand close together, and what is said under
/// them is said once, under the last. A text that was not sent never goes on into another, nor another into
/// it: why it was not sent is always said under it.
bool goesOn(TextMessage text, TextMessage next) =>
    text.inbound == next.inbound &&
    !text.failed &&
    !next.failed &&
    sameDay(text.atMs, next.atMs) &&
    next.atMs - text.atMs >= 0 &&
    next.atMs - text.atMs <= goesOnWithin.inMilliseconds &&
    text.channel == next.channel &&
    (text.inbound || (senderWords(text) == senderWords(next) && stateWords(text) == stateWords(next)));

/// When a conversation's newest text was, on its line of the list: the time today, the day before that.
String threadWhen(int atMs, DateTime now) {
  final day = dayWords(DateTime.fromMillisecondsSinceEpoch(atMs), now);
  return day == 'today' ? clockTime(atMs) : day;
}

/// The words for the files of a text that Twilio has not listed yet: what they are is not known, and most
/// are pictures.
String picturesWords(int n) => n == 1 ? 'A picture' : '$n pictures';

/// A conversation's newest text as one line of the list.
String lastWords(TextLast last) {
  final body = last.body.replaceAll(RegExp(r'\s+'), ' ').trim();
  final said = body.isEmpty && last.picturesN > 0 ? filesWords(last.kinds, last.picturesN) : body;
  if (last.inbound) return said;
  return last.state == 'failed' ? 'Not sent: $said' : 'You: $said';
}

/// What became of a text of ours, under it.
String stateWords(TextMessage text) => switch (text.state) {
  'waiting' => 'Sending',
  'sent' => 'Sent',
  'delivered' => 'Delivered',
  'read' => 'Read',
  'failed' => text.said.isEmpty ? 'Not sent' : 'Not sent: ${text.said}',
  _ => '',
};

/// What became of the ready text of an order rung on the old DOS POS, in a few words for the order's line.
class ReadyText {
  const ReadyText(this.words, {this.failed = false});

  final String words;

  /// Twilio or the phone company did not deliver it: the customer does not know.
  final bool failed;
}

/// The words for an old POS order whose phone number is missing or is none a text can go to.
ReadyText readyWithoutNumber(String phone) =>
    ReadyText(phone.trim().isEmpty ? 'No phone number: no ready text' : 'Not a number a text can go to: no ready text');

/// The ready text of the old POS's order [number] of the business day [day] (`2026-12-13`), found among the
/// [page] of its customer's conversation; [open] while the order is.
///
/// The program that prints the website's orders sends it, when the QR code on the receipt is scanned, so the
/// hub knows the text by the customer's number alone ("From the restaurant's number, not the POS"). What
/// says whose it is is in its words: "Your China Sky order #: 42 is ready for pick up now." The old POS
/// counts from 1 again every day, and its day goes on until 6 in the morning (docs/old-pos-orders.md). A
/// receipt scanned again sends another one: the newest counts. A text the hub itself sent for the order
/// ([orderId] marked ready on a screen here) counts the same.
///
/// Null where nothing can be said: the order names no day, or the page does not reach back to it.
ReadyText? readyTextOf(
  TextPage page, {
  required String number,
  required String day,
  String orderId = '',
  bool open = true,
}) {
  final date = DateTime.tryParse(day);
  if (date == null || number.isEmpty) return null;
  final from = DateTime(date.year, date.month, date.day, 6).millisecondsSinceEpoch;
  final until = DateTime(date.year, date.month, date.day + 1, 6).millisecondsSinceEpoch;
  final said = RegExp('order #: ?0*${RegExp.escape(number)} is (ready|on its way)', caseSensitive: false);
  final found = page.texts.where(
    (text) =>
        !text.inbound &&
        text.atMs >= from &&
        text.atMs < until &&
        (orderId.isNotEmpty && text.orderId == orderId
            ? text.kind == 'ready' || text.kind == 'out'
            : said.hasMatch(text.body)),
  );
  if (found.isEmpty) {
    if (page.more && (page.texts.isEmpty || page.texts.first.atMs >= from)) return null;
    return ReadyText(open ? 'Not scanned: no text yet' : 'No ready text was sent');
  }
  final text = found.reduce((a, b) => b.atMs >= a.atMs ? b : a);
  return becameOfReady(text.state, text.atMs, text.said);
}

/// What became of a ready text of ours, by its [state], when it was sent and why it did not go ([said]): an
/// order's, or the one that tells a waiting party that its table is ready.
ReadyText becameOfReady(String state, int atMs, String said) {
  final time = clockTime(atMs);
  return switch (state) {
    'delivered' => ReadyText('Ready text delivered $time'),
    'read' => ReadyText('Ready text read, sent $time'),
    'waiting' => const ReadyText('Ready text is going out'),
    'failed' => ReadyText('Ready text failed $time${said.isEmpty ? '' : ': $said'}', failed: true),
    _ => ReadyText('Ready text sent $time'),
  };
}

/// Who or what sent a text of ours, under it: the person, or the POS for its own texts to an order. The text
/// that a waiting party's table is ready is the POS's own too, and went because a person tapped.
String senderWords(TextMessage text) => switch (text.kind) {
  'ready' => 'The POS: order ready',
  'out' => 'The POS: order on its way',
  'delayed' => 'The POS: a new time',
  'table' => '${text.by.isEmpty ? 'The POS' : text.by}: table ready',
  'elsewhere' => "From the restaurant's number, not the POS",
  _ => text.by,
};

/// Under a text: who, the time of day (its day stands over the day's texts, [dayHeading]), how it travelled
/// when that is not a plain text, and what became of it.
String underWords(TextMessage text) => [
  if (!text.inbound && senderWords(text).isNotEmpty) senderWords(text),
  clockTime(text.atMs),
  if (text.channel == 'rcs') 'RCS',
  if (!text.inbound && stateWords(text).isNotEmpty) stateWords(text),
].join(' · ');

/// What a first text looks like on the customer's phone, with what the hub puts around it. With [pictures]
/// and no words it still says who it is from: the name without its colon, as the hub sends it.
String wrapped(TextPage page, String typed, {bool pictures = false}) {
  final words = typed.trim();
  if (words.isNotEmpty || !pictures) return '${page.before}$words${page.after}';
  final from = page.before.trimRight();
  return '${from.endsWith(':') ? from.substring(0, from.length - 1) : from}${page.after}'.trim();
}

/// What the hub's refusal to send a text means, for whoever wrote it. Null for a word that has no words of
/// its own here: the hub's are shown then.
String? textRefusal(String word) => switch (word) {
  Refusal.stopped => 'This customer answered STOP: no text goes to them until they text START.',
  Refusal.noService => 'This hub has no Twilio account yet. A manager types it under Location › Keys and connections.',
  Refusal.tooLong => 'That is too long for one text. Send it as two.',
  Refusal.noNumber => 'That is not a number a text can go to.',
  Refusal.tooMany => 'That is more pictures and files than one text carries. Take one off and send it again.',
  Refusal.tooBig => 'Those are too big together for one text. Take one off and send it again.',
  Refusal.badPicture => 'One of those is not a picture a text can carry. Take it off and send it again.',
  Refusal.badFile => 'One of those files is empty or did not arrive whole. Take it off and send it again.',
  _ => null,
};

/// What the Texts tile of the home screen's menu says under its name: how many conversations hold something
/// nobody has read. Nothing while none does.
String? unreadNote(int unread) => unread <= 0 ? null : '$unread not read';
