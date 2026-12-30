import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../source_adapters/installed_module.dart' show deviceModule;
import 'demo_source.dart';
import 'release_source.dart';
import 'source_module.dart';

/// DEMO=true замінює мережеві джерела вигаданими даними.
const SourceModule installedModule = bool.fromEnvironment('DEMO') ? DemoModule() : deviceModule;

class DemoModule implements SourceModule {
  const DemoModule();

  @override
  List<ReleaseSource> primary(Ref ref, Dio dio) => const [DemoSource()];
  @override
  List<ReleaseSource> optional(Ref ref, Dio dio) => const [];
  @override
  Widget settings() => const SizedBox.shrink();
  @override
  DirectDownload? resolve(String text) => null;
  @override
  bool videoOnly(String source) => false;
  @override
  bool collapseCopies(String source) => false;
  @override
  Uri? page(String source, String id) => source == DemoSource.sourceId
      ? Uri.https('example.com', '/releases/$id') : null;
}
