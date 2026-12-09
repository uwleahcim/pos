part of '../settings_screen.dart';

/// How face sign-in stands on this terminal: what the hub says of it, then this terminal's own camera.
mixin _SettingsFaces on _SettingsCore {
  FaceStatus? _faceStatus;
  String? _faceError;

  Future<void> _askFaces() async {
    final api = widget.api;
    if (api == null) return;
    try {
      final status = await api.faceStatus();
      if (mounted) setState(() => _faceStatus = status);
    } on ApiException catch (err) {
      if (mounted) setState(() => _faceError = 'The hub has not answered about face sign-in: ${err.message}');
    }
  }

  /// How face sign-in stands here: what the hub says, then this terminal's own camera.
  String _faceLine() {
    final hub = _faceError ?? _faceStatus?.line ?? 'Asking the hub…';
    final camera = widget.camera;
    if (camera == null) return hub;
    final here = camera is NoCamera
        ? 'This terminal has no camera: PIN only.'
        : camera.ready
        ? 'This terminal\'s camera is up.'
        : 'This terminal\'s camera: ${camera.error ?? 'starting'}.';
    return '$hub. $here';
  }

  /// Whether the hub knows faces, and how many it has enrolled: what face sign-in stands on here.
  Widget _faceRow() {
    return ListTile(
      key: const ValueKey('terminal:face-status'),
      leading: const Icon(Icons.face_outlined),
      title: const Text('Face sign-in'),
      subtitle: Text(_faceLine(), key: const ValueKey('face-line')),
    );
  }
}
