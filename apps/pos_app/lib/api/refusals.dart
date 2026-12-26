part of '../api.dart';

// The words of the hub's refusals that the app tells apart by name (docs/refusals.md, "The app's side").
//
// A call the hub turns away is answered with one word under `detail.error` ([ApiException.word]), and the
// hub lists every word it says (`backend/src/pos/api/refusals.py`). An operation it does not take, in a
// batch that went well, says one too, under `error` of its entry of `refused`. Most refusals the app shows
// in the hub's own words. For the ones below it does something of its own: other words on the screen,
// another call, or nothing at all. Each such word is written once, here, and matched by this name.
//
// `test/refusals_test.dart` holds each name to the hub's list as the hub's tests write it out
// (`test/refusals.json`): a word the hub stops saying or says with another status fails there. A word the
// app starts to match is written here first.

/// A word the hub refuses with, by the name the app has for it.
abstract final class Refusal {
  /// The time clock: this person is on the clock already.
  static const alreadyIn = 'already_in';

  /// A text: one of its files is empty, or did not arrive whole.
  static const badFile = 'bad_file';

  /// A text: one of its pictures is no JPEG, PNG or GIF.
  static const badPicture = 'bad_picture';

  /// The hub is busy with other files just now: whoever asked may ask again.
  static const busy = 'busy';

  /// An operation's time is too far from the hub's: this device's clock is off.
  static const clockDrift = 'clock_drift';

  /// A sign-in with a PIN from the guide, at a hub that takes none of those.
  static const demoPin = 'demo_pin';

  /// A call's recording: the phone server no longer has it.
  static const gone = 'gone';

  /// The time clock: a correction that changes nothing.
  static const noChange = 'no_change';

  /// The guest list: no visit from this number.
  static const noGuest = 'no_guest';

  /// A text: not a number a text can go to.
  static const noNumber = 'no_number';

  /// A text: the hub has no account to send it with.
  static const noService = 'no_service';

  /// The prices that changed: the save is not among the ones the hub lists any more.
  static const noSuchSave = 'no_such_save';

  /// Prices kept for a day: the set was taken back, or never was.
  static const noSuchSet = 'no_such_set';

  /// A text with pictures or files: the hub has no way in from the internet for them to be fetched by.
  static const noWay = 'no_way';

  /// A sign-in from a screen with no key of its own, at a hub that takes enrolled screens only.
  static const notEnrolled = 'not_enrolled';

  /// The time clock: this person is not on the clock.
  static const notIn = 'not_in';

  /// The time clock: this person is not on a break.
  static const notOnBreak = 'not_on_break';

  /// A hub whose order log takes no write just now, while it answers what is read (docs/hub-reliability.md,
  /// "A write that is held up"): nothing of the call was kept, and it is sent again.
  static const notWritten = 'not_written';

  /// The time clock is off at this location.
  static const off = 'off';

  /// The time clock: this person is on a break already.
  static const onBreak = 'on_break';

  /// A hub that is standing by: it takes nothing but reads.
  static const readOnly = 'read_only';

  /// The time clock: a correction with no reason given.
  static const reasonNeeded = 'reason_needed';

  /// A sign-in from a screen whose key ran out.
  static const screenExpired = 'screen_expired';

  /// A sign-in from a screen whose key a manager took back.
  static const screenRevoked = 'screen_revoked';

  /// A text to a customer who answered STOP.
  static const stopped = 'stopped';

  /// A check opened by a tap on a table that has an open check already: an operation refused in a batch
  /// that went well (an entry of `refused`), which names the check the table has.
  static const tableTaken = 'table_taken';

  /// A text: its pictures are too big together.
  static const tooBig = 'too_big';

  /// A text: too long for one.
  static const tooLong = 'too_long';

  /// A text: more pictures than one carries.
  static const tooMany = 'too_many';

  /// A check's history or its calls: the hub has no such check.
  static const unknownId = 'unknown_id';

  /// A delivery: the hub has no such check.
  static const unknownOrder = 'unknown_order';

  /// The hub does not know who is signed in.
  static const unknownStaff = 'unknown_staff';
}
