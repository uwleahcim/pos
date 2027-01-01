import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../passing_folder.dart';
import '../text_files.dart';
import 'compact.dart';
import 'second_touch.dart' show Turns;
import 'theme.dart';

/// Shows a text's video over the screen until somebody closes it (docs/text-inbox.md, "What a text can
/// carry"). [mp4] is the video as the hub made it: an MP4 every device plays.
Future<void> showTextVideo(BuildContext context, Uint8List mp4) => showDialog<void>(
  context: context,
  builder: (context) => TextVideoDialog(mp4: mp4),
);

/// A video of a text, playing: the picture, a button that plays and pauses, a bar that says how far in it is
/// and can be dragged, and a way out.
///
/// The device's player takes a video from a file, not from memory, so the video is put in a file of the
/// device's own folder for passing things ([passingFolder]), played from there, and removed when this closes:
/// nothing of a customer's video stays on the device.
class TextVideoDialog extends StatefulWidget {
  const TextVideoDialog({super.key, required this.mp4, this.folder});

  final Uint8List mp4;

  /// Stands in for the device's temp folder in tests.
  final Future<Directory> Function()? folder;

  @override
  State<TextVideoDialog> createState() => _TextVideoDialogState();
}

class _TextVideoDialogState extends State<TextVideoDialog> {
  VideoPlayerController? _player;
  File? _file;
  bool _failed = false;
  bool _gone = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    VideoPlayerController? player;
    File? file;
    try {
      final folder = await passingFolder(named: widget.folder);
      file = File('${folder.path}/pos-text-${DateTime.now().microsecondsSinceEpoch}.mp4');
      await file.writeAsBytes(widget.mp4, flush: true);
      if (_gone) return _drop(null, file);
      player = VideoPlayerController.file(file);
      await player.initialize();
      // Closed while the player was reading it: this is nobody's to let go of later, so it goes now.
      if (_gone) return _drop(player, file);
      setState(() {
        _player = player;
        _file = file;
      });
      await player.play();
    } catch (err) {
      debugPrint('texts: a video could not be played: $err');
      _drop(player, file);
      if (!_gone) setState(() => _failed = true);
    }
  }

  void _drop(VideoPlayerController? player, File? file) {
    if (player != null) unawaited(player.dispose().catchError((Object _) {}));
    if (file != null) unawaited(_remove(file));
  }

  static Future<void> _remove(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (err) {
      debugPrint('texts: a video file could not be removed: $err');
    }
  }

  @override
  void dispose() {
    _gone = true;
    _drop(_player, _file);
    super.dispose();
  }

  void _toggle(VideoPlayerController player) {
    final now = player.value;
    if (now.isPlaying) {
      unawaited(player.pause());
    } else {
      // at its end a tap starts it over
      final ended = now.duration > Duration.zero && now.position >= now.duration;
      unawaited(ended ? player.seekTo(Duration.zero).then((_) => player.play()) : player.play());
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final player = _player;
    return Dialog(
      key: const ValueKey('text-video-large'),
      constraints: pictureBox,
      insetPadding: const EdgeInsets.all(12),
      clipBehavior: Clip.antiAlias,
      backgroundColor: Colors.black,
      child: Stack(
        alignment: Alignment.topRight,
        children: [
          if (_failed)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 56, 24, 32),
              child: Text(
                'This device could not play the video.',
                key: const ValueKey('text-video-unplayed'),
                style: theme.textTheme.bodyMedium?.copyWith(color: Colors.white),
              ),
            )
          else if (player == null)
            const SizedBox(
              width: 240,
              height: 180,
              child: Center(child: CircularProgressIndicator(color: Colors.white)),
            )
          else
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: AspectRatio(
                    aspectRatio: player.value.aspectRatio <= 0 ? 4 / 3 : player.value.aspectRatio,
                    child: Turns(
                      child: GestureDetector(onTap: () => _toggle(player), child: VideoPlayer(player)),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 12, 4),
                  child: Row(
                    children: [
                      // only the button and the clock follow the player: the picture is not built again
                      ValueListenableBuilder<VideoPlayerValue>(
                        valueListenable: player,
                        builder: (context, now, _) => Turns(
                          child: IconButton(
                            key: const ValueKey('text-video-toggle'),
                            tooltip: now.isPlaying ? 'Pause' : 'Play',
                            color: Colors.white,
                            onPressed: () => _toggle(player),
                            icon: Icon(now.isPlaying ? Icons.pause : Icons.play_arrow),
                          ),
                        ),
                      ),
                      Expanded(
                        child: VideoProgressIndicator(
                          player,
                          allowScrubbing: true,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          colors: VideoProgressColors(
                            playedColor: scheme.primary,
                            bufferedColor: Colors.white30,
                            backgroundColor: Colors.white24,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      ValueListenableBuilder<VideoPlayerValue>(
                        valueListenable: player,
                        builder: (context, now, _) => Text(
                          '${clipLength(now.position)} / ${clipLength(now.duration)}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: Colors.white,
                            fontFeatures: PosTheme.tabular,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          Padding(
            padding: const EdgeInsets.all(4),
            child: IconButton.filledTonal(
              key: const ValueKey('text-video-close'),
              tooltip: 'Close',
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.close),
            ),
          ),
        ],
      ),
    );
  }
}
