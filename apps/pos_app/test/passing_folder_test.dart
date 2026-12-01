// The device's folder for passing things (lib/passing_folder.dart): a recorded call, a voice clip or a video
// is a file there for as long as the device's player needs one. A Mac names a folder that nothing has made
// (`…/Library/Caches/org.chinasky.posApp`), and a recorded call could not be played on one for that reason
// alone, so the folder is made by whoever asks for it, and everything in lib/ asks here.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pos_app/passing_folder.dart';

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('pos_passing');
    addTearDown(() => dir.delete(recursive: true));
  });

  test('a folder the device names and has not made is made, with the folders above it', () async {
    final named = Directory('${dir.path}/Library/Caches/org.chinasky.posApp');
    expect(named.existsSync(), isFalse);
    final folder = await passingFolder(named: () async => named);
    expect(folder.path, named.path);
    expect(named.existsSync(), isTrue);
    await File('${folder.path}/pos-call-1.mp3').writeAsBytes([1, 2, 3], flush: true); // a file can be put there
  });

  test('a folder that is there is left as it is, with what is in it', () async {
    final kept = File('${dir.path}/a-ring.mp3')..writeAsBytesSync([7]);
    final folder = await passingFolder(named: () async => dir);
    expect(folder.path, dir.path);
    expect(kept.readAsBytesSync(), [7]);
  });

  test('nothing in lib/ asks the plugin for that folder itself: it may not be there', () {
    final asking = [
      for (final entry in Directory('lib').listSync(recursive: true))
        if (entry is File && entry.path.endsWith('.dart') && entry.readAsStringSync().contains('getTemporaryDirectory'))
          entry.path.replaceAll(r'\', '/'),
    ];
    expect(asking, ['lib/passing_folder.dart'], reason: 'ask passingFolder() for it: that one makes the folder');
  });
}
