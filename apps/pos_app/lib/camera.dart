import 'dart:async';
import 'dart:io' show File, FileSystemException, Platform;

import 'package:camera/camera.dart' as cam;
import 'package:camera_macos/camera_macos.dart' as mac;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show DeviceOrientation;
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

/// The front camera as the app uses it: a live preview widget, and one small frame on demand.
///
/// The preview must be on screen for the camera to run; the orders screen keeps a thumbnail in its app bar,
/// which is also the visible sign that the operator may be photographed.
abstract class EventCamera extends ChangeNotifier {
  bool get ready;
  String? get error;

  Widget preview();

  /// A JPEG of the operator right now, or null when the camera is not ready.
  Future<Uint8List?> snap();

  /// A frame for the face sign-in, bigger than an audit photo (about [maxSide] px on the long side, so a
  /// face at arm's length is a hundred pixels or more) and silent on every platform. The audit [snap] by
  /// default.
  Future<Uint8List?> frame({int maxSide = 480}) => snap();

  /// Keeps the camera's frames coming while a screen looks for faces, so [frame] answers at once with the
  /// newest one, and counts in [motion] the times the view in front of the camera changed. Answers whether
  /// the camera can do that; one that cannot (the Mac) goes on answering [frame] as before. Each call is
  /// paired with an [unwatch].
  Future<bool> watch() async => false;

  void unwatch() {}

  /// Goes up, with a notification, each time the picture in front of a watched camera changes (someone
  /// stepping up to the screen): the sign-in loop sends a frame at once rather than waiting its turn.
  int motion = 0;

  static EventCamera forPlatform() {
    if (kIsWeb) return NoCamera();
    if (Platform.isMacOS) return MacCamera();
    if (Platform.isIOS || Platform.isAndroid) return PhoneCamera();
    return NoCamera();
  }
}

class NoCamera extends EventCamera {
  @override
  bool get ready => false;
  @override
  String? get error => 'no camera on this platform';
  @override
  Widget preview() => const ColoredBox(
    color: Colors.black26,
    child: Center(child: Icon(Icons.no_photography)),
  );
  @override
  Future<Uint8List?> snap() async => null;
}

/// macOS through the camera_macos plugin: the view creates the controller once it is in the tree.
///
/// The Mac has one camera and the plugin one view of it, while the app has several previews on screen at
/// once: the orders screen's thumbnail stays under the sign-in pad when the screen locks, under the enrol
/// dialog, and beside the sign-in screen while one fades into the other. Only the newest preview holds the
/// camera view; the others show a still box until it is theirs again. (One view under a key of its own in
/// several places was a "Duplicate GlobalKey" in a debug build, and a view torn from its place in a
/// release one.)
///
/// The plugin's view starts the camera and never stops it: the camera runs, light on, until it is destroyed,
/// whatever views there are. A view that takes over starts the camera anew, which stops what ran. So the
/// camera is destroyed here whenever nothing takes over: the last preview left the screen, the app closed
/// the camera, or the camera came up for a view that had left with no other on screen. Never while a start
/// is on its way (the start would finish after it and leave the camera on): then when its answer comes.
class MacCamera extends EventCamera {
  mac.CameraMacOSController? _controller;
  String? _error;
  final List<_MacPreviewState> _previews = []; // on screen, in the order they came up
  _MacPreviewState? _holder; // the one that builds the camera view
  bool _handing = false;
  bool _disposed = false;

  @override
  bool get ready => _controller != null;
  @override
  String? get error => _error;

  @override
  Widget preview() => _MacPreview(this);

  void _came(_MacPreviewState preview) {
    _previews.add(preview);
    _hand();
  }

  void _left(_MacPreviewState preview) {
    _previews.remove(preview);
    _hand();
  }

  /// Gives the camera view to the newest preview on screen, once what is being built now is built: the
  /// preview that had it lets go of it in the same frame the next one takes it.
  void _hand() {
    if (_handing) return;
    _handing = true;
    scheduleMicrotask(() {
      _handing = false;
      final next = _previews.lastOrNull;
      final was = _holder;
      if (_disposed || next == was) return;
      _holder = next;
      final up = _controller;
      _controller = null; // the camera a view started goes with that view
      if (next == null && up != null) _release(up); // no preview is left to start it over
      if (was != null && was.mounted) was._redraw();
      if (next != null && next.mounted) next._redraw();
      notifyListeners();
    });
  }

