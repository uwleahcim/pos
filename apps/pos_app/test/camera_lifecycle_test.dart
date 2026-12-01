// The cameras' lifecycles (audit of 2026-11-29, 3.2): the Mac's one camera view under several previews, and
// a phone's camera that fails to start, is let go of while it starts, or is closed while it streams.

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:camera/camera.dart' as cam;
import 'package:camera_macos/camera_macos.dart' as mac;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/camera.dart';

/// The Mac's camera plugin: counts the times a view started the camera, and can hold a start back. Like the
/// real one it has one camera, which runs from a start until it is destroyed, whatever views there are.
class FakeMac extends mac.CameraMacOSPlatform {
  int started = 0;
  Completer<void>? gate;

  /// The camera is on (its light too).
  bool running = false;
  final log = <String>[];

  @override
  Future<mac.CameraMacOSArguments?> initialize({
    String? deviceId,
    String? audioDeviceId,
    bool enableAudio = true,
    mac.PictureFormat pictureFormat = mac.PictureFormat.tiff,
    mac.VideoFormat videoFormat = mac.VideoFormat.mp4,
    mac.PictureResolution resolution = mac.PictureResolution.max,
    mac.AudioFormat audioFormat = mac.AudioFormat.kAudioFormatAppleLossless,
    mac.AudioQuality audioQuality = mac.AudioQuality.max,
    mac.FlashMode flashMode = mac.FlashMode.off,
    mac.CameraOrientation orientation = mac.CameraOrientation.orientation0deg,
    bool isVideoMirrored = true,
    required mac.CameraMacOSMode cameraMacOSMode,
  }) async {
    started += 1;
    await gate?.future;
    running = true;
    log.add('start');
    return mac.CameraMacOSArguments(textureId: started, size: const Size(4, 3));
  }

  @override
  Future<bool?> destroy() async {
    if (!running) throw mac.CameraMacOSException(code: 'CAMERA_DESTROY_ERROR', message: 'already destroyed');
    running = false;
    log.add('destroy');
    return true;
  }

  @override
  Future<mac.CameraMacOSFile?> takePicture() async => mac.CameraMacOSFile(bytes: Uint8List.fromList([0xff, 0xd8]));
}

/// A phone's camera as the plugin's controller shows it, with every step counted and holdable.
class FakeController extends ValueNotifier<cam.CameraValue> implements cam.CameraController {
  FakeController(cam.CameraDescription camera) : super(cam.CameraValue.uninitialized(camera));

  Object? failsToStart;
  Completer<void>? startGate;
  String? photo;
  final log = <String>[];

  bool get streaming => value.isStreamingImages;

  @override
  cam.CameraDescription get description => value.description;

  @override
  Future<void> initialize() async {
    await startGate?.future;
    final fails = failsToStart;
    if (fails != null) throw fails;
    value = value.copyWith(isInitialized: true, previewSize: const Size(640, 480));
  }

  @override
  Future<void> startImageStream(void Function(cam.CameraImage image) onAvailable) async {
    if (streaming) throw cam.CameraException('A camera has started streaming images.', '');
    log.add('stream');
    await null; // the platform's turn
    value = value.copyWith(isStreamingImages: true);
  }

  @override
  Future<void> stopImageStream() async {
    if (!streaming) throw cam.CameraException('No camera is streaming images', '');
    log.add('stop');
    value = value.copyWith(isStreamingImages: false);
  }

  @override
  Future<cam.XFile> takePicture() async => cam.XFile(photo!);

