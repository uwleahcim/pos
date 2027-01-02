import 'package:flutter/foundation.dart' show immutable;

import 'api.dart';
import 'words.dart' show sentence;

// Why a hub did not do something, in the same words wherever the app says it (docs/one-look.md, "A place the
// hub could not fill" and "A press that came to nothing"). Four kinds of why, and a screen that writes its own
// words for one of them gets the others wrong: no hub answered, the hub is there and failed, it refused, and
// what it said cannot be read. Some 45 buttons said "The hub is not answering" of all but the third.

/// What a place says in its middle when it could not be filled (`MiddleWords`): what is not there, and why.
/// [what] names what would be there: "The menu".
///
/// [said]: the screen's bar says in words that no hub answers ("The hub is not answering: the list is kept
/// there"), so the place does not say it a second time.
String notRead(ApiException err, String what, {bool said = false}) =>
    err.away && said ? '$what could not be read.' : '$what could not be read. ${because(err)}';

/// What is said of a press that came to nothing: why, and what that leaves as it is ([stays]: "nothing was
/// saved"). A refusal is the hub's to say.
///
/// One that the hub may have done, with its answer lost on the way, is not said to have come to nothing
/// ([ApiException.unsure]). It is pressed again to be sure, since that does it no second time; or looked for
/// first, where it would ([ApiException.again]: a print), and where the second would be refused for the first
/// ([look]: somebody added to the staff).
String notDone(ApiException err, String stays, {bool look = false}) {
  if (err.unsure) {
    final then = err.again && !look ? 'try again to be sure' : 'look before trying again';
    return '${err.message}. It may be done all the same: $then.';
  }
  return err.status == null ? sentence('${err.message}: $stays') : whyNot(err);
}

/// Why a hub did not give something, or did not do it, for a bar over what was read before and for the foot of
/// the screen: "The hub is not answering", or what the hub said, as it said it.
String whyNot(ApiException err) => _hubsWords(err) ?? (_noAnswer(err) ? err.message : because(err));

/// The same as a sentence of its own, which says whose words the hub's are: "The hub is not answering.", "The
/// hub said: At most 92 days at a time."
String because(ApiException err) {
  if (_hubsWords(err) case final words?) return sentence('The hub said: $words');
  if (_noAnswer(err)) return sentence(err.message);
  // (an answer the app cannot read, a call the hub does not know, and one it could not read itself)
  if (err.message == hubUnreadable || _noSuchCall(err) || err.said is List) {
    return 'The hub and this app may be of different versions.';
  }
  // (a word of the program's: it helps whoever is asked about it, and nobody else)
  return err.word == null ? 'The hub refused.' : 'The hub refused (${err.word}).';
}

/// Whether [err] is said as [had] was, which stands on the screen: a screen that reads every second is not drawn
/// again for a failure it says already.
bool sameWhy(ApiException? had, ApiException err) => had != null && whyNot(had) == whyNot(err);

/// Nothing came back that is about the call: the words are the app's own ([ApiException.message]).
bool _noAnswer(ApiException err) => err.status == null || err.unsure;

/// The sentence a hub refused with, or the line of text that was all it said ("no such item").
String? _hubsWords(ApiException err) => switch (err.detail?['message'] ?? err.said) {
  final String words when !_noSuchCall(err) => words,
  _ => null,
};

/// A hub that knows no such call at all: one from before it. The two lines are the web framework's; what the hub
/// itself does not find it says in words of its own.
bool _noSuchCall(ApiException err) =>
    err.word == null &&
    (err.status == 404 || err.status == 405) &&
    (err.said is! String || const ['Not Found', 'Method Not Allowed'].contains(err.said));

/// What is said on a page that stands on a manager's PIN once the hour is over for which that holds. What to open
/// again for a new one comes after it.
const hourOver = "The manager's hour here is over";

/// The same on a page that has a button for a new PIN itself (Today).
const pinHourOver = 'The hour of this PIN is over';

/// Why something a hub was asked for is not there ([unread]). Two that say the same are the same: a screen that asks at
/// a pace is not drawn again for a failure it says already.
@immutable
class Unread {
  const Unread(this.words, {String? why, this.older = false, this.lost = false}) : why = why ?? words;

  /// For the middle of the page: what could not be read, and why.
  final String words;

  /// Why alone, for the page's bar while what was read before still stands under it.
  final String why;

  /// The hub answered, and is from before the page was built.
  final bool older;

  /// Nothing answered: it was lost on its way, and is asked for again by itself (`AsksAgain`).
  final bool lost;

  @override
  bool operator ==(Object other) =>
      other is Unread && (other.words, other.why, other.older, other.lost) == (words, why, older, lost);

  @override
  int get hashCode => Object.hash(words, why, older, lost);
}

/// What a page says when a hub did not give it. [what] names it: "The sales report".
///
/// [hour]: the page stands on a manager's PIN, which holds for an hour; this is what to open again for a new one
/// ("Location"). [older]: what to say of a hub from before the page, which answers 404 with no word of its own;
/// null where every hub has it. [said]: the bar says that no hub answers ([notRead]).
Unread unread(ApiException err, String what, {String? hour, String? older, bool said = false}) => switch (err.status) {
  401 || 403 when hour != null => Unread('$hourOver: go back and open $hour again.'),
  404 when older != null && _noSuchCall(err) => Unread(older, older: true),
  _ => Unread(
    notRead(err, what, said: said),
    why: whyNot(err),
    lost: err.away,
  ),
};
