import 'package:material_ui/material_ui.dart';

import '../address_list.dart';
import '../address_parts.dart';
import '../clock.dart';
import '../delivery_fee.dart';
import '../takeout.dart';
import 'address_fields.dart';
import 'fee_lookup.dart';
import 'fee_picker.dart';

/// The day and the time an order is for (docs/catering.md): today, tomorrow or any later day off a
/// calendar, and the time. Chips that wrap, so the row fits a phone at any size of type.
class WhenPicker extends StatelessWidget {
  const WhenPicker({super.key, required this.day, required this.time, required this.onDay, required this.onTime});

  /// The day picked (its date alone counts).
  final DateTime day;
  final TimeOfDay? time;
  final ValueChanged<DateTime> onDay;
  final ValueChanged<TimeOfDay> onTime;

  /// How far ahead an order can be taken.
  static const ahead = Duration(days: 366);

  static DateTime dateOf(DateTime at) => DateTime(at.year, at.month, at.day);

  /// [day] at [time], on the terminal's clock.
  static DateTime at(DateTime day, TimeOfDay time) => DateTime(day.year, day.month, day.day, time.hour, time.minute);

  @override
  Widget build(BuildContext context) {
    final today = dateOf(DateTime.now());
    final tomorrow = dateOf(today.add(const Duration(days: 1, hours: 6))); // an hour's change of clock aside
    final picked = dateOf(day);
    final other = picked != today && picked != tomorrow;
    Future<void> pickDay() async {
      final to = await showDatePicker(
        context: context,
        initialDate: picked.isBefore(today) ? today : picked,
        firstDate: today,
        lastDate: today.add(ahead),
        helpText: 'The day it is for',
      );
      if (to != null) onDay(dateOf(to));
    }

    Future<void> pickTime() async {
      final to = await showTimePicker(context: context, initialTime: time ?? TimeOfDay.now());
      if (to != null) onTime(to);
    }

    return Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ChoiceChip(
          key: const ValueKey('day:today'),
          label: const Text('Today'),
          selected: picked == today,
          onSelected: (_) => onDay(today),
        ),
        ChoiceChip(
          key: const ValueKey('day:tomorrow'),
          label: const Text('Tomorrow'),
          selected: picked == tomorrow,
          onSelected: (_) => onDay(tomorrow),
        ),
        ChoiceChip(
          key: const ValueKey('day:other'),
          avatar: other ? null : const Icon(Icons.calendar_month_outlined, size: 18),
          label: Text(other ? dayName(picked) : 'Another day'),
          selected: other,
          onSelected: (_) => pickDay(),
        ),
        OutlinedButton.icon(
          key: const ValueKey('takeout-time'),
          onPressed: pickTime,
          icon: const Icon(Icons.schedule),
          label: Text(time == null ? 'Time' : hourWords(time!.hour, time!.minute)),
        ),
      ],
    );
  }
}

/// Whether an order is picked up or delivered: a button each, the one picked lit.
class HandoverChips extends StatelessWidget {
  const HandoverChips({super.key, required this.handover, required this.onHandover});

  final String handover;
  final ValueChanged<String> onHandover;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 4,
    children: [
      for (final way in handovers)
        ChoiceChip(
          key: ValueKey('handover:$way'),
          label: Text(handoverLabel(way)),
          selected: handover == way,
          onSelected: (_) => onHandover(way),
        ),
    ],
  );
}

/// How a to-go order leaves, on its form: for a delivery the address, in its parts ([AddressFields]), and a note
/// for the driver (docs/delivery.md). Whether it is delivered is asked over these, beside the language of its
/// papers ([HandoverChips]); a catering order ([guests] given) asks it here, beside how many guests it has, and
/// its note is for the kitchen or the driver about its event (docs/catering.md). Where the location charges for
/// delivery ([fees]), a delivery also picks what it costs, under the note.
class EventFields extends StatelessWidget {
  const EventFields({
    super.key,
    this.guests,
    required this.address,
    required this.note,
    required this.handover,
    required this.onHandover,
    this.onChanged,
    this.fees,
    this.fee,
    this.feeTaken,
    this.onFee,
    this.asker,
    this.onAddressDone,
    this.onAddressChosen,
    this.onLookUp,
    this.addresses,
    this.wholeAddress,
  });