  /// The camera a preview's view started is up. A view that has left the screen, or lost the camera to a
  /// newer preview, says nothing here any more: its answer may come long after.
  void _up(_MacPreviewState preview, mac.CameraMacOSController controller) {
    if (_disposed || _holder != preview || !preview.mounted) {
      // With another preview on screen, that one's view has started the camera over, or is about to, and
      // this camera must be left to it. With none, this camera runs for nobody.
      if (_disposed || _previews.isEmpty) _release(controller);
      return;
    }
    _controller = controller;
    _error = null;
    notifyListeners();
  }

  void _down(_MacPreviewState preview) {
    if (_disposed || _holder != preview || _controller == null) return;
    _controller = null;
    scheduleMicrotask(() {
      if (!_disposed) notifyListeners(); // (told after the build this was called from)
    });
  }

  @override
  Future<Uint8List?> snap() async {
    final controller = _controller;
    if (controller == null) return null;
    try {
      final file = await controller.takePicture();
      return file?.bytes;
    } catch (err) {
      _error = '$err';
      if (!_disposed) notifyListeners();
      return null;
    }
  }

  /// Stops the camera a view started. One that is stopped already says so, which is no trouble.
  static void _release(mac.CameraMacOSController controller) {
    unawaited(controller.destroy().then<void>((_) {}, onError: (Object _) {}));
  }

  @override
  void dispose() {
    _disposed = true;
    final up = _controller;
    _controller = null;
    if (up != null) _release(up); // (one that is still starting is stopped when it comes up: `_up`)
    super.dispose();
  }
}

/// One place the Mac's camera shows: the camera view while this is the newest preview on screen, a still
/// box otherwise.
class _MacPreview extends StatefulWidget {
  const _MacPreview(this.camera);

  final MacCamera camera;

  @override
  State<_MacPreview> createState() => _MacPreviewState();
}

class _MacPreviewState extends State<_MacPreview> {
  @override
  void initState() {
    super.initState();
    widget.camera._came(this);
  }

  @override
  void didUpdateWidget(_MacPreview old) {
    super.didUpdateWidget(old);
    if (old.camera == widget.camera) return;
    old.camera._left(this);
    widget.camera._came(this);
  }

  @override
  void dispose() {
    widget.camera._left(this);
    super.dispose();
  }

  void _redraw() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final camera = widget.camera;
    if (camera._holder != this) return const ColoredBox(color: Colors.black26);
    return mac.CameraMacOSView(
      fit: BoxFit.cover,
      cameraMode: mac.CameraMacOSMode.photo,
      enableAudio: false,
      resolution: mac.PictureResolution.low,
      pictureFormat: mac.PictureFormat.jpg,
      onCameraInizialized: (controller) => camera._up(this, controller),
      // While the camera comes up, and when it will not: the plugin's own two pictures, drawn here. Its own
      // spinner is one of the Material library that was part of Flutter until 3.50
      // (`package:flutter/material.dart`), which finds none of this app's colours: the app draws with
      // `package:material_ui`, and the two do not see each other's theme.
      onCameraLoading: (error) =>
          error != null ? const ColoredBox(color: Colors.black) : const Center(child: CircularProgressIndicator()),
      onCameraDestroyed: () {
        camera._down(this);
        return const SizedBox.shrink();
      },
    );
  }
}

/// iOS and Android through the camera plugin: the front camera at the medium preset (640x480), which the
/// face sign-in wants; an audit photo is shrunk to 320 px.
class PhoneCamera extends EventCamera {
  /// [cameras] and [open] stand in for the camera plugin in tests.
  PhoneCamera({
    Future<List<cam.CameraDescription>> Function()? cameras,
    cam.CameraController Function(cam.CameraDescription camera)? open,
    this.retryAfter = const Duration(seconds: 3),
  }) : _cameras = cameras ?? cam.availableCameras,
       _open = open ?? _plugin;

  final Future<List<cam.CameraDescription>> Function() _cameras;
  final cam.CameraController Function(cam.CameraDescription camera) _open;

  /// How long after a start that failed (no permission yet, the camera in use) before another is tried.
  final Duration retryAfter;

  /// What [error] is on a device that has no camera at all.
  static const none = 'no camera';

