import 'dart:io';

import '../lib/core/app_updater.dart';

int _checks = 0;
int _failures = 0;

void check(bool ok, String label) {
  _checks++;
  if (!ok) {
    _failures++;
    print('FAIL: $label');
  }
}

Future<void> main() async {
  const hex =
      '9a4c0d227bfc01191d8381fc48bc63c1e72d46e3d581f935a6ae1a78f31db0b5';

  // sha256FromDigest (Android v1.5.50): GitHub asset digest parsing.
  check(AppUpdater.sha256FromDigest('sha256:$hex') == hex, 'digest parsed');
  check(AppUpdater.sha256FromDigest('sha256:${hex.toUpperCase()}') == hex,
      'digest lowercased');
  check(AppUpdater.sha256FromDigest(' sha256:$hex ') == hex, 'digest trimmed');
  check(AppUpdater.sha256FromDigest(null) == '', 'null digest empty');
  check(AppUpdater.sha256FromDigest('') == '', 'empty digest empty');
  check(AppUpdater.sha256FromDigest(hex) == '', 'bare hex rejected');
  check(AppUpdater.sha256FromDigest('sha512:$hex') == '',
      'other algorithm rejected');
  check(AppUpdater.sha256FromDigest('sha256:xyz') == '', 'malformed rejected');
  check(AppUpdater.sha256FromDigest('sha256:${hex.substring(0, 63)}') == '',
      'short hex rejected');

  // sha256OfFile against a known vector ("abc").
  final tmp = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}clxy-sha-test.txt');
  await tmp.writeAsString('abc');
  check(
      await AppUpdater.sha256OfFile(tmp) ==
          'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      'sha256 of "abc"');
  await tmp.delete();

  // DownloadHttpException message stays the user-facing string.
  check(const DownloadHttpException(404).toString() ==
      'Download failed (HTTP 404)', 'http exception message');

  print('$_checks checks, $_failures failures');
  if (_failures > 0) throw StateError('app_updater checks failed');
}
