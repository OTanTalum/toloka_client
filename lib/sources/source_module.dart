import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../torrent/torrent_data.dart';
import 'release_source.dart';

typedef DirectDownload = Future<TorrentData> Function(Dio dio, CancelSignal cancel);

/// Реалізацію обирає збірка. Клієнт не отримує конфігурацію сайтів.
abstract interface class SourceModule {
  List<ReleaseSource> primary(Ref ref, Dio dio);
  List<ReleaseSource> optional(Ref ref, Dio dio);
  Widget settings();
  DirectDownload? resolve(String text);
  bool videoOnly(String source);
  bool collapseCopies(String source);
  Uri? page(String source, String id);
}
