// One Flutter and one version line for everybody (audit of 2026-11-29, workstream 7, item 4).
//
// The Flutter the app is built with is named in three places: this app's pubspec.yaml, the two workflows
// GitHub runs (.github/workflows), and the script that sets a cloud session up (.agents/setup.sh). When they
// drift apart, what passes in one place fails in another: the day Flutter 3.50 came out, CI turned red in
// every file with nobody having changed a thing. And the app's version is written in one place, pubspec.yaml,
// which every build reads: a build that is told another version on its command line no longer says what
// it is. Both are held here, and with them the Android build's own tools, which each Flutter wants no older
// than it says.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The repository's folder: the one above this app that holds the workflows.
Directory repository() {
  var dir = Directory.current;
  while (true) {
    if (Directory('${dir.path}/.github/workflows').existsSync()) return dir;
    if (dir.parent.path == dir.path) throw StateError('no .github/workflows above ${Directory.current.path}');
    dir = dir.parent;
  }
}

String read(String path) => File('${repository().path}/$path').readAsStringSync();

/// "3.50" of "3.50.1", ">=3.50.0" and "3.50.x".
String line(String version) {
  final parts = RegExp(r'(\d+)\.(\d+)\.(\d+|x)').firstMatch(version);
  if (parts == null) throw FormatException('no Flutter version in "$version"');
  return '${parts[1]}.${parts[2]}';
}

