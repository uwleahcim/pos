import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

import 'passing_folder.dart';

/// Where the playing of a recorded call stands.
@immutable
class CallPlayback {
  const CallPlayback({this.position = Duration.zero, this.length, this.playing = false});

  /// Nothing loaded.
  static const idle = CallPlayback();

  /// How far in.
  final Duration position;

  /// How long the recording runs, once the player has read it.
  final Duration? length;

  /// Sounding now; otherwise paused, at its end, or not started.
  final bool playing;

  CallPlayback copyWith({Duration? position, Duration? length, bool? playing}) => CallPlayback(
    position: position ?? this.position,
    length: length ?? this.length,
    playing: playing ?? this.playing,
  );

  @override
  bool operator ==(Object other) =>
      other is CallPlayback && other.position == position && other.length == length && other.playing == playing;

  @override
  int get hashCode => Object.hash(position, length, playing);
}

/// Plays one recorded call at a time (docs/call-recordings.md). The calls sheet talks to this and never to
/// the speaker itself, so a test can stand in for it.
abstract class CallPlayer {
  /// Where the playing stands; it changes a few times a second while a call plays.
  ValueListenable<CallPlayback> get playback;

  /// Plays a call's MP3 from its start, in place of whatever played before.
  Future<void> play(Uint8List mp3);

  Future<void> pause();

  /// Goes on from where it was paused, or from the start once it has played to its end.
  Future<void> resume();

  Future<void> seek(Duration to);

  /// Stops and lets go of the recording: nothing of it is left on the device.
  Future<void> close();
}

/// The speaker of a device, every platform alike. The recording is put in a file of the device's own folder
/// for passing things ([passingFolder], which makes the folder where the device has not), since not every
/// platform's player takes sound from memory, played from there, and removed when the sheet closes.
class DeviceCallPlayer implements CallPlayer {
  /// [player] and [folder] stand in for the audio plugin and the device's temp folder in tests.
  DeviceCallPlayer({AudioPlayer Function()? player, this._folder}) : _make = player ?? AudioPlayer.new;

  final AudioPlayer Function() _make;
  final Future<Directory> Function()? _folder;
  final _playback = ValueNotifier<CallPlayback>(CallPlayback.idle);
  final _hears = <StreamSubscription<Object?>>[];
  AudioPlayer? _player;
  File? _file;
  int _turn = 0; // which play() is current: an older one that is still loading gives way
  bool _ended = false;
  bool _closed = false;

  /// The player holds the recording picked last. False from the moment another is picked until the player
  /// has taken it, and for good when it never does: there is nothing in the player to move within then.
  bool _loaded = false;

  @override
  ValueListenable<CallPlayback> get playback => _playback;

  void _say(CallPlayback next) {
    if (!_closed) _playback.value = next;
  }

  AudioPlayer _ready() {
    var player = _player;
    if (player != null) return player;
    player = _player = _make();
    _hears
      ..add(player.onPositionChanged.listen((at) => _say(_playback.value.copyWith(position: at))))
      ..add(player.onDurationChanged.listen((length) => _say(_playback.value.copyWith(length: length))))
      ..add(
        player.onPlayerStateChanged.listen(
          (state) => _say(_playback.value.copyWith(playing: state == PlayerState.playing)),
        ),
      )
      ..add(
        player.onPlayerComplete.listen((_) {
          _ended = true;
          final length = _playback.value.length;
          _say(_playback.value.copyWith(playing: false, position: length));
        }),
      );
    return player;
  }

  @override
  Future<void> play(Uint8List mp3) async {
    if (_closed) return;
    final turn = ++_turn;
    _loaded = false;
    final player = _ready();
    await player.stop();
    if (turn != _turn || _closed) return;
    _say(CallPlayback.idle);
    final folder = await passingFolder(named: _folder);
    if (turn != _turn || _closed) return;
    final file = File('${folder.path}/pos-call-${DateTime.now().microsecondsSinceEpoch}-$turn.mp3');
    await file.writeAsBytes(mp3, flush: true);
    if (turn != _turn || _closed) {
      // Closed, or another call picked, while this one was being written: it is nobody's to remove later,
      // so it goes now. Only the call that plays keeps a file.
      await _remove(file);
      return;
    }
    final before = _file;
    _file = file;
    if (before != null) unawaited(_remove(before));
    _ended = false;
    await player.setReleaseMode(ReleaseMode.stop);
    // Closed, or another call picked, while the player was being set up: that one took this call's file with
    // it, and a start now would play over the call picked last, or on a player that was let go of.
    if (turn != _turn || _closed) return;
    await player.play(DeviceFileSource(file.path, mimeType: 'audio/mpeg'));
    if (turn == _turn && !_closed) _loaded = true;
  }

  @override
  Future<void> pause() async => _player?.pause();

  @override
  Future<void> resume() async {
    if (_closed) return;
    final player = _player;
    final file = _file;
    if (player == null || file == null) return;
    if (_ended) {
      _ended = false;
      await player.play(DeviceFileSource(file.path, mimeType: 'audio/mpeg'));
    } else {
      await player.resume();
    }
  }

  /// Does nothing while the player holds no recording (the one picked could not be put on the device, or the
  /// player would not take it). The plugin waits for the player to say it has moved, a player with nothing
  /// in it never says so, and the drag would end 30 seconds later in a timeout nobody catches.
  @override
  Future<void> seek(Duration to) async {
    final player = _player;
    if (player == null || !_loaded) return;
    _ended = false;
    await player.seek(to);
    _say(_playback.value.copyWith(position: to));
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _turn++;
    for (final hears in _hears) {
      unawaited(hears.cancel());
    }
    _hears.clear();
    final player = _player;
    _player = null;
    try {
      await player?.stop();
      await player?.dispose();
    } catch (err) {
      debugPrint('call player: $err');
    }
    final file = _file;
    _file = null;
    if (file != null) await _remove(file);
    _playback.dispose();
  }

  static Future<void> _remove(File file) async {
    try {
      await file.delete();
    } on FileSystemException {
      // already gone, or the folder was cleared: nothing is left either way
    }
  }
}
