import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../camera.dart';
import '../face_signin.dart';
import '../faces.dart';
import '../why_not.dart';
import 'face_guide.dart';
import 'theme.dart' show PosTheme, goodInk;
import 'words_room.dart' show columnWide, tallestOf;

/// A manager enrolls one staff member's face: the person looks at this screen's camera and turns their head
/// a little while frames go to the hub, which keeps each view that is good and new until it has enough. The
/// hub refuses a view that already matches someone else, so the manager's own face cannot slip in.
class FaceEnrollDialog extends StatefulWidget {
  const FaceEnrollDialog({
    super.key,
    required this.api,
    required this.token,
    required this.staff,
    required this.camera,
    required this.device,
    this.interval = const Duration(milliseconds: 600),
  });

  final PosApi api;
  final String token;
  final StaffEntry staff;
  final EventCamera camera;
  final String device;
  final Duration interval;

  @override
  State<FaceEnrollDialog> createState() => _FaceEnrollDialogState();
}

class _FaceEnrollDialogState extends State<FaceEnrollDialog> {
  EnrollStep? _last;
  String? _hint;
  String? _error;
  bool _first = true; // the first view of a fresh enrollment drops the views kept before
  bool _done = false;
  bool _busy = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    unawaited(widget.camera.watch()); // frames at hand while the dialog is up
    FaceSignIn.hold(); // the face in front of the camera is being enrolled, not signed in
    _schedule(Duration.zero);
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.camera.unwatch();
    FaceSignIn.release();
    super.dispose();
  }

  void _schedule(Duration after) {
    _timer?.cancel();
    _timer = Timer(after, () => unawaited(_step()));
  }

  Future<void> _step() async {
    if (_done || _busy || !mounted) return;
    _busy = true;
    try {
      final jpeg = await widget.camera.frame();
      if (!mounted) return;
      if (jpeg == null) {
        _schedule(const Duration(seconds: 1));
        return;
      }
      final step = await widget.api.enrollFace(
        widget.token,
        widget.staff.staffId,
        device: widget.device,
        jpeg: jpeg,
        replace: _first,
      );
      _first = false;
      if (!mounted) return;
      setState(() {
        _last = step;
        _error = null;
        _hint = _hintFor(step);
        _done = step.done || step.reason == 'full';
      });
      if (!_done) _schedule(widget.interval);
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() => _error = whyNot(err));
      _schedule(const Duration(seconds: 3));
    } finally {
      _busy = false;
    }
  }

  String get _lookHere => 'Ask ${widget.staff.name} to look at the camera';

  String get _enrolled => 'Enrolled: ${widget.staff.name} can sign in by face now';

  String _looksLike(String somebody) => 'This looks like $somebody. Is ${widget.staff.name} the one at the camera?';

  String _hintFor(EnrollStep step) {
    if (step.done) return _enrolled;
    return switch (step.reason) {
      null => 'Good. Now turn the head a little',
      'no_face' => _lookHere,
      'several_faces' => 'Only ${widget.staff.name} in the picture, please',
      'too_small' => 'Closer to the camera',
      'blurry' => 'Hold still',
      'same_view' => 'Turn the head a little: to a side, up, down',
      'looks_like' => _looksLike(step.looksLike ?? 'somebody else'),
      'full' => 'That is plenty',
      'not_ready' => 'The hub has no face models yet',
      final other => other,
    };
  }

  /// The longest things it may come to say: the hint keeps their room, or the picture that the person looks at and the
  /// button under it moved each time the hub asked for something else.
  List<String> get _longest => [_lookHere, _enrolled, _looksLike(widget.staff.name)];

  /// How high the picture is at the least: a face in it is still one. Where a box has less room than that under its
  /// words (a small phone on its side) all of it scrolls.
  static const _least = 96.0;

  /// What the camera sees, with the ring the face goes into.
  Widget _picture(EnrollStep? last) {
    final scheme = Theme.of(context).colorScheme;
    final ring = _done
        ? goodInk(context)
        : last == null || last.accepted
        ? scheme.primary
        : scheme.outline;
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.camera.preview(),
          // (smaller with the picture, its lines as they are)
          LayoutBuilder(
            builder: (context, box) =>
                FaceGuide(color: ring, width: box.maxHeight * 120 / 210, height: box.maxHeight * 156 / 210),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final said = theme.textTheme.bodyMedium;
    final count = theme.textTheme.labelSmall?.copyWith(
      color: scheme.onSurfaceVariant,
      fontFeatures: PosTheme.tabular, // (or the dots beside it moved with each view)
    );
    final last = _last;
    final wanted = last?.wanted ?? 5;
    final samples = last?.samples ?? 0;
    return AlertDialog(
      title: Text(_done ? '${widget.staff.name} enrolled' : 'Enroll ${widget.staff.name}'),
      content: SizedBox(
        width: 300,
        child: LayoutBuilder(
          builder: (context, room) {
            final views = '$samples of $wanted views';
            final hint = tallestOf(context, _longest, said, room.maxWidth);
            // The words have the room they need, and the picture what is left: 280 by 210 where there is that much.
            final words = 14 + tallestOf(context, [views], count, room.maxWidth) + 10 + hint;
            return SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: math.max(room.maxHeight, _least + words)),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 280, maxHeight: 210),
                        child: AspectRatio(aspectRatio: 280 / 210, child: _picture(last)),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Row(
                          key: const ValueKey('enroll-progress'),
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (var i = 0; i < wanted; i++)
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                margin: const EdgeInsets.symmetric(horizontal: 5),
                                width: 14,
                                height: 14,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: i < samples ? scheme.primary : scheme.surfaceContainerHighest,
                                  border: Border.all(
                                    color: i < samples ? scheme.primary : scheme.outlineVariant,
                                    width: 1.5,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        Text(views, style: count),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ConstrainedBox(
                      constraints: BoxConstraints(minHeight: hint),
                      child: Text(
                        _error ?? _hint ?? _lookHere,
                        key: const ValueKey('enroll-hint'),
                        textAlign: TextAlign.center,
                        style: said?.copyWith(color: _error != null ? scheme.error : scheme.onSurface),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
      actions: [
        if (!_done)
          TextButton(
            key: const ValueKey('enroll-cancel'),
            onPressed: () => Navigator.of(context).pop(samples),
            // (as wide as the longer of its words from the start: an answer of the hub's changes it, not a tap)
            child: Builder(
              builder: (context) => SizedBox(
                width: columnWide(context, const ['Cancel', 'Stop here'], DefaultTextStyle.of(context).style),
                child: Text(samples > 0 ? 'Stop here' : 'Cancel', textAlign: TextAlign.center),
              ),
            ),
          ),
        if (_done)
          FilledButton(
            key: const ValueKey('enroll-done'),
            onPressed: () => Navigator.of(context).pop(samples),
            child: const Text('Done'),
          ),
      ],
    );
  }
}
