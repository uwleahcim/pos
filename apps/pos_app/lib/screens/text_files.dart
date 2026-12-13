import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../call_player.dart';
import '../text_files.dart';
import '../texts.dart';
import 'expressive.dart';
import 'text_video.dart';
import 'theme.dart';

/// How a link is opened on the device: its browser, or its maps. False when the device would not.
typedef LinkOpen = Future<bool> Function(Uri link);

/// How a video is shown: over the screen, until somebody closes it.
typedef VideoShow = Future<void> Function(BuildContext context, Uint8List mp4);

/// The device's own way to open a link: outside the POS, in whatever the device opens such a link with.
Future<bool> openOnDevice(Uri link) async {
  try {
    return await launchUrl(link, mode: LaunchMode.externalApplication);
  } catch (err) {
    debugPrint('texts: a link could not be opened: $err');
    return false;
  }
}

/// What the Texts screen has of the files and the links of its texts (docs/text-inbox.md, "What a text can
/// carry"): each is asked of the hub once and kept while the screen is open, however often a text is drawn
/// again. It also holds the one player the screen's sounds go through, so two voice clips never talk over
/// each other, and the device's ways to open a link and to show a video ([open], [show]), which a test
/// stands in for.
class TextFiles {
  TextFiles({required this.api, required this.staffId, CallPlayer Function()? player, LinkOpen? open, VideoShow? show})
    : _makePlayer = player ?? DeviceCallPlayer.new,
      open = open ?? openOnDevice,
      show = show ?? showTextVideo;

  final PosApi api;
  final String staffId;
  final CallPlayer Function() _makePlayer;
  final LinkOpen open;
  final VideoShow show;

  final _bytes = <String, Future<Uint8List?>>{};
  final _cards = <String, Future<TextCard?>>{};
  final _links = <String, Future<LinkPreview?>>{};
  CallPlayer? _player;
  bool _disposed = false;

  /// Which sound is in the player (`<text>/<n>`); null while none is.
  final ValueNotifier<String?> playing = ValueNotifier(null);

  /// A file of a text as it came: a picture.
  Future<Uint8List?> picture(String textId, int n) => _bytes['$textId/$n'] ??= api.textPicture(staffId, textId, n);

  /// A picture this screen just sent: shown from here, not fetched back from the hub.
  void keep(String textId, int n, Uint8List bytes) => _bytes['$textId/$n'] = Future.value(bytes);

  /// A file of a text as the hub makes it for a screen ([PosApi.textFile]). One that could not be had is
  /// asked for again the next time, not remembered as nothing.
  Future<Uint8List?> made(String textId, int n, String as, {int page = 1}) {
    final key = '$textId/$n/$as/$page';
    return _bytes[key] ??= api.textFile(staffId, textId, n, as: as, page: page).then((bytes) {
      if (bytes == null) unawaited(_bytes.remove(key));
      return bytes;
    });
  }

  /// What a file that is no picture is. While no hub answers, or the hub is busy with other files, it is
  /// asked again the next time.
  Future<TextCard?> card(String textId, int n) {
    final key = '$textId/$n';
    return _cards[key] ??= api.textCard(staffId, textId, n).then((card) {
      if (card == null || card.again) unawaited(_cards.remove(key));
      return card;
    });
  }

  /// What a link of a text leads to.
  Future<LinkPreview?> link(String textId, int n) {
    final key = '$textId/$n';
    return _links[key] ??= api.textLink(staffId, textId, n).then((found) {
      if (found == null) unawaited(_links.remove(key));
      return found;
    });
  }

  /// The picture that goes with a link.
  Future<Uint8List?> linkImage(String textId, int n) =>
      _bytes['$textId/$n/link'] ??= api.textLinkImage(staffId, textId, n);

  /// The player the screen's sounds go through.
  CallPlayer get player => _player ??= _makePlayer();

  /// Plays a text's sound from its start, in place of whatever played, and says how that went. A sound the
  /// device could not play is nobody's to drag or pause: nothing is left as the one that plays.
  Future<SoundStart> play(String textId, int n) async {
    final mp3 = await made(textId, n, 'sound');
    if (mp3 == null || _disposed) return SoundStart.notMade;
    final id = '$textId/$n';
    playing.value = id;
    try {
      await player.play(mp3);
    } on Object catch (err) {
      debugPrint('texts: a sound could not be played: $err');
      if (!_disposed && playing.value == id) playing.value = null;
      return SoundStart.notPlayed;
    }
    return SoundStart.playing;
  }

