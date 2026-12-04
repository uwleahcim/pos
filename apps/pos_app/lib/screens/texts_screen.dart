import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../call_player.dart';
import '../live.dart';
import '../phone.dart' show formatPhoneNumber;
import '../text_files.dart';
import '../text_pictures.dart';
import '../texts.dart';
import 'bar_note.dart';
import 'expressive.dart';
import 'text_files.dart';
import 'theme.dart';

/// What the Texts screen was left with when the customer of a conversation wants food: a to-go order is
/// started for them, with their number and name filled in.
class StartOrderFor {
  const StartOrderFor(this.phone, this.name);

  /// The number as the orders keep it (`7815550142`).
  final String phone;
  final String name;
}

/// The Texts screen was left to book a table for the customer of a conversation, number and name filled in.
class BookTableFor {
  const BookTableFor(this.phone, this.name);

  final String phone;
  final String name;
}

/// Conversations by text with customers (docs/text-inbox.md): what they wrote to the restaurant's number,
/// what somebody here answered, and the POS's own texts to their orders, all by the customer's number.
///
/// A list of the conversations, the one with the newest text first, and the one that is open beside it
/// where there is room; on a phone the list, and the conversation over it. **New text** starts one with a
/// number that has none. From a conversation, **Start order** and **Book a table** leave the screen with a
/// [StartOrderFor] or a [BookTableFor]: the screen underneath takes it from there.
///
/// A text carries pictures too (the button beside the box): from the device's photos or its camera, made to
/// fit a text before they leave the device (`text_pictures.dart`). The hub says whether a picture can go.
///
/// What a customer sends besides pictures shows as what it is (`text_files.dart`): a voice clip plays, a
/// video plays over the screen, a contact, a place, an invitation, a PDF and a text file are read out, and a
/// link in a text gets a card of what it leads to where the location looks at links.
///
/// The hub keeps the texts and tells this screen when one came or went. With [only], the screen is one
/// conversation and nothing else: the one an order's **Text** button opens.
class TextsScreen extends StatefulWidget {
  const TextsScreen({
    super.key,
    required this.api,
    required this.staffId,
    this.device = '',
    this.open,
    this.openName = '',
    this.only = false,
    this.nowMs,
    this.pick,
    this.player,
    this.openLink,
    this.showVideo,
  });

  final PosApi api;

  /// Who is at the screen: the hub writes down who sent a text and who opened a conversation.
  final String staffId;

  /// This device's name, kept with what is sent from it.
  final String device;

  /// The number of the conversation to come up with, however it is written.
  final String? open;

  /// What the screen underneath knows that customer by, for a number the hub has no name for.
  final String openName;

  /// Only the conversation with [open]: no list, and nothing that leads on to an order or a table.
  final bool only;

  /// The hub's clock; the app's reading of it when null.
  final int Function()? nowMs;

  /// How pictures for a text are chosen; the device's own way ([pickPictures]) when null.
  final PicturePick? pick;

  /// What a text's sound plays through; the device's speaker when null.
  final CallPlayer Function()? player;

  /// How a link or a place is opened; the device's browser or maps ([openOnDevice]) when null.
  final LinkOpen? openLink;

  /// How a text's video is shown; over the screen, by the device's player ([showTextVideo]) when null.
  final VideoShow? showVideo;

  @override
  State<TextsScreen> createState() => _TextsScreenState();
}

class _TextsScreenState extends State<TextsScreen> {
  TextInbox? _inbox;
  String? _open; // the number of the conversation that is open (+17815550142)
  String _openName = ''; // what this screen knows them by, until the hub says
  TextPage? _page; // the open conversation as last read
  String? _problem; // why there is nothing to show: said in the middle of the screen
  bool _away = false; // no hub answers: what shows is what was last read
  bool _sending = false;
  bool _picking = false; // the device's photos are open, or what was chosen is being made to fit
  final _picked = <Uint8List>[]; // the pictures that go with the text in the box
  String? _pickSaid; // what came of choosing pictures, over the box: it must not cover the box as a bar would
  bool _fetching = false; // the texts before the oldest shown are on their way
  Set<String> _fresh = const {}; // the texts a reading or a send added that no frame has shown yet
  int _sent = 0; // counts this screen's texts, for their ids
  final _q = TextEditingController();
  final _draft = TextEditingController();
  final _draftFocus = FocusNode();
  // the files and the links of the texts on the screen, each asked of the hub once, and the one player
  late final _files = TextFiles(
    api: widget.api,
    staffId: widget.staffId,
    player: widget.player,
    open: widget.openLink,
    show: widget.showVideo,
  );
  Timer? _timer;
  Timer? _typing; // the search waits until the typing stops
  late final _poll = SafetyPoll(widget.api.live);
  late final _reader = Paced(const Duration(milliseconds: 400), _read);
  StreamSubscription<LiveChange>? _live;

