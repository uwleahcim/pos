import 'package:flutter_test/flutter_test.dart';
import 'package:pos_app/device_keys.dart';
import 'package:pos_app/phone.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'keychain.dart';

/// The two secrets a terminal holds, on a device with a keychain for them (docs/security.md, "What a backup
/// of the device carries"): the screen's key and the phone's secret are kept there and not in the settings
/// file, what an older build left in the file is moved, and a keychain that refuses loses nothing.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const enrolled = {'device': 'ipad1', 'screen_key': 'key-s1', 'screen_id': 's1', 'screen_name': 'ipad1'};
  const withPhone = {
    'device': 'ipad1',
    'phone_enabled': true,
    'phone_server': 'pbx.example',
    'phone_port': 8089,
    'phone_extension': '204',
    'phone_secret': 'sip-secret',
  };

  /// What the settings file holds under a name.
  Future<Object?> filed(String name) async => (await SharedPreferences.getInstance()).get(name);

  group('the keychain, from the app', () {
    test('what it is given it keeps, gives back, and lets go', () async {
      final keys = Keychain().keys;
      expect(await keys.read('screen_key'), isNull);
      expect(await keys.keep('screen_key', 'key-s1'), isTrue);
      expect(await keys.read('screen_key'), 'key-s1');
      expect(await keys.keep('screen_key', 'key-s2'), isTrue, reason: 'in place of the one before');
      expect(await keys.read('screen_key'), 'key-s2');
      expect(await keys.forget('screen_key'), isTrue);
      expect(await keys.read('screen_key'), isNull);
      expect(await keys.forget('screen_key'), isTrue, reason: 'nothing there is nothing left');
    });

    test('one that refuses is said by what comes back: nothing is thrown', () async {
      final keychain = Keychain()..held['screen_key'] = 'key-s1';
      keychain.refuses = true;
      expect(await keychain.keys.read('screen_key'), isNull);
      expect(await keychain.keys.keep('screen_key', 'key-s2'), isFalse);
      expect(await keychain.keys.forget('screen_key'), isFalse);
      expect(keychain.held, {'screen_key': 'key-s1'});
    });

    test('one that is not there to answer is said the same way', () async {
      final keychain = Keychain()..gone();
      expect(await keychain.keys.read('screen_key'), isNull);
      expect(await keychain.keys.keep('screen_key', 'key-s1'), isFalse);
      expect(await keychain.keys.forget('screen_key'), isFalse);
    });

    test('one that never answers is waited for so long and no longer', () async {
      final keychain = Keychain()..held['screen_key'] = 'key-s1';
      keychain.silent = true;
      const keys = DeviceKeys(patience: Duration(milliseconds: 20));
      expect(await keys.read('screen_key'), isNull);
      expect(await keys.keep('screen_key', 'key-s2'), isFalse);
      expect(await keys.forget('screen_key'), isFalse);
      expect(keychain.asked, ['read screen_key', 'write screen_key', 'remove screen_key']);
    });

    test('a secret counts as kept only once the keychain gives the same one back', () async {
      final keychain = Keychain()..keepsNothing = true;
      expect(await keychain.keys.keep('screen_key', 'key-s1'), isFalse);
      keychain.held['screen_key'] = 'another';
      expect(await keychain.keys.keep('screen_key', 'key-s1'), isFalse);
    });

    test('the machine these tests run on has none for the app, as Android and a Mac have none', () {
      expect(DeviceKeys.forPlatform(), isNull);
    });
  });

  group('what an older build left in the settings', () {
    test('the screen\'s key moves to the keychain, and is in the settings no more', () async {
      SharedPreferences.setMockInitialValues(enrolled);
      final keychain = Keychain();
      final settings = await Settings.load(keys: keychain.keys);
      expect(settings.screenKey, 'key-s1');
      expect(keychain.held, {'screen_key': 'key-s1'});
      expect(await filed('screen_key'), isNull);
      expect(await filed('screen_id'), 's1', reason: 'what is no secret stays where it was');
      expect(settings.keyInKeychain, isTrue);
      // and the next start finds it there
      final again = await Settings.load(keys: keychain.keys);
      expect((again.screenKey, again.screenId, again.screenName), ('key-s1', 's1', 'ipad1'));
      expect(again.keyInKeychain, isTrue);
    });

    test('the phone\'s secret moves as well', () async {
      SharedPreferences.setMockInitialValues(withPhone);
      final keychain = Keychain();
      final settings = await Settings.load(keys: keychain.keys);
      expect(settings.phone.secret, 'sip-secret');
      expect(keychain.held, {'phone_secret': 'sip-secret'});
      expect(await filed('phone_secret'), isNull);
      final again = await Settings.load(keys: keychain.keys);
      expect((again.phone.extension, again.phone.secret), ('204', 'sip-secret'));
    });

    test(
      'a keychain that refuses changes nothing: the key is used from the settings, and moved when it can be',
      () async {
        SharedPreferences.setMockInitialValues(enrolled);
        final keychain = Keychain()..refuses = true;
        final settings = await Settings.load(keys: keychain.keys);
        expect(settings.screenKey, 'key-s1');
        expect(await filed('screen_key'), 'key-s1');
        expect(keychain.held, isEmpty);
        expect(settings.keyInKeychain, isFalse);
        keychain.refuses = false;
        final again = await Settings.load(keys: keychain.keys);
        expect(again.screenKey, 'key-s1');
        expect(keychain.held, {'screen_key': 'key-s1'});
        expect(await filed('screen_key'), isNull);
        expect(again.keyInKeychain, isTrue);
      },
    );

    test('a keychain that is not there changes nothing either', () async {
      SharedPreferences.setMockInitialValues({...enrolled, ...withPhone});
      final keychain = Keychain()..gone();
      final settings = await Settings.load(keys: keychain.keys);
      expect((settings.screenKey, settings.phone.secret), ('key-s1', 'sip-secret'));
      expect((await filed('screen_key'), await filed('phone_secret')), ('key-s1', 'sip-secret'));
      expect(settings.keyInKeychain, isFalse);
    });

    test('a keychain that never answers does not keep the app from starting', () async {
      SharedPreferences.setMockInitialValues({...enrolled, ...withPhone});
      Keychain().silent = true;
      final settings = await Settings.load(keys: const DeviceKeys(patience: Duration(milliseconds: 20)));
      expect((settings.screenKey, settings.phone.secret), ('key-s1', 'sip-secret'));
      expect((await filed('screen_key'), await filed('phone_secret')), ('key-s1', 'sip-secret'));
      expect(settings.keyInKeychain, isFalse);
    });

    test('the key leaves the settings only once the keychain gave it back', () async {
      SharedPreferences.setMockInitialValues(enrolled);
      final keychain = Keychain()..keepsNothing = true;
      final settings = await Settings.load(keys: keychain.keys);
      expect(settings.screenKey, 'key-s1');
      expect(await filed('screen_key'), 'key-s1');
      expect(settings.keyInKeychain, isFalse);
    });

    test('a phone that was given no secret has nothing to move', () async {
      SharedPreferences.setMockInitialValues({...withPhone, 'phone_secret': ''});
      final keychain = Keychain();
      final settings = await Settings.load(keys: keychain.keys);
      expect(settings.phone.secret, '');
      expect(keychain.held, isEmpty);
      expect(keychain.asked, isEmpty);
    });
  });

  group('a key enrolled on a device with a keychain', () {
    test('goes to the keychain and not to the settings, and is there when the app starts again', () async {
      SharedPreferences.setMockInitialValues({'device': 'ipad1'});
      final keychain = Keychain();
      final settings = await Settings.load(keys: keychain.keys);
      expect((settings.enrolled, settings.keyInKeychain), (false, null));
      await settings.saveScreenKey(key: 'key-s1', screenId: 's1', name: 'ipad1', by: 'Mike', atMs: 1700000000000);
      expect(keychain.held, {'screen_key': 'key-s1'});
      expect(await filed('screen_key'), isNull);
      expect(settings.keyInKeychain, isTrue);
      final again = await Settings.load(keys: keychain.keys);
      expect(
        (again.screenKey, again.screenId, again.screenBy, again.screenMs),
        ('key-s1', 's1', 'Mike', 1700000000000),
      );
    });

    test('the key the hub makes again takes its place there', () async {
      SharedPreferences.setMockInitialValues(enrolled);
      final keychain = Keychain();
      final settings = await Settings.load(keys: keychain.keys);
      await settings.renewScreenKey('key-s1-again');
      expect(keychain.held, {'screen_key': 'key-s1-again'});
      expect(await filed('screen_key'), isNull);
      expect((await Settings.load(keys: keychain.keys)).screenKey, 'key-s1-again');
    });

    test('a key the keychain refuses is kept in the settings, so the screen goes on working', () async {
      SharedPreferences.setMockInitialValues({'device': 'ipad1'});
      final keychain = Keychain()..refuses = true;
      final settings = await Settings.load(keys: keychain.keys);
      await settings.saveScreenKey(key: 'key-s1', screenId: 's1', name: 'ipad1');
      expect(settings.screenKey, 'key-s1');
      expect(await filed('screen_key'), 'key-s1');
      expect(settings.keyInKeychain, isFalse);
      // the next start, with a keychain that answers, moves it
      keychain.refuses = false;
      final again = await Settings.load(keys: keychain.keys);
      expect(again.screenKey, 'key-s1');
      expect(keychain.held, {'screen_key': 'key-s1'});
      expect(await filed('screen_key'), isNull);
    });

    test('a newer key the keychain refused wins over the older one it holds', () async {
      SharedPreferences.setMockInitialValues(enrolled);
      final keychain = Keychain();
      final settings = await Settings.load(keys: keychain.keys);
      keychain.refuses = true;
      await settings.renewScreenKey('key-s1-again');
      expect(keychain.held, {'screen_key': 'key-s1'});
      expect(await filed('screen_key'), 'key-s1-again');
      expect(settings.keyInKeychain, isFalse);
      keychain.refuses = false;
      final again = await Settings.load(keys: keychain.keys);
      expect(again.screenKey, 'key-s1-again');
      expect(keychain.held, {'screen_key': 'key-s1-again'});
      expect(await filed('screen_key'), isNull);
    });

    test('a key the keychain takes after one it refused leaves none in the settings', () async {
      SharedPreferences.setMockInitialValues({'device': 'ipad1'});
      final keychain = Keychain()..refuses = true;
      final settings = await Settings.load(keys: keychain.keys);
      await settings.saveScreenKey(key: 'key-s1', screenId: 's1', name: 'ipad1');
      keychain.refuses = false;
      await settings.renewScreenKey('key-s1-again');
      expect(keychain.held, {'screen_key': 'key-s1-again'});
      expect(await filed('screen_key'), isNull, reason: 'an older one left there would be taken for the newer');
      expect(settings.keyInKeychain, isTrue);
    });

    test('a key a manager took back is gone from the keychain and from the settings', () async {
      SharedPreferences.setMockInitialValues(enrolled);
      final keychain = Keychain();
      final settings = await Settings.load(keys: keychain.keys);
      await settings.forgetScreenKey();
      expect(keychain.held, isEmpty);
      expect((await filed('screen_key'), await filed('screen_id')), (null, null));
      final again = await Settings.load(keys: keychain.keys);
      expect((again.enrolled, again.keyInKeychain), (false, null));
    });

    test('a key the keychain would not let go is not used again', () async {
      SharedPreferences.setMockInitialValues(enrolled);
      final keychain = Keychain();
      final settings = await Settings.load(keys: keychain.keys);
      keychain.refuses = true;
      await settings.forgetScreenKey();
      expect(settings.enrolled, isFalse);
      expect(keychain.held, {'screen_key': 'key-s1'});
      keychain.refuses = false;
      final again = await Settings.load(keys: keychain.keys);
      expect(again.enrolled, isFalse);
      // and the next enrollment writes over it
      await again.saveScreenKey(key: 'key-s2', screenId: 's2', name: 'ipad1');
      expect(keychain.held, {'screen_key': 'key-s2'});
      expect((await Settings.load(keys: keychain.keys)).screenKey, 'key-s2');
    });
  });

  group('what a deleted app left in the keychain', () {
    // iOS keeps an app's keychain items when the app is deleted; its settings and files go
    test('is not the key of the app put on again, which starts as a new one', () async {
      SharedPreferences.setMockInitialValues({});
      final keychain = Keychain()..held.addAll({'screen_key': 'key-s1', 'phone_secret': 'sip-secret'});
      final settings = await Settings.load(keys: keychain.keys);
      expect((settings.enrolled, settings.phone.secret), (false, ''));
      expect(keychain.asked, isEmpty, reason: 'nothing is read, and nothing is taken out as the app starts');
    });

    test('is written over when the screen is enrolled and the phone set up', () async {
      SharedPreferences.setMockInitialValues({});
      final keychain = Keychain()..held.addAll({'screen_key': 'key-old', 'phone_secret': 'old-secret'});
      final settings = await Settings.load(keys: keychain.keys);
      await settings.saveScreenKey(key: 'key-s1', screenId: 's1', name: 'ipad1');
      await settings.savePhone(
        const PhoneSettings(enabled: true, server: 'pbx.example', extension: '204', secret: 'sip-secret'),
      );
      expect(keychain.held, {'screen_key': 'key-s1', 'phone_secret': 'sip-secret'});
      final again = await Settings.load(keys: keychain.keys);
      expect((again.screenKey, again.phone.secret), ('key-s1', 'sip-secret'));
    });
  });

  group('the phone\'s secret on a device with a keychain', () {
    const phone = PhoneSettings(enabled: true, server: 'pbx.example', extension: '204', secret: 'sip-secret');

    test('goes to the keychain, and the rest of the phone to the settings', () async {
      SharedPreferences.setMockInitialValues({'device': 'ipad1'});
      final keychain = Keychain();
      final settings = await Settings.load(keys: keychain.keys);
      await settings.savePhone(phone);
      expect(keychain.held, {'phone_secret': 'sip-secret'});
      expect((await filed('phone_secret'), await filed('phone_extension')), (null, '204'));
      final again = await Settings.load(keys: keychain.keys);
      expect((again.phone.enabled, again.phone.server, again.phone.secret), (true, 'pbx.example', 'sip-secret'));
    });

    test('a secret taken off the phone is taken out of the keychain', () async {
      SharedPreferences.setMockInitialValues(withPhone);
      final keychain = Keychain();
      final settings = await Settings.load(keys: keychain.keys);
      await settings.savePhone(const PhoneSettings(enabled: true, server: 'pbx.example', extension: '204'));
      expect(keychain.held, isEmpty);
      expect((await Settings.load(keys: keychain.keys)).phone.secret, '');
    });

    test('a secret taken off while the keychain refused stays off', () async {
      SharedPreferences.setMockInitialValues(withPhone);
      final keychain = Keychain();
      final settings = await Settings.load(keys: keychain.keys);
      keychain.refuses = true;
      await settings.savePhone(const PhoneSettings(enabled: true, server: 'pbx.example', extension: '204'));
      expect(keychain.held, {'phone_secret': 'sip-secret'});
      keychain.refuses = false;
      expect((await Settings.load(keys: keychain.keys)).phone.secret, '');
    });

    test('a secret the keychain refuses is kept in the settings', () async {
      SharedPreferences.setMockInitialValues({'device': 'ipad1'});
      final keychain = Keychain()..refuses = true;
      final settings = await Settings.load(keys: keychain.keys);
      await settings.savePhone(phone);
      expect(await filed('phone_secret'), 'sip-secret');
      expect((await Settings.load(keys: keychain.keys)).phone.secret, 'sip-secret');
    });
  });

  group('a device with no keychain for the app', () {
    test('keeps both in its settings, as before', () async {
      SharedPreferences.setMockInitialValues({'device': 't1'});
      final settings = await Settings.load();
      await settings.saveScreenKey(key: 'key-s1', screenId: 's1', name: 't1');
      await settings.savePhone(
        const PhoneSettings(enabled: true, server: 'pbx.example', extension: '204', secret: 'sip-secret'),
      );
      expect((await filed('screen_key'), await filed('phone_secret')), ('key-s1', 'sip-secret'));
      expect(settings.keyInKeychain, isNull);
      final again = await Settings.load();
      expect((again.screenKey, again.phone.secret), ('key-s1', 'sip-secret'));
      await again.forgetScreenKey();
      expect(await filed('screen_key'), isNull);
      await again.savePhone(const PhoneSettings());
      expect(await filed('phone_secret'), '');
    });
  });
}