  /// Whatever plays stops: the conversation it was in is no longer on the screen.
  void quiet() {
    if (playing.value == null || _disposed) return;
    playing.value = null;
    unawaited(_player?.pause());
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    final player = _player;
    _player = null;
    if (player != null) unawaited(player.close());
    playing.dispose();
  }
}

IconData _iconOf(String kind) => switch (kind) {
  FileKind.sound => Icons.graphic_eq,
  FileKind.video => Icons.videocam_outlined,
  FileKind.card => Icons.person_outline,
  FileKind.invite => Icons.event_outlined,
  FileKind.pages => Icons.picture_as_pdf_outlined,
  FileKind.words => Icons.description_outlined,
  FileKind.sheet => Icons.table_chart_outlined,
  FileKind.doc => Icons.article_outlined,
  FileKind.slides => Icons.slideshow_outlined,
  _ => Icons.attach_file,
};

/// The square a file takes while there is nothing of it to show, or never will be: an icon and a few words,
/// as tall as the words need (large type makes them three lines and more).
class FilePlain extends StatelessWidget {
  const FilePlain({super.key, required this.icon, required this.words, this.busy = false, this.onTap});

  final IconData icon;
  final String words;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final box = Container(
      width: 132,
      constraints: const BoxConstraints(minHeight: 132),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: scheme.surface, borderRadius: BorderRadius.circular(10)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (busy)
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2, color: scheme.onSurfaceVariant),
            )
          else
            Icon(icon, color: scheme.onSurfaceVariant),
          const SizedBox(height: 6),
          Text(words, textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
        ],
      ),
    );
    return onTap == null ? box : InkWell(onTap: onTap, borderRadius: BorderRadius.circular(10), child: box);
  }
}

/// One file of a text that is no picture: a sound to play, a video, a contact, a place, an invitation, a
/// PDF's pages, a text file's or a document's words, a spreadsheet's cells. The hub says what it is
/// ([TextFiles.card]), by what the file holds and not by what it was called: a file a phone company called
/// "some bytes" is asked about too. Until the hub has said, and for what it cannot read, the file is named
/// and not opened.
class TextFileTile extends StatefulWidget {
  const TextFileTile({
    super.key,
    required this.files,
    required this.text,
    required this.file,
    required this.now,
    this.maps = false,
    this.onText,
    required this.onPicture,
  });

  final TextFiles files;
  final TextMessage text;
  final TextPicture file;
  final DateTime now;

  /// The location draws small maps: a place that came as a card gets one.
  final bool maps;

  /// Opens the conversation with a contact's number; null where the screen is one conversation only.
  final void Function(String number, String name)? onText;

  /// Shows a picture large: a PDF's page.
  final void Function(Uint8List bytes) onPicture;

  @override
  State<TextFileTile> createState() => _TextFileTileState();
}

class _TextFileTileState extends State<TextFileTile> {
  late Future<TextCard?> _card = widget.files.card(widget.text.id, widget.file.n);

  String get _id => '${widget.text.id}/${widget.file.n}';

  void _again() => setState(() {
    _card = widget.files.card(widget.text.id, widget.file.n);
  });