  /// The guests of a catering order's event; null on any other order.
  final TextEditingController? guests;

  /// The address on one line, as the order carries it. The form shows it in its parts, each in a box of
  /// its own, and those boxes keep this line.
  final TextEditingController address;
  final TextEditingController note;
  final String handover;
  final ValueChanged<String> onHandover;

  /// Something was typed.
  final VoidCallback? onChanged;

  /// What a delivery costs here; null where no fee is charged, or the hub knows of none.
  final DeliveryFees? fees;

  /// The fee picked on this form (a [FeePick]); null while nobody picked.
  final String? fee;

  /// The fee the order already carries, on a form that changes an order.
  final OrderFee? feeTaken;
  final ValueChanged<String>? onFee;

  /// Where the hub looks the distance up: [onAddressDone] when the address is done being typed (Enter, or
  /// the box is left), [onAddressChosen] when it was chosen off the list of addresses (then the fee for
  /// its distance is picked whatever was picked before; null: as [onAddressDone]), [onLookUp] when
  /// somebody asks for the distance by hand.
  final DistanceAsker? asker;
  final VoidCallback? onAddressDone;
  final VoidCallback? onAddressChosen;
  final LookUp? onLookUp;

  /// How the hub is asked what the letters typed in the address could become (`PosApi.suggestAddresses`):
  /// the list under the street. Null where there is none.
  final AddressSource? addresses;

  /// How the hub is asked for the parts a tapped line of that list left out (`PosApi.wholeAddress`); null
  /// where it is not asked.
  final AddressWhole? wholeAddress;

  /// What the boxes hold, as an order carries it. With no [guests] box it is no catering order: the note is
  /// the driver's, and an order the customer comes for has none.
  static EventDetails read({
    TextEditingController? guests,
    required TextEditingController address,
    required TextEditingController note,
    required String handover,
  }) {
    final n = int.tryParse(guests?.text.trim() ?? '');
    return EventDetails(
      guests: n != null && n > 0 ? n : null,
      handover: handover,
      address: oneLine(address.text),
      note: guests == null && handover != 'delivery' ? '' : oneLine(note.text),
    );
  }

  @override
  Widget build(BuildContext context) {
    final guests = this.guests;
    final catering = guests != null;
    return Column(
      key: ValueKey(catering ? 'event-fields' : 'delivery-fields'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (guests != null)
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 110,
                child: TextField(
                  key: const ValueKey('event-guests'),
                  controller: guests,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Guests', isDense: true),
                  onChanged: (_) => onChanged?.call(),
                ),
              ),
              HandoverChips(handover: handover, onHandover: onHandover),
            ],
          ),
        if (handover == 'delivery') ...[
          const SizedBox(height: 8),
          AddressFields(
            address: address,
            source: addresses,
            whole: wholeAddress,
            // nearly every delivery stays in the restaurant's own state
            homeState: AddressParts.stateOf(fees?.origin ?? ''),
            onChanged: onChanged,
            onDone: onAddressDone,
            onChosen: onAddressChosen,
            onLeft: () {
              // a form that is closing takes the focus away too: that is nobody done with the address
              if (context.mounted && (ModalRoute.of(context)?.isCurrent ?? true)) onAddressDone?.call();
            },
          ),
        ],
        if (catering || handover == 'delivery') ...[
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('event-note'),
            controller: note,
            maxLength: eventTextMax,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: catering ? 'Note for the event' : 'Note for the driver',
              hintText: catering ? 'e.g. set up by 11:30, side door' : 'e.g. ring twice, side door',
              prefixIcon: Icon(catering ? Icons.event_note_outlined : Icons.delivery_dining_outlined),
              counterText: '',
            ),
            onChanged: (_) => onChanged?.call(),
          ),
        ],
        if (handover == 'delivery' && onFee != null && FeePicker.shown(fees, feeTaken)) ...[
          const SizedBox(height: 10),
          FeePicker(
            fees: fees,
            pick: fee,
            taken: feeTaken,
            onPick: onFee!,
            asker: asker,
            address: address.text,
            onLookUp: onLookUp,
          ),
        ],
      ],
    );
  }
}
