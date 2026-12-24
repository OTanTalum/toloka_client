import 'dart:async';

import 'package:flutter/widgets.dart';

/// Ширина, до якої зменшується широке зображення в пам'яті.
const wideImageWidth = 1280;

/// Завантажує зображення й перевіряє, чи годиться воно на всю ширину.
Future<bool> isWideImage(ImageProvider image) {
  final result = Completer<bool>();
  final stream = ResizeImage.resizeIfNeeded(
    wideImageWidth,
    null,
    image,
  ).resolve(ImageConfiguration.empty);
  late final ImageStreamListener listener;
  void finish(bool wide) {
    if (!result.isCompleted) result.complete(wide);
    stream.removeListener(listener);
  }

  listener = ImageStreamListener((info, _) {
    final ratio = info.image.width / info.image.height;
    info.dispose();
    finish(ratio > 1.3 && ratio < 3);
  }, onError: (_, _) => finish(false));
  stream.addListener(listener);
  return result.future;
}
