/// What a text carries besides its words, and what the links in it lead to, as the hub answers them
/// (docs/text-inbox.md, "What a text can carry" and "Links in a text").
///
/// A phone attaches whatever its owner picks: a photo, a voice clip, a video, a contact, a place, a PDF, an
/// invitation. The hub sorts each by what it is ([TextPicture.kind]), reads it ([TextCard]) and makes it into
/// something every screen shows: a sound as an MP3, a video as an MP4 with a still, a PDF as its pages. It
/// also looks at what a link in a text leads to ([LinkPreview]): a video, a place, a page. The hub makes
/// every rule; this is its answers read into names, and the words the screens say about them.
library;

import 'phone.dart' show formatPhoneNumber;
import 'shift_notes.dart' show dayWords;
import 'takeout.dart' show clockTime;

String _s(Object? value, [String or = '']) => value is String ? value : or;
int _i(Object? value) => value is num ? value.toInt() : 0;
double? _d(Object? value) => value is num ? value.toDouble() : null;
int? _ms(Object? value) => value is num ? value.toInt() : null;

/// The kinds of file a text carries, as the hub names them.
abstract final class FileKind {
  static const picture = 'picture';
  static const sound = 'sound';
  static const video = 'video';
  static const card = 'card';
  static const invite = 'invite';
  static const pages = 'pages';
  static const words = 'words';
  static const file = 'file';
}

/// One number of a contact card, with what it is for ("mobile", "work") where the card says.
class CardPhone {
  const CardPhone(this.number, [this.label = '']);

  final String number;
  final String label;
}

/// What a file that is no picture is, read by the hub (`GET /texts/card/{id}/{n}`).
///
/// [what] says which of the fields mean anything: `sound` and `video` ([seconds]); `contact` ([name], [org],
/// [phones], [emails], [address], [note]); `place` ([name], [address], [lat], [lng], [url]); `invite`
/// ([title], [startsMs], [endsMs], [allDay], [where], [about]); `words` ([words], [more]); `pages` ([pages],
/// [morePages]); and `file` for what the hub cannot read, which a screen names and does not open ([said]:
/// why, where the hub said).
class TextCard {
  const TextCard({
    this.what = 'file',
    this.seconds,
    this.name = '',
    this.org = '',
    this.phones = const [],
    this.emails = const [],
    this.address = '',
    this.url = '',
    this.note = '',
    this.others = 0,
    this.lat,
    this.lng,
    this.title = '',
    this.startsMs,
    this.endsMs,
    this.allDay = false,
    this.where = '',
    this.about = '',
    this.words = '',
    this.more = false,
    this.pages = 0,
    this.morePages = 0,
    this.said = '',
    this.again = false,
  });

  factory TextCard.fromJson(Map<String, dynamic> json) {
    final what = _s(json['is'], 'file');
    return TextCard(
      what: what,
      seconds: _d(json['seconds']),
      name: _s(json['name']),
      org: _s(json['org']),
      phones: [
        if (json['phones'] is List)
          for (final row in json['phones'] as List)
            if (row is Map && _s(row['number']).isNotEmpty) CardPhone(_s(row['number']), _s(row['label'])),
      ],
      emails: [
        if (json['emails'] is List)
          for (final email in json['emails'] as List)
            if (email is String) email,
      ],
      address: _s(json['address']),
      url: _s(json['url']),
      note: _s(json['note']),
      // `more` counts the other cards of a contact's file, says whether words were cut, and counts a
      // PDF's pages beyond the ones shown
      others: what == 'contact' || what == 'place' ? _i(json['more']) : 0,
      lat: _d(json['lat']),
      lng: _d(json['lng']),
      title: _s(json['title']),
      startsMs: _ms(json['starts_ms']),
      endsMs: _ms(json['ends_ms']),
      allDay: json['all_day'] == true,
      where: _s(json['where']),
      about: _s(json['about']),
      words: _s(json['words']),
      more: what == 'words' && json['more'] == true,
      pages: _i(json['pages']),
      morePages: what == 'pages' ? _i(json['more']) : 0,
    );
  }

