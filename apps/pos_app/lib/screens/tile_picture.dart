import 'package:material_ui/material_ui.dart';

/// The width a picture is decoded at for a tile [side] wide that it fills ([BoxFit.cover]): the tile in the
/// dots of this screen, twice over, so that a picture up to twice as wide as it is tall still fills the tile
/// sharply. A picture never grows by it (one smaller than this is decoded as it is).
///
/// A decoded picture takes four bytes a dot whatever its file weighs: a phone's photo of twelve million
/// dots is 48 MB, and it was decoded whole for a tile of 132 (audit of 2026-12-24, part 4). Shown large, a
/// picture is decoded whole, as before.
int tileDecodeWidth(BuildContext context, double side) => (side * MediaQuery.devicePixelRatioOf(context) * 2).ceil();
