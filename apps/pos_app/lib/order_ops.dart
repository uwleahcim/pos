/// The operations a screen says to the hub one at a time, each put together in one place.
///
/// An operation is a kind and what it carries ([Op]). The hub declares what each kind may carry
/// (docs/operations.md), and test/order_ops_test.dart holds every one made here to that. A screen asks for an
/// operation by what it is for and spells none of its keys: test/screens_build_no_operation_test.dart reads
/// the screens for one that does.
///
/// Four more files make operations, each for one thing: line_ops.dart changes a line of a check, moves.dart
/// takes a check to another table, split.dart parts it, and kitchen_screen.dart marks dishes made.
library;

import 'allergies.dart';
import 'bag.dart';
import 'bags.dart';
import 'kitchen_word.dart';
import 'line_ops.dart' show Op;
import 'order_fields.dart';
import 'pricing.dart' show DiscountSaid;
import 'takeout.dart' show PayChoice;
import 'voids.dart' show VoidWord;

export 'line_ops.dart' show Op;

/// Who did it, as an operation that names them carries it: nothing of whoever is not known.
Map<String, dynamic> _who(String? by, String? byId) => {'by': ?by, 'by_id': ?byId};

// --- the order itself ----------------------------------------------------------------------------------------------

/// A new order, with the fields it is [opened] with (lib/order_fields.dart). Whose it is where that is known, and who opened it
/// where it was opened for somebody else. [free] is the screen's word that it is opened by a tap on a table
/// its map showed free: the hub opens no second check for a table another screen has opened since, and says
/// which check the table has (docs/one-tap-one-check.md). Nothing is said of it otherwise.
Op createOp(Changed opened, {String? server, String? serverId, String? by, String? byId, bool free = false}) => (
  'create',
  {...opened.carried, 'server': ?server, 'server_id': ?serverId, ..._who(by, byId), if (free) 'free': true},
);

/// The check is closed (docs/voids.md, "Closing a check with money owed"). [nothingDue] is what this screen
/// shows, a payment sent with the close counted: the hub keeps the check open where it knows of money owed.
/// One nobody paid says why instead, by a [reason] of the location's, who closed it and the manager's
/// [approval]. A to-go order handed over, whose money was asked about then, says neither.
Op closeOp({bool nothingDue = false, String? reason, String? by, String? byId, String? approval}) =>
    ('close', {if (nothingDue) 'nothing_due': true, 'reason': ?reason, ..._who(by, byId), 'approval': ?approval});

/// A closed check is opened again, with the manager's [approval] where the hub asks for one.
Op reopenOp({String? by, String? byId, String? approval}) =>
    ('reopen', {'by': ?by, 'by_id': ?byId, 'approval': ?approval});

// --- its fields ----------------------------------------------------------------------------------------------------

/// The fields of an order that [changed] (lib/order_fields.dart), and who changed them.
Op fieldsOp(Changed changed, {String? by, String? byId}) => ('set_field', {...changed.carried, ..._who(by, byId)});

/// How many guests sit at the table, and how many of them nobody counted ([guessed]): the seats of a table that
/// was opened with a tap, where another party or table joins it.
Op guestsOp(int guests, {int guessed = 0, String? by, String? byId}) =>
    ('set_field', {'guests': guests, if (guessed > 0) 'guests_guessed': guessed, ..._who(by, byId)});

/// The check is [server]'s from now on.
Op serverOp({required String server, required String serverId, String? by, String? byId}) =>
    ('set_field', {'server': server, 'server_id': serverId, ..._who(by, byId)});

/// A tab sits down at [table] as a check of its own: with how many guests where they are counted, how many
/// of them nobody counted ([guessed]), and whose the check is where both the name and the person are known.
Op seatOp({
  required String table,
  int? guests,
  int guessed = 0,
  String? server,
  String? serverId,
  String? by,
  String? byId,
}) => (
  'set_field',
  {
    'table': table,
    'guests': ?guests,
    if (guessed > 0) 'guests_guessed': guessed,
    if (server != null && serverId != null) ...{'server': server, 'server_id': serverId},
    ..._who(by, byId),
  },
);

/// What goes in the bag of a to-go order, as it was answered.
Op bagOp(List<BagItem> answer, {String? by, String? byId}) =>
    ('set_field', {'bag': bagField(answer), ..._who(by, byId)});

/// What the bags of a to-go order are called, by their numbers.
Op bagNamesOp(Map<int, String> names) => ('set_field', {bagNamesField: bagNamesToField(names)});

/// A big order's time, settled as it is first sent: how long it was quoted, and when it is promised for
/// where the customer named no time ([promisedAt] null says nothing of it).
Op quoteOp({required int quotedMinutes, int? promisedAt}) =>
    ('set_field', {'quoted_minutes': quotedMinutes, 'promised_at': ?promisedAt});

/// The check is exempt from sales tax: who it is for, the number of their certificate, and the manager's
/// [approval] (docs/tax-exempt.md).
Op taxExemptOp({
  required String organisation,
  required String certificate,
  required String approval,
  String? by,
  String? byId,
}) => (
  'set_field',
  {
    'tax_exempt': {'organisation': organisation, 'certificate': certificate},
    'approval': approval,
    ..._who(by, byId),
  },
);

