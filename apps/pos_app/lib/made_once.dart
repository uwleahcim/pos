import 'dart:math';

final _random = Random.secure();

/// An id for a new thing this screen asks the hub to make, shaped as the hub shapes its own: 32 digits and
/// letters a to f. The hub takes no other shape (`pos.api.once`).
String newThingId() => [for (var i = 0; i < 16; i++) _random.nextInt(256).toRadixString(16).padLeft(2, '0')].join();

/// Sends a new thing (a party for the waitlist, a booking, a note, an entry) so that the hub makes it once,
/// however often it is sent (docs/hub-reliability.md).
///
/// A call the hub took can still fail here: the answer is lost on the way back, or the app hears nothing
/// from the hub's first address and asks its second. The screen cannot tell that from a call that never
/// arrived, so whoever is at it taps again. Each send goes out under an id, and the hub answers one it
/// already has with what the first made.
///
/// The id belongs to the words. The same [W] sent again goes under the same id, for as long as no send
/// of them was answered with the thing made. Other words are another thing and get another id, as in the
/// box that gives points by hand: the hub cannot know that words put right after a send nobody answered
/// are meant to replace the first.
///
/// One of these lives as long as the place the words are typed in: a dialog that stays open until its
/// thing is made, or a screen whose dialog closes before the send. It is for one kind of thing, and [W] is
/// compared by what it holds (a record of what was typed).
class MadeOnce<W extends Object> {
  final _ids = <W, String>{}; // the words sent and not known to be made -> the id they went under
  W? _last;

  /// The words of the last send, where it was not answered with the thing made, for a screen that offers
  /// them again; null once they were made, and before anything was sent.
  W? get unsent => _last;

  /// Sends [words] through [call] under their id, and answers what it answers. An id is used up only by an
  /// answer that says the thing was made: after anything else (no answer, or a refusal, where the hub made
  /// nothing under it) the same words go under the same id again.
  Future<T> send<T>(W words, Future<T> Function(String id) call) async {
    final id = _ids.putIfAbsent(words, newThingId);
    _last = words;
    final made = await call(id);
    _ids.remove(words);
    if (_last == words) _last = null;
    return made;
  }
}
