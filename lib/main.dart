import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';

import 'torrent/desktop_engine.dart';
import 'torrent/torrent_player.dart';
import 'ui/desktop.dart';
import 'ui/device.dart';
import 'ui/focus_cue.dart';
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
  runApp(
    ProviderScope(
      overrides: [
        isTvProvider.overrideWithValue(tv),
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

class ReleaseSearchApp extends ConsumerStatefulWidget {
  const ReleaseSearchApp({super.key});

  @override
  ConsumerState<ReleaseSearchApp> createState() => _ReleaseSearchAppState();
}

class _ReleaseSearchAppState extends ConsumerState<ReleaseSearchApp> {
  final _navigator = GlobalKey<NavigatorState>();
  late final VoidCallback _detachFocusCue;

  @override
  void initState() {
    super.initState();
    _detachFocusCue = FocusCue.attach(tv: ref.read(isTvProvider));
  }

  @override
  void dispose() {
    _detachFocusCue();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Пошук релізів',
    debugShowCheckedModeBanner: false,
    locale: const Locale('uk'),
    supportedLocales: const [Locale('uk')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: appTheme(tv: ref.watch(isTvProvider)),
    navigatorKey: _navigator,
    builder: (_, child) => ref.watch(isDesktopProvider)
        ? DesktopShortcuts(navigator: _navigator, child: child!)
        : child!,
    home: const HomePage(),
  );
}