  @override
  Widget build(BuildContext context) {
    final kind = widget.file.kind;
    return FutureBuilder<TextCard?>(
      future: _card,
      builder: (context, read) {
        if (read.connectionState != ConnectionState.done) {
          return FilePlain(icon: _iconOf(kind), words: kindWords(kind), busy: true);
        }
        final card = read.data;
        if (card == null || card.again) {
          final why = card == null || card.said.isEmpty ? 'The hub did not answer.' : card.said;
          return FilePlain(
            key: ValueKey('text-file-again:$_id'),
            icon: _iconOf(kind),
            words: '${kindWords(kind)}. $why Tap to try again.',
            onTap: _again,
          );
        }
        final files = widget.files, text = widget.text, n = widget.file.n;
        if (card.isSound) return _SoundRow(key: ValueKey('text-sound:$_id'), files: files, id: _id, card: card);
        if (card.isVideo) return _VideoTile(key: ValueKey('text-video:$_id'), files: files, id: _id, card: card);
        if (card.isContact) {
          return _ContactCard(key: ValueKey('text-contact:$_id'), id: _id, card: card, onText: widget.onText);
        }
        if (card.isPlace) {
          return _PlaceCard(key: ValueKey('text-place:$_id'), files: files, id: _id, card: card, maps: widget.maps);
        }
        if (card.isInvite) return _InviteCard(key: ValueKey('text-invite:$_id'), card: card, now: widget.now);
        if (card.isWords) return _WordsCard(key: ValueKey('text-words:$_id'), card: card);
        if (card.isSheet) return _SheetCard(key: ValueKey('text-sheet:$_id'), card: card);
        if (card.isPages) {
          return _PagesTile(
            key: ValueKey('text-pages:$_id'),
            files: files,
            textId: text.id,
            n: n,
            card: card,
            onPicture: widget.onPicture,
          );
        }
        if (card.isOld) {
          return FilePlain(
            key: ValueKey('text-file-old:$_id'),
            icon: _iconOf(kind),
            words: 'An Office file from before 2007, or one with a password. The POS does not open it.',
          );
        }
        final why = card.said.isEmpty ? '' : ' ${card.said}';
        return FilePlain(
          key: ValueKey('text-file-unread:$_id'),
          icon: _iconOf(kind),
          words: kind == FileKind.file
              ? 'A file the POS does not show (${widget.file.type}).$why'
              : '${kindWords(kind)} the POS cannot open (${widget.file.type}).$why',
        );
      },
    );
  }
}

/// The box a card of a text stands in: no wider than a text, as tall as it needs.
class _CardBox extends StatelessWidget {
  const _CardBox({super.key, required this.child, this.onTap, this.padded = true});

  final Widget child;
  final VoidCallback? onTap;
  final bool padded;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final box = Material(
      color: scheme.surface,
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: padded ? const EdgeInsets.all(10) : EdgeInsets.zero, child: child),
      ),
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 300),
      child: SizedBox(width: double.infinity, child: box),
    );
  }
}

/// How a press on a sound's play button came out.
enum SoundStart {
  /// It plays.
  playing,

  /// The hub could not make it playable, or did not answer.
  notMade,

  /// The hub made it, and this device could not put it in a file or its player would not take it.
  notPlayed,
}

/// A sound: a button that plays and pauses it, a bar that says how far in it is and can be dragged, and its
/// length. The hub makes it an MP3 the first time it is played, which takes a moment.
class _SoundRow extends StatefulWidget {
  const _SoundRow({super.key, required this.files, required this.id, required this.card});

  final TextFiles files;
  final String id;
  final TextCard card;

  @override
  State<_SoundRow> createState() => _SoundRowState();
}

class _SoundRowState extends State<_SoundRow> {
  bool _busy = false; // the hub is making it playable
  String? _failed; // why the last press played nothing, in the screen's words
  double? _drag; // where the thumb is held, in milliseconds, while a finger is on it

  Future<void> _tap(bool mine, CallPlayback playback) async {
    final files = widget.files;
    if (mine) {
      final length = playback.length;
      final ended = length != null && playback.position >= length;
      return playback.playing ? files.player.pause() : (ended ? _start() : files.player.resume());
    }
    return _start();
  }

