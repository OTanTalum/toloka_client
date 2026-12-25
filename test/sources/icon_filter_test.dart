import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:dio/dio.dart';
import 'package:flutter/painting.dart' show MemoryImage;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/search/title_group.dart';
import 'package:toloka_client/search/title_parser.dart';
import 'package:toloka_client/sources/demo_source.dart';
import 'package:toloka_client/sources/icon_filter.dart';
import 'package:toloka_client/sources/release_source.dart';
import 'package:toloka_client/ui/providers.dart';

import '../ui/pump_app.dart' show memoryDatabase;
import 'fake_http.dart';

Future<Uint8List> png(int width, int height) async {
  final recorder = PictureRecorder();
  Canvas(recorder).drawColor(const Color(0xFF00AA88), BlendMode.src);
  final image = await recorder.endRecording().toImage(width, height);
  final data = await image.toByteData(format: ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

Screenshot shot(Uri url) => (thumbnail: url, full: url);

/// Перша роздача має лише значок, друга — значок і кадр.
class _Source extends DemoSource implements ScreenshotSource, ArtworkSource {
  @override
  Future<Artwork> findArtwork(
    Release release, {
    required CancelSignal cancel,
  }) async => (poster: null, wide: Uri.https('a.test', '/50x50'));

  @override
  Future<List<Screenshot>> findScreenshots(
    Release release, {
    required CancelSignal cancel,
  }) async => [
    shot(Uri.https('a.test', '/50x50')),
    if (release.id == '2') shot(Uri.https('a.test', '/320x180')),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Map<String, Uint8List> files;
  late Dio dio;
  setUp(() async {
    files = {
      for (final (w, h) in [(50, 50), (200, 34), (320, 180), (240, 100)])
        '/${w}x$h': await png(w, h),
    };
    (dio, _) = fakeDio((request) {
      final file = files[request.uri.path];
      return file == null ? reply('', status: 404) : reply(file);
    });
  });

  test('значки й плашки відкидаються, кадри лишаються', () async {
    final images = [
      for (final path in [...files.keys, '/missing'])
        shot(Uri.https('a.test', path)),
    ];
    final kept = await IconFilter(dio)
        .withoutIcons(images, cancel: CancelSignal());
    expect(kept.map((s) => s.thumbnail.path), [
      '/320x180',
      '/240x100',
      '/missing',
    ]);
  });

  test(
    'без кадрів у першій роздачі береться наступна, кадр стає тлом',
    () async {
      final db = memoryDatabase();
      addTearDown(db.close);
      final container = ProviderContainer(
        overrides: [
          sourcesProvider.overrideWithValue([_Source()]),
          dioProvider.overrideWithValue(dio),
          databaseProvider.overrideWithValue(db),
          tmdbProvider.overrideWithValue(null),
          imageLoaderProvider.overrideWithValue(
            (url) => MemoryImage(files[url.path]!),
          ),
        ],
      );
      addTearDown(container.dispose);
      final group = groupReleases([
        for (final id in ['1', '2'])
          describeRelease(
            id: id,
            source: 'demo',
            title: 'Закони рою / The Rivals of Amziah King (2026) WEB-DL 1080p',
            sourceUrl: Uri.https('a.test', '/$id'),
          ),
      ]).single;
      final found = await container
          .listen(screenshotsProvider(group).future, (_, _) {})
          .read();
      expect(found.map((s) => s.thumbnail.path), ['/320x180']);
      final wide = container.listen(wideImageProvider(group).future, (_, _) {});
      expect((await wide.read())?.path, '/320x180');
    },
  );

  test('великий файл не завантажується, повільний не затримує', () async {
    await HttpOverrides.runZoned(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        if (request.uri.path == '/slow') return;
        // Решта файлу не надходить ніколи.
        request.response.contentLength = 5000000;
        request.response.add(Uint8List(1000));
        await request.response.flush();
      });
      final base = Uri.parse('http://127.0.0.1:${server.port}');
      Future<int> kept(String path, Duration timeout) async =>
          (await IconFilter(Dio(), timeout: timeout).withoutIcons([
            shot(base.resolve(path)),
          ], cancel: CancelSignal())).length;
      expect(
        await kept(
          '/big',
          const Duration(minutes: 1),
        ).timeout(const Duration(seconds: 5)),
        1,
      );
      expect(await kept('/slow', const Duration(milliseconds: 100)), 1);
    }, createHttpClient: (_) => _RealHttp().createHttpClient(null));
  });
}

/// Тести Flutter підміняють HTTP, а тут потрібен справжній локальний сервер.
class _RealHttp extends HttpOverrides {}
