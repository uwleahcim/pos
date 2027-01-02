import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../printers.dart';
import 'bar_note.dart' show wordsWide;
import 'expressive.dart';
import 'not_read.dart';
import 'one_line.dart';
import 'print_layouts_screen.dart';
import 'print_log_screen.dart';
import 'save_bar.dart';
import 'say.dart';
import 'theme.dart';

part 'printers/state.dart';
part 'printers/row.dart';
part 'printers/names.dart';
part 'printers/rows.dart';
part 'printers/finding.dart';
part 'printers/fallbacks.dart';
part 'printers/keeping.dart';
part 'printers/papers.dart';
part 'printers/card.dart';
part 'printers/view.dart';
part 'printers/group_dialog.dart';

/// The kitchen printers, for a manager: each prints for one station of the menu or several, by its address
/// (typed, or picked from the printers the hub finds on the LAN: the magnifier), in the language the printer
/// itself answers with (Auto) or one set by hand, with the printers that take its tickets when it is down,
/// in order (never round in a loop). A printer for several stations prints a send on one ticket or on a
/// ticket for each station, with the stations grouped on its card sharing one. The screen says which stations the menu prints at and have no printer yet (one tap adds it)
/// and sets the station a to-go order prints whole at. The hub keeps it all and routes the next ticket by
/// it. Behind the manager PIN, from Location settings. Nothing is kept as it is changed: a bar with Save
/// comes up at the bottom of the screen with the first change ([SaveBarScaffold]).
///
/// The print log opens from here ([PrintLogScreen]): everything the printers printed, each paper on the
/// screen, and Reprint. The row at the top shows every printer's prints, a printer's own Log button its own.
class PrintersScreen extends StatefulWidget {
  const PrintersScreen({super.key, required this.api, required this.token, this.addresses});

  final PosApi api;
  final String token;

  /// Addresses that name the subnets to look for printers on: this terminal's own and the hub's. Found by
  /// the screen itself when left out.
  final List<String>? addresses;

  @override
  State<PrintersScreen> createState() => _PrintersScreenState();
}

/// The printers screen's start and end: it reads the printers when it opens and lets go of every row's boxes.
/// The rest of it is in `printers/`, a file for each thing the screen does (what a printer and a station are
/// called, the rows, finding a printer on the network, the fallbacks, what the hub keeps, a printer's papers,
/// a printer's card), each a mixin on [_PrintersCore] (`printers/state.dart`), which holds what more than one
/// of them reads; `printers/view.dart` is `build`. A new method goes into the file of its part, never here
/// (test/screens_shape_test.dart).
class _PrintersScreenState extends _PrintersCore
    with
        _PrintersNames,
        _PrintersRows,
        _PrintersFinding,
        _PrintersFallbacks,
        _PrintersKeeping,
        _PrintersPapers,
        _PrintersCard,
        _PrintersView {
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final row in _rows) {
      row.dispose();
    }
    super.dispose();
  }
}