  Future<void> _start() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = null;
    });
    final (textId, n) = _parts(widget.id);
    final went = await widget.files.play(textId, n);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _failed = switch (went) {
        SoundStart.playing => null,
        SoundStart.notMade => 'The hub could not make this playable. Tap to try again.',
        SoundStart.notPlayed => 'This device could not play it. Tap to try again.',
      };
    });
  }

  static (String, int) _parts(String id) {
    final at = id.lastIndexOf('/');
    return (id.substring(0, at), int.parse(id.substring(at + 1)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant, fontFeatures: PosTheme.tabular);
    final said = clipSaid(widget.card.seconds);
    return _CardBox(
      padded: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 2, 12, 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ValueListenableBuilder<String?>(
              valueListenable: widget.files.playing,
              builder: (context, playing, _) {
                final mine = playing == widget.id;
                if (!mine) return _row(context, false, CallPlayback.idle, said, small);
                return ValueListenableBuilder<CallPlayback>(
                  valueListenable: widget.files.player.playback,
                  builder: (context, playback, _) => _row(context, true, playback, said, small),
                );
              },
            ),
            if (_failed != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 0, 0, 8),
                child: Text(
                  _failed!,
                  key: ValueKey('text-sound-failed:${widget.id}'),
                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _row(BuildContext context, bool mine, CallPlayback playback, Duration? said, TextStyle? small) {
    final length = (mine ? playback.length : null) ?? said ?? Duration.zero;
    final most = length.inMilliseconds <= 0 ? 1.0 : length.inMilliseconds.toDouble();
    final at = mine ? (_drag ?? playback.position.inMilliseconds.toDouble()).clamp(0.0, most) : 0.0;
    final sounding = mine && playback.playing;
    return Row(
      children: [
        IconButton(
          key: ValueKey('text-sound-play:${widget.id}'),
          tooltip: sounding ? 'Pause' : 'Play',
          onPressed: _busy ? null : () => unawaited(_tap(mine, playback)),
          icon: _busy
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
              : Icon(sounding ? Icons.pause_circle_filled : Icons.play_circle_fill, size: 34),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
            ),
            child: Slider(
              key: ValueKey('text-sound-seek:${widget.id}'),
              value: at,
              max: most,
              onChanged: mine ? (to) => setState(() => _drag = to) : null,
              onChangeEnd: mine
                  ? (to) {
                      setState(() => _drag = null);
                      unawaited(widget.files.player.seek(Duration(milliseconds: to.round())));
                    }
                  : null,
            ),
          ),
        ),
        Text(
          mine && at > 0 ? clipLength(Duration(milliseconds: at.round())) : clipLength(length),
          key: ValueKey('text-sound-length:${widget.id}'),
          style: small,
        ),
      ],
    );
  }
}

/// A video: a still of it with its length; a tap has the hub make it playable and shows it over the screen.
class _VideoTile extends StatefulWidget {
  const _VideoTile({super.key, required this.files, required this.id, required this.card});

  final TextFiles files;
  final String id;
  final TextCard card;

  @override
  State<_VideoTile> createState() => _VideoTileState();
}

class _VideoTileState extends State<_VideoTile> {
  late final (String, int) _at = _SoundRowState._parts(widget.id);
  late final Future<Uint8List?> _still = widget.files.made(_at.$1, _at.$2, 'still');
  bool _busy = false;
  bool _failed = false;

  Future<void> _play() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    widget.files.quiet(); // a voice clip does not go on under a video
    final mp4 = await widget.files.made(_at.$1, _at.$2, 'video');
    if (!mounted) return;
    setState(() {
      _busy = false;
      _failed = mp4 == null;
    });
    if (mp4 != null) await widget.files.show(context, mp4);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final length = clipSaid(widget.card.seconds);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            key: ValueKey('text-video-play:${widget.id}'),
            onTap: _busy ? null : () => unawaited(_play()),
            child: SizedBox(
              width: 176,
              height: 132,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(color: scheme.surface),
                  FutureBuilder<Uint8List?>(
                    future: _still,
                    builder: (context, read) {
                      final data = read.data;
                      if (data == null) return const SizedBox.shrink();
                      return Image.memory(
                        data,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      );
                    },
                  ),
                  Center(
                    child: DecoratedBox(
                      decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: _busy
                            ? const SizedBox(
                                width: 28,
                                height: 28,
                                child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                              )
                            : const Icon(Icons.play_arrow, color: Colors.white, size: 28),
                      ),
                    ),
                  ),
                  if (length != null)
                    Positioned(
                      left: 6,
                      bottom: 6,
                      child: DecoratedBox(
                        decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(4)),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                          child: Text(
                            clipLength(length),
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: Colors.white,
                              fontFeatures: PosTheme.tabular,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        if (_busy || _failed)
          SizedBox(
            width: 176,
            child: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                _busy
                    ? 'The hub is making it playable…'
                    : 'The hub could not make this video playable. Tap to try again.',
                key: ValueKey('text-video-said:${widget.id}'),
                style: theme.textTheme.bodySmall?.copyWith(color: _failed ? scheme.error : scheme.onSurfaceVariant),
              ),
            ),
          ),
      ],
    );
  }
}

