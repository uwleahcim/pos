import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../print_layouts.dart';
import '../print_log.dart';
import '../print_sizes.dart';
import '../restaurant.dart';
import 'comes_over.dart';
import 'expressive.dart';
import 'fold_away.dart';
import 'keeps_its_taps.dart';
import 'not_read.dart';
import 'one_line.dart';
import 'paper_feed.dart';
import 'paper_view.dart';
import 'print_layouts_dialogs.dart';
import 'restaurant_details_screen.dart';
import 'save_bar.dart';
import 'say.dart';
import 'second_touch.dart' show Turns;
import 'sheet.dart';
import 'text_size_picker.dart';
import 'theme.dart';
import 'words_room.dart';

part 'print_layouts/state.dart';
part 'print_layouts/preview.dart';
part 'print_layouts/loading.dart';
part 'print_layouts/saving.dart';
part 'print_layouts/changes.dart';
part 'print_layouts/profiles.dart';
part 'print_layouts/organizer.dart';
part 'print_layouts/words.dart';
part 'print_layouts/adding.dart';
part 'print_layouts/restaurant.dart';
part 'print_layouts/inspector.dart';
part 'print_layouts/dragging.dart';
part 'print_layouts/row_head.dart';
part 'print_layouts/element_card.dart';
part 'print_layouts/grid.dart';
part 'print_layouts/box.dart';
part 'print_layouts/canvas.dart';
part 'print_layouts/view.dart';
part 'print_layouts/synced_text_field.dart';
part 'print_layouts/drop_target.dart';
part 'print_layouts/column_splitter.dart';

/// Editor for customizing how printers print kitchen tickets, bar tickets, guest bills, paid receipts,
/// pack sheets and bag labels: enable or disable fields, rearrange their order, change text and roll sizes,
/// add 2D barcodes (QR, PDF417, Data Matrix), monochrome logos, custom text, tip guides, dividers and
/// spacers, and manage profiles per document and order type.
class PrintLayoutsScreen extends StatefulWidget {
  const PrintLayoutsScreen({super.key, required this.api, required this.token, this.initialDocType});

  final PosApi api;
  final String token;
  final String? initialDocType;

  @override
  State<PrintLayoutsScreen> createState() => _PrintLayoutsScreenState();
}

/// The print layout editor's start and its end: the paper it was asked to open on and the first read, and
/// the wait for the next sample given up. The rest of it is in `print_layouts/`, a file for each thing the
/// screen does, each a mixin on [_PrintLayoutsCore] (`print_layouts/state.dart`), and the widgets its rows
/// are made with in files of their own; nothing but the start and the end is written here
/// (test/screens_shape_test.dart).
class _PrintLayoutsScreenState extends _PrintLayoutsCore
    with
        _PrintLayoutsPreview,
        _PrintLayoutsLoading,
        _PrintLayoutsSaving,
        _PrintLayoutsChanges,
        _PrintLayoutsProfiles,
        _PrintLayoutsOrganizer,
        _PrintLayoutsWords,
        _PrintLayoutsAdding,
        _PrintLayoutsRestaurant,
        _PrintLayoutsInspector,
        _PrintLayoutsDragging,
        _PrintLayoutsElementCard,
        _PrintLayoutsGrid,
        _PrintLayoutsBox,
        _PrintLayoutsCanvas,
        _PrintLayoutsView {
  @override
  void initState() {
    super.initState();
    if (widget.initialDocType case final dt? when docTypeLabels.containsKey(dt)) {
      _selectedDocType = dt;
    }
    _load();
  }

  @override
  void dispose() {
    _previewDebounce?.cancel();
    super.dispose();
  }
}
