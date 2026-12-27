import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pos_app/side_by_side.dart';

void main() {
  /// Twenty questions, each answered when the test says so; [asked] is how many were on their way when.
  ({List<Completer<void>> answers, List<int> begun, List<Future<void> Function()> reads}) twenty() {
    final answers = [for (var i = 0; i < 20; i += 1) Completer<void>()];
    final begun = <int>[];
    return (
      answers: answers,
      begun: begun,
      reads: [
        for (final (i, answer) in answers.indexed)
          () {
            begun.add(i);
            return answer.future;
          },
      ],
    );
  }

  test('six are on their way at a time, in the order they were listed', () async {
    final q = twenty();
    final all = sideBySide(q.reads);
    await pumpEventQueue();
    expect(q.begun, [0, 1, 2, 3, 4, 5]);
    q.answers[3].complete();
    await pumpEventQueue();
    expect(q.begun, [0, 1, 2, 3, 4, 5, 6]);
    for (final answer in q.answers) {
      if (!answer.isCompleted) answer.complete();
    }
    await all;
    expect(q.begun, [for (var i = 0; i < 20; i += 1) i]);
  });

  test('one that takes long holds up none of the others', () async {
    final q = twenty();
    var over = false;
    final all = sideBySide(q.reads).whenComplete(() => over = true);
    for (var i = 1; i < 20; i += 1) {
      await pumpEventQueue();
      q.answers[i].complete();
    }
    await pumpEventQueue();
    expect((q.begun.length, over), (20, false));
    q.answers.first.complete();
    await all;
  });

  test('one that breaks is told once the others are through', () async {
    final q = twenty();
    final all = sideBySide(q.reads);
    q.answers.first.completeError(StateError('a word nobody reads'));
    for (final answer in q.answers.skip(1)) {
      answer.complete();
    }
    await expectLater(all, throwsStateError);
    expect(q.begun, hasLength(20));
  });
}
