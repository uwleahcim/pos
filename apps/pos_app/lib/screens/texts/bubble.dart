part of '../texts_screen.dart';

// One text of a conversation as it is drawn (docs/text-inbox.md), and how one that comes while the
// conversation is open comes in.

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
    this.readsFiles = false,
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

  /// The hub looks at what a file is that came as "some bytes" (a PDF, a contact, an Office file under no
  /// name of its own), so such a file is asked of it. A hub from before that shows none of them.
  final bool readsFiles;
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
                                _Named(
                                  id: '${text.id}/${one.n}',
                                  file: one,
                                  ink: ink,
                                  // a picture is shown as it is; anything else is asked of the hub, which
                                  // reads it by what it holds (a hub from before the kinds calls every
                                  // other file a file, and shows none of them)
                                  child: one.kind == FileKind.picture || (one.kind == FileKind.file && !readsFiles)
                                      ? _PictureTile(
                                          key: ValueKey('text-picture:${text.id}/${one.n}'),
                                          picture: one,
                                          ask: one.image ? () => files.picture(text.id, one.n) : null,
                                          onOpen: onPicture,
                                        )
                                      : TextFileTile(
                                          key: ValueKey('text-file:${text.id}/${one.n}'),
                                          files: files,
                                          text: text,
                                          file: one,
                                          now: now,
                                          maps: previews.maps,
                                          onText: onText,
                                          onPicture: onPicture,
                                        ),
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
                  child: UnbrokenText(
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
