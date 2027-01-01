import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../party_text.dart';
import '../waitlist.dart';
import 'bar_note.dart' show wordsWide;
import 'compact.dart';
import 'say.dart';
import 'texts_screen.dart';

/// What the waitlist shows of the texts with a party (docs/waitlist.md, "A text when the table is ready"):
/// the button at its row's end, what stands beside its name, the line on the opened party, and the message
/// with the way back.

/// A waiting party's name, and beside it in small type what became of the text that its table is ready, or
/// what the guest wrote ([PartyText.beside]): in as many words as the row has room for.
///
/// All of it is one line, as high as the name alone: a text that was delivered and a guest who answers come
/// by themselves, and move nothing on the list (docs/nothing-shifts.md). The name stands first and whole;
/// beside a long one on a phone only the button says that the guest was texted.
class PartyName extends StatelessWidget {
  const PartyName({super.key, required this.name, this.text, required this.nowMs});

  final String name;
  final PartyText? text;
  final int nowMs;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = theme.textTheme.titleMedium;
    final alone = Text(name, style: style, maxLines: 1, overflow: TextOverflow.ellipsis);
    final text = this.text;
    final forms = text?.beside(nowMs) ?? const <String>[];
    if (text == null || forms.isEmpty) return alone;
    final said = theme.textTheme.bodySmall?.copyWith(
      // in the colour a call by voice is said in; red for a guest who was not told
      color: text.stopped
          ? scheme.onSurfaceVariant
          : text.wrote == null && text.failed
          ? scheme.error
          : scheme.primary,
      fontWeight: FontWeight.w600,
    );
    return LayoutBuilder(
      builder: (context, box) {
        // (and a hair, for a width that does not come out whole)
        final room = box.maxWidth - wordsWide(context, name, style) - 1;
        bool fits(String words) => wordsWide(context, '  $words', said) <= room;
        final words = forms.where(fits).firstOrNull;
        // only a guest's own words are cut where the row ends, unless hardly one of them would be seen
        if (words == null && (text.stopped || text.wrote == null || !fits('text sent'))) return alone;
        return Text.rich(
          TextSpan(
            text: name,
            children: [TextSpan(text: '  ${words ?? forms.last}', style: said)],
          ),
          style: style,
          // whatever letters a guest writes in, the line is as high as the name's
          strutStyle: style == null ? null : StrutStyle.fromTextStyle(style, forceStrutHeight: true),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        );
      },
    );
  }
}

/// The button of a waiting party's row that tells the guest by text that the table is ready. One tap sends
/// it; from then on the button is lit and opens the conversation. The guest's texts nobody has read stand on
/// it as a count, and it opens them before it tells anybody anything.
///
/// It is as wide whichever of the two it does, so that what comes by itself does not move the row: with its
/// words where there is room, its sign alone on a phone. Just after it turned from one to the other it takes
/// no tap: the second of a quick two was meant for what stood there before.
class PartyTextButton extends StatefulWidget {
  const PartyTextButton({
    super.key,
    required this.name,
    required this.text,
    required this.onReady,
    required this.onTexts,
  });

  static const ready = 'Table ready';
  static const texts = 'Texts';

  /// The party's, for what the button says it does.
  final String name;
  final PartyText text;

  /// Sends the text, and opens the conversation. Null while the list is busy with the party.
  final VoidCallback? onReady;
  final VoidCallback? onTexts;

  @override
  State<PartyTextButton> createState() => _PartyTextButtonState();
}

class _PartyTextButtonState extends State<PartyTextButton> {
  static const _settles = Duration(milliseconds: 400);
  Timer? _turned; // runs just after the button turned from telling the guest to opening their texts, or back

  @override
  void didUpdateWidget(PartyTextButton old) {
    super.didUpdateWidget(old);
    if (old.text.sends == widget.text.sends) return;
    _turned?.cancel();
    _turned = Timer(_settles, () => _turned = null);
  }

