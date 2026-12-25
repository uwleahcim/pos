part of '../texts_screen.dart';

// What goes with a text (docs/text-inbox.md, "Pictures (MMS)" and "Files the staff send"): a picture or a
// named file in a text's bubble, and what was chosen for the text in the box, each with its cross.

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
              cacheWidth: tileDecodeWidth(context, 132),
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => plain(Icons.broken_image_outlined, 'A picture this device cannot show'),
            ),
          ),
        );
      },
    );
  }
}

/// A file of a text with what the staff sent it as: under a file they sent stands its name, and "Sent as a
/// link" where it went as one. A customer's file, and a picture, have no name and stand as they are.
class _Named extends StatelessWidget {
  const _Named({required this.id, required this.file, required this.ink, required this.child});

  final String id;
  final TextPicture file;

  /// The colour of the words in the text's bubble.
  final Color ink;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (file.name.isEmpty && !file.link) return child;
    final style = Theme.of(context).textTheme.labelSmall?.copyWith(color: ink);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 300),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          child,
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 3, 2, 0),
            child: Text(
              [if (file.name.isNotEmpty) file.name, if (file.link) 'Sent as a link'].join(' · '),
              key: ValueKey('text-file-name:$id'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          ),
        ],
      ),
    );
  }
}

/// The cross on something that goes with the text in the box, as it is drawn: in the thing's corner.
class _Cross extends StatelessWidget {
  const _Cross();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.all(3),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: scheme.inverseSurface, shape: BoxShape.circle),
      child: Icon(Icons.close, size: 14, color: scheme.onInverseSurface),
    );
  }
}

/// What a finger gets of that cross: it takes the thing off again. As large as a finger needs
/// (docs/how-much-fits.md, "What a finger needs"), which is more than the cross: it stands over the thing's
/// corner and over the room kept [over] and [beside] it, so that the middle of a picture 64 across still
/// opens the picture.
class _Off extends StatelessWidget {
  const _Off({required this.n, required this.what, required this.onRemove});

  final int n;
  final String what;
  final VoidCallback? onRemove;

  static const size = 44.0;

  /// The room over a picked thing, which the strip had there already.
  static const over = 8.0;

  /// The room after a picture, and after a file (whose cross has the file's own corner to stand on).
  static const beside = 20.0;
  static const besideFile = 8.0;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Take $what ${n + 1} off',
    child: InkWell(
      key: ValueKey('text-picked-off:$n'),
      onTap: onRemove,
      customBorder: const CircleBorder(),
      child: const SizedBox(width: size, height: size),
    ),
  );
}

/// A file that goes with the text in the box: as tall as a picture beside it, with its name, how much it
/// weighs and which way it will go (in the text, or as a link), and the same cross that takes it off.
class _PickedFile extends StatelessWidget {
  const _PickedFile({super.key, required this.n, required this.file, required this.link, required this.onRemove});

  final int n;
  final TextAttachment file;
  final bool link;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // wider where the device's type is large, so the way it goes is still read whole
    final width = MediaQuery.textScalerOf(context).scale(188).clamp(188.0, 260.0);
    return SizedBox(
      width: width + _Off.besideFile,
      height: 64 + _Off.over,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: _Off.over,
            width: width,
            height: 64,
            child: DecoratedBox(
              decoration: BoxDecoration(color: scheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(10)),
              child: Row(
                children: [
                  const SizedBox(width: 10),
                  Icon(link ? Icons.link : Icons.attach_file, size: 20, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          file.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelLarge,
                        ),
                        Text(
                          '${sizeWords(file.bytes.length)} · ${link ? 'as a link' : 'in the text'}',
                          key: ValueKey('text-picked-way:$n'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  const Align(alignment: Alignment.topRight, child: _Cross()),
                ],
              ),
            ),
          ),
          // around the cross, with the room over the file and after it
          Positioned(
            right: 0,
            top: 0,
            child: _Off(n: n, what: 'file', onRemove: onRemove),
          ),
        ],
      ),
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
      width: 64 + _Off.beside,
      height: 64 + _Off.over,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: _Off.over,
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
                const Align(
                  alignment: Alignment.topRight,
                  child: IgnorePointer(child: _Cross()),
                ),
              ],
            ),
          ),
          // over the picture's corner and the room over and after it: the picture's middle is clear of it
          Positioned(
            right: 0,
            top: 0,
            child: _Off(n: n, what: 'picture', onRemove: onRemove),
          ),
        ],
      ),
    );
  }
}