  static cam.CameraController _plugin(cam.CameraDescription camera) => cam.CameraController(
    camera,
    cam.ResolutionPreset.medium,
    enableAudio: false,
    // The stream's pixel format: BGRA on iOS, the planar YUV Android's camera gives (encodeYuv turns it
    // into a JPEG).
    imageFormatGroup: Platform.isIOS ? cam.ImageFormatGroup.bgra8888 : cam.ImageFormatGroup.yuv420,
    // Fifteen frames a second are plenty for the preview and the sign-in, and half the copying while the
    // stream is open (a hint: the platform picks the nearest rate it supports).
    fps: 15,
  );

  /// iOS takes the photo off the preview stream (its still capture plays a shutter sound and flashes the
  /// screen); Android's still capture is silent, so it takes an ordinary picture. A face frame comes off
  /// the stream on both (see [frame]): a still every second would be a shutter sound a second on a Samsung
  /// that forces one.
  final bool fromStream = Platform.isIOS;

  cam.CameraController? _controller;
  Future<void>? _starting;
  DateTime? _failedAt; // when the camera last could not start
  String? _error;
  bool _disposed = false;

  // While watched, the preview stream stays open and the newest frame is kept here.
  int _watchers = 0;
  cam.CameraImage? _latest;
  int _latestSeq = 0; // goes up with each frame delivered
  int _handedSeq = 0; // the frame last handed out
  Completer<cam.CameraImage>? _waiting; // a caller waiting for the next frame
  Uint8List? _handedLook; // a coarse picture of the frame last handed out, to see the view change
  int _delivered = 0;
  int _motionAt = 0;
  Future<void>? _streamLast; // the start or stop of the image stream in hand or waiting, if any

  @override
  bool get ready => _controller?.value.isInitialized ?? false;
  @override
  String? get error => _error;

  /// Brings the camera up. One that could not start (no permission yet, the camera in use) is tried again
  /// by the next call that comes [retryAfter] or more later: a preview calls this on every build.
  Future<void> start() {
    if (_disposed) return Future.value();
    final failed = _failedAt;
    if (_starting == null && failed != null && DateTime.now().difference(failed) < retryAfter) return Future.value();
    return _starting ??= _start();
  }

  Future<void> _start() async {
    cam.CameraController? controller;
    try {
      final cameras = await _cameras();
      if (cameras.isEmpty) {
        _error = none;
        if (!_disposed) notifyListeners();
        return;
      }
      final front = cameras.firstWhere(
        (c) => c.lensDirection == cam.CameraLensDirection.front,
        orElse: () => cameras.first,
      );
      controller = _open(front);
      await controller.initialize();
      if (_disposed) {
        await controller.dispose(); // closed while it was coming up
        return;
      }
      _controller = controller;
      _error = null;
      _failedAt = null;
    } catch (err) {
      _error = '$err';
      // Not kept as "started": the next call tries again. The controller that never came up holds a
      // camera session of its own, and is let go of.
      _failedAt = DateTime.now();
      _starting = null;
      try {
        await controller?.dispose();
      } catch (_) {
        // it never came up: nothing to let go of
      }
    }
    if (!_disposed) notifyListeners();
  }

  /// The live picture once the controller is up. The widget follows the camera on its own, so a screen built
  /// while the camera was still starting (the sign-in screen at app start) shows the picture the moment it is
  /// there, with no rebuild of its own.
  @override
  Widget preview() {
    start();
    return ListenableBuilder(listenable: this, builder: (context, _) => _livePreview());
  }

