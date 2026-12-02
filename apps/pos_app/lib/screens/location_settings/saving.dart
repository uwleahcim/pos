part of '../location_settings_screen.dart';

/// The one Save of the screen (what waits for it: `waiting.dart`).
mixin _LocationSaving
    on _LocationSettingsCore, _LocationWaiting, _LocationCourses, _LocationDeskPhones, _LocationFaces, _LocationToGo {
  List<SaveProblem> _problems = const []; // why the last Save did not keep a part

  /// The one Save of the screen: every part that waits is sent to the hub, each by itself. What cannot be
  /// sent as it stands is said first and nothing is sent; what the hub refuses is said with the part's
  /// name, and that part keeps waiting while the others are kept.
  Future<void> _save() async {
    if (_saving) return;
    final waiting = _waiting;
    final unfit = <SaveProblem>[
      if (waiting.contains(_coursesPart) && _rows.any((r) => r.name.isEmpty))
        (about: _coursesPart, text: 'Every course needs a name.')
      else if (waiting.contains(_coursesPart) && _enabled && _rows.isEmpty)
        (about: _coursesPart, text: 'Coursing needs at least one course, or turn it off.'),
      if (waiting.contains(_phonesPart) && _phones.any((p) => p.link.extension.isEmpty || p.link.device.isEmpty))
        (about: _phonesPart, text: 'Every phone needs its extension and the name of its screen.'),
    ];
    if (unfit.isNotEmpty || waiting.isEmpty) {
      setState(() => _problems = unfit);
      return;
    }
    setState(() {
      _saving = true;
      _problems = const [];
    });
    final kept = <String>[];
    final refused = <SaveProblem>[];
    // One part: sent, and the screen made to stand as the hub answered. False once the screen is gone.
    Future<bool> send<T>(String part, Future<T> Function() ask, void Function(T answer) stand) async {
      if (!waiting.contains(part)) return true;
      try {
        final answer = await ask();
        if (!mounted) return false;
        setState(() => stand(answer));
        kept.add(part);
      } on ApiException catch (err) {
        if (!mounted) return false;
        refused.add((about: part, text: err.detail?['message'] as String? ?? err.message));
      }
      return true;
    }

    final api = widget.api;
    final token = widget.token;
    final all =
        await send(_pinAutoPart, () => api.savePinAuto(token, on: _pinAutoDraft!), (saved) {
          _pinAuto = saved;
          _pinAutoDraft = null;
        }) &&
        await send(_previewsPart, () => api.saveTextPreviews(token, _previewsDraft!), (saved) {
          _previews = saved;
          _previewsDraft = null;
        }) &&
        await send(_coursesPart, () => api.saveCoursing(token, _coursingEdited), _apply) &&
        await send(_seatsPart, () => api.saveSeats(token, enabled: _seatsDraft!), (saved) {
          _seats = saved;
          _seatsDraft = null;
        }) &&
        await send(
          _shipdayPart,
          // only the switch that was turned is sent: the hub keeps the other as it stands
          () => api.saveShipdaySetting(
            token,
            movesChecks: _shipdayMovesWaits ? _shipdayMovesDraft : null,
            tellsReady: _shipdayTellsWaits ? _shipdayTellsDraft : null,
          ),
          (saved) {
            _shipdayMoves = saved.movesChecks;
            _shipdayTells = saved.tellsReady ?? _shipdayTells;
            _shipdayMovesDraft = _shipdayTellsDraft = null;
            if (saved.sends) _shipdayPickup = saved;
          },
        ) &&
        await send(_clockPart, () => api.saveClockSetting(token, _clockDraft!), (saved) {
          _clock = saved;
          _clockDraft = null;
        }) &&
        await send(_ticketsPart, () => api.saveTicketWords(token, _ticketWordsDraft!), (saved) {
          _ticketWords = saved;
          _ticketWordsDraft = null;
        }) &&
        await send(
          _phonesPart,
          () => api.saveDeskPhones(token, DeskPhoneLinks([for (final phone in _phones) phone.link])),
          _applyPhones,
        ) &&
        await send(
          _facePart,
          () async {
            final on = await api.saveFaceSetting(token, enabled: _faceDraft!);
            return (on, await api.faceStatus());
          },
          (answer) {
            _faceEnabled = answer.$1;
            _faceStatus = answer.$2;
            _faceDraft = null;
          },
        ) &&
        await send(_handsFreePart, () => api.saveHandsFree(token, _handsFreeDraft!), (saved) {
          _handsFree = saved;
          _handsFreeDraft = null;
        });
    if (!all || !mounted) return;
    setState(() {
      _saving = false;
      _problems = refused;
    });
    if (kept.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${_named(kept)} saved')));
    }
  }
}