  @override
  void dispose() {
    _turned?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = widget.text, name = widget.name;
    final sends = text.sends;
    final lit = text.told || text.unread > 0;
    final does = sends ? widget.onReady : widget.onTexts;
    final onTap = does == null
        ? null
        : () {
            if (_turned == null) does();
          };
    final tip = sends
        ? 'Text $name that the table is ready'
        : text.unread > 0
        ? 'Read what $name wrote'
        : 'Texts with $name';
    final sign = Badge(
      isLabelVisible: text.unread > 0,
      label: Text('${text.unread}'),
      // the colour of a count, not of trouble
      backgroundColor: scheme.primary,
      textColor: scheme.onPrimary,
      child: Icon(sends ? Icons.send_to_mobile_outlined : Icons.sms_outlined, size: 20),
    );
    final line = BorderSide(color: lit ? scheme.primaryContainer : scheme.outlineVariant);
    final color = lit ? scheme.onPrimaryContainer : scheme.onSurface;
    final fill = lit ? scheme.primaryContainer : null;
    if (compact(context)) {
      return IconButton(
        tooltip: tip,
        style: IconButton.styleFrom(
          fixedSize: const Size.square(44),
          backgroundColor: fill,
          disabledBackgroundColor: fill,
          foregroundColor: color,
          side: line,
        ),
        onPressed: onTap,
        icon: sign,
      );
    }
    final words = theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600);
    return Tooltip(
      message: tip,
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          backgroundColor: fill,
          disabledBackgroundColor: fill,
          foregroundColor: color,
          side: line,
          textStyle: words,
        ),
        onPressed: onTap,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            sign,
            const SizedBox(width: 12), // (a count on the sign stands clear of the words, in large type too)
            SizedBox(
              width: wordsWide(context, PartyTextButton.ready, words),
              child: Text(
                sends ? PartyTextButton.ready : PartyTextButton.texts,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The opened party's line to the conversation with its guest, as a to-go order has one to its customer's:
/// what the guest wrote, or what became of the text. Somebody who may not text with guests is told that one
/// was sent, and the line opens nothing. Null where there is nothing to say.
Widget? partyTextLine(WaitParty party, PartyText? text, {required VoidCallback onTap}) {
  if (text == null || (!text.can && text.state.isEmpty)) return null;
  return ClipRRect(
    borderRadius: BorderRadius.circular(12),
    child: TextStrip(
      name: party.name,
      thread: text.can ? text.thread(party.name, party.phone) : null,
      ready: text.became,
      lines: 3, // (nothing under it moves while the party is open: all of what there is to say may show)
      onTap: onTap,
    ),
  );
}

/// Says that the text goes out, with what the guest will read, and for as long as the hub offers it the way
/// to take it back ([PartyTexted.held]). The message outlives the page: a host who went on to the floor map
/// can still say that it was a mistake.
///
/// Says it, too, where nothing went: the party was texted before (another host was first), or the text was
/// not taken.
void sayTexted(
  ScaffoldMessengerState messenger,
  WaitParty party,
  PartyTexted done, {
  required Future<void> Function(TextHeld held) onUndo,
}) {
  final held = done.held, text = done.list.party?.text;
  messenger.say(
    SnackBar(
      // A button does not keep it up: Flutter would, until it is tapped, and it was written to go.
      persist: false,
      key: const ValueKey('party-texted'),
      duration: Duration(seconds: held?.seconds ?? 4),
      // (the name as it goes out is in the first line: a note typed into it is seen in time)
      content: Text(
        held != null
            ? 'To ${party.name}: ${held.words}'
            : text?.failed ?? false
            ? 'Not sent to ${party.name}${text!.said.isEmpty ? '' : ': ${text.said}'}'
            : '${party.name} was texted already',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      action: held == null ? null : SnackBarAction(label: 'Undo', onPressed: () => onUndo(held)),
    ),
  );
}

/// Says that the text did not go, or that no hub answered and nobody can tell, to a host who tapped and went
/// on to another page: the list, which would have said it, is gone.
void sayNotTexted(ScaffoldMessengerState messenger, WaitParty party, ApiException err) {
  messenger.say(
    SnackBar(
      key: const ValueKey('party-not-texted'),
      content: Text(
        err.status == null
            ? 'The hub cannot be reached: ${party.name} may not have been texted.'
            : 'Not sent to ${party.name}: ${err.detail?['message'] as String? ?? err.message}',
      ),
    ),
  );
}

/// Takes the text back and says so, or that it was too late. Answers the list as it stands; null where the
/// text was not taken back. It asks nothing of the page it began on, which may be gone.
Future<Waitlist?> takeTextBack(
  PosApi api,
  String staffId,
  WaitParty party,
  TextHeld held,
  ScaffoldMessengerState messenger,
) async {
  Waitlist? list;
  String said;
  try {
    list = await api.takePartyTextBack(staffId, party.id, id: held.id);
    said = 'Taken back: ${party.name} was not texted';
  } on ApiException catch (err) {
    said = err.status == null
        ? 'The hub cannot be reached: the text to ${party.name} may go out all the same.'
        : err.detail?['message'] as String? ?? err.message;
  }
  if (messenger.mounted) messenger.say(SnackBar(key: const ValueKey('party-untexted'), content: Text(said)));
  return list;
}
