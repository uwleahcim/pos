import 'dart:async';

import 'live.dart';
import 'menu.dart';

/// The dishes' sizes and choices this screen has read since the menu last changed, kept for as long as the
/// app runs: a dish tapped once opens at the next tap with nothing asked of the hub, on whichever check.
///
/// (The menu panel kept these for itself, and a panel lives as long as one check is open: the first tap of
/// each dish on every check waited for the hub.)
///
/// Only while the hub's feed is live, since it is the feed that says when the menu changed (a save, an 86 of
/// a size or of a choice): whatever was kept goes at that word, and when the feed drops or comes back. While
/// the feed is not live nothing is kept and nothing handed out, and a screen asks as it always did.
class ItemsSeen {
  ItemsSeen(this._feed) {
    _feed.addListener(_onFeed);
    _changes = _feed.changes.listen((change) {
      if (change.menu || change.everything) _seen.clear();
    });
  }

  final LiveFeed _feed;
  late final StreamSubscription<LiveChange> _changes;
  final _seen = <String, ItemDetail>{};

  void _onFeed() {
    if (!_feed.isLive) _seen.clear();
  }

  static String _key(String itemId, String? entryId, String locale) => '$locale:${entryId ?? ''}:$itemId';

  /// The dish as it was read since the menu last changed, or null: then it is to be asked for.
  ItemDetail? of(String itemId, {String? entryId, String locale = 'en'}) =>
      _feed.isLive ? _seen[_key(itemId, entryId, locale)] : null;

  /// The hub just answered with this dish.
  void keep(String itemId, ItemDetail detail, {String? entryId, String locale = 'en'}) {
    if (_feed.isLive) _seen[_key(itemId, entryId, locale)] = detail;
  }

  void dispose() {
    _feed.removeListener(_onFeed);
    unawaited(_changes.cancel());
  }
}