void main() {
  final pubspec = read('apps/pos_app/pubspec.yaml');
  final workflows = [
    for (final file in Directory('${repository().path}/.github/workflows').listSync().whereType<File>())
      if (file.path.endsWith('.yml')) file,
  ]..sort((a, b) => a.path.compareTo(b.path));

  group('the Flutter the app is built with', () {
    final asked = RegExp(r'^  flutter: "(>=\d+\.\d+\.\d+)"$', multiLine: true).firstMatch(pubspec)?[1];

    test('is named by pubspec.yaml, from one line of Flutter on', () {
      expect(asked, isNotNull, reason: 'pubspec.yaml says which Flutter the app needs (environment: flutter:)');
      expect(asked, endsWith('.0'), reason: 'the first of its line: any later 3.50 will do');
    });

    test('is the one pubspec.lock was written with', () {
      final locked = RegExp(
        r'^  flutter: "(>=\d+\.\d+\.\d+)"$',
        multiLine: true,
      ).firstMatch(read('apps/pos_app/pubspec.lock'))?[1];
      expect(locked, asked, reason: 'run `flutter pub get` with the Flutter pubspec.yaml names, and keep the lock');
    });

    test('is the one every workflow installs, from the stable channel', () {
      var installs = 0;
      for (final workflow in workflows) {
        final name = workflow.uri.pathSegments.last;
        final text = workflow.readAsStringSync();
        final steps = RegExp(r'uses: subosito/flutter-action@').allMatches(text).length;
        final versions = [
          for (final match in RegExp(r'^\s+flutter-version: (\S+)$', multiLine: true).allMatches(text)) match[1]!,
        ];
        expect(versions, hasLength(steps), reason: '$name: every step that installs Flutter says which');
        for (final version in versions) {
          expect(version, '${line(asked!)}.x', reason: '$name installs another Flutter than pubspec.yaml names');
        }
        expect(
          RegExp(r'^\s+channel: stable$', multiLine: true).allMatches(text),
          hasLength(steps),
          reason: '$name: Flutter comes from the stable channel',
        );
        installs += steps;
      }
      expect(installs, greaterThanOrEqualTo(3), reason: 'the app job, the Android job and the Apple build');
    });

    test('is the one a cloud session is set up with', () {
      final script = read('.agents/setup.sh');
      final version = RegExp(r'^FLUTTER_VERSION="(\d+\.\d+\.\d+)"$', multiLine: true).firstMatch(script)?[1];
      expect(version, isNotNull, reason: '.agents/setup.sh names the Flutter it installs');
      expect(line(version!), line(asked!), reason: '.agents/setup.sh installs another Flutter than CI');
      final others = RegExp(r'flutter[-_](?:linux_)?(\d+\.\d+\.\d+)').allMatches(script).map((match) => match[1]);
      expect(others, isEmpty, reason: 'the version is written once in the script, in FLUTTER_VERSION');
    });
  });

  group('the app\'s version', () {
    final version = RegExp(r'^version: (\S+)$', multiLine: true).firstMatch(pubspec)?[1];

    test('is three numbers and the number of the build, and no longer the one a new project starts with', () {
      expect(version, isNotNull);
      final parts = RegExp(r'^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)\+([1-9]\d*)$').firstMatch(version!);
      expect(parts, isNotNull, reason: '"$version" is not MAJOR.MINOR.PATCH+BUILD');
      expect(int.parse(parts![1]!), greaterThanOrEqualTo(1), reason: 'the app is in use: 1.0.0 or later');
    });

    test('is told to no build on its command line: pubspec.yaml is the one place', () {
      for (final workflow in workflows) {
        final text = workflow.readAsStringSync();
        final name = workflow.uri.pathSegments.last;
        expect(text, isNot(contains('--build-name')), reason: '$name builds the app as another version');
        expect(text, isNot(contains('--build-number')), reason: '$name builds the app with another build number');
      }
    });

    test('is what Android, iOS and macOS read, each in its own file', () {
      final android = read('apps/pos_app/android/app/build.gradle.kts');
      expect(android, contains('versionCode = flutter.versionCode'));
      expect(android, contains('versionName = flutter.versionName'));
      for (final plist in ['apps/pos_app/ios/Runner/Info.plist', 'apps/pos_app/macos/Runner/Info.plist']) {
        final text = read(plist);
        expect(text, contains(r'<string>$(FLUTTER_BUILD_NAME)</string>'), reason: plist);
        expect(text, contains(r'<string>$(FLUTTER_BUILD_NUMBER)</string>'), reason: plist);
      }
    });
  });

  group('the Android build', () {
    // Flutter refuses to build an Android app whose Gradle, Android Gradle plugin or Kotlin plugin is older
    // than it supports, and says so only in the Android build, which neither a cloud session nor a Mac without
    // the Android SDK runs: Flutter 3.50 refused two of the three the project had under 3.47 (the Android Gradle
    // plugin 9.1.0 and Kotlin 2.4.0), and here every test passed. The least of each is written in Flutter's own
    // Gradle plugin, and is read from there.
    final checker = File(
      '${Platform.environment['FLUTTER_ROOT']}/packages/flutter_tools/gradle/src/main/kotlin/DependencyVersionChecker.kt',
    );

    /// The least of [tool] ("Gradle", "AGP", "KGP") that the Flutter running this test builds with.
    String least(String tool) {
      final found = RegExp('error${tool}Version: \\w+ = \\w+\\((\\d+), (\\d+), (\\d+)\\)')
          .firstMatch(checker.readAsStringSync());
      if (found == null) throw StateError('${checker.path} no longer says the least $tool it builds with');
      return '${found[1]}.${found[2]}.${found[3]}';
    }

    /// Whether [version] is [least] or later, number by number: "9.5" is 9.5.0.
    bool reaches(String version, String least) {
      final has = [for (final part in version.split('.')) int.parse(part)];
      final wants = [for (final part in least.split('.')) int.parse(part)];
      for (var i = 0; i < wants.length; i++) {
        final here = i < has.length ? has[i] : 0;
        if (here != wants[i]) return here > wants[i];
      }
      return true;
    }

    test('has a Gradle, an Android Gradle plugin and a Kotlin that this Flutter builds with', () {
      expect(
        checker.existsSync(),
        isTrue,
        reason: 'Flutter keeps what it builds with somewhere else now: read it there',
      );
      final wrapper = read('apps/pos_app/android/gradle/wrapper/gradle-wrapper.properties');
      final settings = read('apps/pos_app/android/settings.gradle.kts');
      final has = {
        'Gradle': RegExp(r'/gradle-(\d+(?:\.\d+)+)-(?:all|bin)\.zip$', multiLine: true).firstMatch(wrapper)?[1],
        'AGP': RegExp(r'id\("com\.android\.application"\) version "(\d+(?:\.\d+)+)"').firstMatch(settings)?[1],
        'KGP': RegExp(r'id\("org\.jetbrains\.kotlin\.android"\) version "(\d+(?:\.\d+)+)"').firstMatch(settings)?[1],
      };
      const names = {'Gradle': 'Gradle', 'AGP': 'the Android Gradle plugin', 'KGP': 'the Kotlin plugin'};
      for (final MapEntry(key: tool, value: version) in has.entries) {
        final name = names[tool]!;
        expect(version, isNotNull, reason: 'the Android project says which $name it builds with');
        expect(
          reaches(version!, least(tool)),
          isTrue,
          reason: 'this Flutter refuses to build the Android app with $name $version: it wants ${least(tool)} or later',
        );
      }
    });

    test('is run by CI on Java 21 or later', () {
      // Flutter 3.50 itself asks for Java 17. The Android Gradle plugin 9.3 checks each package's release code
      // with a lint that calls a method Java has from 21 on: on 17 the build stopped in
      // `:camera_android_camerax:lintVitalAnalyzeRelease` with "NoSuchMethodError: java.util.List.removeLast()".
      final javas = [
        for (final workflow in workflows)
          for (final match in RegExp(
            r'^\s+java-version: "?(\d+)"?$',
            multiLine: true,
          ).allMatches(workflow.readAsStringSync()))
            int.parse(match[1]!),
      ];
      expect(javas, isNotEmpty, reason: 'the job that builds the APK says which Java it builds with');
      expect(javas, everyElement(greaterThanOrEqualTo(21)), reason: 'the Android build needs Java 21 or later');
    });

    test('tells a version that reaches another from one that does not', () {
      expect(reaches('9.1.1', '9.1.1'), isTrue);
      expect(reaches('9.3.1', '9.1.1'), isTrue);
      expect(reaches('10.0', '9.5.0'), isTrue);
      expect(reaches('9.5', '9.5.0'), isTrue);
      expect(reaches('9.1.0', '9.1.1'), isFalse);
      expect(reaches('2.4.0', '2.4.10'), isFalse, reason: 'by number, not by letter: 10 is more than 2');
      expect(reaches('2.4.9', '2.4.10'), isFalse);
      expect(reaches('9.5', '9.5.1'), isFalse);
    });
  });
}