  /// A file the hub cannot read, or could not just now: [said] is why, in the hub's words. [again] for
  /// one it may read the next time it is asked (it was busy with other files).
  const TextCard.unread([String said = '', bool again = false]) : this(said: said, again: again);

  final String what;

  /// How long a sound or a video is, where the file says.
  final double? seconds;
  final String name;
  final String org;
  final List<CardPhone> phones;
  final List<String> emails;
  final String address;

  /// A place's map link, as the card carries it.
  final String url;
  final String note;

  /// How many more contacts the same file holds.
  final int others;
  final double? lat;
  final double? lng;
  final String title;
  final int? startsMs;
  final int? endsMs;
  final bool allDay;
  final String where;
  final String about;
  final String words;

  /// The words go on after what is shown.
  final bool more;

  /// How many pages of a PDF the hub shows, and how many more it has.
  final int pages;
  final int morePages;
  final String said;

  /// The hub could not read it just now and may the next time: it is asked again, not remembered so.
  final bool again;

  bool get isSound => what == FileKind.sound;
  bool get isVideo => what == FileKind.video;
  bool get isContact => what == 'contact';
  bool get isPlace => what == 'place';
  bool get isInvite => what == FileKind.invite;
  bool get isWords => what == FileKind.words;
  bool get isPages => what == FileKind.pages;

  /// The place is known by its two numbers: a map can be drawn of it.
  bool get located => lat != null && lng != null;
}

/// What a link in a text leads to, as the hub found it (`GET /texts/link/{id}/{n}`): a `video`, a `place` or
/// a `page`; `none` for a link the hub cannot show anything of.
class LinkPreview {
  const LinkPreview({
    this.what = 'none',
    this.url = '',
    this.host = '',
    this.site = '',
    this.title = '',
    this.about = '',
    this.by = '',
    this.name = '',
    this.address = '',
    this.lat,
    this.lng,
    this.image = false,
  });

  factory LinkPreview.fromJson(Map<String, dynamic> json) => LinkPreview(
    what: _s(json['is'], 'none'),
    url: _s(json['url']),
    host: _s(json['host']),
    site: _s(json['site']),
    title: _s(json['title']),
    about: _s(json['about']),
    by: _s(json['by']),
    name: _s(json['name']),
    address: _s(json['address']),
    lat: _d(json['lat']),
    lng: _d(json['lng']),
    image: json['image'] == true,
  );

  static const none = LinkPreview();

  final String what;
  final String url;

  /// The name the link leads to, as a person reads it: `youtu.be`.
  final String host;
  final String site;
  final String title;
  final String about;

  /// Whose video it is.
  final String by;
  final String name;
  final String address;
  final double? lat;
  final double? lng;

  /// The hub has a picture for it: a video's still, a page's picture, a place's small map.
  final bool image;

  bool get isNone => what == 'none';
  bool get isVideo => what == 'video';
  bool get isPlace => what == 'place';

  /// The first line of the card: the video's or the page's title, the place's name.
  String get heading {
    if (!isPlace) return title;
    if (name.isNotEmpty) return name;
    return address.isNotEmpty ? address : 'A place on the map';
  }

  /// The second line: whose video, what a page says of itself, a place's address or its two numbers.
  String get detail {
    if (isVideo) return by;
    if (!isPlace) return about;
    if (address.isNotEmpty && name.isNotEmpty) return address;
    final lat = this.lat, lng = this.lng;
    return lat == null || lng == null ? '' : placeNumbers(lat, lng);
  }

  /// The last line: where the link leads, so nobody opens it without knowing.
  String get from => site.isEmpty || site.toLowerCase() == host.toLowerCase() ? host : '$site · $host';
}

/// Whether the hub looks at the links in a text, and whether it draws a place's small map (`previews` of a
/// conversation, and the location's setting). Neither from a hub that says nothing of them.
class TextPreviews {
  const TextPreviews({this.links = false, this.maps = false});

  factory TextPreviews.fromJson(Object? json) =>
      json is Map ? TextPreviews(links: json['links'] == true, maps: json['maps'] == true) : const TextPreviews();