  Widget _livePreview() {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return ColoredBox(
        color: Colors.black26,
        child: Center(child: _error == null ? const CircularProgressIndicator() : const Icon(Icons.no_photography)),
      );
    }
    // The preview keeps the sensor's aspect ratio and is cropped to the box it is given, never stretched.
    final value = controller.value;
    final orientation = value.lockedCaptureOrientation ?? value.deviceOrientation;
    final landscape = orientation == DeviceOrientation.landscapeLeft || orientation == DeviceOrientation.landscapeRight;
    final ratio = landscape ? value.aspectRatio : 1 / value.aspectRatio;
    return ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        clipBehavior: Clip.hardEdge,
        child: SizedBox(width: 100 * ratio, height: 100, child: cam.CameraPreview(controller)),
      ),
    );
  }

  Future<Uint8List?>? _snapping;

  /// One frame off the preview stream, encoded here: no shutter sound, no screen flash, unlike
  /// `takePicture`, which goes through the system photo capture on iOS.
  @override
  Future<Uint8List?> snap() => _snapping ??= _snap().whenComplete(() => _snapping = null);

  Future<Uint8List?> _snap() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return null;
    try {
      if (!fromStream) {
        // The plugin writes each picture to a file of its own in the cache folder: read, then deleted,
        // whatever became of it.
        final photo = await controller.takePicture();
        try {
          return await compute(shrinkJpeg, await photo.readAsBytes());
        } finally {
          try {
            await File(photo.path).delete();
          } on FileSystemException {
            // gone already
          }
        }
      }
      return await _streamed(controller, 320);
    } catch (err) {
      _error = '$err';
      if (!_disposed) notifyListeners();
      return null;
    }
  }

  @override
  Future<Uint8List?> frame({int maxSide = 480}) async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return null;
    try {
      return await _streamed(controller, maxSide);
    } catch (err) {
      _error = '$err';
      if (!_disposed) notifyListeners();
      return null;
    }
  }

  @override
  Future<bool> watch() async {
    _watchers += 1;
    await start();
    return _inTurn(_follow);
  }

  @override
  void unwatch() {
    if (_watchers == 0) return;
    _watchers -= 1;
    if (_watchers > 0) return;
    _latest = null;
    _handedLook = null;
    unawaited(_inTurn(_follow));
  }

  /// Runs [step] after every start and stop of the image stream asked for before it, whether or not they
  /// worked: two of them at once would leave the stream in a state nobody asked for.
  Future<T> _inTurn<T>(Future<T> Function() step) async {
    final before = _streamLast;
    final mine = Completer<void>();
    _streamLast = mine.future;
    try {
      if (before != null) await before;
      return await step();
    } finally {
      if (identical(_streamLast, mine.future)) _streamLast = null;
      mine.complete();
    }
  }

  /// Brings the image stream in line with whether anybody watches now: started for a watcher, stopped
  /// when the last one left, also one who left while the camera or the stream was still coming up. Whether
  /// it runs for a watcher.
  Future<bool> _follow() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return false;
    final wanted = _watchers > 0 && !_disposed;
    try {
      if (wanted && !controller.value.isStreamingImages) {
        await controller.startImageStream(_onFrame);
      } else if (!wanted && controller.value.isStreamingImages) {
        await controller.stopImageStream();
      }
      return wanted;
    } catch (err) {
      _error = '$err';
      if (!_disposed) notifyListeners();
      return false;
    }
  }

  void _onFrame(cam.CameraImage image) {
    _latest = image;
    _latestSeq += 1;
    final waiting = _waiting;
    if (waiting != null && !waiting.isCompleted) {
      _waiting = null;
      waiting.complete(image);
    }
    _delivered += 1;
    if (_delivered % 3 == 0) _lookForMotion(image);
  }

  /// The newest frame: straight off the open stream while watched (never the same frame twice), else one
  /// frame off a short stream of its own.
  Future<cam.CameraImage?> _grab(cam.CameraController controller) async {
    bool watched() => _watchers > 0 && controller.value.isStreamingImages;
    if (!watched()) {
      // In its turn among the stream's starts and stops; a watcher that came meanwhile has the stream
      // open by then, and the frame comes off that.
      final one = await _inTurn(() async => watched() ? null : await _oneFrame(controller));
      if (one != null || !watched()) return one;
    }
    var image = _latest;
    if (image == null || _latestSeq == _handedSeq) {
      final next = _waiting ??= Completer<cam.CameraImage>();
      try {
        image = await next.future.timeout(const Duration(seconds: 2));
      } on TimeoutException {
        return null; // the app is in the background, or the camera went
      }
    }
    _handedSeq = _latestSeq;
    _handedLook = _look(image);
    return image;
  }

  /// A coarse grey picture of a frame, 24 by 18 samples of its first plane (the luma on Android, the green
  /// of BGRA on iOS): enough to tell an empty view from one with someone in it.
  static Uint8List _look(cam.CameraImage image) {
    final plane = image.planes.first;
    final step = plane.bytesPerPixel ?? 1;
    final offset = step == 4 ? 1 : 0;
    final bytes = plane.bytes;
    final out = Uint8List(24 * 18);
    var k = 0;
    for (var row = 0; row < 18; row++) {
      final y = (row * image.height + image.height ~/ 2) ~/ 18;
      for (var col = 0; col < 24; col++) {
        final x = (col * image.width + image.width ~/ 2) ~/ 24;
        final i = y * plane.bytesPerRow + x * step + offset;
        out[k++] = i < bytes.length ? bytes[i] : 0;
      }
    }
    return out;
  }

  /// Has the view changed since the frame last handed out? Then [motion] goes up, at most a few times a
  /// second. A still view, with or without someone in it, stays quiet.
  void _lookForMotion(cam.CameraImage image) {
    final before = _handedLook;
    if (before == null) return;
    final now = _look(image);
    var diff = 0;
    for (var i = 0; i < now.length; i++) {
      diff += (now[i] - before[i]).abs();
    }
    if (diff < motionThreshold * now.length) return;
    final at = DateTime.now().millisecondsSinceEpoch;
    if (at - _motionAt < 300) return;
    _motionAt = at;
    motion += 1;
    if (!_disposed) notifyListeners();
  }

  /// Mean change per sample (of 255) between two looks that counts as the view changing.
  static const int motionThreshold = 12;

  /// One frame off the preview stream as a JPEG at most [maxSide] px on the long side, upright.
  Future<Uint8List?> _streamed(cam.CameraController controller, int maxSide) async {
    final frame = await _grab(controller);
    if (frame == null) return null;
    final turn = _rotation(controller);
    if (frame.format.group == cam.ImageFormatGroup.bgra8888) {
      return compute(encodeFrame, FramePixels.of(frame, turn, maxSide: maxSide));
    }
    if (frame.planes.length == 3) return compute(encodeYuv, YuvPixels.of(frame, turn, maxSide: maxSide));
    throw StateError('unexpected camera frame: ${frame.format.group} with ${frame.planes.length} planes');
  }

  /// Start the image stream, keep the first frame, stop the stream again (the camera is not watched).
  Future<cam.CameraImage?> _oneFrame(cam.CameraController controller) async {
    if (controller.value.isStreamingImages) return null;
    final first = Completer<cam.CameraImage>();
    await controller.startImageStream((image) {
      if (!first.isCompleted) first.complete(image);
    });
    try {
      return await first.future.timeout(const Duration(seconds: 2));
    } on TimeoutException {
      return null;
    } finally {
      if (controller.value.isStreamingImages) await controller.stopImageStream();
    }
  }

  /// Degrees to turn a raw sensor frame so it is upright for the operator (front camera).
  static int _rotation(cam.CameraController controller) {
    final device = switch (controller.value.deviceOrientation) {
      DeviceOrientation.portraitUp => 0,
      DeviceOrientation.landscapeLeft => 90,
      DeviceOrientation.portraitDown => 180,
      DeviceOrientation.landscapeRight => 270,
    };
    return (controller.description.sensorOrientation + device) % 360;
  }

  /// The stream is stopped before the camera is let go of: the plugin's own dispose leaves it running.
  @override
  void dispose() {
    _disposed = true;
    _watchers = 0;
    _latest = null;
    final controller = _controller;
    _controller = null;
    if (controller != null) {
      unawaited(
        _inTurn(() async {
          try {
            if (controller.value.isStreamingImages) await controller.stopImageStream();
          } catch (_) {
            // the camera went first: there is no stream left to stop
          }
          await controller.dispose();
        }).catchError((Object _) {}),
      );
    }
    super.dispose();
  }
}

