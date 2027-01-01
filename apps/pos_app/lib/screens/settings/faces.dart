part of '../settings_screen.dart';

/// How face sign-in stands on this terminal: what the hub says of it, then this terminal's own camera.
mixin _SettingsFaces on _SettingsCore {
  FaceStatus? _faceStatus; // null until the hub says
  Unread? _noFaces; // the hub did not say, and why

  Future<void> _askFaces() async {
    final api = widget.api;
    if (api == null) return;
    try {
      final status = await api.faceStatus();
      if (mounted) setState(() => _faceStatus = status);
    } on ApiException catch (err) {
      if (mounted) setState(() => _noFaces = unread(err, 'Face sign-in'));
    }
  }

  /// How face sign-in stands here: what the hub says, then this terminal's own camera.
  String _faceLine() {
    final hub = _faceStatus?.line ?? _noFaces?.words ?? _until('Face sign-in', asked: 'Asking the hub…');
    final camera = widget.camera;
    if (camera == null) return hub;
    final here = camera is NoCamera || camera.error == PhoneCamera.none
        ? 'This terminal has no camera: PIN only.'
        : camera.ready
        ? "This terminal's camera is up."
        : _cameraLine(camera.error);
    return '${sentence(hub)} $here';
  }

  /// Why this terminal's camera is not up, and what to do about it. The device's own words for it name a class and
  /// a code ("CameraException(CameraAccessDenied, ...)").
  static String _cameraLine(String? error) {
    if (error == null) return "This terminal's camera: starting.";
    final said = error.toLowerCase();
    final off = said.contains('denied') || said.contains('restricted') || said.contains('permission');
    return off
        ? "This terminal's camera is off for this app: turn it on in the device's settings."
        : "This terminal's camera did not come up: another app may have it.";
  }

  /// Whether the hub knows faces, and how many it has enrolled: what face sign-in stands on here.
  Widget _faceRow() {
    return ListTile(
      key: const ValueKey('terminal:face-status'),
      leading: const Icon(Icons.face_outlined),
      title: const Text('Face sign-in'),
      subtitle: AsksAgain(
        onAgain: _faceStatus == null && _noFaces != null ? _askFaces : null,
        lost: _noFaces?.lost ?? false,
        child: Text(_faceLine(), key: const ValueKey('face-line')),
      ),
    );
  }
}