  @override
  Future<void> dispose() async {
    log.add('closed');
    super.dispose();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const front = cam.CameraDescription(
  name: 'front',
  lensDirection: cam.CameraLensDirection.front,
  sensorOrientation: 270,
);

/// A phone camera over fakes: every controller the app opened is in [opened].
(PhoneCamera, List<FakeController>) phone({
  void Function(FakeController made)? each,
  Duration retryAfter = const Duration(seconds: 3),
}) {
  final opened = <FakeController>[];
  final camera = PhoneCamera(
    cameras: () async => const [front],
    open: (description) {
      final made = FakeController(description);
      each?.call(made);
      opened.add(made);
      return made;
    },
    retryAfter: retryAfter,
  );
  return (camera, opened);
}

/// Lets everything that is not waiting on a gate run.
Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  group('the Mac\'s camera', () {
    const under = ValueKey('orders-screen');
    const over = ValueKey('lock-pad');
    late FakeMac plugin;
    late MacCamera camera;

    setUp(() {
      plugin = FakeMac();
      mac.CameraMacOSPlatform.instance = plugin;
      camera = MacCamera();
    });

    Widget screens({bool orders = true, bool pad = false}) => MaterialApp(
      home: Stack(
        children: [
          if (orders) Positioned(left: 0, top: 0, width: 80, height: 60, key: under, child: camera.preview()),
          if (pad) Positioned(left: 100, top: 0, width: 280, height: 210, key: over, child: camera.preview()),
        ],
      ),
    );

    Finder viewIn(Key where) => find.descendant(of: find.byKey(where), matching: find.byType(mac.CameraMacOSView));

    testWidgets('two previews at once (the sign-in pad over the orders screen) show one camera view, the newest', (
      tester,
    ) async {
      await tester.pumpWidget(screens());
      await tester.pumpAndSettle();
      expect(viewIn(under), findsOneWidget);
      expect(camera.ready, isTrue);

      await tester.pumpWidget(screens(pad: true)); // the screen locked: the pad lies over what was open
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(mac.CameraMacOSView), findsOneWidget, reason: 'the Mac has one camera');
      expect(viewIn(over), findsOneWidget);
      expect(camera.ready, isTrue);

      await tester.pumpWidget(screens()); // signed in again: the pad is gone
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(viewIn(under), findsOneWidget, reason: 'the preview underneath has the camera back');
      expect(camera.ready, isTrue);
      expect(await camera.snap(), isNotNull);
    });

    testWidgets('one screen fading into the next, each with a preview, never has two camera views', (tester) async {
      Widget fading(String screen) => MaterialApp(
        home: AnimatedSwitcher(
          duration: const Duration(milliseconds: 260),
          child: SizedBox(key: ValueKey(screen), width: 80, height: 60, child: camera.preview()),
        ),
      );
      await tester.pumpWidget(fading('sign-in'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(fading('orders'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50)); // both are in the tree while one fades out
        expect(tester.takeException(), isNull);
        expect(find.byType(mac.CameraMacOSView).evaluate().length, lessThanOrEqualTo(1));
      }
      await tester.pumpAndSettle();
      expect(viewIn(const ValueKey('orders')), findsOneWidget);
      expect(camera.ready, isTrue);
    });

    testWidgets('while the camera comes up the preview shows a spinner in the app\'s own colours', (tester) async {
      // The plugin draws with the Material library that was part of Flutter, whose spinner knows nothing of
      // this app's theme (package:material_ui): the app hands the plugin its own.
      const ours = Color(0xFF0B6E4F);
      plugin.gate = Completer<void>();
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            colorScheme: ColorScheme.fromSeed(seedColor: ours).copyWith(primary: ours),
          ),
          home: Center(child: SizedBox(width: 280, height: 210, child: camera.preview())),
        ),
      );
      await tester.pump();
      expect(plugin.started, 1);
      final spinner = find.byType(CircularProgressIndicator);
      expect(spinner, findsOneWidget, reason: 'the spinner is the app\'s Material, not the plugin\'s');
      expect(Theme.of(tester.element(spinner)).colorScheme.primary, ours);
      plugin.gate!.complete();
      await tester.pump();
      await tester.pump();
      expect(spinner, findsNothing);
      expect(camera.ready, isTrue);
    });

