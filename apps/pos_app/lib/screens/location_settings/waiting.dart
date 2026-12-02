part of '../location_settings_screen.dart';

// What this screen sets itself, by the names the Save bar calls it. Each waits once it stands differently
// on the screen than the hub has it, and stops waiting when it is put back as it was.

const _pinAutoPart = 'Auto-confirm';
const _previewsPart = 'Links in texts';
const _coursesPart = 'Courses';
const _seatsPart = 'Guests';
const _shipdayPart = 'Shipday';
const _clockPart = 'Time clock';
const _ticketsPart = 'Tickets';
const _phonesPart = 'Desk phones';
const _facePart = 'Face sign-in';
const _handsFreePart = 'Hands-free switching';

/// What waits to be saved: for each part the screen sets itself, whether it stands differently on the
/// screen than the hub has it, and all of them by name for the Save bar ([_waiting]). The Save itself is
/// in `saving.dart`.
mixin _LocationWaiting on _LocationSettingsCore {
  String _shown = ''; // the parts the Save bar was last built for, to tell a letter that changes them

  bool get _coursesWait {
    final kept = _coursing;
    if (kept == null) return false;
    if (_enabled != kept.enabled || _rows.length != kept.courses.length) return true;
    for (final (i, row) in _rows.indexed) {
      if (row.id != kept.courses[i].id || row.name != kept.courses[i].name) return true;
    }
    return _defaultKey != kept.defaultCourse;
  }

  bool get _phonesWait {
    final kept = _phonesKept.links;
    if (_phones.length != kept.length) return true;
    for (final (i, phone) in _phones.indexed) {
      final link = phone.link;
      if (link.extension != kept[i].extension || link.device != kept[i].device) return true;
    }
    return false;
  }

  bool get _pinAutoWaits => _pinAutoDraft != null && _pinAuto != null && _pinAutoDraft != _pinAuto;
  bool get _previewsWait => _previewsDraft != null && _previews != null && _previewsDraft != _previews;
  bool get _seatsWait => _seatsDraft != null && _seats != null && _seatsDraft != _seats;
  bool get _shipdayMovesWaits =>
      _shipdayMovesDraft != null && _shipdayMoves != null && _shipdayMovesDraft != _shipdayMoves;
  bool get _shipdayTellsWaits =>
      _shipdayTellsDraft != null && _shipdayTells != null && _shipdayTellsDraft != _shipdayTells;
  bool get _shipdayWaits => _shipdayMovesWaits || _shipdayTellsWaits;
  bool get _clockWaits => _clockDraft != null && _clock != null && _clockDraft != _clock;
  bool get _ticketsWait => _ticketWordsDraft != null && _ticketWords != null && _ticketWordsDraft != _ticketWords;
  bool get _faceWaits => _faceDraft != null && _faceDraft != _faceEnabled;
  bool get _handsFreeWaits => _handsFreeDraft != null && _handsFree != null && _handsFreeDraft != _handsFree;

  /// The parts that wait to be saved, in the order they stand on the screen.
  List<String> get _waiting => [
    if (_pinAutoWaits) _pinAutoPart,
    if (_previewsWait) _previewsPart,
    if (_coursesWait) _coursesPart,
    if (_seatsWait) _seatsPart,
    if (_shipdayWaits) _shipdayPart,
    if (_clockWaits) _clockPart,
    if (_ticketsWait) _ticketsPart,
    if (_phonesWait) _phonesPart,
    if (_faceWaits) _facePart,
    if (_handsFreeWaits) _handsFreePart,
  ];

  /// A letter was typed in a course's name or a desk phone's row: the Save bar follows when that makes a
  /// part wait, or stop waiting. (Not a rebuild a letter.)
  void _typed() {
    if (mounted && _waiting.join('|') != _shown) setState(() {});
  }
}

/// "Courses, desk phones and face sign-in": parts by name in a sentence, the first as it is written.
String _named(List<String> parts) => inSentence([...parts.take(1), for (final part in parts.skip(1)) _small(part)]);

/// A part's name inside a sentence: in small letters, but for a name that is somebody's own.
String _small(String words) => words.toLowerCase().replaceAll('shipday', 'Shipday');