/// The sales tax is charged on the check again.
Op taxedAgainOp({String? by, String? byId}) => ('set_field', {'tax_exempt': null, ..._who(by, byId)});

// --- its dishes ----------------------------------------------------------------------------------------------------

/// A dish rung in: its own id, what it is called and how many; the seat (on a to-go order, the bag) and the
/// course it goes to; who rang it in; and what the menu was asked for it ([request]). [replaces] names the
/// line it takes the place of where a dish's choices were changed, [wentWith] the dish it was suggested with,
/// and [checks] the checks of a split table it is paid on, where it was put on them by hand.
Op addLineOp({
  required String lineId,
  required String item,
  required int qty,
  required Map<String, dynamic> request,
  int? seat,
  String? course,
  String? replaces,
  String? by,
  String? byId,
  String note = '',
  String? wentWith,
  List<int>? checks,
}) => (
  'add_line',
  {
    'line_id': lineId,
    'item': item,
    'qty': qty,
    'seat': ?seat,
    'course': ?course,
    'replaces': ?replaces,
    ..._who(by, byId),
    if (note.isNotEmpty) 'note': note,
    'request': request,
    'went_with': ?wentWith,
    'checks': ?checks,
  },
);

/// The [course] goes to the kitchen (`*`: everything that has not gone).
Op fireOp(String course) => ('fire', {'course': course});

/// A dish is kept back from the next fire, or let go again.
Op holdOp(String lineId, {required bool on, String? by, String? byId}) =>
    ('set_line', {'line_id': lineId, 'on_hold': on, ..._who(by, byId)});

/// A dish of a to-go order goes in [bag] (null: in none).
Op lineBagOp(String lineId, int? bag) => ('set_line', {'line_id': lineId, 'seat': bag});

/// A dish of a table's check goes to [seat] (null: to the table, for everyone), and who put it there.
Op lineSeatOp(String lineId, int? seat, {String? by, String? byId}) =>
    ('set_line', {'line_id': lineId, 'seat': seat, ..._who(by, byId)});

/// A dish whose choices were changed comes off, with the [word] its void carries (the reason picked, who is
/// voiding, the manager's approval; nothing for a dish the kitchen was not sent). The dish that takes its
/// place is an [addLineOp] in the same batch.
Op voidChangedOp(String lineId, [VoidWord word = const VoidWord.none()]) =>
    ('void_line', {'line_id': lineId, 'reason': 'changed', ...word.toOp()});

/// The server carried these dishes to the table: the word the pass says at its own screen. [back] takes it
/// back.
Op wentOutOp(List<String> lineIds, {bool back = false, String? by, String? byId}) =>
    ('done', {'station': passStation, 'line_ids': lineIds, if (back) 'done': false, ..._who(by, byId)});

/// An allergy told, changed or taken off, for the table or for one seat.
Op allergyOp(Allergy told, {String? by, String? byId}) => ('allergy', told.toOp(by: by, byId: byId));

// --- its money -----------------------------------------------------------------------------------------------------

/// The payment [choice] makes, of what it says was taken: the whole of [due] where it names no amount. Only
/// a choice that takes money makes one.
Op payOp(PayChoice choice, {required String paymentId, required String due, String? by}) {
  assert(choice.takesMoney, 'a choice that takes no money makes no payment');
  return (
    'pay',
    {
      'payment_id': paymentId,
      'method': choice.method,
      'amount': choice.amount ?? due,
      'tendered': ?choice.tendered,
      if (choice.note.isNotEmpty) 'note': choice.note,
      'check': ?choice.check,
      'by': ?by,
    },
  );
}

/// A discount chosen from the sheet or the comp menu, as it says itself ([said]), under its own [id], with
/// who put it on and the manager's [approval] where its reason needs one.
Op discountOp(DiscountSaid said, {required String id, String? appliedBy, String? approval}) =>
    ('discount', {'discount_id': id, ...said.toOp(), 'applied_by': ?appliedBy, 'approval': ?approval});

/// A charge of the location's list ([code]) put on the check, under its own [id].
Op chargeOp(String code, {required String id, String? appliedBy, String? approval}) =>
    ('charge', {'charge_id': id, 'code': code, 'applied_by': ?appliedBy, 'approval': ?approval});

/// Points spent on the check (docs/points.md).
Op pointsOp({required String discountId, required int points, String? appliedBy, String? approval}) => (
  'discount',
  {'discount_id': discountId, 'reason': 'points', 'points': points, 'applied_by': ?appliedBy, 'approval': ?approval},
);

/// A dish for points ("A free dish for points" in the same guide): which [reward], and which dish.
Op rewardOp({
  required String discountId,
  required String reward,
  required String lineId,
  String? appliedBy,
  String? approval,
}) => (
  'discount',
  {
    'discount_id': discountId,
    'reason': 'points',
    'reward': reward,
    'line_id': lineId,
    'applied_by': ?appliedBy,
    'approval': ?approval,
  },
);

/// A discount comes off.
Op removeDiscountOp(String discountId) => ('remove_discount', {'discount_id': discountId});

/// A charge comes off, with the manager's [approval] where the rules ask for one.
Op removeChargeOp(String chargeId, {String? approval}) =>
    ('remove_charge', {'charge_id': chargeId, 'approval': ?approval});
