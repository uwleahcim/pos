/// A tap that has to ask the hub something before its box can come up, seen to once (docs/a-second-tap.md).
///
/// Until the answer is there the screen looks as it did, and on slow Wi-Fi that is long enough to tap again. The
/// second tap asked for itself then and opened a box of its own over the first one's, and what each of them was
/// told was done.
class OneTap {
  final _begun = <Object>{};

  /// Does [does], unless [what] is being done already: nothing is begun then, and the answer is null. It is over
  /// once [does] is, with everything that follows from its box.
  Future<T?> call<T>(Object what, Future<T?> Function() does) async {
    if (!_begun.add(what)) return null;
    try {
      return await does();
    } finally {
      _begun.remove(what);
    }
  }
}