/// A BGRA frame copied out of the camera image, so it can cross to a worker isolate.
class FramePixels {
  final int width;
  final int height;
  final int rowStride;
  final Uint8List bytes;
  final int rotation;
  final int maxSide;

  FramePixels(this.width, this.height, this.rowStride, this.bytes, this.rotation, {this.maxSide = 320});

  factory FramePixels.of(cam.CameraImage frame, int rotation, {int maxSide = 320}) {
    final plane = frame.planes.first;
    return FramePixels(
      frame.width,
      frame.height,
      plane.bytesPerRow,
      Uint8List.fromList(plane.bytes),
      rotation,
      maxSide: maxSide,
    );
  }
}

/// A planar YUV 4:2:0 frame (Android's camera stream) copied out of the camera image: the Y plane, then the
/// U and V planes with their own row stride and the pixel stride that interleaves them when the camera
/// hands out NV21 as three planes.
class YuvPixels {
  final int width;
  final int height;
  final Uint8List y;
  final int yRowStride;
  final Uint8List u;
  final Uint8List v;
  final int uvRowStride;
  final int uvPixelStride;
  final int rotation;
  final int maxSide;

  YuvPixels(
    this.width,
    this.height,
    this.y,
    this.yRowStride,
    this.u,
    this.v,
    this.uvRowStride,
    this.uvPixelStride,
    this.rotation, {
    this.maxSide = 320,
  });

