import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Телевізор із пультом. Значення задає main до першого кадру.
final isTvProvider = Provider<bool>((ref) => false);

/// Комп'ютер із мишею та клавіатурою. Значення задає main.
final isDesktopProvider = Provider<bool>((ref) => false);

bool get runsOnDesktop => Platform.isWindows || Platform.isLinux;

Future<bool> detectTv() async {
  const channel = MethodChannel('toloka_client/device');
  try {
    return await channel.invokeMethod<bool>('isTv') ?? false;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}

/// Назва пристрою, за якою людина впізнає його серед своїх.
final deviceNameProvider = FutureProvider<String>((ref) async {
  String? name;
  if (runsOnDesktop) {
    name = Platform.localHostname;
  } else {
    try {
      name = await const MethodChannel('toloka_client/device')
          .invokeMethod<String>('name');
    } on PlatformException {
      // Нижче є запасна назва.
    } on MissingPluginException {
      // Так само.
    }
  }
  name = name?.trim() ?? '';
  return name.isEmpty ? 'Пристрій' : String.fromCharCodes(name.runes.take(40));
}, retry: (_, _) => null);

/// Посилання, яким відкрито застосунок. Навмисно без порівняння: те саме
/// посилання, натиснуте вдруге, має знову спрацювати.
class AppLink {
  AppLink(this.uri);

  final Uri uri;
}

/// Посилання kinotoloka://…. Лише на Android.
final linksProvider = StreamProvider<AppLink>((ref) async* {
  if (defaultTargetPlatform != TargetPlatform.android) return;
  const channel = MethodChannel('toloka_client/links');
  final links = StreamController<AppLink>();
  ref.onDispose(() {
    channel.setMethodCallHandler(null);
    links.close();
  });
  void add(Object? link) {
    if (link is! String || links.isClosed) return;
    if (Uri.tryParse(link) case final uri?) links.add(AppLink(uri));
  }

  channel.setMethodCallHandler((call) async => add(call.arguments));
  add(await channel.invokeMethod<String>('initial'));
  yield* links.stream;
}, retry: (_, _) => null);

/// Мобільний інтернет: 4K автоматично не вибирається.
final meteredProvider = StreamProvider<bool>((ref) async* {
  // Там стан мережі знає лише NetworkManager, а він є не скрізь.
  if (Platform.isLinux) {
    yield false;
    return;
  }
  final connectivity = Connectivity();
  try {
    yield _isMobile(await connectivity.checkConnectivity());
    yield* connectivity.onConnectivityChanged.map(_isMobile);
  } on PlatformException {
    yield false;
  } on MissingPluginException {
    yield false;
  }
}, retry: (_, _) => null);

bool _isMobile(List<ConnectivityResult> results) =>
    results.contains(ConnectivityResult.mobile) &&
    !results.contains(ConnectivityResult.wifi) &&
    !results.contains(ConnectivityResult.ethernet);
