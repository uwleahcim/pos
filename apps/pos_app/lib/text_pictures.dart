/// Pictures and files the staff put in a text to a customer (docs/text-inbox.md, "Instant delivery and
/// pictures" and "Files the staff send").
///
/// A picture is chosen from the device's photos (a file on a Mac) or taken with its camera, and made to fit
/// a text before it leaves the device: a phone's photo is ten times what a phone company carries. What
/// goes to the hub is a JPEG no wider or taller than [textPictureSide] and no heavier than
/// [textPictureBytes], so five of them stay under what the hub takes for one text.
///
/// Any other file (a PDF, a spreadsheet, a contact) is chosen with the device's own file chooser and goes
/// to the hub as it is, under its name. The hub says which way it then goes: in the text, where the phone
/// companies carry its kind, or as a link at the end of the words ([TextAttachment.asLink] says beforehand).
library;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

/// Where a picture for a text comes from.
enum PictureFrom { library, camera }

/// Asks the person at the screen for pictures, at the most [most] of them (one more may come back, so the
/// screen can say that some were left out). Each comes back fitted for a text; null stands for one that
/// could not be read as a picture. Nothing when they chose none. A device that will not open its photos or
/// its camera throws.
typedef PicturePick = Future<List<Uint8List?>> Function(PictureFrom from, int most);

/// The widest or tallest a picture goes in a text, in pixels: plenty for a dish, a receipt or a storefront.
const textPictureSide = 1600;

/// The most one picture weighs once it is fitted, in bytes.
const textPictureBytes = 900000;

/// Whether this device takes a photo for a text: a phone or a tablet does. A Mac chooses a file.
bool get takesPhotos =>
    !kIsWeb && (defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.android);

/// The device's own way of choosing pictures ([PicturePick]).
Future<List<Uint8List?>> pickPictures(PictureFrom from, int most) async {
  final picker = ImagePicker();
  final side = textPictureSide.toDouble();
  final List<XFile> files;
  if (from == PictureFrom.camera) {
    final taken = await picker.pickImage(
      source: ImageSource.camera,
      maxWidth: side,
      maxHeight: side,
      imageQuality: 85,
      requestFullMetadata: false,
    );
    files = [?taken];
  } else {
    files = await picker.pickMultiImage(
      maxWidth: side,
      maxHeight: side,
      imageQuality: 85,
      limit: most < 1 ? 1 : most,
      requestFullMetadata: false,
    );
  }
  final fitted = <Uint8List?>[];
  // not every device holds the choosing to `most`: one more than fits tells the screen so, the rest are left
  for (final file in files.take(most + 1)) {
    Uint8List? raw;
    try {
      raw = await file.readAsBytes();
    } on Object {
      raw = null; // it was there to choose and is not there to read
    }
    fitted.add(raw == null ? null : await compute(fitForText, raw));
  }
  return fitted;
}

bool _gif(Uint8List raw) =>
    raw.length > 6 && raw[0] == 0x47 && raw[1] == 0x49 && raw[2] == 0x46 && raw[3] == 0x38; // "GIF8"

/// [raw] as it goes in a text: turned the way it was taken, no larger than [textPictureSide] a side, as a
/// JPEG of at most [textPictureBytes]. A small GIF goes as it is, so one that moves keeps moving. Null for
/// what is no picture this device can read (a HEIC file on a Mac, a PDF, a video).
Uint8List? fitForText(Uint8List raw) {
  try {
    if (_gif(raw) && raw.length <= textPictureBytes) return raw;
    final decoded = img.decodeImage(raw);
    if (decoded == null) return null;
    var image = img.bakeOrientation(decoded);
    if (image.numChannels == 4) {
      // a JPEG has no see-through: what was clear becomes white, not black
      final white = img.Image(width: image.width, height: image.height)..clear(img.ColorRgb8(255, 255, 255));
      image = img.compositeImage(white, image);
    }
    for (final (side, quality) in const [(textPictureSide, 82), (1280, 74), (1024, 66), (800, 58)]) {
      final jpeg = img.encodeJpg(_within(image, side), quality: quality);
      if (jpeg.length <= textPictureBytes) return jpeg;
    }
    return null;
  } on Object {
    return null; // a file that only looked like a picture
  }
}

