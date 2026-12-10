// A new thing a screen names itself, so that one sent twice is made once (docs/hub-reliability.md): the id
// belongs to the words, and is used up only by an answer that says the thing was made.

import 'package:flutter_test/flutter_test.dart';
import 'package:pos_app/api.dart' show ApiException;
import 'package:pos_app/made_once.dart';

typedef Party = (String, int);

void main() {
  final shape = RegExp(r'^[0-9a-f]{32}$');

  test('an id is shaped as the hub shapes its own, and no two are the same', () {
    final ids = {for (var i = 0; i < 2000; i++) newThingId()};
    expect(ids, hasLength(2000));
    expect(ids.every(shape.hasMatch), isTrue);
  });

  test('the same words go under the same id until the hub says the thing was made', () async {
    final once = MadeOnce<Party>();
    final sent = <String>[];
    Future<String> lost(String id) async {
      sent.add(id);
      throw ApiException('no answer');
    }

    Future<String> refused(String id) async {
      sent.add(id);
      throw ApiException('too_many', status: 409);
    }

    Future<String> made(String id) async {
      sent.add(id);
      return 'made $id';
    }

    expect(once.unsent, isNull);
    await expectLater(once.send(('Chen', 4), lost), throwsA(isA<ApiException>()));
    expect(once.unsent, ('Chen', 4));
    // nothing answered, and then the hub refused: whatever it made, it made under this id
    await expectLater(once.send(('Chen', 4), refused), throwsA(isA<ApiException>()));
    expect(await once.send(('Chen', 4), made), 'made ${sent.first}');
    expect(sent, hasLength(3));
    expect(sent.toSet(), hasLength(1));
    expect(sent.first, matches(shape));
    expect(once.unsent, isNull);

    // made: the same words sent now are another party of that name
    expect(await once.send(('Chen', 4), made), isNot('made ${sent.first}'));
    expect(sent.toSet(), hasLength(2));
  });

  test('other words are another thing, and get another id', () async {
    final once = MadeOnce<Party>();
    final sent = <String>[];
    Future<void> lost(String id) async {
      sent.add(id);
      throw ApiException('no answer');
    }

    await expectLater(once.send(('Chen', 4), lost), throwsA(isA<ApiException>()));
    await expectLater(once.send(('Chen', 5), lost), throwsA(isA<ApiException>()));
    expect(sent.toSet(), hasLength(2));
    expect(once.unsent, ('Chen', 5));
    // put back as they were first, the words are the first thing again
    await expectLater(once.send(('Chen', 4), lost), throwsA(isA<ApiException>()));
    expect(sent, [sent[0], sent[1], sent[0]]);
    expect(once.unsent, ('Chen', 4));
  });
}
