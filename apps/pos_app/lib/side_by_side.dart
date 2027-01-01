/// Reads a page's many answers side by side: [most] of [reads] on their way at a time, in the order they are
/// listed, the next one begun as one is through, so that one that takes long holds up none of the others.
/// Not all of them at once: each question on its way is a connection of its own to the hub, which every
/// screen of the location shares.
///
/// It is over when all are through. Each read sees to its own refusals; one that breaks in a way it did not
/// see to is told here, after the others.
Future<void> sideBySide(Iterable<Future<void> Function()> reads, {int most = 6}) async {
  final left = reads.iterator;
  Future<void> lane() async {
    while (left.moveNext()) {
      await left.current();
    }
  }

  await Future.wait([for (var i = 0; i < most; i += 1) lane()]);
}