/// A contact somebody shared: who it is and their numbers, each with a button that opens the conversation
/// with that number.
class _ContactCard extends StatelessWidget {
  const _ContactCard({super.key, required this.id, required this.card, required this.onText});

  final String id;
  final TextCard card;
  final void Function(String number, String name)? onText;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final onText = this.onText;
    return _CardBox(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.person_outline, color: scheme.onSurfaceVariant),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(card.name, style: theme.textTheme.titleSmall),
                    if (card.org.isNotEmpty) Text(card.org, style: small),
                  ],
                ),
              ),
            ],
          ),
          for (final (i, phone) in card.phones.indexed)
            Row(
              children: [
                Expanded(child: SelectableText(cardPhoneWords(phone), style: theme.textTheme.bodyMedium)),
                if (onText != null && textNumber(phone.number) != null)
                  TextButton(
                    key: ValueKey('text-contact-text:$id/$i'),
                    // a row for each number, no taller than its words need
                    style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                    onPressed: () => onText(textNumber(phone.number)!, card.name),
                    child: const Text('Text'),
                  ),
              ],
            ),
          for (final email in card.emails) SelectableText(email, style: theme.textTheme.bodyMedium),
          if (card.address.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(card.address, style: small),
            ),
          if (card.note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(card.note, style: small),
            ),
          if (card.others > 0)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                card.others == 1
                    ? 'and one more contact in this file'
                    : 'and ${card.others} more contacts in this file',
                style: small,
              ),
            ),
        ],
      ),
    );
  }
}

/// A place somebody shared from their phone (an iPhone sends it as a card): its small map where the location
/// draws them, its name, and a tap that opens it in the device's maps.
class _PlaceCard extends StatefulWidget {
  const _PlaceCard({super.key, required this.files, required this.id, required this.card, required this.maps});

  final TextFiles files;
  final String id;
  final TextCard card;
  final bool maps;

  @override
  State<_PlaceCard> createState() => _PlaceCardState();
}

class _PlaceCardState extends State<_PlaceCard> {
  late final (String, int) _at = _SoundRowState._parts(widget.id);
  late final Future<Uint8List?>? _map = widget.maps && widget.card.located
      ? widget.files.made(_at.$1, _at.$2, 'map')
      : null;
  bool _unopened = false;

  Uri? get _link {
    final card = widget.card;
    final carried = Uri.tryParse(card.url);
    if (carried != null && carried.scheme == 'https' && carried.host.isNotEmpty) return carried;
    return card.located ? placeLink(card.lat!, card.lng!) : null;
  }

  Future<void> _open() async {
    final link = _link;
    if (link == null) return;
    final opened = await widget.files.open(link);
    if (mounted) setState(() => _unopened = !opened);
  }

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    final numbers = card.located ? placeNumbers(card.lat!, card.lng!) : '';
    return _PlaceBox(
      onTap: _link == null ? null : () => unawaited(_open()),
      map: _map,
      heading: card.name.isEmpty ? 'A place on the map' : card.name,
      detail: card.address.isNotEmpty ? card.address : numbers,
      from: _link == null ? '' : 'Tap to open in maps',
      unopened: _unopened,
    );
  }
}

/// A place as a card: the map above, the words under it.
class _PlaceBox extends StatelessWidget {
  const _PlaceBox({
    required this.onTap,
    required this.map,
    required this.heading,
    required this.detail,
    required this.from,
    this.unopened = false,
  });

