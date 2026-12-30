import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../search/models.dart';
import '../storage/cookie_session.dart';
import '../storage/credentials.dart';
import 'external_settings.dart';
import 'external_sources_tile.dart';
import '../sources/demo_source.dart';
import '../sources/release_source.dart';
import '../sources/site_client.dart';
import '../sources/source_module.dart';
import 'archive_source.dart';
import 'jackett_source.dart';
import 'mazepa_source.dart';
import 'mybit_source.dart';
import 'toloka_source.dart';
import 'uakino_source.dart';
import 'utp_source.dart';
import 'video_index_source.dart';
import 'yts_source.dart';

const SourceModule deviceModule = DeviceModule();

class DeviceModule implements SourceModule {
  const DeviceModule();

  @override
  List<ReleaseSource> primary(Ref ref, Dio dio) {
    SiteClient site(Uri base, String key) =>
        SiteClient(dio, CookieSession(SecureTokenStore(key)), base);
    return [
      UtpSource(site(utpBase, 'utp_cookies')),
      TolokaSource(site(tolokaBase, 'toloka_cookies')),
      MazepaSource(site(mazepaBase, 'mazepa_cookies')),
      ArchiveSource(dio),
    ];
  }

  @override
  List<ReleaseSource> optional(Ref ref, Dio dio) {
    final settings = ref.watch(externalProvider).value;
    if (settings == null) return const [];
    return [
      if (settings.uaKino) UaKinoSource(dio),
      if (settings.yts) YtsSource(dio),
      for (final index in VideoIndex.values)
        if (settings.indexes.contains(index.key)) VideoIndexSource(
          dio, index, adultVideo: settings.adultVideo, noSeeds: settings.noSeeds,
        ),
      if (settings.myBit) MyBitSource(dio),
      if (settings.server case final server?)
        for (final entry in settings.selected.entries)
          if ((!settings.yts || entry.value != 'YTS') &&
              !VideoIndex.values.any((index) =>
                  settings.indexes.contains(index.key) && entry.value == index.label))
            JackettSource(dio, server, entry.key, entry.value, adultVideo: settings.adultVideo),
    ];
  }

  @override
  Widget settings() => const ExternalSourcesTile();

  @override
  DirectDownload? resolve(String text) {
    final id = uaKinoId(text);
    if (id == null) return null;
    return (dio, cancel) {
      final source = UaKinoSource(dio);
      return source.loadTorrent(
        Release(id: id, source: source.id, title: source.displayName,
            sourceUrl: Uri.https('uakino.best', '/download/$id/torrent/')),
        cancel: cancel,
      );
    };
  }

  @override
  bool videoOnly(String source) =>
      const {'archive', 'mybit', 'uakino', 'yts'}.contains(source) ||
      source.startsWith('index_') || source.startsWith('jackett_');

  @override
  bool collapseCopies(String source) => source == ArchiveSource.sourceId;

  @override
  Uri? page(String source, String id) => switch (source) {
      DemoSource.sourceId => Uri.https('example.com', '/releases/$id'),

      'toloka' => tolokaBase.resolve('t$id'),
      'utp' => utpBase.resolve('torrents/$id'),
      'mazepa' => mazepaBase.resolve('viewtopic.php?t=$id'),
      ArchiveSource.sourceId => archiveBase.resolve('details/$id'),
      _ => null,
    };
}
