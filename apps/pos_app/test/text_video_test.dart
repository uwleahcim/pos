import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/text_video.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

/// A text's video over the screen (docs/text-inbox.md, "What a text can carry"): the MP4 the hub made is
/// put in a file of the device's own, played from there by the device's player, and removed when the
/// video is closed. The player is the plugin's; a pretend one stands in for it here.

/// Stands in for the device's video player: keeps what it was told.
class FakeVideos extends VideoPlayerPlatform {
  final did = <String>[];

  /// The files it was handed, and whether each was there, with what in it, when it was.
  final opened = <(String, List<int>?)>[];
  final _events = <int, StreamController<VideoEvent>>{};
  bool refuses = false;
  Duration position = Duration.zero;
  int _next = 0;

  @override
  Future<void> init() async {}

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    if (refuses) throw PlatformException(code: 'VideoError', message: 'this is no video');
    final file = File.fromUri(Uri.parse(options.dataSource.uri!));
    opened.add((file.path, file.existsSync() ? file.readAsBytesSync() : null));
    final id = ++_next;
    _events[id] = StreamController<VideoEvent>()
      ..add(
        VideoEvent(
          eventType: VideoEventType.initialized,
          duration: const Duration(seconds: 12),
          size: const Size(640, 360),
        ),
      );
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => _events[playerId]!.stream;

  @override
  Future<void> dispose(int playerId) async {
    did.add('dispose');
    await _events.remove(playerId)?.close();
  }

  @override
  Future<void> play(int playerId) async => did.add('play');

  @override
  Future<void> pause(int playerId) async => did.add('pause');

  @override
  Future<void> seekTo(int playerId, Duration position) async {
    did.add('seek ${position.inSeconds}');
    this.position = position;
  }

  @override
  Future<Duration> getPosition(int playerId) async => position;

  @override
  Future<void> setLooping(int playerId, bool looping) async {}

  @override
  Future<void> setVolume(int playerId, double volume) async {}

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}

  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      const ColoredBox(key: ValueKey('the-video'), color: Color(0xFF224466));
}

Finder key(String name) => find.byKey(ValueKey(name));

void main() {
  late Directory dir;
  late FakeVideos videos;
  final mp4 = Uint8List.fromList([0, 0, 0, 24, 0x66, 0x74, 0x79, 0x70, 1, 2, 3]);
  List<String> files() => [for (final entry in dir.listSync()) entry.path];

  setUp(() {
    dir = Directory.systemTemp.createTempSync('pos_text_video');
    addTearDown(() => dir.deleteSync(recursive: true));
    videos = FakeVideos();
    VideoPlayerPlatform.instance = videos;
  });

  /// The device's disk is real and a test's clock is not: the test lets real time pass, a little at a
  /// time, until [done] (never a fixed wait: a slow machine takes as long as it takes).
  Future<void> until(WidgetTester tester, bool Function() done, String what) async {
    for (var i = 0; i < 2000 && !done(); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump();
    }
    expect(done(), isTrue, reason: what);
  }

  Future<void> show(WidgetTester tester, {Size size = const Size(900, 700), Directory? named}) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => TextVideoDialog(mp4: mp4, folder: () async => named ?? dir),
              ),
              child: const Text('show the video'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('show the video'));
    await tester.pump();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.tap(key('text-video-close'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1)); // the dialog's way out
  }

  testWidgets('the video is a file while it shows, starts by itself, and is gone when it is closed', (tester) async {
    await show(tester);
    await until(tester, () => videos.did.contains('play'), 'the video never started');
    final (path, held) = videos.opened.single;
    expect(held, mp4, reason: 'the player was handed the whole video, written out before it was opened');
    expect(files(), [path]);
    expect(key('the-video'), findsOneWidget);
    expect(find.text('0:00 / 0:12'), findsOneWidget);
    expect(tester.widget<IconButton>(key('text-video-toggle')).tooltip, 'Pause');

    await tester.tap(key('text-video-toggle'));
    await tester.pump();
    expect(videos.did.last, 'pause');
    expect(tester.widget<IconButton>(key('text-video-toggle')).tooltip, 'Play');
    await tester.tap(key('the-video')); // a tap on the picture plays and pauses too
    await tester.pump();
    expect(videos.did.last, 'play');

    await close(tester);
    expect(key('text-video-large'), findsNothing);
    await until(tester, () => files().isEmpty, "a customer's video was left on the device");
    expect(videos.did, contains('dispose'));
  });

  // A Mac names a folder of the app's own inside its caches and does not make it (test/call_player_test.dart
  // has the story): a video had nowhere to be put there, and the box said the device could not play it.
  testWidgets('a folder the device names and has not made yet is made: the video plays all the same', (tester) async {
    final named = Directory('${dir.path}/Caches/org.chinasky.posApp');
    await show(tester, named: named);
    await until(
      tester,
      () => videos.did.contains('play') || key('text-video-unplayed').evaluate().isNotEmpty,
      'the video neither started nor said why not',
    );
    expect(find.text('This device could not play the video.'), findsNothing);
    final (path, held) = videos.opened.single;
    expect(held, mp4);
    expect(File(path).parent.path, named.path);
    await close(tester);
    await until(tester, () => named.listSync().isEmpty, "a customer's video was left on the device");
  });

  testWidgets('closed while the video is still being put on the device, nothing of it is left there', (tester) async {
    await show(tester);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await close(tester); // before the disk has answered
    await until(
      tester,
      () => files().isEmpty && videos.opened.length == videos.did.where((d) => d == 'dispose').length,
      'a video closed early was left on the device',
    );
    expect(videos.did, isNot(contains('play')), reason: 'nothing plays behind a closed dialog');
  });

  testWidgets('a video the device cannot play says so, and leaves no file', (tester) async {
    videos.refuses = true;
    await show(tester);
    await until(tester, () => key('text-video-unplayed').evaluate().isNotEmpty, 'the failure was never said');
    expect(find.text('This device could not play the video.'), findsOneWidget);
    await until(tester, () => files().isEmpty, 'the file of a video that cannot play was left on the device');
    await close(tester);
  });

  for (final (name, size) in const [('a small phone', Size(320, 568)), ('a phone turned sideways', Size(844, 390))]) {
    testWidgets('fits $name', (tester) async {
      await show(tester, size: size);
      await until(tester, () => videos.did.contains('play'), 'the video never started');
      expect(tester.takeException(), isNull);
      final box = tester.getRect(key('text-video-large'));
      expect(box.right <= size.width && box.bottom <= size.height, isTrue);
      expect(tester.getRect(key('text-video-toggle')).bottom <= size.height, isTrue, reason: 'the buttons are in view');
      await close(tester);
      await until(tester, () => files().isEmpty, 'the file was left on the device');
    });
  }
}
