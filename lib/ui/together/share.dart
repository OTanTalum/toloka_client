import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../common/device.dart';

/// Надсилає текст в інший застосунок. false — тут такого вибору немає.
typedef TextSharer = Future<bool> Function(String text);

final textSharerProvider = Provider<TextSharer>((ref) {
  if (ref.watch(isDesktopProvider)) return (_) async => false;
  const channel = MethodChannel('toloka_client/device');
  return (text) async {
    try {
      await channel.invokeMethod<void>('share', text);
      return true;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  };
});
