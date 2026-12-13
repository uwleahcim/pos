/// The paper the editor draws by itself (part of `print_layouts.dart`): a sample paper under a profile, as
/// steps the paper view draws ([buildInstantPreview]), and a stand-in for a 2D barcode until the hub's own
/// comes ([fallbackBarcodeStep]).
///
/// The hub draws the same sample a moment later (`POST /print/layouts/preview`), and what it draws is what
/// prints. This is a second copy of the hub's sample papers and of its layout renderer
/// (backend/src/pos/printing/layouts/samples.py and render.py), kept here so that a switch redraws the
/// paper at once.
library;

import 'dart:convert';
import 'dart:math' show max, min;

import 'package:flutter/foundation.dart';

import '../money.dart';
import '../print_log.dart';
import '../restaurant.dart';
import 'model.dart';

/// What a sample paper calls a dish with these two names for its ticket (`_dish` in the hub's samples.py):
/// in one [language] (`en`, `zh`) that name alone, and in both (null) the Chinese before the English on a
/// line. A dish with no [chinese] name is called the same on every paper. [both] false is a dish whose ticket
/// was given a Chinese name alone: that is its line, and its English is the dish's name on the menu.
String _sampleDish(String? language, String english, String chinese, {bool both = true}) {
  if (chinese.isEmpty || language == 'en') return english;
  return language == 'zh' || !both ? chinese : '$chinese $english';
}

/// Deterministic fallback 2D matrix preview for offline/0-ms rendering before the hub's exact matrix arrives.
PaperStep fallbackBarcodeStep(LayoutElement el, String resolvedData) {
  final sym = el.symbology;
  final cols = sym == 'pdf417' ? 52 : (sym == 'datamatrix' ? 18 : 21);
  final rows = sym == 'pdf417' ? 8 : (sym == 'datamatrix' ? 18 : 21);
  final rowBytes = (cols + 7) >> 3;
  final buf = Uint8List(rowBytes * rows);

  void mark(int r, int c) {
    if (r < 0 || r >= rows || c < 0 || c >= cols) return;
    buf[r * rowBytes + (c >> 3)] |= 0x80 >> (c & 7);
  }

  var hash = 2166136261;
  for (final unit in resolvedData.codeUnits) {
    hash = ((hash ^ unit) * 16777619) & 0x7fffffff;
  }

  if (sym == 'qr') {
    void finder(int top, int left) {
      for (var r = 0; r < 7; r++) {
        for (var c = 0; c < 7; c++) {
          if (r == 0 || r == 6 || c == 0 || c == 6 || (r >= 2 && r <= 4 && c >= 2 && c <= 4)) {
            mark(top + r, left + c);
          }
        }
      }
    }

    finder(0, 0);
    finder(0, cols - 7);
    finder(rows - 7, 0);
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        final inFinder = (r < 8 && c < 8) || (r < 8 && c >= cols - 8) || (r >= rows - 8 && c < 8);
        if (!inFinder && ((hash + r * 31 + c * 17) % 3 == 0)) mark(r, c);
      }
    }
  } else if (sym == 'datamatrix') {
    for (var i = 0; i < cols; i++) {
      mark(rows - 1, i);
      mark(i, 0);
      if (i.isEven) mark(0, i);
      if (i.isOdd) mark(i, cols - 1);
    }
    for (var r = 1; r < rows - 1; r++) {
      for (var c = 1; c < cols - 1; c++) {
        if ((hash + r * 23 + c * 13) % 2 == 0) mark(r, c);
      }
    }
  } else {
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < 6; c++) {
        if (c < 4 || c.isEven) mark(r, c);
        if (c < 4 || c.isOdd) mark(r, cols - 1 - c);
      }
      for (var c = 7; c < cols - 7; c++) {
        if ((hash + r * 19 + c * 11) % 3 != 0) mark(r, c);
      }
    }
  }

  return PaperStep(
    kind: 'barcode',
    sym: sym,
    text: resolvedData,
    graphicSize: el.size,
    align: el.align,
    gridWidth: cols,
    gridHeight: rows,
    bits: base64Encode(buf),
  );
}

