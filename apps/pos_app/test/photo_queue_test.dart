// The audit photos waiting for a hub (audit of 2026-11-29, 3.2): kept on disk and not in memory, named
// apart, and never thrown away for an answer that is not about the photo.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/camera.dart';
import 'package:pos_app/photos.dart';
import 'package:pos_app/queue_store.dart';
import 'package:pos_app/session.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SnapCamera extends EventCamera {
  @override
  bool get ready => true;
  @override
  String? get error => null;
  @override
  Widget preview() => const SizedBox();
  @override
  Future<Uint8List?> snap() async => Uint8List.fromList([0xff, 0xd8, 0xff, 0xd9]);
}

/// A hub that takes photos, or answers what it is told to.
class PhotoHub {
  var up = true;
  final taken = <Map<String, dynamic>>[];
  final next = <http.Response>[];
  Completer<void>? gate;
  var asked = 0;

  http.Client client() => MockClient((request) async {
    if (!up) throw http.ClientException('connection refused', request.url);
    asked += 1;
    await gate?.future;
    if (next.isNotEmpty) return next.removeAt(0);
    taken.add(jsonDecode(request.body) as Map<String, dynamic>);
    return http.Response('{}', 202);
  });
}

/// A folder whose disk can be made to fail.
class FailingFolder extends FolderStore {
  FailingFolder(super.folder, {required super.id});
  var broken = false;
  @override
  Future<void> add(List<Map<String, dynamic>> items) async {
    if (broken) throw const FileSystemException('No space left on device');
    await super.add(items);
  }
}

void main() {
  Future<(PhotoQueue, PhotoHub, Directory)> queue({
    int keep = 50,
    bool failing = false,
    DateTime Function()? clock,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final settings = Settings(
      device: 'mac1',
      endpoints: const ['http://hub1:8000'],
      prefs: await SharedPreferences.getInstance(),
    );
    final hub = PhotoHub();
    final api = PosApi(settings, client: hub.client(), timeout: const Duration(milliseconds: 200));
    final dir = await Directory.systemTemp.createTemp('pos_photos');
    addTearDown(() => dir.delete(recursive: true));
    final store = failing
        ? (FailingFolder(dir, id: PhotoQueue.idField)..broken = true)
        : FolderStore(dir, id: PhotoQueue.idField);
    final photos = PhotoQueue(api, settings, SnapCamera(), Session(api), store: store, keep: keep, clock: clock);
    return (photos, hub, dir);
  }

  test('photos waiting for a hub are on disk and not in memory, and go whole when it answers', () async {
    final (photos, hub, dir) = await queue();
    hub.up = false;
    for (var i = 0; i < 4; i++) {
      await photos.capture('fire', opId: 'op$i');
    }
    await photos.flush();
    expect(photos.pending, 4);
    expect(dir.listSync(), hasLength(4));
    expect(photos.waiting.where((photo) => photo.containsKey('jpeg_b64')), isEmpty, reason: 'only what names them');
    hub.up = true;
    await photos.flush();
    expect([for (final photo in hub.taken) photo['op_id']], ['op0', 'op1', 'op2', 'op3']);
    expect(hub.taken.every((photo) => photo['jpeg_b64'] == base64Encode([0xff, 0xd8, 0xff, 0xd9])), isTrue);
    expect(dir.listSync(), isEmpty);
    photos.dispose();
  });

  test('after a restart the waiting photos are read from disk one at a time as they go', () async {
    final (photos, hub, dir) = await queue();
    hub.up = false;
    await photos.capture('fire', opId: 'op0');
    await photos.capture('close', opId: 'op1');
    photos.dispose();

    final settings = Settings(device: 'mac1', endpoints: const ['http://hub1:8000']);
    final api = PosApi(settings, client: hub.client(), timeout: const Duration(milliseconds: 200));
    final again = PhotoQueue(
      api,
      settings,
      SnapCamera(),
      Session(api),
      store: FolderStore(dir, id: PhotoQueue.idField),
    );
    await again.restore();
    await again.flush();
    expect(again.pending, 2);
    expect(again.waiting.where((photo) => photo.containsKey('jpeg_b64')), isEmpty);
    hub.up = true;
    await again.flush();
    expect([for (final photo in hub.taken) photo['op_id']], ['op0', 'op1']);
    expect(hub.taken.every((photo) => (photo['jpeg_b64'] as String).isNotEmpty), isTrue);
    again.dispose();
  });

  test('photos taken in the same instant are named apart', () async {
    final instant = DateTime(2026, 11, 30, 19, 30); // a clock that does not move between two photos
    final (photos, hub, dir) = await queue(clock: () => instant);
    hub.up = false;
    await Future.wait([for (var i = 0; i < 20; i++) photos.capture('fire', opId: 'op$i')]);
    final ids = {for (final photo in photos.waiting) photo['photo_id']};
    expect(ids, hasLength(20), reason: 'a second photo under the first one\'s name replaced it at the hub');
    expect(dir.listSync(), hasLength(20));
    photos.dispose();
  });

  test('a photo is not thrown away for an answer that is not about the photo', () async {
    for (final status in [401, 408, 429]) {
      final (photos, hub, dir) = await queue();
      hub.next.add(http.Response('<html>not now</html>', status));
      await photos.capture('void', opId: 'op-$status');
      await photos.flush();
      expect(photos.pending, 1, reason: '$status says nothing about the picture');
      expect(dir.listSync(), hasLength(1));
      photos.dispose();
    }
  });

  test('a photo the hub says it will never take (not a picture, too big) is let go of', () async {
    for (final refusal in [
      http.Response(
        jsonEncode({
          'detail': {'error': 'not_jpeg'},
        }),
        422,
      ),
      http.Response(
        jsonEncode({
          'detail': {'error': 'too_large'},
        }),
        413,
      ),
    ]) {
      final (photos, hub, dir) = await queue();
      hub.next.add(refusal);
      await photos.capture('void', opId: 'bad');
      await photos.capture('void', opId: 'good');
      await photos.flush();
      expect(photos.pending, 0);
      expect([for (final photo in hub.taken) photo['op_id']], ['good']);
      expect(dir.listSync(), isEmpty);
      photos.dispose();
    }
  });

  test('a disk that takes no write stops neither the action nor the photo', () async {
    final (photos, hub, dir) = await queue(failing: true);
    await photos.capture('close', opId: 'op0'); // never throws: the action it goes with went ahead
    await photos.flush();
    expect(dir.listSync(), isEmpty);
    expect([for (final photo in hub.taken) photo['op_id']], ['op0'], reason: 'sent from memory');
    expect(photos.pending, 0);
    photos.dispose();
  });

  test('a queue closed while a photo is on its way does nothing more when the answer comes', () async {
    final (photos, hub, _) = await queue();
    hub.gate = Completer<void>();
    unawaited(photos.capture('fire', opId: 'op0'));
    // (the photo is written to a real file first, which takes the disk's time: waited for, not timed)
    for (var tries = 0; tries < 400 && hub.asked == 0; tries++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(hub.asked, 1);
    final flushing = photos.flush();
    photos.dispose();
    hub.gate!.complete();
    await flushing; // nothing thrown at a closed queue
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(hub.asked, 1);
  });
}
