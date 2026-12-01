import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// The device's folder for passing things: where a recorded call, a voice clip or a video is put for the
/// moment the device's player needs it as a file. Made here if it is not there.
///
/// Not every platform's folder is there to begin with. A Mac names a folder of the app's own inside its
/// caches (`…/Library/Caches/org.chinasky.posApp`) and leaves the making of it to whoever writes there
/// first. A file written into it before that fails with "no such folder", and that is how a recorded call
/// on a Mac said "This device could not play the recording" without ever reaching the player: on that Mac
/// neither the softphone's ring nor the kitchen's chime had sounded yet (the audio plugin keeps their sounds
/// in the same folder, and makes it for them).
///
/// Whatever writes into this folder asks for it here and never from the plugin itself;
/// test/passing_folder_test.dart holds lib/ to that. [named] stands in for the plugin in tests.
Future<Directory> passingFolder({Future<Directory> Function()? named}) async {
  final folder = await (named ?? getTemporaryDirectory)();
  return folder.create(recursive: true);
}