/// Instant 0-ms preview builder in Dart so toggling switches, dragging rows, changing sizes or editing text
/// redraws `PaperView` immediately without waiting on a round-trip. [restaurant] is what the sample says of
/// the restaurant, as the hub's own sample does ([PrintLayoutsSettings.restaurant]); without it (a hub older
/// than the restaurant's details), a made-up one.
List<List<PaperStep>> buildInstantPreview(
  LayoutProfile profile,
  List<LayoutLogo> logos, {
  String? scenario,
  Map<String, PaperStep> cachedBarcodes = const {},
  RestaurantDetails? restaurant,
}) {
  final place = restaurant ?? RestaurantDetails.sample;
  final cols = profile.paperWidth == '58mm' ? 32 : 48;
  final logosById = {for (final l in logos) l.id: l};
  final otypes = profile.match.orderTypes;
  // The kind of order the sample is of: the one picked, else the one the profile is for. A kind the paper
  // has no sample of is its usual one, as on the hub.
  final effScenario = switch (profile.docType) {
    'ticket' => switch (scenario ??
        (otypes.contains('delivery')
            ? 'delivery'
            : otypes.contains('tab')
            ? 'bar'
            : (otypes.contains('takeout') || profile.match.bagCopy == true)
            ? 'takeout'
            : 'dine_in')) {
      final kind && ('takeout' || 'delivery' || 'bar') => kind,
      _ => 'dine_in',
    },
    'bill' => switch (scenario ??
        (otypes.contains('delivery')
            ? 'delivery'
            : profile.match.paymentState == 'paid'
            ? 'paid'
            : 'unpaid')) {
      final kind && ('paid' || 'delivery') => kind,
      _ => 'unpaid',
    },
    _ => 'default',
  };
  final sample = _sampleOf(profile.docType, effScenario);
  final encodedAddress = sample.address.isEmpty ? '' : Uri.encodeQueryComponent(sample.address);

  final ctx = <String, String>{
    'order_id': sample.orderId,
    'short_id': sample.shortId,
    'order_no': sample.orderNo,
    'ticket_no': sample.ticketNo,
    'table': sample.table,
    'guests': sample.guests,
    'customer': sample.customer,
    'channel': sample.channel,
    'server': sample.server,
    'station': sample.station,
    'total': sample.total,
    'subtotal': sample.subtotal,
    'due': sample.due,
    'date': _sampleDay,
    'time': _sampleClock,
    'location': place.name,
    ...place.words,
    'address': sample.address,
    'address_url': encodedAddress,
    'maps_url': sample.address.isEmpty ? '' : 'https://maps.google.com/?q=$encodedAddress',
    'phone': sample.phone,
    'delivery_note': sample.deliveryNote,
  };
  const stamp = '$_sampleDay $_sampleClock:00';

  String interp(String tpl) => tpl.replaceAllMapped(RegExp(r'\{([a-z0-9_]+)\}'), (m) => ctx[m[1]] ?? m[0]!);

  PaperStep ln(String text, {String size = 'normal', bool bold = false, bool invert = false, String align = 'left'}) =>
      PaperStep(
        kind: 'line',
        text: text,
        bold: bold,
        big: size == 'large',
        center: align == 'center',
        invert: invert,
        size: size == 'normal' || size == 'large' ? null : size,
        align: align == 'right' ? 'right' : null,
      );

  PaperStep pair(String left, String right, {String size = 'normal', bool bold = false, bool invert = false}) =>
      PaperStep(
        kind: 'cols',
        text: left,
        right: right,
        bold: bold,
        big: size == 'large',
        invert: invert,
        size: size == 'normal' || size == 'large' ? null : size,
      );

  void addCustom(List<PaperStep> steps, LayoutElement el) {
    switch (el.kind) {
      case 'divider':
        steps.add(PaperStep(kind: 'rule', ruleStyle: el.style));
      case 'spacer':
        steps.add(PaperStep(kind: 'feed', count: el.lines));
      case 'custom_text':
        final rendered = interp(el.text);
        if (rendered.trim().isEmpty) return;
        for (final line in rendered.split('\n')) {
          steps.add(ln(line, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        }
      case 'barcode_2d':
        if (el.usesDeliveryAddress && sample.address.isEmpty) return;
        // (a placeholder of several lines, the hours, goes into a barcode on one line, as on the hub)
        String oneLine(String text) =>
            text.split('\n').map((part) => part.trim()).where((part) => part.isNotEmpty).join(', ');
        final resolved = oneLine(interp(el.data));
        final data = resolved.isEmpty ? sample.orderId : resolved;
        // (data that is more than its kind holds is no code on the hub, and its caption goes with it)
        if (codeTooLong(el.symbology, data) != null) return;
        final cached = cachedBarcodes['${el.symbology}:${el.size}:${el.align}:$data'];
        steps.add(cached ?? fallbackBarcodeStep(el, data));
        final cap = oneLine(interp(el.caption));
        if (cap.isNotEmpty) steps.add(ln(cap, size: 'small', align: el.align));
      case 'logo':
        // (a logo that names no picture is the first there is; one whose picture is gone is none)
        final logo = logosById[el.logoId] ?? (el.logoId.isEmpty ? logos.firstOrNull : null);
        if (logo != null && logo.width > 0 && logo.height > 0 && logo.bitsB64.isNotEmpty) {
          steps.add(
            PaperStep(
              kind: 'bitmap',
              gridWidth: logo.width,
              gridHeight: logo.height,
              bits: logo.bitsB64,
              graphicSize: el.size,
              align: el.align,
            ),
          );
        } else {
          steps.add(ln('[LOGO — choose or create an image]', size: 'small', bold: true, align: el.align));
        }
      case 'tip_guide':
        final base = _cents(el.tipBase == 'after_tax' ? sample.total : sample.subtotal);
        final parts = el.percents.isNotEmpty && base > 0
            ? [for (final p in el.percents) '$p%: \$${_tipWords(base, p)}']
            : const <String>[];
        // the round-ups go by the total with tax, whatever the percentages are of (pos.money.round_ups)
        final ups = [
          for (final (to, tip) in roundUps(_cents(sample.total), el.roundUps))
            'To \$${_money(to).replaceFirst(RegExp(r'\.00$'), '')}: \$${_money(tip)}',
        ];
        if (parts.isNotEmpty || ups.isNotEmpty) {
          steps.add(ln('Suggested tip', size: el.size, bold: true, align: el.align));
          if (parts.isNotEmpty) steps.add(ln(parts.join('   '), size: el.size, align: el.align));
          if (ups.isNotEmpty) steps.add(ln(ups.join('   '), size: el.size, align: el.align));
        }
        if (el.tipLine) {
          steps.add(const PaperStep(kind: 'feed'));
          steps.add(pair('Tip:', '________________', size: el.size));
          steps.add(pair('Total:', '________________', size: el.size, bold: true));
        }
        if (el.signatureLine) {
          steps.add(const PaperStep(kind: 'feed'));
          steps.add(pair('Sign:', '________________________', size: el.size));
        }
    }
  }

  List<PaperStep> startPage() => [if (cols != 48) PaperStep(kind: 'paper', columns: cols)];

  // What is drawn inside a row or a box is drawn as on a narrower paper: the hub makes a builder for each
  // cell and each box that is so many dots across and holds a letter to every twelve (`_render_grid_row`,
  // `_render_box` and `_box_inner_dots` in render.py). [dots] is how wide the place the elements stand in
  // is; [within] is how many letters a line of it holds, and null on the paper itself.
  int boxInnerDots(int dots, LayoutElement box) {
    final rim = const {'none': 0, 'solid': 2, 'dashed': 2, 'double': 6, 'stars': 10}[box.style] ?? 2;
    final edge = rim + (box.invert && box.style != 'none' ? 3 : 0);
    final least = min(64, max(24, dots - 2 * edge - 8));
    final margin = min(max(0, min(96, box.margin)), max(0, (dots - least - 2 * edge) ~/ 2));
    final width = max(24, dots - 2 * margin);
    final padding = min(max(box.invert ? 4 : 0, min(36, box.padding)), max(0, (width - least - 2 * edge) ~/ 2));
    return max(24, width - 2 * (edge + padding));
  }

  void emitElements(
    List<PaperStep> out,
    List<LayoutElement> elements,
    void Function(List<PaperStep> steps, LayoutElement el, {required int? within}) emitOne, {
    int? dots,
    int? within,
  }) {
    final across = dots ?? (cols == 32 ? 384 : 576);
    for (final el in elements) {
      if (!el.enabled) continue;
      if (el.isGrid) {
        final cells = <PaperGridCell>[];
        final shares = el.cells.fold(0, (sum, cell) => sum + cell.flex.clamp(1, 12));
        for (final cell in el.cells) {
          final cellSteps = <PaperStep>[];
          final cellDots = max(64, across * cell.flex.clamp(1, 12) ~/ max(1, shares));
          emitElements(cellSteps, cell.elements, emitOne, dots: cellDots, within: max(6, cellDots ~/ 12));
          if (cellSteps.isEmpty && el.collapseEmpty) continue;
          cells.add(PaperGridCell(flex: cell.flex, invert: cell.invert, steps: cellSteps));
        }
        if (cells.any((c) => c.steps.isNotEmpty)) {
          out.add(
            PaperStep(
              kind: 'grid',
              border: el.border,
              valign: el.valign,
              gap: el.gap,
              padding: el.padding,
              cells: cells,
            ),
          );
        }
      } else if (el.isBox) {
        // (a box nothing was put into is not printed; one whose contents say nothing is, where it is kept)
        if (el.elements.isEmpty) continue;
        final boxSteps = <PaperStep>[];
        final boxDots = boxInnerDots(across, el);
        emitElements(boxSteps, el.elements, emitOne, dots: boxDots, within: max(6, boxDots ~/ 12));
        if (boxSteps.isNotEmpty || !el.collapseEmpty) {
          out.add(
            PaperStep(
              kind: 'box',
              ruleStyle: el.style,
              margin: el.margin,
              padding: el.padding,
              invert: el.invert,
              steps: boxSteps.isEmpty ? const [PaperStep(kind: 'line', text: '')] : boxSteps,
            ),
          );
        }
      } else {
        emitOne(out, el, within: within);
      }
    }
  }

  if (profile.docType == 'labels') {
    List<PaperStep> oneLabel(int bag, String bagTitle) {
      final page = startPage();
      emitElements(page, profile.elements, (s, el, {required within}) {
        if (!el.isField) {
          addCustom(s, el);
          return;
        }
        switch (el.field) {
          case 'order_number':
            s.add(ln('#42', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          case 'customer_name':
            s.add(ln('LINDA P.', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          case 'order_customer':
            s.add(ln('#42  LINDA P.', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          case 'bag_index':
            s.add(ln('BAG $bag OF 2', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          case 'bag_name':
            s.add(ln(bagTitle, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          case 'delivery_badge':
            s.add(ln('DELIVERY', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          case 'delivery_address':
            s.add(
              ln(
                '74 Elm Street, Apt 3B, Winchester, MA 01890',
                size: el.size,
                bold: el.bold,
                invert: el.invert,
                align: el.align,
              ),
            );
          case 'customer_phone':
            final ph = el.options['show_label'] != false ? 'Phone (781) 555-0148' : '(781) 555-0148';
            s.add(ln(ph, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          case 'promised_time':
            s.add(ln(sample.promised, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          case 'order_id_stamp':
            s.add(ln(sample.shortId, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          case 'print_timestamp':
            s.add(ln(stamp, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          case 'footer_stamp':
            s.add(ln('${sample.shortId}  $stamp', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        }
      });
      page.add(const PaperStep(kind: 'feed'));
      return page;
    }

    return [oneLabel(1, 'HOT FOOD'), oneLabel(2, 'SUSHI & COLD')];
  }

  void emitDocElement(List<PaperStep> steps, LayoutElement el, {required int? within}) {
    if (!el.isField) {
      addCustom(steps, el);
      return;
    }
    if (profile.docType == 'ticket') {
      final tno = effScenario == 'takeout'
          ? 148
          : effScenario == 'delivery'
          ? 149
          : effScenario == 'bar'
          ? 150
          : 3412;
      final kind = effScenario == 'delivery'
          ? 'delivery'
          : effScenario == 'takeout'
          ? 'takeout'
          : 'dine in';
      switch (el.field) {
        case 'station_header':
          final st = effScenario == 'bar' ? 'BAR' : (effScenario == 'takeout' ? 'TAKEOUT' : 'WOK 1');
          steps.add(ln(st, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'ticket_number':
          steps.add(ln('#$tno', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'order_type':
          steps.add(ln(kind, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'ticket_time':
          steps.add(ln(_sampleClock, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'ticket_meta':
          steps.add(pair('#$tno  $kind', _sampleClock, size: el.size, bold: el.bold, invert: el.invert));
        case 'order_number':
          if (effScenario == 'takeout' || effScenario == 'delivery') {
            final ono = effScenario == 'delivery' ? '#88' : '#42';
            steps.add(ln(ono, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'customer_name':
          if (effScenario == 'bar') {
            steps.add(ln('TAB SAM RIVERA', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          } else if (effScenario == 'takeout' || effScenario == 'delivery') {
            final cname = effScenario == 'delivery' ? 'MARCUS CHEN' : 'LINDA P.';
            steps.add(ln(cname, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'order_banner':
          if (effScenario == 'bar') {
            steps.add(ln('TAB SAM RIVERA', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          } else if (effScenario == 'takeout' || effScenario == 'delivery') {
            final who = effScenario == 'delivery' ? '#88  MARCUS CHEN' : '#42  LINDA P.';
            steps.add(ln(who, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'promised_time':
          if (effScenario == 'takeout' || effScenario == 'delivery') {
            steps.add(ln(sample.promised, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'payment_status':
          final hi = el.options['highlight_unpaid'] != false;
          if (effScenario == 'takeout') {
            final effInv = el.invert || hi;
            final effAl = (hi && el.align == 'left') ? 'center' : el.align;
            steps.add(ln('NOT PAID  \$38.45', size: el.size, bold: el.bold, invert: effInv, align: effAl));
          } else if (effScenario == 'delivery') {
            steps.add(ln('PAID', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'table_name':
          if (effScenario == 'dine_in') {
            steps.add(ln('Table 12', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'guest_count':
          if (effScenario == 'dine_in') {
            steps.add(ln('4 guests', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'channel':
          if (effScenario == 'delivery') {
            steps.add(ln('Phone  DELIVERY', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          } else if (effScenario == 'takeout') {
            steps.add(ln('Online', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'table_channel':
          if (effScenario == 'dine_in') {
            steps.add(ln('Table 12  4 guests', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          } else if (effScenario == 'delivery') {
            steps.add(ln('Phone  DELIVERY', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          } else if (effScenario == 'takeout') {
            steps.add(ln('Online', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'delivery_address':
          if (effScenario == 'delivery') {
            steps.add(
              ln(
                '74 Elm Street, Apt 3B, Winchester, MA 01890',
                size: el.size,
                bold: el.bold,
                invert: el.invert,
                align: el.align,
              ),
            );
          }
        case 'customer_phone':
          if (sample.phone.isNotEmpty) {
            final ph = el.options['show_label'] != false ? 'Phone ${sample.phone}' : sample.phone;
            steps.add(ln(ph, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'delivery_note':
          if (effScenario == 'delivery') {
            steps.add(ln('Ring side buzzer', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'server':
          final srv = effScenario == 'bar' ? 'Jordan' : 'Amy';
          steps.add(ln('Server $srv', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'course':
          if (effScenario == 'dine_in') {
            steps.add(ln('Course: Entrees', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'ticket_part':
          steps.add(ln('Ticket 1 of 2', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'also_at':
          final others = switch (effScenario) {
            'takeout' => 'Wok 1, Sushi Bar',
            'delivery' => 'Fryer',
            'bar' => 'Kitchen',
            _ => 'Sushi Bar',
          };
          steps.add(ln('Also at: $others', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'top_rule' || 'bottom_rule':
          steps.add(PaperStep(kind: 'rule', ruleStyle: el.options['style'] as String? ?? 'dashed'));
        case 'allergies':
          final told = switch (effScenario) {
            'takeout' => 'Order: Peanuts',
            'delivery' => 'Order: Sesame',
            'bar' => 'Tab: Citrus',
            _ => 'Seat 1: Peanuts',
          };
          final toldAl = el.align == 'center' ? 'left' : el.align;
          steps.add(ln('ALLERGY', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          steps.add(ln(told, bold: el.bold, align: toldAl));
          steps.add(const PaperStep(kind: 'rule'));
        case 'customer_note':
          final note = switch (effScenario) {
            'takeout' => 'Please pack extra soy sauce on the side',
            'delivery' => 'Ring side buzzer, leave on porch',
            'bar' => 'Coaster on the side',
            _ => 'Celebrating anniversary',
          };
          steps.add(ln("CUSTOMER'S NOTE", bold: true, invert: true, align: 'center'));
          steps.add(ln(note, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          steps.add(const PaperStep(kind: 'rule'));
        case 'dishes':
          final showSeats = el.options['show_seats'] != false;
          final showMods = el.options['show_modifiers'] != false;
          final showNotes = el.options['show_notes'] != false;
          final modSz = el.options['mod_size'] as String? ?? 'normal';
          final bagged = effScenario == 'takeout' || effScenario == 'delivery';
          String tag(int n) => !showSeats ? '' : (bagged ? ' [BAG $n]' : ' [s$n]');
          final language = dishLanguage(el.options);
          String dish(String english, [String chinese = '', bool both = true]) =>
              _sampleDish(language, english, chinese, both: both);
          if (effScenario == 'bar') {
            steps.add(
              ln('2 x Lychee Martini${tag(1)}', size: el.size, bold: el.bold, invert: el.invert, align: el.align),
            );
            if (showMods) steps.add(ln('    + Up', size: modSz, invert: el.invert, align: el.align));
            steps.add(
              ln('1 x Sapporo Draft (20oz)${tag(2)}', size: el.size, bold: el.bold, invert: el.invert, align: el.align),
            );
            if (showNotes) {
              steps.add(ln('    ** chilled glass **', size: modSz, bold: true, invert: el.invert, align: el.align));
            }
          } else if (effScenario == 'takeout') {
            steps.add(
              ln(
                "1 x ${dish("General Gao's Chicken", '左宗鸡')} (Qt)${tag(1)}",
                size: el.size,
                bold: el.bold,
                invert: el.invert,
                align: el.align,
              ),
            );
            if (showMods) {
              steps.add(ln('    + Brown rice', size: modSz, invert: el.invert, align: el.align));
              steps.add(ln('    + Extra spicy', size: modSz, invert: el.invert, align: el.align));
            }
            steps.add(
              ln('2 x Spicy Tuna Roll${tag(2)}', size: el.size, bold: el.bold, invert: el.invert, align: el.align),
            );
            if (showMods) steps.add(ln('    + No sesame', size: modSz, invert: el.invert, align: el.align));
            if (showNotes) {
              steps.add(ln('    ** cut in 8 **', size: modSz, bold: true, invert: el.invert, align: el.align));
            }
          } else if (effScenario == 'delivery') {
            steps.add(
              ln(
                '1 x ${dish('Beef Lo Mein', '牛肉捞面')} (Qt)${tag(1)}',
                size: el.size,
                bold: el.bold,
                invert: el.invert,
                align: el.align,
              ),
            );
            if (showMods) steps.add(ln('    + Less oil', size: modSz, invert: el.invert, align: el.align));
            steps.add(
              ln(
                '2 x ${dish('Scallion Pancakes', '葱油饼')}${tag(1)}',
                size: el.size,
                bold: el.bold,
                invert: el.invert,
                align: el.align,
              ),
            );
            if (showMods) steps.add(ln('    + Extra ginger soy', size: modSz, invert: el.invert, align: el.align));
            if (showNotes) {
              steps.add(ln('    ** extra crispy **', size: modSz, bold: true, invert: el.invert, align: el.align));
            }
          } else {
            steps.add(
              ln(
                "1 x ${dish("General Gao's Chicken", '左宗鸡')} (Qt)${tag(2)}",
                size: el.size,
                bold: el.bold,
                invert: el.invert,
                align: el.align,
              ),
            );
            if (showMods) {
              for (final mod in const ['加辣', '糙米', '加虾']) {
                steps.add(ln('    + $mod', size: modSz, invert: el.invert, align: el.align));
              }
            }
            steps.add(
              ln(
                '2 x ${dish('Kung Pao Chicken', '宫保鸡丁')} (Pt)${tag(1)}',
                size: el.size,
                bold: el.bold,
                invert: el.invert,
                align: el.align,
              ),
            );
            if (showMods) steps.add(ln('    + no peanuts', size: modSz, invert: el.invert, align: el.align));
            if (showNotes) {
              steps.add(ln('    ** allergy: peanut **', size: modSz, bold: true, invert: el.invert, align: el.align));
            }
            // (a dish nobody gave a seat, whose ticket was given a Chinese name alone)
            steps.add(
              ln(
                '1 x ${dish('Mapo Tofu', '麻婆豆腐', false)}',
                size: el.size,
                bold: el.bold,
                invert: el.invert,
                align: el.align,
              ),
            );
            if (showMods) {
              for (final mod in const ['lunch special', '酸辣汤', '炒饭']) {
                steps.add(ln('    + $mod', size: modSz, invert: el.invert, align: el.align));
              }
            }
          }
        case 'bag_items':
          if (effScenario == 'takeout' || effScenario == 'delivery') {
            steps.add(const PaperStep(kind: 'rule'));
            steps.add(ln('ALSO IN THE BAG', bold: true, align: el.align));
            final items = effScenario == 'delivery'
                ? const ['3 x Chopsticks', 'Forks']
                : const ['2 x Chopsticks', 'Napkins'];
            for (final item in items) {
              steps.add(ln(item, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
            }
          }
        case 'order_id_stamp':
          steps.add(ln(sample.shortId, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'print_timestamp':
          steps.add(ln(stamp, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'footer_stamp':
          steps.add(ln('${sample.shortId}  $stamp', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
      }
    } else if (profile.docType == 'bill') {
      switch (el.field) {
        case 'restaurant_name':
          if (place.name.isNotEmpty) {
            steps.add(ln(place.name, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'restaurant_address' || 'restaurant_hours':
          for (final text in el.field == 'restaurant_address' ? place.address : place.hours) {
            steps.add(ln(text, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'restaurant_phone' || 'restaurant_fax':
          final (number, word) = el.field == 'restaurant_phone' ? (place.phone, 'Phone') : (place.fax, 'Fax');
          if (number.isNotEmpty) {
            final said = el.options['show_label'] == true ? '$word $number' : number;
            steps.add(ln(said, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'restaurant_email' || 'restaurant_website':
          final text = el.field == 'restaurant_email' ? place.email : place.website;
          if (text.isNotEmpty) steps.add(ln(text, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        // (a hub older than the address and the phone number as fields of their own: one field held both)
        case 'restaurant_details':
          steps.add(
            ln('142 Harbor Ave · (781) 555-0199', size: el.size, bold: el.bold, invert: el.invert, align: el.align),
          );
        case 'header':
          steps.add(ln('Golden Dragon Kitchen', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          steps.add(ln('142 Harbor Ave · (781) 555-0199', align: el.align));
          steps.add(const PaperStep(kind: 'rule'));
        case 'table_order':
          final w = effScenario == 'delivery' ? 'Order #88' : 'Table 12';
          steps.add(ln(w, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'guests_customer':
          final d = effScenario == 'delivery' ? 'Marcus Chen' : '4 guests';
          steps.add(ln(d, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'check_time':
          steps.add(ln('6:42 PM', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'order_info':
          final left = effScenario == 'delivery' ? 'Order #88  Marcus Chen' : 'Table 12  4 guests';
          steps.add(pair(left, '6:42 PM', size: el.size, bold: el.bold, invert: el.invert));
        case 'channel':
          if (effScenario == 'delivery') {
            steps.add(ln('Phone', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'server':
          steps.add(ln('Server Amy', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'check_date':
          steps.add(ln('Dec 2, 2026', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'server_date':
          final who = effScenario == 'delivery' ? 'Phone  Server Amy' : 'Server Amy';
          steps.add(pair(who, 'Dec 2, 2026', size: el.size, bold: el.bold, invert: el.invert));
        case 'split_note':
          final note = effScenario == 'delivery' ? 'Check 1 of 1' : 'Check 1 of 2';
          steps.add(ln(note, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'delivery_banner':
          if (effScenario == 'delivery') {
            if (within == null && el.options['top_divider'] != false) {
              steps.add(const PaperStep(kind: 'rule'));
            }
            steps.add(ln('DELIVERY', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'delivery_address':
          if (effScenario == 'delivery') {
            steps.add(
              ln(
                '74 Elm Street, Apt 3B, Winchester, MA 01890',
                size: el.size,
                bold: el.bold,
                invert: el.invert,
                align: el.align,
              ),
            );
          }
        case 'customer_phone':
          if (effScenario == 'delivery' || el.options['all_orders'] == true) {
            final ph = el.options['show_label'] != false ? 'Phone (781) 555-0148' : '(781) 555-0148';
            steps.add(ln(ph, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'delivery_note':
          if (effScenario == 'delivery') {
            steps.add(ln('Ring side buzzer', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'delivery_info':
          if (effScenario == 'delivery') {
            steps.add(const PaperStep(kind: 'rule'));
            steps.add(ln('DELIVERY', size: 'large', bold: true, invert: el.invert, align: el.align));
            steps.add(
              ln(
                '74 Elm Street, Apt 3B, Winchester, MA 01890',
                size: el.size,
                bold: el.bold,
                invert: el.invert,
                align: el.align,
              ),
            );
            steps.add(ln('Phone (781) 555-0148', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
            steps.add(ln('Ring side buzzer', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'header_rule' || 'items_rule' || 'totals_rule' || 'total_rule':
          // (nothing over the first rule to set off, where the restaurant says nothing of itself)
          if (el.field == 'header_rule' && place.isEmpty) break;
          steps.add(PaperStep(kind: 'rule', ruleStyle: el.options['style'] as String? ?? 'dashed'));
        case 'items':
          final showMods = el.options['show_modifiers'] != false;
          final showDisc = el.options['show_discounts'] != false;
          final modSz = el.options['mod_size'] as String? ?? 'normal';
          steps.add(pair("1  General Gao's Chicken (Qt)", '25.95', size: el.size, bold: el.bold, invert: el.invert));
          if (showMods) {
            steps.add(ln('   Brown rice +1.00', size: modSz, invert: el.invert));
            steps.add(ln('   Extra Add shrimp +8.00', size: modSz, invert: el.invert));
          }
          steps.add(pair('2  Hot & Sour Soup', '7.90', size: el.size, bold: el.bold, invert: el.invert));
          steps.add(pair('1  Peking Duck', '48.00', size: el.size, bold: el.bold, invert: el.invert));
          if (showDisc) steps.add(ln('   Manager comp -48.00', size: modSz, invert: el.invert));
        case 'subtotal':
          steps.add(pair('Subtotal', '81.85', size: el.size, bold: el.bold, invert: el.invert));
        case 'discounts':
          steps.add(pair('Manager comp, Peking Duck', '-48.00', size: el.size, bold: el.bold, invert: el.invert));
        case 'service_charges':
          if (effScenario == 'delivery') {
            steps.add(pair('Delivery fee', '4.00', size: el.size, bold: el.bold, invert: el.invert));
          }
        case 'tax':
          steps.add(pair('Sales tax 7%', '2.37', size: el.size, bold: el.bold, invert: el.invert));
        case 'subtotal_tax':
          steps.add(pair('Subtotal', '81.85', size: el.size, bold: el.bold, invert: el.invert));
          steps.add(pair('Manager comp, Peking Duck', '-48.00', size: el.size, bold: el.bold, invert: el.invert));
          steps.add(pair('Sales tax 7%', '2.37', size: el.size, bold: el.bold, invert: el.invert));
        case 'total':
          final tot = effScenario == 'delivery' ? '\$40.22' : '\$36.22';
          steps.add(pair('TOTAL', tot, size: el.size, bold: el.bold, invert: el.invert));
        case 'payments':
          if (effScenario == 'paid' || effScenario == 'delivery') {
            final label = effScenario == 'delivery' ? 'Paid online' : 'Paid card';
            final amt = effScenario == 'delivery' ? '-40.22' : '-36.22';
            steps.add(pair(label, amt, size: el.size, bold: el.bold, invert: el.invert));
          } else {
            steps.add(pair('Paid cash', '-20.00', size: el.size, bold: el.bold, invert: el.invert));
          }
        case 'amount_due':
          if (effScenario == 'paid' || effScenario == 'delivery') {
            steps.add(ln('PAID IN FULL', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          } else {
            steps.add(pair('DUE', '\$16.22', size: el.size, bold: el.bold, invert: el.invert));
          }
        case 'payments_due':
          final paidRowSz = el.size == 'large' ? 'normal' : el.size;
          if (effScenario == 'paid' || effScenario == 'delivery') {
            final label = effScenario == 'delivery' ? 'Paid online' : 'Paid card';
            steps.add(pair(label, '-36.22', size: paidRowSz, invert: el.invert));
            steps.add(ln('PAID IN FULL', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          } else {
            steps.add(pair('Paid cash', '-20.00', size: paidRowSz, invert: el.invert));
            steps.add(pair('DUE', '\$16.22', size: el.size, bold: el.bold, invert: el.invert));
          }
        case 'loyalty_points':
          steps.add(const PaperStep(kind: 'rule'));
          steps.add(
            ln(
              'You earned 36 points today · Balance: 240 pts',
              size: el.size,
              bold: el.bold,
              invert: el.invert,
              align: el.align,
            ),
          );
        case 'footer':
          steps.add(const PaperStep(kind: 'rule'));
          steps.add(ln('Thank you!', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'order_id_stamp':
          steps.add(ln(sample.shortId, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'print_timestamp':
          steps.add(ln(stamp, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'footer_stamp':
          steps.add(const PaperStep(kind: 'feed'));
          steps.add(ln('${sample.shortId}  $stamp', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
      }
    } else if (profile.docType == 'pack') {
      // (thirty long, or what is left of a narrower paper, cell or box once the words are on it)
      final sigUnderscores = '_' * max(6, min(30, (within ?? cols) - 12));
      switch (el.field) {
        case 'pack_header':
          steps.add(ln('PACK SHEET', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'order_number':
          steps.add(ln('#54', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'customer_name':
          steps.add(ln('HARBOR TECH OFFICE', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'customer_banner':
          steps.add(ln('#54  HARBOR TECH OFFICE', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'promised_time':
          steps.add(ln(sample.promised, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'handover_mode':
          steps.add(ln('DELIVERY', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'delivery_address':
          steps.add(
            ln(
              '500 Atlantic Ave, Floor 4, Boston, MA 02210',
              size: el.size,
              bold: el.bold,
              invert: el.invert,
              align: el.align,
            ),
          );
        case 'promised_handover':
          steps.add(ln(sample.promised, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          steps.add(ln('DELIVERY', size: 'large', bold: true, invert: el.invert, align: el.align));
          steps.add(
            ln(
              '500 Atlantic Ave, Floor 4, Boston, MA 02210',
              size: el.size,
              bold: el.bold,
              invert: el.invert,
              align: el.align,
            ),
          );
        case 'channel':
          steps.add(ln('Catering', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'guest_count':
          steps.add(ln('18 guests', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'customer_phone':
          final ph = el.options['show_label'] == true ? 'Phone (781) 555-0177' : '(781) 555-0177';
          steps.add(ln(ph, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'contact_guests':
          steps.add(
            ln('Catering  18 guests  (781) 555-0177', size: el.size, bold: el.bold, invert: el.invert, align: el.align),
          );
        case 'event_note':
          steps.add(
            ln(
              '** Set up by reception before 11:45 **',
              size: el.size,
              bold: el.bold,
              invert: el.invert,
              align: el.align,
            ),
          );
        case 'customer_note':
          steps.add(ln("CUSTOMER'S NOTE", bold: true, invert: true, align: 'center'));
          steps.add(
            ln('Call upon arrival at reception', size: el.size, bold: el.bold, invert: el.invert, align: el.align),
          );
        case 'notes':
          steps.add(
            ln(
              '** Set up by reception before 11:45 **',
              size: el.size,
              bold: el.bold,
              invert: el.invert,
              align: el.align,
            ),
          );
          steps.add(ln("CUSTOMER'S NOTE", bold: true, invert: true, align: 'center'));
          steps.add(
            ln('Call upon arrival at reception', size: el.size, bold: el.bold, invert: el.invert, align: el.align),
          );
        case 'payment_status':
          steps.add(ln('PAID', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'top_rule' || 'dishes_rule' || 'summary_rule' || 'bottom_rule':
          steps.add(PaperStep(kind: 'rule', ruleStyle: el.options['style'] as String? ?? 'dashed'));
        case 'allergies':
          final toldAl = el.align == 'center' ? 'left' : el.align;
          steps.add(ln('ALLERGY', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          steps.add(ln('Bag 2: Tree nuts', bold: el.bold, align: toldAl));
          steps.add(const PaperStep(kind: 'rule'));
        case 'dishes':
          final showSeats = el.options['show_seats'] != false;
          final showMods = el.options['show_modifiers'] != false;
          final showNotes = el.options['show_notes'] != false;
          final modSz = el.options['mod_size'] as String? ?? 'normal';
          String ptag(int n) => showSeats ? ' [s$n]' : '';
          final language = dishLanguage(el.options);
          steps.add(
            ln(
              '[ ] 2 x ${_sampleDish(language, 'House Lo Mein Tray', '本楼捞面')}${ptag(1)}',
              size: el.size,
              bold: el.bold,
              invert: el.invert,
              align: el.align,
            ),
          );
          if (showMods) steps.add(ln('        + Vegetable', size: modSz, invert: el.invert, align: el.align));
          steps.add(
            ln(
              "[ ] 1 x ${_sampleDish(language, "General Gao's Chicken Tray", '左宗鸡')}${ptag(1)}",
              size: el.size,
              bold: el.bold,
              invert: el.invert,
              align: el.align,
            ),
          );
          if (showMods) steps.add(ln('        + Sauce on side', size: modSz, invert: el.invert, align: el.align));
          if (showNotes) {
            steps.add(
              ln('        ** extra serving spoon **', size: modSz, bold: true, invert: el.invert, align: el.align),
            );
          }
          steps.add(
            ln(
              '[ ] 2 x Cucumber Salad Tray${ptag(2)}',
              size: el.size,
              bold: el.bold,
              invert: el.invert,
              align: el.align,
            ),
          );
        case 'dish_count':
          steps.add(ln('3 dishes to pack', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'bag_items':
          steps.add(ln('ALSO IN THE BAG', bold: true, align: el.align));
          for (final words in _packBag) {
            steps.add(ln(words, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
        case 'bag_summary':
          steps.add(ln('3 dishes to pack', bold: true, invert: el.invert, align: el.align));
          steps.add(ln('ALSO IN THE BAG', bold: true, align: el.align));
          for (final words in _packBag) {
            steps.add(ln(words, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
          }
          steps.add(const PaperStep(kind: 'rule'));
        case 'packed_by':
          if (within == null) steps.add(const PaperStep(kind: 'feed'));
          steps.add(ln('Packed by  $sigUnderscores', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'checked_by':
          if (within == null) steps.add(const PaperStep(kind: 'feed'));
          steps.add(ln('Checked by $sigUnderscores', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'signatures':
          steps.add(const PaperStep(kind: 'feed'));
          steps.add(
            ln(
              'Packed by  ______________________________',
              size: el.size,
              bold: el.bold,
              invert: el.invert,
              align: el.align,
            ),
          );
          steps.add(const PaperStep(kind: 'feed'));
          steps.add(
            ln(
              'Checked by ______________________________',
              size: el.size,
              bold: el.bold,
              invert: el.invert,
              align: el.align,
            ),
          );
          steps.add(const PaperStep(kind: 'rule'));
        case 'order_id_stamp':
          steps.add(ln(sample.shortId, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'print_timestamp':
          steps.add(ln(stamp, size: el.size, bold: el.bold, invert: el.invert, align: el.align));
        case 'footer_stamp':
          steps.add(ln('${sample.shortId}  $stamp', size: el.size, bold: el.bold, invert: el.invert, align: el.align));
      }
    }
  }

  final pageSteps = startPage();
  emitElements(pageSteps, profile.elements, emitDocElement);
  pageSteps.add(const PaperStep(kind: 'feed', count: 2));
  return [pageSteps];
}

/// The day and the minute every sample paper says it was printed at.
const _sampleDay = '2026-12-02';
const _sampleClock = '18:42';

/// What else goes into the bags of the sample pack sheet.
const _packBag = ['20 x Chopsticks', '20 x Plates & Napkins', 'Serving tongs'];

const _elmStreet = '74 Elm Street, Apt 3B, Winchester, MA 01890';

/// What a sample paper knows of its order: what the hub's own sample of the same kind knows
/// (`sample_for_profile` in backend/src/pos/printing/layouts/samples.py), as a placeholder says it
/// (`context_of` in `context.py`). A detail the paper does not have is empty: a ticket at a table has no
/// order number, a bill no station.
class _Sample {
  const _Sample({
    required this.orderId,
    required this.total,
    required this.subtotal,
    this.orderNo = '',
    this.ticketNo = '',
    this.table = '',
    this.guests = '',
    this.customer = '',
    this.channel = '',
    this.server = '',
    this.station = '',
    this.due = '',
    this.address = '',
    this.phone = '',
    this.deliveryNote = '',
    this.promised = '',
  });

  final String orderId;
  final String total;
  final String subtotal;
  final String orderNo;
  final String ticketNo;
  final String table;
  final String guests;
  final String customer;
  final String channel;
  final String server;
  final String station;

  /// What is still owed, where the paper says so.
  final String due;
  final String address;
  final String phone;
  final String deliveryNote;

  /// The line that says when the order is promised, as the paper prints it: so long after [_sampleClock].
  final String promised;

  /// The end of the order's id: what a paper is stamped with.
  String get shortId => orderId.substring(orderId.length - 8);
}

/// The sample of [kind] for the paper [docType]: a ticket's is `dine_in`, `takeout`, `delivery` or `bar`, a
/// bill's `unpaid`, `paid` or `delivery`; a pack sheet and a bag label have one each.
_Sample _sampleOf(String docType, String kind) => switch (docType) {
  'ticket' => switch (kind) {
    'takeout' => const _Sample(
      orderId: '0193f2a7-sample-togo',
      ticketNo: '148',
      orderNo: '42',
      customer: 'Linda P.',
      channel: 'Online',
      server: 'Amy',
      station: 'Takeout',
      total: '38.45',
      subtotal: '35.93',
      due: '38.45',
      phone: '(781) 555-0122',
      promised: 'READY BY 19:02',
    ),
    'delivery' => const _Sample(
      orderId: '0193f2a7-sample-dlv',
      ticketNo: '149',
      orderNo: '88',
      customer: 'Marcus Chen',
      channel: 'Phone',
      server: 'Amy',
      station: 'Wok 1',
      total: '44.80',
      subtotal: '41.87',
      address: _elmStreet,
      phone: '(781) 555-0148',
      deliveryNote: 'Ring side buzzer',
      promised: 'READY BY 19:17',
    ),
    'bar' => const _Sample(
      orderId: '0193f2a7-sample-bar',
      ticketNo: '150',
      customer: 'Sam Rivera',
      server: 'Jordan',
      station: 'Bar',
      total: '34.00',
      subtotal: '31.78',
    ),
    _ => const _Sample(
      orderId: '0193f2a7-demo-ticket',
      ticketNo: '3412',
      table: '12',
      guests: '4',
      server: 'Amy',
      station: 'Wok 1',
      total: '62.50',
      subtotal: '58.41',
      phone: '(781) 555-0148',
    ),
  },
  'bill' => switch (kind) {
    'delivery' => const _Sample(
      orderId: '0193f2a7-sample-dlv',
      orderNo: '88',
      customer: 'Marcus Chen',
      channel: 'Phone',
      server: 'Amy',
      total: '40.22',
      subtotal: '81.85',
      due: '0.00',
      address: _elmStreet,
      phone: '(781) 555-0148',
      deliveryNote: 'Ring side buzzer',
    ),
    _ => _Sample(
      orderId: '0193f2a7-sample-bill',
      table: '12',
      guests: '4',
      server: 'Amy',
      total: '36.22',
      subtotal: '81.85',
      due: kind == 'paid' ? '0.00' : '16.22',
      phone: '(781) 555-0148',
    ),
  },
  'pack' => const _Sample(
    orderId: '0193f2a7-sample-pack',
    orderNo: '54',
    guests: '18',
    customer: 'Harbor Tech Office',
    channel: 'Catering',
    total: '245.00',
    subtotal: '228.97',
    address: '500 Atlantic Ave, Floor 4, Boston, MA 02210',
    phone: '(781) 555-0177',
    deliveryNote: 'Set up by reception before 11:45',
    promised: 'FOR 20:42  WED DEC 2',
  ),
  _ => const _Sample(
    orderId: '0193f2a7-sample-lbl',
    orderNo: '42',
    customer: 'Linda P.',
    total: '38.45',
    subtotal: '35.93',
    address: _elmStreet,
    phone: '(781) 555-0148',
    promised: 'READY BY 19:07',
  ),
};

/// An amount as the samples write one (`62.50`), in cents.
int _cents(String amount) => ((double.tryParse(amount) ?? 0) * 100).round();

/// So many percent of so many cents as a tip guide prints it, the hub's way: to the cent, a half going up
/// as everywhere on a check (15.625 is 15.63), with a comma at each thousand.
String _tipWords(int cents, int percent) {
  final hundredths = cents * percent; // of a cent
  var whole = hundredths ~/ 100;
  final rest = hundredths % 100;
  if (rest >= 50) whole++;
  return _money(whole);
}

/// Cents as a paper says them: "1,234.50".
String _money(int cents) {
  final dollars = '${cents ~/ 100}'.replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');
  return '$dollars.${'${cents % 100}'.padLeft(2, '0')}';
}
