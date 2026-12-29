import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';

import 'licenses.dart';
import 'log.dart';
import 'together/room_secret.dart';
import 'torrent/desktop_engine.dart';
import 'torrent/torrent_player.dart';
import 'ui/common/desktop.dart';
import 'ui/common/device.dart';
import 'ui/common/focus_cue.dart';
import 'ui/common/theme.dart';
import 'ui/home/home_page.dart';
import 'ui/library/shared_history.dart';
import 'ui/providers.dart';
import 'ui/settings/pairing_dialogs.dart';
import 'ui/together/join_room.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  logUncaughtErrors();
  await _openLog();
  MediaKit.ensureInitialized();
  LicenseRegistry.addLicense(bundledLicenses);
  final tv = await detectTv();
  runApp(
    ProviderScope(
      observers: const [LogObserver()],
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

/// Без журналу застосунок має запуститися однаково.
Future<void> _openLog() async {
  try {
    final directory = await getApplicationSupportDirectory();
    appLog.attach(File('${directory.path}/errors.log'));
  } catch (e) {
    appLog.add('Журнал', e);
  }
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
    _prune().onError<Object>((e, _) => appLog.add('База', e));
  }

  Future<void> _prune() async {
    final store = ref.read(libraryStoreProvider);
    final own = ref.read(ownTorrentsProvider);
    await store.prune();
    await own.prune(await store.ownTorrents());
  }

  @override
  void dispose() {
    _detachFocusCue();
    super.dispose();
  }

  /// kinotoloka://pair/123456 — додати пристрій, kinotoloka://watch/… —
  /// запрошення дивитися разом.
  void _open(Uri link) {
    final context = _navigator.currentContext;
    if (context == null) return;
    if (link.host == 'pair') {
      showJoinAccount(context, code: link.pathSegments.firstOrNull);
    }
    if (RoomSecret.fromLink('$link') case final secret?) {
      showJoinRoom(context, secret: secret, confirm: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Обмін триває, доки застосунок відкрито, зокрема й під час перегляду.
    ref.listen(sharedHistoryProvider, (_, _) {});
    ref.listen(linksProvider, (_, link) {
      if (link.value case final link?) _open(link.uri);
    });
    return MaterialApp(
      title: 'Кінотолока',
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
}
