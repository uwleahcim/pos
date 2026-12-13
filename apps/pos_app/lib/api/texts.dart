part of '../api.dart';

/// Texts with customers: the conversations, what is sent, and the pictures, files and links in them.
mixin _TextsApi on PosTransport {
  // Conversations by text with customers (docs/text-inbox.md). ------------------------------------------------

  /// How many conversations hold a text nobody has opened, for a button's badge, and whether the hub has a
  /// Twilio account at all. Null where there is nothing to show: a hub older than the conversations, a
  /// person who may not read them, or no hub answering.
  Future<TextsUnread?> textsUnread(String staffId) async {
    try {
      return TextsUnread.fromJson(await _get('/texts/unread', query: {'staff_id': staffId}));
    } on ApiException {
      return null;
    }
  }

  /// The conversations, the one with the newest text first; [q] narrows them to the ones that hold every
  /// word of it in the name, the number or a text. 403 `not_allowed` for somebody who may not read them,
  /// 404 from a hub older than the conversations.
  Future<TextInbox> texts(String staffId, {String q = ''}) async =>
      TextInbox.fromJson(await _get('/texts', query: {'staff_id': staffId, if (q.trim().isNotEmpty) 'q': q.trim()}));

  /// One conversation: its newest hundred texts the oldest first, or the hundred before [beforeMs]; with
  /// [limit], no more than that many (an order's Text button wants the newest one alone).
  Future<TextPage> textsWith(String staffId, String phone, {int? beforeMs, int? limit}) async => TextPage.fromJson(
    await _get(
      '/texts/with/${Uri.encodeComponent(phone)}',
      query: {
        'staff_id': staffId,
        if (beforeMs != null) 'before_ms': '$beforeMs',
        if (limit != null) 'limit': '$limit',
      },
    ),
  );

  /// Sends a text to a customer. [id] is this screen's own name for it, so a tap sent twice is one text;
  /// [name] is what the screen knows the customer by. [pictures] go with it (JPEG, PNG or GIF, as many and
  /// as heavy as the hub's `send` says); with a picture the words may be empty. [files] are any other
  /// files, each under its name, only for a hub whose `send` knows of files ([TextSends.filesKnown]; an
  /// older one would send the text without them): the hub puts one in the text where the phone companies
  /// carry its kind, and otherwise ends the words in a link to it, which the answer's body shows. The
  /// answer is the text, `waiting`: what becomes of it is told on the change feed. 409 `no_service`
  /// without a Twilio account, 409 `stopped` for a customer who answered STOP, 409 `no_way` for a picture
  /// or a file on a hub that cannot be reached from the internet, 422 `no_number`, `no_text`, `too_long`,
  /// `too_many`, `too_big`, `bad_picture`, `bad_file`.
  Future<TextMessage> sendText(
    String staffId,
    String phone, {
    required String body,
    required String id,
    String name = '',
    String device = '',
    List<Uint8List> pictures = const [],
    List<({String name, Uint8List bytes})> files = const [],
  }) async => TextMessage.fromJson(
    await _post(
      '/texts/with/${Uri.encodeComponent(phone)}',
      {
        'staff_id': staffId,
        'body': body,
        'device': device,
        'id': id,
        'name': name,
        if (pictures.isNotEmpty) 'pictures': [for (final picture in pictures) base64Encode(picture)],
        if (files.isNotEmpty)
          'files': [
            for (final file in files) {'name': file.name, 'data': base64Encode(file.bytes)},
          ],
      },
      // pictures and files are a few megabytes over the restaurant's own network
      timeout: Duration(seconds: pictures.isEmpty && files.isEmpty ? 6 : 30),
      // [id] makes a second tap one text on the hub that has the first; another hub would send it again
      once: true,
    ),
  );

  /// The conversation was opened: what the customer wrote in it is read, for everybody.
  Future<void> textsRead(String staffId, String phone) =>
      _post('/texts/with/${Uri.encodeComponent(phone)}/read', {'staff_id': staffId});

  /// A picture a text carries. The hub fetches it from Twilio the first time somebody looks, which can take
  /// a few seconds. Null when it cannot be had.
  Future<Uint8List?> textPicture(String staffId, String textId, int n) async {
    try {
      final response = await _send(
        (base) => _client.get(
          Uri.parse('$base/texts/picture/${Uri.encodeComponent(textId)}/$n')
              .replace(queryParameters: {'staff_id': staffId}),
        ),
        timeout: const Duration(seconds: 20),
      );
      return response.statusCode == 200 && response.bodyBytes.isNotEmpty ? response.bodyBytes : null;
    } on ApiException {
      return null;
    }
  }

  /// A file of a text as the hub makes it for a screen (docs/text-inbox.md, "What a text can carry"): [as]
  /// is `sound` (an MP3), `video` (an MP4), `still` (a JPEG of a video), `page` (a JPEG of a PDF's [page],
  /// the first is 1) or `map` (the small map of a place that came as a contact card). The hub makes it the
  /// first time somebody asks, which takes seconds for a voice clip and longer for a video, and keeps it.
  /// Null when it cannot be had: a file the hub cannot read, a hub without the program for it or from
  /// before all this, or no hub answering. Asked of one hub and no other: a second would make it again.
  Future<Uint8List?> textFile(String staffId, String textId, int n, {required String as, int page = 1}) async {
    try {
      final response = await _send(
        (base) => _client.get(
          Uri.parse('$base/texts/picture/${Uri.encodeComponent(textId)}/$n')
              .replace(queryParameters: {'staff_id': staffId, 'as': as, if (as == 'page') 'page': '$page'}),
        ),
        // a video is made playable before it is handed over
        timeout: Duration(seconds: as == 'video' ? 120 : 60),
        once: true,
      );
      final type = response.headers['content-type'] ?? '';
      // a hub from before all this hands the file over as it came, whatever was asked: that is not it
      final made = type.startsWith(as == 'sound' ? 'audio/mpeg' : (as == 'video' ? 'video/mp4' : 'image/jpeg'));
      return response.statusCode == 200 && made && response.bodyBytes.isNotEmpty ? response.bodyBytes : null;
    } on ApiException {
      return null;
    }
  }

  /// What a file of a text that is no picture is, read by the hub: a sound or a video and how long, a
  /// contact, a place, an invitation, words, a PDF's pages, a spreadsheet's cells. A [TextCard.unread] for
  /// one the hub cannot read (with the hub's words where it said why: no program for it), and from a hub
  /// from before the cards; one marked [TextCard.again] where the hub was only busy. Null while no hub
  /// answers: whoever asks may ask again.
  Future<TextCard?> textCard(String staffId, String textId, int n) async {
    try {
      final response = await _send(
        (base) => _client.get(
          Uri.parse('$base/texts/card/${Uri.encodeComponent(textId)}/$n')
              .replace(queryParameters: {'staff_id': staffId}),
        ),
        timeout: const Duration(seconds: 30), // the hub fetches the file from Twilio first
        once: true,
      );
      if (response.statusCode >= 400) {
        final refused = _refused(response);
        // busy with other files: that passes, so whoever asks may ask again
        final busy = refused.word == Refusal.busy;
        return TextCard.unread(refused.detail?['message'] as String? ?? '', busy);
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      return decoded is Map ? TextCard.fromJson(decoded.cast<String, dynamic>()) : const TextCard.unread();
    } on ApiException {
      return null;
    } on FormatException {
      return const TextCard.unread();
    }
  }

  /// What the link number [n] of a text leads to, as the hub found it: a video, a place or a page.
  /// [LinkPreview.none] for a link the hub can show nothing of, where the location turned previews off, and
  /// from a hub from before previews. Null while no hub answers. The hub looks the first time somebody
  /// asks, on the internet, which takes seconds; asked of one hub and no other.
  Future<LinkPreview?> textLink(String staffId, String textId, int n) async {
    try {
      final response = await _send(
        (base) => _client.get(
          Uri.parse('$base/texts/link/${Uri.encodeComponent(textId)}/$n')
              .replace(queryParameters: {'staff_id': staffId}),
        ),
        timeout: const Duration(seconds: 30),
        once: true,
      );
      if (response.statusCode >= 400) return LinkPreview.none;
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      return decoded is Map ? LinkPreview.fromJson(decoded.cast<String, dynamic>()) : LinkPreview.none;
    } on ApiException {
      return null;
    } on FormatException {
      return LinkPreview.none;
    }
  }

  /// The picture that goes with a link (a JPEG): a video's still, a page's picture, a place's small map.
  /// Null when there is none.
  Future<Uint8List?> textLinkImage(String staffId, String textId, int n) async {
    try {
      final response = await _send(
        (base) => _client.get(
          Uri.parse('$base/texts/link/${Uri.encodeComponent(textId)}/$n/image')
              .replace(queryParameters: {'staff_id': staffId}),
        ),
        timeout: const Duration(seconds: 30),
        once: true,
      );
      final type = response.headers['content-type'] ?? '';
      return response.statusCode == 200 && type.startsWith('image/') && response.bodyBytes.isNotEmpty
          ? response.bodyBytes
          : null;
    } on ApiException {
      return null;
    }
  }

  /// Whether the hub looks at the links in a text for a preview, and whether it draws a place's small map
  /// (docs/text-inbox.md, "Links in a text"), for the screen that sets them: null from a hub older than
  /// the setting.
  Future<TextPreviews?> textPreviewsSetting() async {
    try {
      return TextPreviews.fromJson(await _get('/settings/text_previews'));
    } on ApiException catch (err) {
      if (err.status == 404) return null;
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) says whether the hub looks at links and draws maps.
  Future<TextPreviews> saveTextPreviews(String token, TextPreviews previews) async => TextPreviews.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/text_previews'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode({'links': previews.links, 'maps': previews.maps}),
      ),
    ),
  );
}
