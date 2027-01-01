import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Компоненти, про які Flutter не знає: ліцензії пакунків він додає сам.
const _licenses = {
  'Кінотолока': 'LICENSE',
  'Manrope': 'assets/fonts/OFL.txt',
  'mpv, FFmpeg': 'assets/licenses/LGPL-3.0.txt',
  'libtorrent': 'assets/licenses/libtorrent.txt',
  'libtorrent4j': 'assets/licenses/libtorrent4j.txt',
  'oscar_data, film-awards-db': 'assets/licenses/awards.txt',
};

Stream<LicenseEntry> bundledLicenses() async* {
  for (final MapEntry(key: name, value: asset) in _licenses.entries) {
    yield LicenseEntryWithLineBreaks([
      name,
    ], await rootBundle.loadString(asset));
  }
}
