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

  /// What setting the player up waits for, play by play: a test holds one play there and lets go.
  final held = <Completer<void>>[];
  int setUps = 0;

  @override
  Future<void> setReleaseMode(ReleaseMode releaseMode) async {
    final mine = setUps++;
    if (mine < held.length) await held[mine].future;
  }

  @override
  Future<void> play(
    Source source, {
    double? volume,
    double? balance,
    AudioContext? ctx,
    Duration? position,
    PlayerMode? mode,
  }) async {
    if (refuses) throw Exception('Failed to set playerItem');
    played.add((source as DeviceFileSource).path);
  }

  /// The device's player will not take the file.
  bool refuses = false;

  /// What it was asked to move to. A player that holds no sound never answers (a Mac's does not, and the
  /// plugin waits 30 seconds for it before it gives up), so here that one never comes back either.
  final seeks = <Duration>[];

  @override
  Future<void> seek(Duration position) {
    seeks.add(position);
    return played.isEmpty ? Completer<void>().future : Future.value();
  }

  /// Lets go of its four streams too, as the plugin's own player does.
  @override
  Future<void> dispose() async {
    disposed = true;
    await Future.wait([position.close(), duration.close(), states.close(), complete.close()]);
  }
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

  // A Mac's folder for passing things is a folder of the app's own inside its caches
  // (`…/Library/Caches/org.chinasky.posApp`), and nothing makes it: until the softphone's ring or the kitchen's
  // chime had sounded on that Mac (their sounds are kept there), a recorded call had nowhere to be put, and
  // the sheet said "This device could not play the recording."
  test('a folder the device names and has not made yet is made: the call plays all the same', () async {
    final named = Directory('${dir.path}/Caches/org.chinasky.posApp');
    final player = DeviceCallPlayer(player: () => audio, folder: () async => named);
    await player.play(call);
    expect(audio.played, hasLength(1), reason: 'the call never reached the player');
    expect(File(audio.played.single).readAsBytesSync(), call);
    expect(File(audio.played.single).parent.path, named.path);
    await player.close();
    expect(named.listSync(), isEmpty, reason: 'a customer\'s call left in the temp folder');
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

  /// Waits for something a play does on the way (its file is real, and takes real time to write).
  Future<void> until(bool Function() there) async {
    for (var tries = 0; tries < 400 && !there(); tries++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(there(), isTrue);
  }

  test('a sheet closed while the player is being set up plays nothing afterwards', () async {
    audio.held.add(Completer<void>());
    final player = DeviceCallPlayer(player: () => audio, folder: () async => dir);
    final playing = player.play(call);
    await until(() => audio.setUps == 1); // the file is written, and the player is being set up for it
    await player.close();
    audio.held.single.complete();
    await playing;
    expect(audio.played, isEmpty, reason: 'started on a player that was let go of, from a file that is gone');
    expect(files(), isEmpty);
  });

  test('a second call picked while the first is being set up: the second plays, and only that', () async {
    audio.held.add(Completer<void>()); // the first call's set-up takes its time
    final player = DeviceCallPlayer(player: () => audio, folder: () async => dir);
    final one = player.play(call);
    await until(() => audio.setUps == 1);
    await player.play(Uint8List.fromList([0x49, 0x44, 0x33, 9]));
    audio.held.single.complete();
    await one;
    expect(audio.played, hasLength(1), reason: 'the first call started over the one picked after it');
    expect(File(audio.played.single).readAsBytesSync().last, 9, reason: 'the call picked last');
    // (the first call's file is removed aside from the play, which waits for the disk no more than a tap does)
    await until(() => files().length == 1);
    expect(files(), [audio.played.single]);
    await player.close();
    expect(files(), isEmpty);
  });

  // Seen in the log of Mike's Mac (2026-12-01): a voice clip that never loaded, its bar dragged, and 30
  // seconds later "TimeoutException: Future not completed" out of the plugin's seek.
  test('the bar dragged on a recording that never loaded asks nothing of the player', () async {
    audio.refuses = true;
    final player = DeviceCallPlayer(player: () => audio, folder: () async => dir);
    await expectLater(player.play(call), throwsException);
    var back = false;
    unawaited(player.seek(const Duration(seconds: 30)).then((_) => back = true));
    await pumpEventQueue();
    expect(audio.seeks, isEmpty, reason: 'a player with nothing in it never answers a seek');
    expect(back, isTrue, reason: 'the drag is still waiting for the player');
    expect(player.playback.value.position, Duration.zero);
    await player.close();
    expect(files(), isEmpty);
  });

  test('the bar dragged on a recording that plays moves it, as before', () async {
    final player = DeviceCallPlayer(player: () => audio, folder: () async => dir);
    await player.play(call);
    await player.seek(const Duration(seconds: 30));
    expect(audio.seeks, [const Duration(seconds: 30)]);
    expect(player.playback.value.position, const Duration(seconds: 30));
    await player.close();
  });

  test('a second recording that will not load leaves nothing to drag, though the first played', () async {
    final player = DeviceCallPlayer(player: () => audio, folder: () async => dir);
    await player.play(call);
    audio.refuses = true;
    await expectLater(player.play(Uint8List.fromList([0x49, 0x44, 0x33, 9])), throwsException);
    var back = false;
    unawaited(player.seek(const Duration(seconds: 5)).then((_) => back = true));
    await pumpEventQueue();
    expect(audio.seeks, isEmpty);
    expect(back, isTrue);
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