    testWidgets('a preview that left the screen before its camera came up leaves the camera not ready', (tester) async {
      plugin.gate = Completer<void>();
      await tester.pumpWidget(screens());
      await tester.pump();
      await tester.pump();
      expect(plugin.started, 1);
      await tester.pumpWidget(screens(orders: false)); // gone before the camera answered
      await tester.pump();
      plugin.gate!.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(camera.ready, isFalse, reason: 'no preview is on screen: nobody may be photographed');
      expect(await camera.snap(), isNull);
    });
  });

  group('the Mac\'s camera is let go of', () {
    late FakeMac plugin;
    late MacCamera camera;

    setUp(() {
      plugin = FakeMac();
      mac.CameraMacOSPlatform.instance = plugin;
      camera = MacCamera();
    });

    Widget screens({bool orders = true, bool pad = false}) => MaterialApp(
      home: Stack(
        children: [
          if (orders) Positioned(left: 0, top: 0, width: 80, height: 60, child: camera.preview()),
          if (pad) Positioned(left: 100, top: 0, width: 280, height: 210, child: camera.preview()),
        ],
      ),
    );

    testWidgets('when the last preview leaves the screen, and started again when one comes back', (tester) async {
      await tester.pumpWidget(screens());
      await tester.pumpAndSettle();
      expect(plugin.running, isTrue);

      await tester.pumpWidget(screens(orders: false)); // a screen with no preview on it
      await tester.pumpAndSettle();
      expect(plugin.running, isFalse, reason: 'the camera stays on, its light too, with nothing showing it');
      expect(camera.ready, isFalse);

      await tester.pumpWidget(screens());
      await tester.pumpAndSettle();
      expect(plugin.log, ['start', 'destroy', 'start']);
      expect(camera.ready, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('when it comes up for a preview that has left the screen meanwhile', (tester) async {
      plugin.gate = Completer<void>();
      await tester.pumpWidget(screens());
      await tester.pump();
      await tester.pumpWidget(screens(orders: false)); // gone before the camera came up
      await tester.pump();
      plugin.gate!.complete();
      await tester.pumpAndSettle();
      expect(plugin.log, ['start', 'destroy'], reason: 'it came up for nobody, and stayed on');
      expect(camera.ready, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('not when it comes up for a preview that lost it to a newer one: that one has it', (tester) async {
      plugin.gate = Completer<void>();
      await tester.pumpWidget(screens());
      await tester.pump();
      await tester.pumpWidget(screens(pad: true)); // the pad came over it before the camera was up
      await tester.pump();
      plugin.gate!.complete();
      await tester.pumpAndSettle();
      expect(plugin.log, ['start', 'start'], reason: 'the newer preview\'s camera was taken from it');
      expect(plugin.running, isTrue);
      expect(camera.ready, isTrue);

      await tester.pumpWidget(screens()); // and back: handed from one preview to the other, never let go of
      await tester.pumpAndSettle();
      expect(plugin.log, ['start', 'start', 'start']);
      expect(camera.ready, isTrue);
    });

    testWidgets('when the app closes it', (tester) async {
      await tester.pumpWidget(screens());
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      camera = MacCamera(); // (the one above is let go of by its last preview: this one is closed while up)
      await tester.pumpWidget(screens());
      await tester.pumpAndSettle();
      expect(plugin.running, isTrue);
      camera.dispose();
      await tester.pump();
      expect(plugin.running, isFalse);
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    });

    testWidgets('when the app closes it while it starts', (tester) async {
      plugin.gate = Completer<void>();
      await tester.pumpWidget(screens());
      await tester.pump();
      camera.dispose();
      plugin.gate!.complete();
      await tester.pump();
      await tester.pump();
      expect(plugin.log, ['start', 'destroy']);
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    });
  });

  group('a phone\'s camera', () {
    test('one that could not start is let go of, and is tried again after a while, not at once', () async {
      final (camera, opened) = phone(each: (made) => made.failsToStart = cam.CameraException('denied', 'no access'));
      await camera.start();
      expect(camera.ready, isFalse);
      expect(camera.error, contains('denied'));
      expect(opened.single.log, ['closed'], reason: 'a controller that never came up is not kept');
      await camera.start(); // a screen built again right after
      expect(opened, hasLength(1), reason: 'not on every build');
      camera.dispose();

      // and once the pause is over (the person allowed the camera meanwhile) it comes up
      var allowed = false;
      final (later, again) = phone(
        each: (made) => made.failsToStart = allowed ? null : cam.CameraException('denied', 'no access'),
        retryAfter: Duration.zero,
      );
      await later.start();
      expect(later.ready, isFalse);
      allowed = true;
      await later.start();
      expect(again, hasLength(2));
      expect(later.ready, isTrue);
      expect(later.error, isNull);
      later.dispose();
    });

    test('let go of while it is still starting, it is left with no stream running', () async {
      final gate = Completer<void>();
      final (camera, opened) = phone(each: (made) => made.startGate = gate);
      final watching = camera.watch(); // the sign-in pad comes up
      camera.unwatch(); // and is gone again before the camera is up
      gate.complete();
      await watching;
      await settle();
      expect(opened.single.streaming, isFalse, reason: 'nobody is watching: fifteen frames a second for nothing');
      camera.dispose();
    });

    test('watched, let go and watched again in one breath, it ends with the one stream its watcher needs', () async {
      final (camera, opened) = phone();
      await camera.start();
      final first = camera.watch();
      camera.unwatch();
      final second = camera.watch();
      await Future.wait([first, second]);
      await settle();
      final controller = opened.single;
      expect(controller.streaming, isTrue);
      expect(await second, isTrue);
      camera.unwatch();
      await settle();
      expect(controller.streaming, isFalse);
      // never two starts without a stop between them (the plugin throws on the second)
      for (var i = 1; i < controller.log.length; i++) {
        expect(controller.log[i], isNot(controller.log[i - 1]), reason: '${controller.log}');
      }
      expect(camera.error, isNull);
      camera.dispose();
    });

    test('closed while it is watched, its stream is stopped before the camera is let go', () async {
      final (camera, opened) = phone();
      expect(await camera.watch(), isTrue);
      camera.dispose();
      await settle();
      expect(opened.single.log, ['stream', 'stop', 'closed']);
    });

    test('an Android picture\'s own file is deleted once it was read', () async {
      final dir = await Directory.systemTemp.createTemp('pos_camera');
      addTearDown(() => dir.delete(recursive: true));
      final photo = File('${dir.path}/CAP123.jpg')..writeAsBytesSync(img.encodeJpg(img.Image(width: 64, height: 48)));
      final (camera, _) = phone(each: (made) => made.photo = photo.path);
      await camera.start();
      expect(camera.fromStream, isFalse, reason: 'this test runs the Android way');
      final jpeg = await camera.snap();
      expect(jpeg, isNotNull);
      expect(photo.existsSync(), isFalse, reason: 'every audit photo left one behind in the cache folder');
      camera.dispose();
    });

    test('a picture that cannot be read still has its file deleted', () async {
      final dir = await Directory.systemTemp.createTemp('pos_camera');
      addTearDown(() => dir.delete(recursive: true));
      final photo = File('${dir.path}/CAP124.jpg')..writeAsBytesSync([]);
      final (camera, _) = phone(each: (made) => made.photo = photo.path);
      await camera.start();
      await camera.snap();
      expect(photo.existsSync(), isFalse);
      camera.dispose();
    });
  });

  group('an Android frame', () {
    // 8 by 6, as a camera that hands out NV21 as three planes does: U and V interleaved (pixel stride 2).
    YuvPixels frame({int cut = 0}) {
      const w = 8, h = 6;
      final y = Uint8List(w * h)..fillRange(0, w * h, 120);
      final chroma = Uint8List(w * (h ~/ 2) - cut)..fillRange(0, w * (h ~/ 2) - cut, 128);
      return YuvPixels(w, h, y, w, chroma, chroma, w, 2, 0);
    }

    test('whose colour planes end a byte or a row short still becomes a picture', () {
      for (final cut in [1, 2, 8]) {
        final decoded = img.decodeJpg(encodeYuv(frame(cut: cut)))!;
        expect((decoded.width, decoded.height), (8, 6), reason: 'cut by $cut');
      }
    });

    test('whose brightness plane ends short still becomes a picture', () {
      final whole = frame();
      final short = YuvPixels(8, 6, Uint8List(8 * 6 - 3), 8, whole.u, whole.v, 8, 2, 0);
      final decoded = img.decodeJpg(encodeYuv(short))!;
      expect((decoded.width, decoded.height), (8, 6));
    });
  });
}
