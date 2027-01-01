/// The texts with a party on the waitlist (docs/waitlist.md, "A text when the table is ready"): what became
/// of the one that its table is ready, and what the guest wrote since the party came.
///
/// The hub reads them from the conversation under the number the party left, and makes every rule; this is
/// its answer read into names, and the words the screens say about it.
library;

import 'clock.dart' show lengthWords;
import 'texts.dart';
import 'waitlist.dart';

/// What the hub says of a waiting party's texts (`text` of a party).
class PartyText {
  const PartyText({
    this.can = false,
    this.stopped = false,
    this.state = '',
    this.atMs = 0,
    this.said = '',
    this.wrote,
    this.unread = 0,
  });

  /// Null where the hub says nothing of texts: it sends none, the party left no number a text can go to or
  /// is off the list, or the hub is older than this.
  static PartyText? of(Object? json) {
    if (json is! Map) return null;
    final state = json['state'], at = json['at_ms'], said = json['said'], wrote = json['wrote'];
    final unread = json['unread'];
    return PartyText(
      can: json['can'] == true,
      stopped: json['stopped'] == true,
      state: state is String ? state : '',
      atMs: at is num ? at.toInt() : 0,
      said: said is String ? said : '',
      wrote: wrote is Map ? TextLast.fromJson(wrote.cast<String, dynamic>()) : null,
      unread: unread is num ? unread.toInt() : 0,
    );
  }

  /// Whoever asked may text with guests (the power `texts`). To anybody else the hub says what became of
  /// the text and nothing the guest wrote.
  final bool can;

  /// The guest answered STOP: no text goes to them.
  final bool stopped;

  /// What became of the text that the table is ready: empty while none was sent, then `waiting`, `sent`,
  /// `delivered`, `read` or `failed`; when it was sent, and why it did not go.
  final String state;
  final int atMs;
  final String said;

  /// The guest's newest text since the party came, until it was read and the party texted after it.
  final TextLast? wrote;

  /// How many of the guest's texts nobody has opened.
  final int unread;

  /// The guest was told that the table is ready. A text that did not go told nobody.
  bool get told => state.isNotEmpty && state != 'failed';
  bool get failed => state == 'failed';

  /// Whether the party's button tells the guest that the table is ready. It opens the conversation once they
  /// were told, while they wrote something nobody has read, and for a guest no text goes to.
  bool get sends => !told && !stopped && unread == 0;

  /// The same to somebody who may not text with guests: what the hub would say to them itself. For a list
  /// kept from when somebody who may was at the screen, and shown while no hub answers.
  PartyText get withoutTheGuests => PartyText(state: state, atMs: atMs, said: said);

  /// What stands beside the party's name on its row at [nowMs]: what the guest wrote, or what became of the
  /// text ("text sent 3 min ago · delivered"). In full first, then in fewer words for a row with less room:
  /// the opened party says the rest. Empty where there is nothing to say.
  List<String> beside(int nowMs) {
    if (stopped) return const ['answered STOP', 'STOP'];
    final wrote = this.wrote;
    if (wrote != null) return ['“${lastWords(wrote)}”'];
    final minutes = nowMs <= atMs ? 0 : (nowMs - atMs) ~/ 60000;
    final sent = minutes == 0
        ? const ['text sent just now', 'text sent']
        : ['text sent ${lengthWords(minutes)} ago', 'text ${lengthWords(minutes)} ago', 'text ${lengthWords(minutes)}'];
    return switch (state) {
      '' => const [],
      'waiting' => const ['text going out'],
      'failed' => [if (said.isNotEmpty) 'text not sent: $said', 'text not sent', 'not sent'],
      'delivered' || 'read' => ['${sent.first} · $state', ...sent],
      _ => sent,
    };
  }

  /// What became of the text, in full, for the party's own line to the conversation: an order's ready text
  /// is said the same way. Null where the line has something else to say: none was sent, the guest wrote
  /// since, or takes no texts.
  ReadyText? get became => state.isEmpty || stopped || wrote != null ? null : becameOfReady(state, atMs, said);

  /// The conversation as [TextStrip] takes it, under the party's [name] and [phone].
  TextThread thread(String name, String phone) =>
      TextThread(phone: phone, name: name, unread: unread, stoppedMs: stopped ? 0 : null, last: wrote);
}

/// A text the hub holds for a few seconds before it goes, in which it can be taken back.
class TextHeld {
  const TextHeld({required this.id, this.words = '', this.seconds = 0});

  static TextHeld? of(Object? json) {
    if (json is! Map) return null;
    final id = json['id'], words = json['words'], seconds = json['seconds'];
    if (id is! String || id.isEmpty) return null;
    return TextHeld(id: id, words: words is String ? words : '', seconds: seconds is num ? seconds.toInt() : 0);
  }

  final String id;

  /// What the guest will read.
  final String words;

  /// For how long to offer to take it back.
  final int seconds;
}

/// What the hub answers once a party was texted: the list as it stands, with the [Waitlist.party], and the
/// text while it can still be taken back. None once it cannot: the party was texted before, or the text did
/// not go.
class PartyTexted {
  const PartyTexted(this.list, this.held);

  factory PartyTexted.fromJson(Map<String, dynamic> json) =>
      PartyTexted(Waitlist.fromJson(json), TextHeld.of(json['held']));

  final Waitlist list;
  final TextHeld? held;
}
