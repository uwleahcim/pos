/// Customizable paper layouts and profiles (`GET/PUT /settings/print_layouts`): how kitchen tickets, guest
/// bills, paid receipts, pack sheets and bag labels are laid out on paper.
///
/// Each [LayoutProfile] belongs to a document family (`ticket`, `bill`, `pack`, `labels`), chooses a roll
/// width (`80mm` or `58mm`), states when it applies ([ProfileMatch]), and holds an ordered list of
/// [LayoutElement]s: built-in fields that can be turned on or off, resized and rearranged, alongside added
/// 2D barcodes (QR Code, PDF417, Data Matrix), monochrome logos, custom text, tip guides, dividers and
/// spacers.
///
/// Where each part lives, all of it to be had from here as before:
///
/// - `print_layouts/model.dart`: what a layout is, and everything the editor does to one.
/// - `print_layouts/dish_names.dart`: a dish's two names for its ticket, as a Dishes field prints them.
/// - `print_layouts/preview.dart`: the sample paper the editor draws by itself, before the hub's own comes.
///
/// The model knows nothing of the preview (test/print_layouts_parts_test.dart).
library;

export 'print_layouts/dish_names.dart';
export 'print_layouts/model.dart';
export 'print_layouts/preview.dart';
