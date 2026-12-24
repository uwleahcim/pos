import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'mishaps.dart';
import 'screens/middle_words.dart';
import 'screens/theme.dart';
import 'screens/wheel.dart';

/// A start of the app that did not get to its first screen: the step it stopped at, [doing], in plain words
/// that follow "It stopped while", and what stopped it.
class StartFailure implements Exception {
  const StartFailure(this.doing, this.cause, {this.again = true});

  final String doing;
  final Object cause;

  /// Whether trying again can help. Not where something that runs for as long as the app does may be half
  /// made: a second one of it would send, print or ring twice.
  final bool again;

  /// What the system said of it, for whoever looks after the system.
  String get said {
    if (cause is TimeoutException) return 'It took too long.';
    try {
      return '$cause';
    } on Object {
      return '${cause.runtimeType}';
    }
  }

  @override
  String toString() => 'The app could not start: it stopped while $doing ($said)';
}

/// The steps of the app's start, each taken once however often the start is tried.
///
/// A step that went well is not done again: its answer is handed out. A step that is still running when its
/// time is up fails the start, and the next try waits for the same step: it is never started twice. A step
/// that failed is done afresh, unless it is one that may not be ([once], `again`).
class StartSteps {
  StartSteps({this.patience = const Duration(seconds: 20)});

  /// How long one step may take before the start says it failed.
  final Duration patience;

  final _steps = <String, Future<Object?>>{};

  /// Takes the step [doing] ("reading this terminal's settings"), or hands out what it gave before. With
  /// [again] false a failure of it stands for good: [run] makes what must not be made twice.
  Future<T> once<T>(String doing, FutureOr<T> Function() run, {bool again = true}) async {
    var step = _steps[doing];
    if (step == null) {
      step = _steps[doing] = Future<Object?>.sync(run);
      step.ignore(); // a step given up on that fails later is said at the next try, not thrown at nobody
    }
    try {
      return await step.timeout(patience) as T;
    } on TimeoutException catch (late) {
      throw StartFailure(doing, late);
    } on Object catch (err) {
      if (again) _steps.removeWhere((step, _) => step == doing);
      throw StartFailure(doing, err, again: again);
    }
  }
}

/// Runs the app's [start], which ends by showing the first screen. A start that throws or takes too long
/// shows [StartFailedApp] instead of leaving a blank window: which step it stopped at, what the system said,
/// and Try again, which goes on from that step ([steps]). The failure is kept for Settings ([Mishaps]).
Future<void> startGuarded(
  Future<void> Function(StartSteps steps) start, {
  StartSteps? steps,
  void Function(Widget app) show = runApp,
  Mishaps? mishaps,
}) async {
  final taken = steps ?? StartSteps();
  try {
    await start(taken);
  } on Object catch (err, trace) {
    // outside every step: what was half made is not known, so it is not made again
    final failure = err is StartFailure ? err : StartFailure('starting', err, again: false);
    (mishaps ?? Mishaps.shared).record(failure, trace, where: 'starting the app');
    show(
      StartFailedApp(
        failure: failure,
        onAgain: failure.again ? () => startGuarded(start, steps: taken, show: show, mishaps: mishaps) : null,
      ),
    );
  }
}

/// The whole app while it could not start: what failed in words, and the way on. It needs nothing of the
/// app (no settings, no hub, nobody signed in), since any of that may be what failed.
class StartFailedApp extends StatefulWidget {
  const StartFailedApp({super.key, required this.failure, this.onAgain});

  final StartFailure failure;

  /// Tries the start again; null where that is no use ([StartFailure.again]).
  final Future<void> Function()? onAgain;

  @override
  State<StartFailedApp> createState() => _StartFailedAppState();
}

class _StartFailedAppState extends State<StartFailedApp> {
  bool _trying = false;

  Future<void> _again() async {
    setState(() => _trying = true);
    await widget.onAgain!();
    // still here: it failed again, and this screen was handed the new failure
    if (mounted) setState(() => _trying = false);
  }

  @override
  Widget build(BuildContext context) {
    final failure = widget.failure;
    return MaterialApp(
      title: 'POS',
      debugShowCheckedModeBanner: false,
      theme: PosTheme.light(),
      darkTheme: PosTheme.dark(),
      scrollBehavior: const PosScrollBehavior(),
      home: Scaffold(
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, box) {
              final theme = Theme.of(context);
              final small = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
              return SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: box.maxHeight),
                  child: MiddleWords(
                    icon: Icons.error_outline,
                    words: 'The app could not start. It stopped while ${failure.doing}.',
                    under: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.onAgain != null)
                          FilledButton(
                            key: const ValueKey('start-again'),
                            onPressed: _trying ? null : _again,
                            child: Text(_trying ? 'Trying…' : 'Try again'),
                          )
                        else
                          Text('Close the app and open it again.', style: theme.textTheme.bodyMedium),
                        const SizedBox(height: 24),
                        Text('What the system said', style: theme.textTheme.labelMedium),
                        const SizedBox(height: 4),
                        Text(
                          failure.said,
                          key: const ValueKey('start-said'),
                          textAlign: TextAlign.center,
                          maxLines: 8,
                          overflow: TextOverflow.ellipsis,
                          style: small,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
