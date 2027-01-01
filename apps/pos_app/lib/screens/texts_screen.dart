import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../call_player.dart';
import '../live.dart';
import '../phone.dart' show formatPhoneNumber;
import '../phone_list.dart';
import '../text_files.dart';
import '../text_pictures.dart';
import '../texts.dart';
import 'asked_for.dart';
import 'bar_note.dart';
import 'comes_over.dart';
import 'compact.dart';
import 'expressive.dart';
import 'from_the_top.dart';
import 'middle_words.dart';
import 'not_read.dart';
import 'one_line.dart';
import 'phone_box.dart';
import 'say.dart';
import 'sheet.dart';
import 'text_files.dart';
import 'theme.dart';
import 'tile_picture.dart';
import 'unbroken_text.dart';

part 'texts/attached.dart';
part 'texts/bubble.dart';
part 'texts/new_text.dart';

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
    this.pickFile,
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

  /// How other files for a text are chosen; the device's own file chooser ([pickFiles]) when null.
  final FilePick? pickFile;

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
  TextInbox? _inbox; // every conversation
  // Those that have the words looked for, as the hub said last. Null where it said none yet: every conversation
  // stays until then, and is back at once when the words are gone.
  ({String words, TextInbox inbox})? _found;
  TextInbox? get _latest => _found?.inbox ?? _inbox;
  String? _open; // the number of the conversation that is open (+17815550142)
  String _openName = ''; // what this screen knows them by, until the hub says
  // The conversations read here, by their number, each as it was last read: one that is opened again stands from
  // the first frame, and while no hub answers as well.
  final _pages = <String, TextPage>{};
  TextPage? get _page => _pages[_open]; // the open one
  ApiException? _listWrong; // why the list was not read the last time; null when it was
  ApiException? _openWrong; // the same for the open conversation
  bool _asking = false; // "Try again" was tapped, and no answer came yet
  bool _sending = false;
  bool _picking = false; // the device's photos or files are open, or what was chosen is being made to fit
  final _picked = <TextAttachment>[]; // the pictures and files that go with the text in the box
  final _left = <String, ({String words, List<TextAttachment> picked})>{}; // what stood in the box of one left since
  String? _pickSaid; // what came of choosing them, over the box: it must not cover the box as a bar would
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
    ScaffoldMessenger.of(context).say(SnackBar(key: key, content: Text(words)));
  }

  /// Why a hub that answers does not give the texts, where asking it again is of no use: who may not read them, a
  /// hub older than them. Null for anything else.
  static String? _refusal(ApiException err) => switch (err.status) {
    403 => 'You may not read the texts here. A manager changes that under Location › Who may do what.',
    404 => 'This hub is older than texts with customers. Update the hub for them.',
    _ => null,
  };

  /// The list, and the open conversation. One that a hub will not give does not hold up the other; with no hub
  /// answering the second is not asked for, since the first waited for one already.
  Future<void> _read() async {
    _poll.asked();
    final open = _open, words = _q.text.trim();
    TextInbox? inbox;
    TextPage? page;
    ApiException? listWrong, openWrong;
    if (!widget.only) {
      try {
        inbox = await widget.api.texts(widget.staffId, q: words);
      } on ApiException catch (err) {
        listWrong = err;
      }
    }
    if (open != null) {
      if (listWrong?.away ?? false) {
        openWrong = listWrong;
      } else {
        try {
          page = await widget.api.textsWith(widget.staffId, open);
        } on ApiException catch (err) {
          openWrong = err;
        }
      }
    }
    if ((listWrong ?? openWrong) != null) _poll.missed();
    if (!mounted) return;
    setState(() {
      _asking = false;
      _listWrong = listWrong;
      if (inbox != null && words.isEmpty) _inbox = inbox;
      // (the box may have been emptied while the hub answered)
      if (inbox != null && words.isNotEmpty && _finding) _found = (words: words, inbox: inbox);
      if (listWrong != null && _refusal(listWrong) != null) _inbox = _found = null; // not theirs to read any more
      // the conversation may have been left, or another opened, while the hub answered
      if (_open != open || open == null) return;
      _openWrong = openWrong;
      if (openWrong != null && _refusal(openWrong) != null) _pages.remove(open);
      if (page == null) return;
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
      _pages[open] = now;
    });
    if (page != null && _open == open && page.thread.unread > 0) unawaited(_markRead(open!));
  }

  /// The place of what was not read yet ([what]: "The texts"): the reading mark, or, once the reading failed
  /// ([wrong]), why it is empty, with **Try again**.
  Widget _notHere(ApiException? wrong, String what, {required Key key}) {
    if (wrong == null || _asking) return const Center(child: ExpressiveLoadingIndicator());
    final refusal = _refusal(wrong);
    return NotRead.because(
      refusal == null ? unread(wrong, what, said: true) : Unread(refusal, older: wrong.status == 404),
      key: key,
      onAgain: refusal != null
          ? null
          : () {
              setState(() => _asking = true);
              unawaited(_reader.now());
            },
    );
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
      _leaveBox();
      _open = phone;
      _openName = name.trim();
      _openWrong = null;
      if (_left.remove(phone) case final left?) {
        _draft.text = left.words;
        _picked.addAll(left.picked);
      }
    });
    unawaited(_reader.now());
  }

  void _closeThread() {
    _files.quiet();
    setState(() {
      _leaveBox();
      _open = null;
      _openWrong = null;
    });
    unawaited(_reader.now());
  }

  /// The box is emptied for another conversation: what stood in it is kept with the one it was typed to.
  void _leaveBox() {
    if (_open case final open? when _draft.text.trim().isNotEmpty || _picked.isNotEmpty) {
      _left[open] = (words: _draft.text, picked: [..._picked]);
    }
    _draft.clear();
    _picked.clear();
    _pickSaid = null;
  }

  bool get _finding => _q.text.trim().isNotEmpty;

  void _onSearch(String _) {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 300), () => unawaited(_reader.now()));
    setState(() {
      if (!_finding) _found = null;
    });
  }

  /// **New text**: a number is asked for, and its conversation comes up, empty or not.
  Future<void> _new() async {
    final picked = await showDialog<(String, String)>(
      context: context,
      builder: (_) => _NewTextDialog(numbers: widget.api.matchNumbers),
    );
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

  /// The same of a file, which the customer's phone fetches from this hub where no text carries it.
  static const _noFiles =
      'A file cannot go yet: it has to be fetched from this hub, as a picture is. A manager sets that up '
      'under Location › Keys and connections, Texts to customers.';

  /// And of both, for the button on a hub that knows of files.
  static const _nothingYet =
      'A picture or a file cannot go yet: it has to be fetched from this hub. A manager sets that up '
      'under Location › Keys and connections, Texts to customers.';

  /// The button in the box: asks where from (a phone has its photos, its camera and its files; a Mac
  /// chooses a file), lets the person choose, and keeps what they chose beside the box until the text goes.
  /// A file is offered only where the hub knows of files in a text: an older hub would send the text
  /// without it.
  Future<void> _attach() async {
    final sends = _page?.sends ?? const TextSends();
    if (_picking || _sending) return;
    if (!sends.pictures) return setState(() => _pickSaid = sends.filesKnown ? _nothingYet : _noPictures);
    final room = sends.most - _picked.length;
    final what = sends.filesKnown ? 'pictures and files' : 'pictures';
    if (room <= 0) return setState(() => _pickSaid = 'A text carries ${sends.most} $what at the most.');
    // null stands for the device's files. A Mac's chooser is one for both: a picture chosen there is
    // fitted like one from the photos.
    PictureFrom? from = sends.filesKnown ? null : PictureFrom.library;
    if (takesPhotos) {
      final chosen = await showSheet<String>(
        context,
        builder: (context) => SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  key: const ValueKey('text-attach-library'),
                  leading: const Icon(Icons.photo_library_outlined),
                  title: const Text('Choose from the photos'),
                  onTap: () => Navigator.of(context).pop('library'),
                ),
                ListTile(
                  key: const ValueKey('text-attach-camera'),
                  leading: const Icon(Icons.photo_camera_outlined),
                  title: const Text('Take a photo'),
                  onTap: () => Navigator.of(context).pop('camera'),
                ),
                if (sends.filesKnown)
                  ListTile(
                    key: const ValueKey('text-attach-file'),
                    leading: const Icon(Icons.attach_file),
                    title: const Text('Choose a file'),
                    subtitle: const Text('A PDF, a spreadsheet, a document, a contact'),
                    onTap: () => Navigator.of(context).pop('file'),
                  ),
              ],
            ),
          ),
        ),
      );
      if (chosen == null || !mounted) return;
      from = switch (chosen) {
        'library' => PictureFrom.library,
        'camera' => PictureFrom.camera,
        _ => null,
      };
    }
    final open = _open;
    setState(() {
      _picking = true;
      _pickSaid = null;
    });
    try {
      if (from == null) {
        final (taken, said) = await _chosenFiles(sends, room);
        if (!mounted || _open != open) return;
        setState(() {
          _picked.addAll(taken);
          _pickSaid = said;
        });
        return;
      }
      final chosen = await (widget.pick ?? pickPictures)(from, room);
      if (!mounted || _open != open) return;
      final good = [for (final picture in chosen) ?picture];
      final bad = chosen.length - good.length;
      setState(() {
        _picked.addAll([for (final picture in good.take(room)) TextAttachment.picture(picture)]);
        if (good.length > room) {
          _pickSaid = 'A text carries ${sends.most} $what at the most: the others were left out.';
        } else if (bad > 0) {
          _pickSaid = bad == 1 && chosen.length == 1
              ? 'That is not a picture a text can carry. A photo, a JPEG or a PNG goes.'
              : '${bad == 1 ? 'One was' : '$bad were'} left out: not a picture a text can carry.';
        }
      });
    } on Object {
      // the device would not open its photos, its camera or its files: it says why itself where it asks leave
      final which = from == null ? 'files' : 'pictures';
      if (mounted && _open == open) setState(() => _pickSaid = 'The $which could not be opened on this device.');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  /// Lets the person choose files, and gives the ones that can go with this text, with what is to be said
  /// of the choosing: which go as a link, and which were left out and why. A picture among them comes
  /// fitted like one from the photos; a file heavier than a text's files may be together is not even read.
  Future<(List<TextAttachment>, String?)> _chosenFiles(TextSends sends, int room) async {
    final chosen = await (widget.pickFile ?? pickFiles)(sends.bytes);
    final taken = <TextAttachment>[];
    var weighs = _picked.fold(0, (sum, one) => sum + one.bytes.length);
    var heavy = 0, empty = 0, over = 0;
    for (final file in chosen) {
      final bytes = file.bytes;
      if (taken.length >= room) {
        over++;
      } else if (bytes == null) {
        heavy++;
      } else if (bytes.isEmpty) {
        empty++;
      } else {
        final fitted = file.fitted;
        final one = fitted == null ? TextAttachment.file(file.name, bytes) : TextAttachment.picture(fitted);
        if (weighs + one.bytes.length > sends.bytes) {
          heavy++;
        } else {
          weighs += one.bytes.length;
          taken.add(one);
        }
      }
    }
    final all = [..._picked, ...taken];
    final links = goAsLinks(all, carried: sends.carried, fileBytes: sends.fileBytes);
    final said = filesChosenWords(
      links: [
        for (final (n, one) in all.indexed)
          if (n >= _picked.length && links[n]) one.name,
      ],
      heavy: heavy,
      empty: empty,
      over: over,
      sends: sends,
    );
    return (taken, said);
  }

  Future<void> _send() async {
    final open = _open;
    final body = _draft.text.trim();
    final attached = [..._picked];
    final pictures = [
      for (final one in attached)
        if (one.isPicture) one.bytes,
    ];
    final files = [
      for (final one in attached)
        if (!one.isPicture) (name: one.name, bytes: one.bytes),
    ];
    if (open == null || (body.isEmpty && attached.isEmpty) || _sending) return;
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
        files: files,
      );
      if (!mounted) return;
      // What was just sent is shown from here, not fetched back from the hub. The hub lists a text's
      // pictures first, in the order they were sent; its files it reads itself, like a customer's.
      for (final (n, picture) in pictures.indexed) {
        _files.keep(text.id, n, picture);
      }
      setState(() {
        // it went out, so it is no longer in its box; another conversation's, opened meanwhile, is left alone
        if (_open == open) {
          _draft.clear();
          _picked.clear();
          _pickSaid = null;
        } else {
          _left.remove(open);
        }
        final page = _pages[open];
        // shown at once, as the hub wrote it down; the reading that follows says the rest
        if (page != null && !page.texts.any((had) => had.id == text.id)) {
          _pages[open] = page.withTexts([...page.texts, text]);
          if (_open == open) _comeIn({..._fresh, text.id});
        }
      });
      unawaited(_reader.now());
    } on ApiException catch (err) {
      if (!mounted) return;
      final kept = switch ((pictures.isEmpty, files.isEmpty)) {
        (true, true) => 'it is still in the box',
        (false, true) => 'it is still in the box, with its pictures',
        (true, false) => 'it is still in the box, with its files',
        _ => 'it is still in the box, with its pictures and files',
      };
      _say(switch (err.message) {
        _ when err.unsure => tookTooLong(err, may: 'The text may still have been sent', again: 'sending')!,
        _ when err.status == null => notDone(err, 'the text was not sent, $kept'),
        Refusal.noWay => files.isEmpty ? _noPictures : _noFiles,
        final word => textRefusal(word) ?? whyNot(err),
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
      setState(() => _pages[open] = (_page ?? page).withOlder(older));
    } on ApiException catch (err) {
      if (mounted) _say(notRead(err, 'The earlier texts'));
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
          constraints: pictureBox,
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
    final inbox = _latest;
    final conversation = widget.only || (!wide && open != null);
    final from = inbox == null || inbox.number.isEmpty ? '' : formatPhoneNumber(inbox.number);
    final said = _barSays(conversation: conversation);
    // under the title while all is well: a conversation's number where its title is a name, or the restaurant's own
    final usual = conversation
        ? (open == null || _name.isEmpty ? null : formatPhoneNumber(open))
        : (from.isEmpty ? null : 'The restaurant is $from');
    final listWrong = _listWrong;
    final Widget body;
    if (widget.only && open == null) {
      body = const MiddleWords(
        key: ValueKey('texts-problem'),
        icon: Icons.sms_failed_outlined,
        words: 'This is not a number a text can go to.',
      );
    } else if (listWrong != null && inbox == null && _page == null) {
      body = _notHere(listWrong, 'The texts', key: const ValueKey('texts-not-read'));
    } else if (wide) {
      body = Row(
        children: [
          SizedBox(width: 340, child: _list(context)),
          VerticalDivider(width: 1, color: scheme.outlineVariant),
          Expanded(
            child: open == null
                ? const MiddleWords(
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
      body = ComesOver(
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
        // the list and the thread under it stay where they are, and so does the title (bar_note.dart).
        appBar: AppBar(
          backgroundColor: awayBarColor(context, away: said != null),
          title: BarTitle(
            title: conversation && open != null
                ? OneLine(_name.isEmpty ? formatPhoneNumber(open) : _name, key: const ValueKey('text-thread-title'))
                : const OneLine('Texts'),
            note: said ?? usual,
            briefer: said == null ? const [] : brieferOf(said),
            noteKey: ValueKey(said != null ? 'texts-away' : (conversation ? 'text-thread-number' : 'texts-from')),
            noteColor: said != null ? null : scheme.onSurfaceVariant,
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

  /// What the bar says of the last reading, over the list or, with [conversation], over that; null when it was
  /// read. A place that has nothing to show says itself why: all the bar adds then is that no hub answers, and
  /// nothing of what may be behind.
  String? _barSays({required bool conversation}) {
    final wrong = conversation ? _openWrong : _listWrong ?? (_page == null ? null : _openWrong);
    if (wrong == null) return null;
    final shown = conversation ? _page != null : _latest != null;
    if (wrong.away) return shown ? awayWords : wrong.message;
    return shown ? whyNot(wrong) : null;
  }

  /// The open conversation's name and number at the head of its pane, beside the list: two lines from the start, so
  /// that nothing under them steps down as the hub says whose number it is.
  Widget _head(BuildContext context) {
    final theme = Theme.of(context);
    final number = formatPhoneNumber(_open);
    final name = _name;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        OneLine(
          name.isEmpty ? number : name,
          key: const ValueKey('text-thread-title'),
          style: theme.textTheme.titleMedium,
        ),
        Text(
          name.isEmpty ? '' : number,
          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }

  /// A line across the top that says why texts are not coming: it is there or not from what the hub last
  /// said of the account, and stays as it was while the hub cannot be reached (the bar says that, where it
  /// moves nothing).
  Widget? _note(BuildContext context) {
    final inbox = _latest;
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
    final colors = PosColors.of(context);
    return Material(
      key: const ValueKey('texts-note'),
      color: colors.waiting,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline, size: 16, color: colors.waitingText),
            const SizedBox(width: 8),
            Expanded(
              child: Text(words, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.waitingText)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _list(BuildContext context) {
    final inbox = _latest;
    final threads = inbox?.threads ?? const <TextThread>[];
    final now = _now();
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
              hintText: 'Name, number or word',
              suffixIcon: _finding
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
          child: FromTheTop(
            of: _found?.words,
            child: inbox == null
                ? _notHere(_listWrong, 'The texts', key: const ValueKey('texts-not-read'))
                : threads.isEmpty
                ? MiddleWords(
                    key: const ValueKey('texts-none'),
                    icon: _found != null ? Icons.search_off : Icons.sms_outlined,
                    words: _found != null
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
    final sends = page?.sends ?? const TextSends();
    // which of the files in the box will go as a link: the hub ends the words in one for each
    final links = goAsLinks(_picked, carried: sends.carried, fileBytes: sends.fileBytes);
    final linked = links.where((link) => link).length;
    final goes = page == null ? typed : wrapped(page, typed, pictures: _picked.isNotEmpty);
    final letters = goes.length + linked * linkLetters;
    final tooLong = letters > textMax;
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
            child: Row(children: [Expanded(child: _head(context))]),
          ),
        Expanded(
          child: page == null
              ? _notHere(_openWrong, 'This conversation', key: const ValueKey('text-thread-not-read'))
              : texts.isEmpty
              ? MiddleWords(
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
                        readsFiles: sends.filesKnown,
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
                    // (each thing keeps the room over it and after it itself: its cross takes a finger there)
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.only(left: 12),
                      itemCount: _picked.length,
                      itemBuilder: (context, i) {
                        final one = _picked[i];
                        final off = _sending
                            ? null
                            : () => setState(() {
                                _picked.removeAt(i);
                                _pickSaid = null;
                              });
                        // (each keeps a cross of its own as those before it go: docs/a-second-tap.md)
                        return KeyedSubtree(
                          key: ObjectKey(one),
                          child: one.isPicture
                              ? _PickedTile(
                                  key: ValueKey('text-picked:$i'),
                                  n: i,
                                  bytes: one.bytes,
                                  onOpen: () => _showPicture(one.bytes),
                                  onRemove: off,
                                )
                              : _PickedFile(
                                  key: ValueKey('text-picked:$i'),
                                  n: i,
                                  file: one,
                                  link: links[i],
                                  onRemove: off,
                                ),
                        );
                      },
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
                              // them yet says why. Where it knows of files too, the button is for both.
                              if (sends.known)
                                IconButton(
                                  key: const ValueKey('text-attach'),
                                  tooltip: sends.filesKnown ? 'Add a picture or a file' : 'Add a picture',
                                  onPressed: _picking || _sending ? null : _attach,
                                  icon: _picking
                                      ? const SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(strokeWidth: 2),
                                        )
                                      : Icon(sends.filesKnown ? Icons.attach_file : Icons.image_outlined),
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
                                    hintMaxLines: 1, // the bar has the whole name; the room is the messages'
                                    // said only near the end: a text is short
                                    counterText: letters > textMax - 200 ? '$letters / $textMax' : null,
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

/// On a to-go order, and on an opened party of the waitlist: the way to the conversation with its customer,
/// and whether they wrote something nobody has read. Plain, like the customer's line.
class TextStrip extends StatelessWidget {
  const TextStrip({
    super.key,
    required this.name,
    required this.thread,
    this.ready,
    this.lines = 1,
    required this.onTap,
  });

  /// The customer's name as the order has it.
  final String name;

  /// The conversation; null on an order from the old DOS POS with no number a text can go to, whose line says
  /// so ([ready]) and opens nothing, and for somebody who may not read what the party's guest wrote.
  final TextThread? thread;

  /// What became of the ready text of an order from the old DOS POS, or of the one that told a party its table
  /// is ready. It stands in place of the newest text, until the customer writes something nobody has read.
  final ReadyText? ready;

  /// The most lines the words take: one over a check, where a text that comes may move nothing.
  final int lines;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final thread = this.thread, ready = this.ready;
    final unread = (thread?.unread ?? 0) > 0;
    final last = thread?.last;
    final failed = !unread && (ready?.failed ?? false);
    final who = name.trim().isEmpty ? 'the customer' : name.trim();
    final words = unread && last != null
        ? '${thread!.unread == 1 ? 'New text' : '${thread.unread} new texts'}: ${lastWords(last)}'
        : ready != null
        ? ready.words
        : thread?.stopped ?? false
        ? '${who[0].toUpperCase()}${who.substring(1)} answered STOP'
        : last == null
        ? 'Text $who'
        : lastWords(last);
    final style = theme.textTheme.bodySmall?.copyWith(
      color: unread
          ? scheme.onPrimaryContainer
          : failed
          ? scheme.error
          : scheme.onSurface,
      fontWeight: FontWeight.w600,
    );
    final accent = unread ? scheme.onPrimaryContainer : scheme.primary;
    return Material(
      key: const ValueKey('text-strip'),
      color: unread ? scheme.primaryContainer : scheme.surfaceContainerHighest,
      child: InkWell(
        onTap: thread == null ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Row(
            children: [
              Icon(
                unread
                    ? Icons.mark_chat_unread_outlined
                    : failed
                    ? Icons.sms_failed_outlined
                    : Icons.sms_outlined,
                size: 16,
                color: failed ? scheme.error : accent,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(words, maxLines: lines, overflow: TextOverflow.ellipsis, style: style),
              ),
              if (thread != null) ...[
                Text(unread ? 'Read' : 'Text', style: style?.copyWith(color: accent)),
                Icon(Icons.chevron_right, size: 16, color: accent),
              ],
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
