// The device's player of recorded calls (audit of 2026-11-29, 3.2): a recording is a file on the device
// only while it plays, whatever order things happen in, and closing lets go of everything.

import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_app/call_player.dart';

import 'leaks.dart';

/// Stands in for the audio plugin: remembers the file it was told to play.
class FakeAudio extends Fake implements AudioPlayer {
  final position = StreamController<Duration>.broadcast();
  final duration = StreamController<Duration>.broadcast();
  final states = StreamController<PlayerState>.broadcast();
  final complete = StreamController<void>.broadcast();
  final played = <String>[];
  bool disposed = false;

  @override
  Stream<Duration> get onPositionChanged => position.stream;
  @override
  Stream<Duration> get onDurationChanged => duration.stream;
  @override
  Stream<PlayerState> get onPlayerStateChanged => states.stream;
  @override
  Stream<void> get onPlayerComplete => complete.stream;

  @override
  Future<void> stop() async {}
  @override
  Future<void> setReleaseMode(ReleaseMode releaseMode) async {}
  @override
  Future<void> play(
    Source source, {
    double? volume,
    double? balance,
    AudioContext? ctx,
    Duration? position,
    PlayerMode? mode,
  }) async {
    played.add((source as DeviceFileSource).path);
  }

  @override
  Future<void> dispose() async => disposed = true;
}

void main() {
  late Directory dir;
  late FakeAudio audio;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('pos_calls');
    addTearDown(() => dir.delete(recursive: true));
    audio = FakeAudio();
  });

  final call = Uint8List.fromList([0x49, 0x44, 0x33, 1, 2, 3]);
  List<String> files() => [for (final entry in dir.listSync()) entry.path];

  test('a recording is a file while it plays, and gone when the sheet closes', () async {
    final player = DeviceCallPlayer(player: () => audio, folder: () async => dir);
    await player.play(call);
    expect(files(), [audio.played.single]);
    await player.close();
    expect(files(), isEmpty);
    expect(audio.disposed, isTrue);
  });

  test('a sheet closed while a recording is being put on the device leaves nothing of it there', () async {
    final gate = Completer<void>();
    final player = DeviceCallPlayer(
      player: () => audio,
      folder: () async {
        await gate.future;
        return dir;
      },
    );
    final playing = player.play(call);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await player.close(); // the sheet is closed while the recording is on its way to a file
    gate.complete();
    await playing;
    expect(files(), isEmpty, reason: 'a customer\'s call left in the temp folder');
    expect(audio.played, isEmpty);
  });

  test('a second call picked while the first is still loading: the one that plays keeps its file', () async {
    final first = Completer<void>();
    var asked = 0;
    final player = DeviceCallPlayer(
      player: () => audio,
      folder: () async {
        if (asked++ == 0) await first.future; // the first call's file takes its time
        return dir;
      },
    );
    final one = player.play(call);
    await Future<void>.delayed(const Duration(milliseconds: 20)); // the first is waiting for its file by now
    final two = player.play(Uint8List.fromList([0x49, 0x44, 0x33, 9]));
    await two;
    first.complete();
    await one;
    expect(audio.played, hasLength(1));
    expect(files(), [audio.played.single], reason: 'the file that plays is there, and no other');
    expect(File(audio.played.single).readAsBytesSync().last, 9, reason: 'the call picked last');
    await player.close();
    expect(files(), isEmpty);
  });

  test('closing lets go of what the sheet listened to', () async {
    final left = await notDisposed<ValueNotifier<CallPlayback>>(() async {
      final player = DeviceCallPlayer(player: () => audio, folder: () async => dir);
      await player.play(call);
      await player.close();
    });
    expect(left, isEmpty);
  });
}