  @override
  void initState() {
    super.initState();
    final open = widget.open == null ? null : textNumber(widget.open!);
    _open = open;
    _openName = widget.openName.trim();
    if (widget.only && open == null) _problem = 'This is not a number a text can go to.';
    _timer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (_poll.due()) unawaited(_reader.now(must: false));
    });
    _live = widget.api.live.changes.listen((change) {
      if (change.texts || change.everything) _reader();
    });
    _draft.addListener(_onDraft);
    unawaited(_reader.now());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _typing?.cancel();
    unawaited(_live?.cancel());
    _reader.cancel();
    _files.dispose();
    _q.dispose();
    _draft.dispose();
    _draftFocus.dispose();
    super.dispose();
  }

  DateTime _now() => DateTime.fromMillisecondsSinceEpoch((widget.nowMs ?? widget.api.nowMs)());

  void _onDraft() {
    if (mounted) setState(() {}); // the Send button, the count and what a first text goes as follow the typing
  }

  void _say(String words, {Key? key}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(key: key, content: Text(words)));
  }

  /// The words for a hub that would not answer the texts: who may not read them, a hub older than them.
  static String _refusal(ApiException err) => switch (err.status) {
    403 => 'You may not read the texts here. A manager changes that under Location › Who may do what.',
    404 => 'This hub is older than texts with customers. Update the hub for them.',
    _ => err.detail?['message'] as String? ?? err.message,
  };

  Future<void> _read() async {
    _poll.asked();
    final open = _open;
    try {
      TextInbox? inbox;
      if (!widget.only) inbox = await widget.api.texts(widget.staffId, q: _q.text);
      TextPage? page;
      if (open != null) page = await widget.api.textsWith(widget.staffId, open);
      if (!mounted) return;
      setState(() {
        if (inbox != null) _inbox = inbox;
        // the conversation may have been left, or another opened, while the hub answered
        if (page != null && _open == open) {
          final had = _page;
          final now = page.keeping(had);
          // what came while it was open comes in softly; what it opened with is simply there
          final known = {for (final text in had?.texts ?? const <TextMessage>[]) text.id};
          _comeIn(
            had == null
                ? const {}
                : {
                    ..._fresh,
                    for (final text in now.texts)
                      if (!known.contains(text.id)) text.id,
                  },
          );
          _page = now;
        }
        _problem = null;
        _away = false;
      });
      if (page != null && _open == open && page.thread.unread > 0) unawaited(_markRead(open!));
    } on ApiException catch (err) {
      if (!mounted) return;
      if (err.status == null) {
        // nothing answers: what was read stays, and it is said that it may be old
        if (_inbox == null && _page == null) {
          setState(() => _problem = 'The hub cannot be reached, and the texts are kept there.');
        } else if (!_away) {
          setState(() => _away = true);
        }
      } else {
        setState(() => _problem = _refusal(err));
      }
    }
  }

  /// These texts come in softly (`_Arrives`) in the frame that is drawn next, the first to show them. After
  /// it they are texts like the others: one that is scrolled away and back is simply there.
  void _comeIn(Set<String> ids) {
    _fresh = ids;
    if (ids.isNotEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => _fresh = const {});
  }

  /// Somebody is looking at the conversation: what the customer wrote in it is read, for everybody. The hub
  /// tells every screen, and the dots go.
  Future<void> _markRead(String phone) async {
    try {
      await widget.api.textsRead(widget.staffId, phone);
      if (mounted) _reader(); // the dot goes here at once, told by the hub or not
    } on ApiException {
      // it is read the next time it is looked at
    }
  }

  void _openThread(String phone, {String name = ''}) {
    if (phone == _open) return;
    _files.quiet(); // a voice clip does not go on under another conversation
    setState(() {
      _open = phone;
      _openName = name.trim();
      _page = null;
      _draft.clear();
      _picked.clear();
      _pickSaid = null;
    });
    unawaited(_reader.now());
  }

  void _closeThread() {
    _files.quiet();
    setState(() {
      _open = null;
      _page = null;
      _draft.clear();
      _picked.clear();
      _pickSaid = null;
    });
    unawaited(_reader.now());
  }

  void _onSearch(String _) {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 300), () => unawaited(_reader.now()));
    setState(() {}); // the cross in the box
  }

  /// **New text**: a number is asked for, and its conversation comes up, empty or not.
  Future<void> _new() async {
    final picked = await showDialog<(String, String)>(context: context, builder: (_) => const _NewTextDialog());
    if (picked == null || !mounted) return;
    _openThread(picked.$1, name: picked.$2);
    _draftFocus.requestFocus();
  }

  /// The name the customer goes by on this screen: the hub's, or the one the screen underneath knew.
  String get _name {
    final known = _page?.thread.name.trim() ?? '';
    return known.isNotEmpty ? known : _openName;
  }

  String _id() {
    final device = widget.device.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '-');
    final short = device.length > 24 ? device.substring(0, 24) : device;
    return '${short.isEmpty ? 'pos' : short}-${DateTime.now().microsecondsSinceEpoch}-${++_sent}';
  }

  /// Why a picture cannot go from this hub yet, for whoever taps the button.
  static const _noPictures =
      'A picture cannot go yet: Twilio has to be able to fetch it from this hub. A manager sets that up '
      'under Location › Keys and connections, Texts to customers.';

  /// The picture button: asks where the pictures come from (a phone has a camera too), lets the person
  /// choose, and keeps what they chose beside the box until the text goes.
  Future<void> _attach() async {
    final sends = _page?.sends ?? const TextSends();
    if (_picking || _sending) return;
    if (!sends.pictures) return setState(() => _pickSaid = _noPictures);
    final room = sends.most - _picked.length;
    if (room <= 0) return setState(() => _pickSaid = 'A text carries ${sends.most} pictures at the most.');
    var from = PictureFrom.library;
    if (takesPhotos) {
      final chosen = await showModalBottomSheet<PictureFrom>(
        context: context,
        showDragHandle: true,
        builder: (context) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                key: const ValueKey('text-attach-library'),
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('Choose from the photos'),
                onTap: () => Navigator.of(context).pop(PictureFrom.library),
              ),
              ListTile(
                key: const ValueKey('text-attach-camera'),
                leading: const Icon(Icons.photo_camera_outlined),
                title: const Text('Take a photo'),
                onTap: () => Navigator.of(context).pop(PictureFrom.camera),
              ),
            ],
          ),
        ),
      );
      if (chosen == null || !mounted) return;
      from = chosen;
    }
    final open = _open;
    setState(() {
      _picking = true;
      _pickSaid = null;
    });
    try {
      final chosen = await (widget.pick ?? pickPictures)(from, room);
      if (!mounted || _open != open) return;
      final good = [for (final picture in chosen) ?picture];
      final bad = chosen.length - good.length;
      setState(() {
        _picked.addAll(good.take(room));
        if (good.length > room) {
          _pickSaid = 'A text carries ${sends.most} pictures at the most: the others were left out.';
        } else if (bad > 0) {
          _pickSaid = bad == 1 && chosen.length == 1
              ? 'That is not a picture a text can carry. A photo, a JPEG or a PNG goes.'
              : '${bad == 1 ? 'One was' : '$bad were'} left out: not a picture a text can carry.';
        }
      });
    } on Object {
      // the device would not open its photos or its camera: it says why itself where it asks leave
      if (mounted && _open == open) setState(() => _pickSaid = 'The pictures could not be opened on this device.');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _send() async {
    final open = _open;
    final body = _draft.text.trim();
    final pictures = [..._picked];
    if (open == null || (body.isEmpty && pictures.isEmpty) || _sending) return;
    setState(() => _sending = true);
    try {
      final text = await widget.api.sendText(
        widget.staffId,
        open,
        body: body,
        id: _id(),
        name: _name,
        device: widget.device,
        pictures: pictures,
      );
      if (!mounted) return;
      // what was just sent is shown from here, not fetched back from the hub
      for (final (n, picture) in pictures.indexed) {
        _files.keep(text.id, n, picture);
      }
      setState(() {
        _draft.clear();
        _picked.clear();
        _pickSaid = null;
        final page = _page;
        // shown at once, as the hub wrote it down; the reading that follows says the rest
        if (page != null && _open == open && !page.texts.any((had) => had.id == text.id)) {
          _page = page.withTexts([...page.texts, text]);
          _comeIn({..._fresh, text.id});
        }
      });
      unawaited(_reader.now());
    } on ApiException catch (err) {
      if (!mounted) return;
      final kept = pictures.isEmpty ? 'it is still in the box' : 'it is still in the box, with its pictures';
      _say(switch (err.message) {
        _ when err.unsure => tookTooLong(err, may: 'The text may still have been sent', again: 'sending')!,
        _ when err.status == null => 'The hub cannot be reached. The text was not sent: $kept.',
        'stopped' => 'This customer answered STOP: no text goes to them until they text START.',
        'no_service' => 'This hub has no Twilio account yet. A manager types it under Location › Keys and connections.',
        'too_long' => 'That is too long for one text. Send it as two.',
        'no_number' => 'That is not a number a text can go to.',
        'no_way' => _noPictures,
        'too_many' => 'That is more pictures than one text carries. Take one off and send it again.',
        'too_big' => 'Those pictures are too big together for one text. Take one off and send it again.',
        'bad_picture' => 'One of those is not a picture a text can carry. Take it off and send it again.',
        _ => err.detail?['message'] as String? ?? 'The text was not sent (${err.message}).',
      }, key: const ValueKey('text-not-sent'));
      unawaited(_reader.now());
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// The texts before the oldest one shown.
  Future<void> _earlier() async {
    final page = _page, open = _open;
    if (page == null || open == null || page.texts.isEmpty || _fetching) return;
    setState(() => _fetching = true);
    try {
      final older = await widget.api.textsWith(widget.staffId, open, beforeMs: page.texts.first.atMs);
      if (!mounted || _open != open) return;
      setState(() => _page = (_page ?? page).withOlder(older));
    } on ApiException {
      if (mounted) _say('The earlier texts could not be read. Try again in a moment.');
    } finally {
      if (mounted) setState(() => _fetching = false);
    }
  }

  void _showPicture(Uint8List bytes) {
    unawaited(
      showDialog<void>(
        context: context,
        builder: (context) => Dialog(
          key: const ValueKey('text-picture-large'),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            alignment: Alignment.topRight,
            children: [
              InteractiveViewer(maxScale: 5, child: Image.memory(bytes, fit: BoxFit.contain)),
              IconButton.filledTonal(
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final width = MediaQuery.sizeOf(context).width;
    final wide = !widget.only && width >= 720;
    final open = _open;
    final inbox = _inbox;
    final conversation = widget.only || (!wide && open != null);
    final from = inbox == null || inbox.number.isEmpty ? '' : formatPhoneNumber(inbox.number);
    final small = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final problem = _problem;
    final Widget body;
    if (problem != null && (widget.only || inbox == null)) {
      body = _Middle(key: const ValueKey('texts-problem'), icon: Icons.sms_failed_outlined, words: problem);
    } else if (wide) {
      body = Row(
        children: [
          SizedBox(width: 340, child: _list(context)),
          VerticalDivider(width: 1, color: scheme.outlineVariant),
          Expanded(
            child: open == null
                ? const _Middle(
                    key: ValueKey('texts-pick'),
                    icon: Icons.forum_outlined,
                    words: 'Pick a conversation, or start one with New text.',
                  )
                : _conversation(context, header: true),
          ),
        ],
      );
    } else if (widget.only) {
      body = _conversation(context, header: false);
    } else {
      // On a phone the conversation comes up over the list as a screen does over the one before it, and
      // goes back down to it: the tap on a line asked for it, or Back.
      body = _ComesOver(
        over: conversation,
        under: KeyedSubtree(key: const ValueKey('texts-under'), child: _list(context)),
        child: conversation
            ? KeyedSubtree(key: const ValueKey('texts-over'), child: _conversation(context, header: false))
            : null,
      );
    }
    return PopScope(
      // on a phone, back from a conversation is the list
      canPop: widget.only || wide || open == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closeThread();
      },
      child: Scaffold(
        // While the hub cannot be reached the bar says so, in its colour and in the line under its title:
        // the list and the thread under it stay where they are (bar_note.dart).
        appBar: AppBar(
          backgroundColor: awayBarColor(context, away: _away),
          title: conversation && open != null
              ? _title(context)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Texts'),
                    if (_away)
                      Text(
                        awayWords,
                        key: const ValueKey('texts-away'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: small?.copyWith(color: awayInk(context), fontWeight: FontWeight.w700),
                      )
                    else if (from.isNotEmpty)
                      Text('The restaurant is $from', key: const ValueKey('texts-from'), style: small),
                  ],
                ),
          actions: [
            if (!widget.only && (inbox?.on ?? false))
              IconButton(
                key: const ValueKey('text-new'),
                tooltip: 'New text',
                onPressed: _new,
                icon: const Icon(Icons.add_comment_outlined),
              ),
          ],
        ),
        body: SafeArea(child: body),
      ),
    );
  }

  /// A conversation's name and number, as the title of the screen or, with [pane], the head of its pane.
  Widget _title(BuildContext context, {bool pane = false}) {
    final theme = Theme.of(context);
    final number = formatPhoneNumber(_open);
    final name = _name;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          name.isEmpty ? number : name,
          key: const ValueKey('text-thread-title'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: pane ? theme.textTheme.titleMedium : null,
        ),
        if (name.isNotEmpty)
          Text(number, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
      ],
    );
  }

  /// A line across the top that says why texts are not coming: it is there or not from what the hub last
  /// said of the account, and stays as it was while the hub cannot be reached (the bar says that, where it
  /// moves nothing).
  Widget? _note(BuildContext context) {
    final inbox = _inbox;
    final String words;
    if (inbox != null && !inbox.on) {
      words =
          'This hub has no Twilio account yet, so no texts come or go. A manager types it under '
          'Location › Keys and connections.';
    } else if (inbox != null && inbox.listening.ok == false) {
      final said = inbox.listening.said.trim();
      words = "Twilio is not answering the hub, so new texts are not showing yet.${said.isEmpty ? '' : ' ($said)'}";
    } else {
      return null;
    }
    final scheme = Theme.of(context).colorScheme;
    return Material(
      key: const ValueKey('texts-note'),
      color: scheme.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline, size: 16, color: scheme.onTertiaryContainer),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                words,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onTertiaryContainer),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _list(BuildContext context) {
    final inbox = _inbox;
    final threads = inbox?.threads ?? const <TextThread>[];
    final now = _now();
    final finding = _q.text.trim().isNotEmpty;
    return Column(
      children: [
        ?_note(context),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: TextField(
            key: const ValueKey('texts-find'),
            controller: _q,
            onChanged: _onSearch,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              isDense: true,
              prefixIcon: const Icon(Icons.search, size: 20),
              hintText: 'Find a name, a number or a word',
              suffixIcon: finding
                  ? IconButton(
                      tooltip: 'Clear',
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () {
                        _q.clear();
                        _onSearch('');
                      },
                    )
                  : null,
            ),
          ),
        ),
        Expanded(
          child: inbox == null
              ? const Center(child: ExpressiveLoadingIndicator())
              : threads.isEmpty
              ? _Middle(
                  key: const ValueKey('texts-none'),
                  icon: Icons.sms_outlined,
                  words: finding
                      ? 'No conversation has that in it.'
                      : inbox.on
                      ? 'No texts yet. What a customer texts the restaurant shows here, and New text starts one.'
                      : 'No texts yet.',
                )
              : ListView.builder(
                  key: const ValueKey('texts-list'),
                  padding: const EdgeInsets.fromLTRB(8, 2, 8, 12),
                  itemCount: threads.length,
                  itemBuilder: (context, i) {
                    final thread = threads[i];
                    return _ThreadRow(
                      key: ValueKey('text-thread:${thread.phone}'),
                      thread: thread,
                      now: now,
                      picked: thread.phone == _open,
                      onTap: () => _openThread(thread.phone, name: thread.name),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _conversation(BuildContext context, {required bool header}) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final page = _page;
    final now = _now();
    final texts = page?.texts ?? const <TextMessage>[];
    final thread = page?.thread;
    final onward = !widget.only && thread != null;
    final on = page?.on ?? true;
    final typed = _draft.text.trim();
    final goes = page == null ? typed : wrapped(page, typed, pictures: _picked.isNotEmpty);
    final tooLong = goes.length > textMax;
    final sends = page?.sends ?? const TextSends();
    final nothing = typed.isEmpty && _picked.isEmpty;
    // A conversation is read down its middle: on a wide screen it keeps a width the eye takes in without
    // swinging from one edge to the other, and what is under it keeps that width with it.
    Widget column(Widget child) => Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _Bubble.column),
        child: child,
      ),
    );
    return Column(
      children: [
        if (!header) ?_note(context),
        if (header)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Row(children: [Expanded(child: _title(context, pane: true))]),
          ),
        Expanded(
          child: page == null
              ? const Center(child: ExpressiveLoadingIndicator())
              : texts.isEmpty
              ? _Middle(
                  key: const ValueKey('text-thread-empty'),
                  icon: Icons.sms_outlined,
                  words: 'No texts with ${_name.isEmpty ? 'this number' : _name} yet.',
                )
              : LayoutBuilder(
                  builder: (context, box) => ListView.builder(
                    key: const ValueKey('text-thread'),
                    reverse: true, // the newest at the bottom, and it stays there as more come
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    itemCount: texts.length + (page.more ? 1 : 0),
                    itemBuilder: (context, i) {
                      if (i == texts.length) {
                        return Center(
                          child: TextButton(
                            key: const ValueKey('text-earlier'),
                            onPressed: _fetching ? null : _earlier,
                            child: Text(_fetching ? 'Reading…' : 'Earlier texts'),
                          ),
                        );
                      }
                      final at = texts.length - 1 - i;
                      final text = texts[at];
                      final before = at > 0 ? texts[at - 1] : null;
                      final after = at + 1 < texts.length ? texts[at + 1] : null;
                      final goesOnAfter = after != null && goesOn(text, after);
                      return _Bubble(
                        key: ValueKey('text:${text.id}'),
                        text: text,
                        now: now,
                        room: box.maxWidth,
                        files: _files,
                        previews: page.previews,
                        // the day is said once, over the first of its texts on the screen
                        day: before == null || !sameDay(before.atMs, text.atMs) ? dayHeading(text.atMs, now) : null,
                        // texts that go on from one another stand close, and say once what is under them
                        under: goesOnAfter ? null : underWords(text),
                        joinsBefore: before != null && goesOn(before, text),
                        joinsAfter: goesOnAfter,
                        fresh: _fresh.contains(text.id),
                        // a contact's number opens its own conversation, where the screen has more than one
                        onText: widget.only ? null : (number, name) => _openThread(number, name: name),
                        onPicture: _showPicture,
                      );
                    },
                  ),
                ),
        ),
        // What Mike asked the texts for: a customer who texts for food or a table gets it without a call.
        // Over the box, where the newest text is read and the thumb is, and as wide as their words: at the
        // top they stood over every conversation, each stretched to half the screen.
        if (onward)
          column(
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 2, 12, 0),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    OutlinedButton.icon(
                      key: const ValueKey('text-start-order'),
                      style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                      onPressed: () => Navigator.of(context).pop(StartOrderFor(thread.digits, _name)),
                      icon: const Icon(Icons.takeout_dining_outlined, size: 18),
                      label: const Text('Start order', maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                    OutlinedButton.icon(
                      key: const ValueKey('text-book-table'),
                      style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                      onPressed: () => Navigator.of(context).pop(BookTableFor(thread.digits, _name)),
                      icon: const Icon(Icons.event_available_outlined, size: 18),
                      label: const Text('Book a table', maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (thread != null && thread.stopped)
          _Foot(
            key: const ValueKey('text-stopped'),
            icon: Icons.block,
            words:
                '${_name.isEmpty ? 'This customer' : _name} answered STOP. No text goes to them until they '
                'text START.',
          )
        else if (!on)
          const _Foot(
            key: ValueKey('text-no-service'),
            icon: Icons.info_outline,
            words: 'This hub has no Twilio account yet, so nothing can be sent.',
          )
        else if (page != null)
          column(
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // The first text to a number is wrapped by the hub. That is said from the moment the
                // conversation is up until its first text has gone, in words that do not change with what
                // is typed: a line that came with the first letter and grew with the rest pushed the
                // conversation up under the eye (docs/nothing-shifts.md).
                if (page.wraps)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        'The first text to a number says who it is from and how to stop them. It goes as: '
                        '${wrapped(page, '…').replaceAll(RegExp(r'\s+'), ' ')}',
                        key: const ValueKey('text-goes-as'),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ),
                  ),
                if (_picked.isNotEmpty)
                  SizedBox(
                    key: const ValueKey('text-picked'),
                    height: 72,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                      itemCount: _picked.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (context, i) => _PickedTile(
                        key: ValueKey('text-picked:$i'),
                        n: i,
                        bytes: _picked[i],
                        onOpen: () => _showPicture(_picked[i]),
                        onRemove: _sending
                            ? null
                            : () => setState(() {
                                _picked.removeAt(i);
                                _pickSaid = null;
                              }),
                      ),
                    ),
                  ),
                if (_pickSaid != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 4, 0),
                    child: Row(
                      key: const ValueKey('text-pick-said'),
                      children: [
                        Icon(Icons.info_outline, size: 16, color: scheme.onSurfaceVariant),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(_pickSaid!, style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurface)),
                        ),
                        IconButton(
                          key: const ValueKey('text-pick-said-off'),
                          tooltip: 'Close',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => setState(() => _pickSaid = null),
                          icon: const Icon(Icons.close, size: 16),
                        ),
                      ],
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      // The box and what goes into it are one thing, drawn as one: the picture's button
                      // stands inside its edge. The edge says where the keyboard is, as a box's does.
                      Expanded(
                        child: ListenableBuilder(
                          listenable: _draftFocus,
                          builder: (context, child) => DecoratedBox(
                            key: const ValueKey('text-box-edge'),
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerHigh,
                              borderRadius: BorderRadius.circular(26),
                              border: Border.all(
                                width: 1.5,
                                color: tooLong
                                    ? scheme.error
                                    : _draftFocus.hasFocus
                                    ? scheme.primary
                                    : Colors.transparent,
                              ),
                            ),
                            child: child,
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              // only where the hub knows of pictures in a text; one that cannot carry
                              // them yet says why
                              if (sends.known)
                                IconButton(
                                  key: const ValueKey('text-attach'),
                                  tooltip: 'Add a picture',
                                  onPressed: _picking || _sending ? null : _attach,
                                  icon: _picking
                                      ? const SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(strokeWidth: 2),
                                        )
                                      : const Icon(Icons.image_outlined),
                                ),
                              Expanded(
                                child: TextField(
                                  key: const ValueKey('text-box'),
                                  controller: _draft,
                                  focusNode: _draftFocus,
                                  minLines: 1,
                                  maxLines: 5,
                                  textCapitalization: TextCapitalization.sentences,
                                  decoration: InputDecoration(
                                    isDense: true,
                                    filled: false,
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    errorBorder: InputBorder.none,
                                    focusedErrorBorder: InputBorder.none,
                                    contentPadding: EdgeInsets.fromLTRB(sends.known ? 2 : 18, 13, 16, 13),
                                    hintText: _name.isEmpty ? 'Text this customer' : 'Text $_name',
                                    // said only near the end: a text is short
                                    counterText: goes.length > textMax - 200 ? '${goes.length} / $textMax' : null,
                                    errorText: tooLong ? 'Too long for one text' : null,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton.filled(
                        key: const ValueKey('text-send'),
                        tooltip: 'Send',
                        onPressed: nothing || tooLong || _sending ? null : _send,
                        icon: _sending
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.send),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// A few words in the middle of an empty place.
class _Middle extends StatelessWidget {
  const _Middle({super.key, required this.icon, required this.words});

  final IconData icon;
  final String words;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 36, color: scheme.outline),
            const SizedBox(height: 12),
            Text(
              words,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

/// What stands where the box to type in would: why nothing can be sent.
class _Foot extends StatelessWidget {
  const _Foot({super.key, required this.icon, required this.words});

  final IconData icon;
  final String words;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: scheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            Icon(icon, size: 18, color: scheme.onSurfaceVariant),
            const SizedBox(width: 10),
            Expanded(child: Text(words, style: theme.textTheme.bodyMedium)),
          ],
        ),
      ),
    );
  }
}

/// One conversation's line of the list, a card as a check's is in the list of checks: a mark that says
/// who (their initials, or a head for a number with no name), the newest text and when, and a dot on the
/// mark while something in it is not read.
class _ThreadRow extends StatelessWidget {
  const _ThreadRow({super.key, required this.thread, required this.now, required this.picked, required this.onTap});

  final TextThread thread;
  final DateTime now;
  final bool picked;
  final VoidCallback onTap;

  /// The first letters of the first two words of a name: "Pat Sullivan" is "PS". Empty for no name.
  static String initials(String name) => [
    for (final word in name.trim().split(RegExp(r'\s+')).take(2))
      if (word.isNotEmpty) word.characters.first.toUpperCase(),
  ].join();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final last = thread.last;
    final unread = thread.unread > 0;
    final muted = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final letters = initials(thread.name);
    return PressableScale(
      pressedScale: 0.985,
      // a card as the app's other cards are, in the shape the theme gives them; a little air between two
      child: Card(
        // the conversation that is open beside the list is the lit one
        color: picked ? scheme.secondaryContainer : null,
        margin: const EdgeInsets.symmetric(vertical: 3),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
            child: Row(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      alignment: Alignment.center,
                      decoration: ShapeDecoration(
                        color: picked ? scheme.surface : scheme.primaryContainer,
                        shape: const MorphPolygonBorder(ExpressiveShape.squircle),
                      ),
                      child: letters.isEmpty
                          ? Icon(Icons.person_outline, size: 20, color: scheme.onPrimaryContainer)
                          : Text(
                              letters,
                              style: TextStyle(fontWeight: FontWeight.w800, color: scheme.onPrimaryContainer),
                            ),
                    ),
                    if (unread)
                      Positioned(
                        top: -2,
                        right: -2,
                        child: Container(
                          key: ValueKey('text-unread:${thread.phone}'),
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            color: scheme.primary,
                            shape: BoxShape.circle,
                            border: Border.all(color: scheme.surface, width: 2),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              thread.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: unread ? FontWeight.w700 : FontWeight.w500,
                              ),
                            ),
                          ),
                          if (last != null) Text(threadWhen(last.atMs, now), style: muted),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              last == null ? '' : lastWords(last),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: unread
                                  ? theme.textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurface,
                                      fontWeight: FontWeight.w600,
                                    )
                                  : muted,
                            ),
                          ),
                          if (thread.stopped)
                            Padding(
                              padding: const EdgeInsets.only(left: 6),
                              child: Text(
                                'STOP',
                                style: muted?.copyWith(color: scheme.error, fontWeight: FontWeight.w700),
                              ),
                            ),
                          if (thread.unread > 1)
                            Padding(
                              padding: const EdgeInsets.only(left: 6),
                              child: Badge(label: Text('${thread.unread}'), backgroundColor: scheme.primary),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One text: the customer's on the left, ours on the right, with its pictures, its other files, what its
/// links lead to and what became of it.
///
/// Texts that go on from one another ([goesOn]) stand close, with the corners between them drawn tight, and
/// what is said under them ([under]) is said once, under the last. The day stands over the first text of
/// each day ([day]), so no text has to say it.
class _Bubble extends StatelessWidget {
  const _Bubble({
    super.key,
    required this.text,
    required this.now,
    required this.room,
    required this.files,
    required this.previews,
    required this.onText,
    required this.onPicture,
    this.day,
    this.under,
    this.joinsBefore = false,
    this.joinsAfter = false,
    this.fresh = false,
  });

  /// How wide a conversation is drawn at most: a column the eye reads down without swinging from one edge
  /// of a wide screen to the other.
  static const column = 720.0;

  final TextMessage text;
  final DateTime now;

  /// How wide the conversation is: a text takes most of it and no more.
  final double room;
  final TextFiles files;

  /// Whether the hub looks at links and draws maps.
  final TextPreviews previews;
  final void Function(String number, String name)? onText;
  final void Function(Uint8List bytes) onPicture;

  /// The day, over this text: it is the first of its day on the screen. Null on the others.
  final String? day;

  /// What is said under the text; null where the next one goes on from it and says it for both.
  final String? under;

  /// Whether this text goes on from the one before it, and the one after it from this.
  final bool joinsBefore, joinsAfter;

  /// The text came, or was sent, while the conversation was open: it comes in softly ([_Arrives]).
  final bool fresh;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final ours = !text.inbound;
    final failed = text.failed;
    final fill = failed
        ? scheme.errorContainer
        : ours
        ? scheme.primaryContainer
        : scheme.surfaceContainerHighest;
    final ink = failed
        ? scheme.onErrorContainer
        : ours
        ? scheme.onPrimaryContainer
        : scheme.onSurface;
    final coming = text.picturesN - text.pictures.length;
    final widest = ((room < column ? room : column) * 0.8).clamp(160.0, 520.0);
    final under = this.under, day = this.day;
    // round, but for the corners on its own side where another text of the same run is against it
    const round = Radius.circular(18), tight = Radius.circular(5);
    final corners = BorderRadius.only(
      topLeft: !ours && joinsBefore ? tight : round,
      bottomLeft: !ours && joinsAfter ? tight : round,
      topRight: ours && joinsBefore ? tight : round,
      bottomRight: ours && joinsAfter ? tight : round,
    );
    return _Arrives(
      fresh: fresh,
      child: Center(
        child: Container(
          // the whole column, however short the text: its side of the column is where it stands
          width: double.infinity,
          constraints: const BoxConstraints(maxWidth: column),
          padding: EdgeInsets.only(top: joinsBefore ? 1 : 4, bottom: joinsAfter ? 1 : 4),
          child: Column(
            crossAxisAlignment: ours ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              if (day != null)
                Align(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 6, bottom: 10),
                    child: Text(
                      day,
                      key: ValueKey('text-day:${text.id}'),
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: widest),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  decoration: BoxDecoration(color: fill, borderRadius: corners),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (text.pictures.isNotEmpty)
                        Padding(
                          padding: EdgeInsets.only(bottom: text.body.isEmpty ? 0 : 6),
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final one in text.pictures)
                                if (one.kind == FileKind.picture || one.kind == FileKind.file)
                                  _PictureTile(
                                    key: ValueKey('text-picture:${text.id}/${one.n}'),
                                    picture: one,
                                    bytes: one.image ? files.picture(text.id, one.n) : null,
                                    onOpen: onPicture,
                                  )
                                else
                                  TextFileTile(
                                    key: ValueKey('text-file:${text.id}/${one.n}'),
                                    files: files,
                                    text: text,
                                    file: one,
                                    now: now,
                                    maps: previews.maps,
                                    onText: onText,
                                    onPicture: onPicture,
                                  ),
                            ],
                          ),
                        ),
                      if (coming > 0)
                        Text(
                          '${picturesWords(coming)} still coming from Twilio',
                          style: theme.textTheme.bodySmall?.copyWith(color: ink),
                        ),
                      if (text.body.isNotEmpty)
                        SelectableText(text.body, style: theme.textTheme.bodyLarge?.copyWith(color: ink)),
                      if (previews.links)
                        for (final n in Iterable<int>.generate(text.links.length))
                          LinkCard(key: ValueKey('text-link-card:${text.id}/$n'), files: files, text: text, n: n),
                    ],
                  ),
                ),
              ),
              if (under != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 3, 6, 2),
                  child: Text(
                    under,
                    key: ValueKey('text-under:${text.id}'),
                    textAlign: ours ? TextAlign.end : TextAlign.start,
                    style: theme.textTheme.labelSmall?.copyWith(color: failed ? scheme.error : scheme.onSurfaceVariant),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A text that came, or was sent, while its conversation was open comes in softly: it is not there in one
/// frame and whole in the next. Only that: it does not slide and nothing else moves for it (the older texts
/// go up by its height at once, as they always did). A text the conversation opened with is simply there,
/// and so is every text where the device asks for less motion.
class _Arrives extends StatefulWidget {
  const _Arrives({required this.fresh, required this.child});

  final bool fresh;
  final Widget child;

  @override
  State<_Arrives> createState() => _ArrivesState();
}

class _ArrivesState extends State<_Arrives> with SingleTickerProviderStateMixin {
  AnimationController? _in;
  bool _asked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_asked) return; // whether it comes in softly is settled as it first comes
    _asked = true;
    if (!widget.fresh || MediaQuery.disableAnimationsOf(context)) return;
    _in = AnimationController(vsync: this, duration: PosMotion.defaultDuration)..forward();
  }

  @override
  void dispose() {
    _in?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final coming = _in;
    if (coming == null) return widget.child;
    return FadeTransition(
      opacity: CurvedAnimation(parent: coming, curve: PosMotion.effects),
      child: widget.child,
    );
  }
}

/// What comes up over a screen as another screen would, and goes back down to it: a phone's conversation
/// over its list. It moves as the app's screens do when they open (`PosPageRoute`), and what is under it is
/// kept as it was, scrolled where it was, for when it shows again. Where the device asks for less motion it
/// is there and gone at once.
class _ComesOver extends StatefulWidget {
  const _ComesOver({required this.over, required this.under, required this.child});

  /// Whether [child] is over [under].
  final bool over;
  final Widget under;

  /// What is over; null while nothing is.
  final Widget? child;

  @override
  State<_ComesOver> createState() => _ComesOverState();
}

class _ComesOverState extends State<_ComesOver> with SingleTickerProviderStateMixin {
  late final AnimationController _up;
  late final Animation<double> _seen;
  late final Animation<Offset> _at;
  Widget? _last; // what was over last: it is what goes back down

  @override
  void initState() {
    super.initState();
    _up = AnimationController(
      vsync: this,
      duration: PosMotion.defaultDuration,
      reverseDuration: const Duration(milliseconds: 240),
      value: widget.over ? 1 : 0,
    )..addStatusListener(_moved);
    _seen = CurvedAnimation(parent: _up, curve: PosMotion.effects);
    _at = Tween<Offset>(
      begin: const Offset(0, 0.045),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _up, curve: PosMotion.defaultSpatial, reverseCurve: Curves.easeInCubic));
  }

  void _moved(AnimationStatus status) {
    if (!mounted) return;
    if (status.isDismissed) _last = null;
    if (status.isDismissed || status.isCompleted) setState(() {}); // what is under shows again, or stops showing
  }

  @override
  void didUpdateWidget(_ComesOver old) {
    super.didUpdateWidget(old);
    if (widget.over == old.over) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      if (!widget.over) _last = null;
      _up.value = widget.over ? 1 : 0;
    } else if (widget.over) {
      _up.forward();
    } else {
      _up.reverse();
    }
  }

  @override
  void dispose() {
    _up.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.child != null) _last = widget.child;
    final over = widget.over ? widget.child : _last;
    // wholly covered: what is under is neither drawn nor moved, and keeps its place
    final covered = widget.over && _up.isCompleted;
    return Stack(
      fit: StackFit.expand,
      children: [
        Offstage(
          offstage: covered,
          child: TickerMode(enabled: !covered, child: widget.under),
        ),
        if (over != null)
          IgnorePointer(
            ignoring: !widget.over, // on its way down it takes no touch
            child: FadeTransition(
              opacity: _seen,
              child: SlideTransition(
                position: _at,
                child: ColoredBox(color: Theme.of(context).scaffoldBackgroundColor, child: over),
              ),
            ),
          ),
      ],
    );
  }
}

/// A picture of a text, small; a tap shows it large. What is no picture is named and not opened.
class _PictureTile extends StatelessWidget {
  const _PictureTile({super.key, required this.picture, required this.bytes, required this.onOpen});

  final TextPicture picture;
  final Future<Uint8List?>? bytes;
  final void Function(Uint8List bytes) onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // as tall as its words need: large type makes them three lines and more
    Widget plain(IconData icon, String words) => Container(
      width: 132,
      constraints: const BoxConstraints(minHeight: 132),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: scheme.surface, borderRadius: BorderRadius.circular(10)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, color: scheme.onSurfaceVariant),
          const SizedBox(height: 6),
          Text(words, textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
        ],
      ),
    );
    final bytes = this.bytes;
    if (bytes == null) return plain(Icons.attach_file, 'A file the POS does not show (${picture.type})');
    return FutureBuilder<Uint8List?>(
      future: bytes,
      builder: (context, read) {
        if (read.connectionState != ConnectionState.done) {
          return SizedBox(
            width: 132,
            height: 132,
            child: Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2, color: scheme.onSurfaceVariant),
              ),
            ),
          );
        }
        final data = read.data;
        if (data == null) return plain(Icons.broken_image_outlined, 'The picture could not be fetched');
        return ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            onTap: () => onOpen(data),
            child: Image.memory(
              data,
              width: 132,
              height: 132,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => plain(Icons.broken_image_outlined, 'A picture this device cannot show'),
            ),
          ),
        );
      },
    );
  }
}