  final bool links;
  final bool maps;

  @override
  bool operator ==(Object other) => other is TextPreviews && other.links == links && other.maps == maps;

  @override
  int get hashCode => Object.hash(links, maps);
}

/// A place's two numbers the way a person reads them: `42.4525, -71.1370`.
String placeNumbers(double lat, double lng) => '${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)}';

/// A link that opens a place in the device's maps, for a place that came without one.
Uri placeLink(double lat, double lng) => Uri.https('maps.apple.com', '/', {'ll': '$lat,$lng', 'q': '$lat,$lng'});

/// How long a sound or a video runs: `0:07`, `2:31`, `1:02:05`.
String clipLength(Duration length) {
  final seconds = length.inSeconds;
  final s = (seconds % 60).toString().padLeft(2, '0');
  if (seconds < 3600) return '${seconds ~/ 60}:$s';
  return '${seconds ~/ 3600}:${((seconds % 3600) ~/ 60).toString().padLeft(2, '0')}:$s';
}

/// The length the hub said, as the player wants it; null where the file did not say.
Duration? clipSaid(double? seconds) =>
    seconds == null || seconds <= 0 ? null : Duration(milliseconds: (seconds * 1000).round());

/// One file of a kind, in words: "A picture", "An audio clip".
String kindWords(String kind) => switch (kind) {
  FileKind.picture => 'A picture',
  FileKind.sound => 'An audio clip',
  FileKind.video => 'A video',
  FileKind.card => 'A contact',
  FileKind.invite => 'An invitation',
  FileKind.pages => 'A PDF',
  FileKind.words => 'A text file',
  _ => 'A file',
};

String _many(String kind, int n) => switch (kind) {
  FileKind.picture => '$n pictures',
  FileKind.sound => '$n audio clips',
  FileKind.video => '$n videos',
  FileKind.card => '$n contacts',
  FileKind.invite => '$n invitations',
  FileKind.pages => '$n PDFs',
  FileKind.words => '$n text files',
  _ => '$n files',
};

/// What a text carries besides words, in a few words, for its line in the list: "A picture", "2 videos",
/// "3 attachments" for a mix. [n] is how many Twilio says there are; [kinds] is what the hub knows of them
/// (none from a hub from before the kinds, where they are called pictures as they were).
String filesWords(List<String> kinds, int n) {
  if (kinds.isEmpty) return n == 1 ? 'A picture' : '$n pictures';
  final count = n > kinds.length ? n : kinds.length;
  if (kinds.toSet().length > 1 || count != kinds.length) return '$count attachments';
  return count == 1 ? kindWords(kinds.first) : _many(kinds.first, count);
}

/// A contact's number as a screen says it, with what it is for: "781 555 0177 · mobile".
String cardPhoneWords(CardPhone phone) {
  final number = formatPhoneNumber(phone.number);
  return phone.label.isEmpty ? number : '$number · ${phone.label}';
}

/// When an invitation is: "Sat Jun 12, 18:00 to 21:00", "today, 18:00", "Sat Jun 12" for a whole day.
String inviteWhen(TextCard card, DateTime now) {
  final starts = card.startsMs;
  if (starts == null) return '';
  final day = dayWords(DateTime.fromMillisecondsSinceEpoch(starts), now);
  if (card.allDay) return day;
  final ends = card.endsMs;
  final from = '$day, ${clockTime(starts)}';
  if (ends == null || ends <= starts) return from;
  final sameDay = dayWords(DateTime.fromMillisecondsSinceEpoch(ends), now) == day;
  return sameDay ? '$from to ${clockTime(ends)}' : from;
}

/// A PDF's pages in words: "PDF · 3 pages", "PDF · the first 10 of 14 pages".
String pagesWords(TextCard card) {
  if (card.morePages > 0) return 'PDF · the first ${card.pages} of ${card.pages + card.morePages} pages';
  return card.pages == 1 ? 'PDF · 1 page' : 'PDF · ${card.pages} pages';
}
