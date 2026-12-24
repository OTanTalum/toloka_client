import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';

import 'storage/credentials.dart';
import 'torrent/desktop_engine.dart';
import 'torrent/torrent_player.dart';
import 'ui/desktop.dart';
import 'ui/device.dart';
import 'ui/home_page.dart';
import 'ui/providers.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'Manrope',
    ], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
  final tv = await detectTv();
  final tmdbKey = await loadTmdbKey(
    const SecureTokenStore('tmdb_key'),
    bundled: _bundledTmdbKey(),
  );
  runApp(
    ProviderScope(
      overrides: [
        isTvProvider.overrideWithValue(tv),
        savedTmdbKeyProvider.overrideWithValue(tmdbKey),
        if (runsOnDesktop) ...[
          isDesktopProvider.overrideWithValue(true),
          torrentPlayerProvider.overrideWithValue(
            TorrentPlayer(DesktopEngine().call),
          ),
        ],
      ],
      child: const ReleaseSearchApp(),
    ),
  );
}

/// Публічні збірки ключа не мають: його вводять у налаштуваннях. На комп'ютері
/// ключ можна також покласти поруч із застосунком.
String _bundledTmdbKey() {
  if (runsOnDesktop) {
    final file = File('${applicationDirectory.path}/tmdb.key');
    if (file.existsSync()) return file.readAsStringSync().trim();
  }
  return const String.fromEnvironment('TMDB_API_KEY');
}

class ReleaseSearchApp extends ConsumerStatefulWidget {
  const ReleaseSearchApp({super.key});

  @override
  ConsumerState<ReleaseSearchApp> createState() => _ReleaseSearchAppState();
}

class _ReleaseSearchAppState extends ConsumerState<ReleaseSearchApp> {
  final _navigator = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Пошук релізів',
    debugShowCheckedModeBanner: false,
    locale: const Locale('uk'),
    supportedLocales: const [Locale('uk')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: appTheme(tv: ref.watch(isTvProvider)),
    scrollBehavior: ref.watch(isDesktopProvider)
        ? const DesktopScrollBehavior()
        : null,
    navigatorKey: _navigator,
    builder: (_, child) => ref.watch(isDesktopProvider)
        ? DesktopShortcuts(navigator: _navigator, child: child!)
        : child!,
    home: const HomePage(),
  );
}