/// A picture that goes with the text in the box: small, with a cross that takes it off again.
class _PickedTile extends StatelessWidget {
  const _PickedTile({super.key, required this.n, required this.bytes, required this.onOpen, required this.onRemove});

  final int n;
  final Uint8List bytes;
  final VoidCallback onOpen;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 64,
      height: 64,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              onTap: onOpen,
              child: Image.memory(
                bytes,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                cacheWidth: 192,
                errorBuilder: (_, _, _) => ColoredBox(
                  color: scheme.surfaceContainerHighest,
                  child: Icon(Icons.image_outlined, color: scheme.onSurfaceVariant),
                ),
              ),
            ),
          ),
          Align(
            alignment: Alignment.topRight,
            child: Semantics(
              button: true,
              label: 'Take picture ${n + 1} off',
              child: InkWell(
                key: ValueKey('text-picked-off:$n'),
                onTap: onRemove,
                customBorder: const CircleBorder(),
                child: Container(
                  margin: const EdgeInsets.all(3),
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(color: scheme.inverseSurface, shape: BoxShape.circle),
                  child: Icon(Icons.close, size: 14, color: scheme.onInverseSurface),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// **New text**: the number a conversation is to be opened with, and the name where it is known.
class _NewTextDialog extends StatefulWidget {
  const _NewTextDialog();

  @override
  State<_NewTextDialog> createState() => _NewTextDialogState();
}

class _NewTextDialogState extends State<_NewTextDialog> {
  final _number = TextEditingController();
  final _name = TextEditingController();

  @override
  void dispose() {
    _number.dispose();
    _name.dispose();
    super.dispose();
  }

  void _done() {
    final phone = textNumber(_number.text);
    if (phone != null) Navigator.of(context).pop((phone, _name.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    final phone = textNumber(_number.text);
    final typed = _number.text.trim().isNotEmpty;
    return AlertDialog(
      title: const Text('New text'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const ValueKey('text-new-number'),
              controller: _number,
              autofocus: true,
              keyboardType: TextInputType.phone,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _done(),
              decoration: InputDecoration(
                labelText: "The customer's mobile number",
                hintText: '781 555 0142',
                // (the line is there from the start: the name's box does not move as the number is typed)
                helperText: ' ',
                errorText: typed && phone == null ? 'Ten digits, like 781 555 0142' : null,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('text-new-name'),
              controller: _name,
              textCapitalization: TextCapitalization.words,
              onSubmitted: (_) => _done(),
              decoration: const InputDecoration(labelText: 'Their name (if you know it)'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const ValueKey('text-new-open'),
          onPressed: phone == null ? null : _done,
          child: const Text('Open'),
        ),
      ],
    );
  }
}

/// On a to-go order: the way to the conversation with its customer, and whether they wrote something
/// nobody has read. Plain, like the customer's line.
class TextStrip extends StatelessWidget {
  const TextStrip({super.key, required this.name, required this.thread, required this.onTap});

  /// The customer's name as the order has it.
  final String name;
  final TextThread thread;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final unread = thread.unread > 0;
    final last = thread.last;
    final who = name.trim().isEmpty ? 'the customer' : name.trim();
    final words = unread && last != null
        ? '${thread.unread == 1 ? 'New text' : '${thread.unread} new texts'}: ${lastWords(last)}'
        : thread.stopped
        ? '${who[0].toUpperCase()}${who.substring(1)} answered STOP'
        : last == null
        ? 'Text $who'
        : lastWords(last);
    final style = theme.textTheme.bodySmall?.copyWith(
      color: unread ? scheme.onPrimaryContainer : scheme.onSurface,
      fontWeight: FontWeight.w600,
    );
    final accent = unread ? scheme.onPrimaryContainer : scheme.primary;
    return Material(
      key: const ValueKey('text-strip'),
      color: unread ? scheme.primaryContainer : scheme.surfaceContainerHighest,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Row(
            children: [
              Icon(unread ? Icons.mark_chat_unread_outlined : Icons.sms_outlined, size: 16, color: accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(words, maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
              ),
              Text(unread ? 'Read' : 'Text', style: style?.copyWith(color: accent)),
              Icon(Icons.chevron_right, size: 16, color: accent),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens the conversation with [phone] over whatever is showing: an order's own Text button.
Future<void> showTextsWith(
  BuildContext context, {
  required PosApi api,
  required String staffId,
  required String phone,
  String name = '',
  String device = '',
}) => Navigator.of(context).push<void>(
  PosPageRoute(
    builder: (_) => TextsScreen(api: api, staffId: staffId, device: device, open: phone, openName: name, only: true),
  ),
);