  final VoidCallback? onTap;
  final Future<Uint8List?>? map;
  final String heading;
  final String detail;
  final String from;
  final bool unopened;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final map = this.map;
    return _CardBox(
      padded: false,
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (map != null) _Shot(bytes: map, ratio: 2, badge: null),
          Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.place_outlined, color: scheme.onSurfaceVariant),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(heading, style: theme.textTheme.titleSmall),
                      if (detail.isNotEmpty) Text(detail, style: small),
                      if (from.isNotEmpty)
                        Text(from, style: theme.textTheme.labelSmall?.copyWith(color: scheme.primary)),
                      if (unopened) Text('This device could not open it.', style: small?.copyWith(color: scheme.error)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A picture across the top of a card, at one shape whatever the picture's own ([ratio], width to height),
/// so the card does not jump when it arrives; nothing where the hub has none after all.
class _Shot extends StatelessWidget {
  const _Shot({required this.bytes, required this.ratio, required this.badge, this.from = Alignment.center});

  final Future<Uint8List?> bytes;
  final double ratio;
  final IconData? badge;

  /// The part of a picture of another shape that is kept: a page keeps its top, where its title is.
  final Alignment from;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final badge = this.badge;
    return FutureBuilder<Uint8List?>(
      future: bytes,
      builder: (context, read) {
        final data = read.data;
        if (read.connectionState == ConnectionState.done && data == null) return const SizedBox.shrink();
        return AspectRatio(
          aspectRatio: ratio,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: scheme.surfaceContainerHigh),
              if (data != null)
                Image.memory(
                  data,
                  fit: BoxFit.cover,
                  alignment: from,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              if (badge != null && data != null)
                Center(
                  child: DecoratedBox(
                    decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Icon(badge, color: Colors.white, size: 28),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// An invitation somebody sent: what, when and where.
class _InviteCard extends StatelessWidget {
  const _InviteCard({super.key, required this.card, required this.now});

  final TextCard card;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final when = inviteWhen(card, now);
    return _CardBox(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.event_outlined, color: scheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(card.title.isEmpty ? 'An invitation' : card.title, style: theme.textTheme.titleSmall),
                if (when.isNotEmpty) Text(when, style: theme.textTheme.bodyMedium),
                if (card.where.isNotEmpty) Text(card.where, style: small),
                if (card.about.isNotEmpty) Text(card.about, style: small),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A text file's words, or a document's or a presentation's, the first lines of them; a tap shows them all.
/// Over a document's words stands what they are out of ([documentWords]).
class _WordsCard extends StatelessWidget {
  const _WordsCard({super.key, required this.card});

  final TextCard card;

  void _all(BuildContext context) {
    unawaited(
      showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          key: const ValueKey('text-words-large'),
          scrollable: true,
          content: SelectableText(card.more ? '${card.words}\n…' : card.words),
          actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close'))],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final of = documentWords(card);
    final icon = switch (card.of) {
      'powerpoint' => Icons.slideshow_outlined,
      'word' || 'rtf' => Icons.article_outlined,
      _ => Icons.description_outlined,
    };
    final empty = of.isEmpty ? 'An empty text file' : 'Nothing is written in it';
    return _CardBox(
      onTap: () => _all(context),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: scheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (of.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(of, style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                  ),
                Text(
                  card.words.isEmpty ? empty : card.words,
                  maxLines: 8,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A spreadsheet: its first few cells, small, and how much of it there is; a tap shows every sheet the hub
/// read, each under its name, as wide and as long as it is.
class _SheetCard extends StatelessWidget {
  const _SheetCard({super.key, required this.card});

  final TextCard card;

  /// How much of the first sheet the card itself shows.
  static const _rows = 4, _columns = 3;

  void _all(BuildContext context) {
    unawaited(
      showDialog<void>(
        context: context,
        builder: (context) => _SheetsLarge(card: card),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final first = card.sheets.isEmpty ? const CardSheet() : card.sheets.first;
    final shown = first.rows.take(_rows).toList();
    final across = first.columns < _columns ? first.columns : _columns;
    return _CardBox(
      onTap: () => _all(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.table_chart_outlined, size: 18, color: scheme.onSurfaceVariant),
              const SizedBox(width: 6),
              Expanded(child: Text(sheetWords(card), style: theme.textTheme.bodySmall)),
            ],
          ),
          const SizedBox(height: 8),
          if (across == 0)
            Text('Nothing is written in it', style: theme.textTheme.bodyMedium)
          else
            Table(
              border: TableBorder.all(color: scheme.outlineVariant),
              children: [
                for (final row in shown)
                  TableRow(
                    children: [
                      for (var c = 0; c < across; c++)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                          child: Text(
                            c < row.length ? row[c] : '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                    ],
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// A spreadsheet large: every sheet the hub read, one under the other, each under its name. A sheet is as
/// wide as its cells need and is pushed sideways where the screen is narrower; only the rows on the screen
/// are drawn, so a long sheet opens as fast as a short one.
class _SheetsLarge extends StatelessWidget {
  const _SheetsLarge({required this.card});

  final TextCard card;

  /// How wide each column of a sheet is drawn: by its longest cell, within reason.
  static List<double> _widths(CardSheet sheet) {
    final longest = List<int>.filled(sheet.columns, 0);
    for (final row in sheet.rows) {
      for (final (c, cell) in row.indexed) {
        if (cell.length > longest[c]) longest[c] = cell.length;
      }
    }
    return [for (final letters in longest) (letters * 8.0 + 22).clamp(64.0, 260.0)];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final edge = BorderSide(color: scheme.outlineVariant);
    final lines = <Widget>[];
    var widest = 280.0;
    for (final (s, sheet) in card.sheets.indexed) {
      final widths = _widths(sheet);
      final whole = widths.fold(0.0, (sum, width) => sum + width) + 1; // and the line down its left side
      if (whole > widest) widest = whole;
      if (sheet.name.isNotEmpty) {
        lines.add(
          Padding(
            padding: EdgeInsets.fromLTRB(2, s == 0 ? 0 : 16, 48, 6),
            child: Text(sheet.name, key: ValueKey('text-sheet-name:$s'), style: theme.textTheme.titleSmall),
          ),
        );
      } else if (s == 0) {
        lines.add(const SizedBox(height: 40)); // room beside the button that closes it
      }
      if (sheet.rows.isEmpty) {
        lines.add(Text('Nothing is written in it', style: theme.textTheme.bodyMedium));
      }
      for (final (r, row) in sheet.rows.indexed) {
        lines.add(
          Container(
            width: whole,
            decoration: BoxDecoration(
              border: Border(top: r == 0 ? edge : BorderSide.none, bottom: edge, left: edge),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (c, width) in widths.indexed)
                  Container(
                    width: width,
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                    decoration: BoxDecoration(border: Border(right: edge)),
                    child: Text(
                      c < row.length ? row[c] : '',
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
          ),
        );
      }
      if (sheet.more) {
        lines.add(
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'The sheet goes on: only its first rows and columns are shown.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        );
      }
    }
    if (card.moreSheets > 0) {
      lines.add(
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(
            card.moreSheets == 1 ? 'One more sheet is not shown.' : '${card.moreSheets} more sheets are not shown.',
            style: theme.textTheme.bodySmall,
          ),
        ),
      );
    }
    final few = lines.length <= 40; // a short sheet makes a short window
    final tallest = MediaQuery.sizeOf(context).height * 0.86;
    return Dialog(
      key: const ValueKey('text-sheet-large'),
      insetPadding: const EdgeInsets.all(12),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        alignment: Alignment.topRight,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 960, maxHeight: tallest),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.all(12),
              child: SizedBox(
                width: widest,
                child: ListView.builder(
                  shrinkWrap: few,
                  itemCount: lines.length,
                  itemBuilder: (context, i) => Align(alignment: AlignmentDirectional.centerStart, child: lines[i]),
                ),
              ),
            ),
          ),
          IconButton.filledTonal(
            tooltip: 'Close',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close),
          ),
        ],
      ),
    );
  }
}

/// A PDF: its first page, small, and how many it has; a tap shows the pages one under the other.
class _PagesTile extends StatelessWidget {
  const _PagesTile({
    super.key,
    required this.files,
    required this.textId,
    required this.n,
    required this.card,
    required this.onPicture,
  });

  final TextFiles files;
  final String textId;
  final int n;
  final TextCard card;
  final void Function(Uint8List bytes) onPicture;

  void _all(BuildContext context) {
    unawaited(
      showDialog<void>(
        context: context,
        builder: (context) => Dialog(
          key: const ValueKey('text-pages-large'),
          insetPadding: const EdgeInsets.all(12),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            alignment: Alignment.topRight,
            children: [
              // a page is read at about the width of a sheet of paper, however wide the screen
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.all(8),
                  itemCount: card.pages + (card.morePages > 0 ? 1 : 0),
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, i) => i == card.pages
                      ? Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(
                            card.morePages == 1
                                ? 'One more page is not shown.'
                                : '${card.morePages} more pages are not shown.',
                            textAlign: TextAlign.center,
                          ),
                        )
                      : _Page(
                          key: ValueKey('text-page:$textId/$n/${i + 1}'),
                          bytes: files.made(textId, n, 'page', page: i + 1),
                          onOpen: onPicture,
                        ),
                ),
              ),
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
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 176),
      child: Material(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _all(context),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Shot(bytes: files.made(textId, n, 'page'), ratio: 1, badge: null, from: Alignment.topCenter),
              Padding(
                padding: const EdgeInsets.all(8),
                child: Row(
                  children: [
                    Icon(Icons.picture_as_pdf_outlined, size: 18, color: scheme.onSurfaceVariant),
                    const SizedBox(width: 6),
                    Expanded(child: Text(pagesWords(card), style: theme.textTheme.bodySmall)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One page of a PDF in the list of them: a tap shows it large.
class _Page extends StatelessWidget {
  const _Page({super.key, required this.bytes, required this.onOpen});

  final Future<Uint8List?> bytes;
  final void Function(Uint8List bytes) onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FutureBuilder<Uint8List?>(
      future: bytes,
      builder: (context, read) {
        if (read.connectionState != ConnectionState.done) {
          return const SizedBox(height: 200, child: Center(child: ExpressiveLoadingIndicator()));
        }
        final data = read.data;
        if (data == null) {
          return Padding(
            padding: const EdgeInsets.all(24),
            child: Text('This page could not be shown.', style: theme.textTheme.bodyMedium),
          );
        }
        return InkWell(
          onTap: () => onOpen(data),
          child: Image.memory(data, fit: BoxFit.fitWidth, gaplessPlayback: true),
        );
      },
    );
  }
}

/// What a link in a text leads to, under the text: a video by its still and its title, a place by its small
/// map and its name, a page by its picture and its title, each with where the link leads. A tap opens the
/// link on the device. Nothing for a link the hub can show nothing of.
class LinkCard extends StatefulWidget {
  const LinkCard({super.key, required this.files, required this.text, required this.n});

  final TextFiles files;
  final TextMessage text;
  final int n;

  @override
  State<LinkCard> createState() => _LinkCardState();
}

class _LinkCardState extends State<LinkCard> {
  late final Future<LinkPreview?> _found = widget.files.link(widget.text.id, widget.n);
  bool _unopened = false;

  Future<void> _open(LinkPreview found) async {
    final link = Uri.tryParse(found.url.isEmpty ? widget.text.links[widget.n] : found.url);
    if (link == null || link.scheme != 'https') return;
    final opened = await widget.files.open(link);
    if (mounted) setState(() => _unopened = !opened);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    return FutureBuilder<LinkPreview?>(
      future: _found,
      builder: (context, read) {
        final found = read.data;
        if (found == null || found.isNone) return const SizedBox.shrink();
        final id = '${widget.text.id}/${widget.n}';
        final image = found.image ? widget.files.linkImage(widget.text.id, widget.n) : null;
        if (found.isPlace) {
          return Padding(
            padding: const EdgeInsets.only(top: 6),
            child: KeyedSubtree(
              key: ValueKey('text-link:$id'),
              child: _PlaceBox(
                onTap: () => unawaited(_open(found)),
                map: image,
                heading: found.heading,
                detail: found.detail,
                from: found.from,
                unopened: _unopened,
              ),
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.only(top: 6),
          child: _CardBox(
            key: ValueKey('text-link:$id'),
            padded: false,
            onTap: () => unawaited(_open(found)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (image != null)
                  _Shot(
                    bytes: image,
                    ratio: found.isVideo ? 16 / 9 : 1.91,
                    badge: found.isVideo ? Icons.play_arrow : null,
                  ),
                Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        found.heading,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall,
                      ),
                      if (found.detail.isNotEmpty)
                        Text(found.detail, maxLines: 3, overflow: TextOverflow.ellipsis, style: small),
                      Text(found.from, style: theme.textTheme.labelSmall?.copyWith(color: scheme.primary)),
                      if (_unopened)
                        Text('This device could not open it.', style: small?.copyWith(color: scheme.error)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
