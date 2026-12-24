import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';

import 'ui/device.dart';
import 'ui/home_page.dart';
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
      overrides: [isTvProvider.overrideWithValue(tv)],
      child: const ReleaseSearchApp(),
    ),
  );
}

class ReleaseSearchApp extends ConsumerWidget {
  const ReleaseSearchApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp(
    title: 'Пошук релізів',
    debugShowCheckedModeBanner: false,
    locale: const Locale('uk'),
    supportedLocales: const [Locale('uk')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: appTheme(tv: ref.watch(isTvProvider)),
    home: const HomePage(),
  );
}