  factory YuvPixels.of(cam.CameraImage frame, int rotation, {int maxSide = 320}) {
    final planes = frame.planes;
    return YuvPixels(
      frame.width,
      frame.height,
      Uint8List.fromList(planes[0].bytes),
      planes[0].bytesPerRow,
      Uint8List.fromList(planes[1].bytes),
      Uint8List.fromList(planes[2].bytes),
      planes[1].bytesPerRow,
      planes[1].bytesPerPixel ?? 1,
      rotation,
      maxSide: maxSide,
    );
  }
}

/// Worker: a camera JPEG (Android) turned upright and made small like the iOS frames.
Uint8List shrinkJpeg(Uint8List jpeg) {
  final decoded = img.decodeJpg(jpeg);
  if (decoded == null) return jpeg;
  return _small(img.bakeOrientation(decoded));
}

/// Worker: BGRA pixels to a small JPEG, at most `maxSide` px on the long side (320 for an audit photo).
Uint8List encodeFrame(FramePixels f) {
  var image = img.Image.fromBytes(
    width: f.width,
    height: f.height,
    bytes: f.bytes.buffer,
    bytesOffset: f.bytes.offsetInBytes,
    rowStride: f.rowStride,
    numChannels: 4,
    order: img.ChannelOrder.bgra,
  );
  if (f.rotation != 0) image = img.copyRotate(image, angle: f.rotation);
  return _small(image, f.maxSide);
}

/// Worker: planar YUV 4:2:0 pixels to a small JPEG, at most `maxSide` px on the long side. BT.601, full range,
/// as Android's camera streams it.
///
/// Some cameras hand out planes that end short of what the size and the strides say (the last row without
/// its padding, an interleaved plane a byte short): a sample that is not there counts as black luma or as
/// no colour, where reading it used to throw and lose the frame.
Uint8List encodeYuv(YuvPixels f) {
  final rgb = Uint8List(f.width * f.height * 3);
  final yEnd = f.y.length, uEnd = f.u.length, vEnd = f.v.length;
  var out = 0;
  for (var row = 0; row < f.height; row++) {
    final yRow = row * f.yRowStride;
    final uvRow = (row >> 1) * f.uvRowStride;
    for (var col = 0; col < f.width; col++) {
      final at = yRow + col;
      final luma = at < yEnd ? f.y[at] : 0;
      final uv = uvRow + (col >> 1) * f.uvPixelStride;
      final cb = (uv < uEnd ? f.u[uv] : 128) - 128;
      final cr = (uv < vEnd ? f.v[uv] : 128) - 128;
      rgb[out++] = _clamp(luma + ((359 * cr) >> 8));
      rgb[out++] = _clamp(luma - ((88 * cb + 183 * cr) >> 8));
      rgb[out++] = _clamp(luma + ((454 * cb) >> 8));
    }
  }
  var image = img.Image.fromBytes(width: f.width, height: f.height, bytes: rgb.buffer, numChannels: 3);
  if (f.rotation != 0) image = img.copyRotate(image, angle: f.rotation);
  return _small(image, f.maxSide);
}

int _clamp(int v) => v < 0 ? 0 : (v > 255 ? 255 : v);

Uint8List _small(img.Image image, [int maxSide = 320]) {
  final long = image.width > image.height ? image.width : image.height;
  if (long > maxSide) {
    image = image.width >= image.height
        ? img.copyResize(image, width: maxSide)
        : img.copyResize(image, height: maxSide);
  }
  // Chroma at half resolution, as every camera JPEG has it: a quarter less to encode, a smaller file.
  return img.encodeJpg(image, quality: maxSide > 320 ? 80 : 70, chroma: img.JpegChroma.yuv420);
}