img.Image _within(img.Image image, int side) {
  if (image.width <= side && image.height <= side) return image;
  return image.width >= image.height
      ? img.copyResize(image, width: side, interpolation: img.Interpolation.average)
      : img.copyResize(image, height: side, interpolation: img.Interpolation.average);
}

/// A file as the person chose it for a text: its [name], how much it weighs, and what it holds. [bytes] is
/// null for one that was not read: it is heavier than a text's files may be together, or the device would
/// not hand it over. [fitted] is the file as a picture made to fit a text ([fitForText]), where its name
/// says it is a picture and the device could read it as one: it then goes like one from the photos.
class PickedFile {
  const PickedFile(this.name, this.size, this.bytes, {this.fitted});

  final String name;
  final int size;
  final Uint8List? bytes;
  final Uint8List? fitted;
}

/// Asks the person at the screen for files of any kind. A file heavier than [most] bytes is named and not
/// read. Nothing when they chose none. A device that will not open its files throws.
typedef FilePick = Future<List<PickedFile>> Function(int most);

/// The device's own way of choosing files ([FilePick]): its file chooser, with nothing left out.
Future<List<PickedFile>> pickFiles(int most) async {
  final chosen = await openFiles();
  final files = <PickedFile>[];
  for (final file in chosen) {
    var size = 0;
    Uint8List? bytes;
    try {
      size = await file.length();
      if (size <= most) bytes = await file.readAsBytes();
    } on Object {
      bytes = null; // it was there to choose and is not there to read
    }
    final fitted = bytes != null && namedAPicture(file.name) ? await compute(fitForText, bytes) : null;
    files.add(PickedFile(file.name, bytes?.length ?? size, bytes, fitted: fitted));
  }
  return files;
}

/// What a file's name ends in, small: `xlsx` of `Prices.XLSX`. Nothing for a name without an ending.
String fileEnding(String name) {
  final dot = name.lastIndexOf('.');
  if (dot <= 0 || dot == name.length - 1) return '';
  final end = name.substring(dot + 1).toLowerCase();
  return RegExp(r'^[a-z0-9]{1,8}$').hasMatch(end) ? end : '';
}

const _pictureEndings = {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp', 'tif', 'tiff', 'heic', 'heif'};

/// Whether a chosen file is a picture by its name, to be fitted like one from the photos ([fitForText]).
bool namedAPicture(String name) => _pictureEndings.contains(fileEnding(name));

/// Something that goes with the text in the box: a picture, fitted for a text, or a file as it is.
class TextAttachment {
  const TextAttachment.picture(this.bytes) : name = '';
  const TextAttachment.file(this.name, this.bytes);

  /// A file's name; empty for a picture.
  final String name;
  final Uint8List bytes;

  bool get isPicture => name.isEmpty;
}

/// Which of the files in the box go as a link, by what the hub says a text carries: [carried] are the
/// endings of the kinds that go in the text itself, while those files stay under [fileBytes] together, in
/// the order they were chosen. The hub decides when the text is sent, by what each file is and not by its
/// name; this says the same beforehand for a file that is what it is called.
List<bool> goAsLinks(List<TextAttachment> attached, {required List<String> carried, required int fileBytes}) {
  var room = fileBytes;
  final links = <bool>[];
  for (final one in attached) {
    if (one.isPicture) {
      links.add(false);
    } else if (carried.contains(fileEnding(one.name)) && one.bytes.length <= room) {
      room -= one.bytes.length;
      links.add(false);
    } else {
      links.add(true);
    }
  }
  return links;
}

/// How much a file weighs, as a person reads it: `812 bytes`, `248 KB`, `1.2 MB`.
String sizeWords(int bytes) {
  if (bytes < 1000) return bytes == 1 ? '1 byte' : '$bytes bytes';
  if (bytes < 1000000) return '${(bytes / 1000).round()} KB';
  final mb = bytes / 1000000;
  return '${mb >= 10 ? mb.round() : mb.toStringAsFixed(1)} MB';
}
