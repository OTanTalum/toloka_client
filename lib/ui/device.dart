import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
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
