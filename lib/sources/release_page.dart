import 'mazepa_source.dart';
import 'toloka_source.dart';
import 'utp_source.dart';

/// Сторінка роздачі за її номером. null — джерело невідоме.
Uri? releasePage({required String source, required String id}) =>
    switch (source) {
      'toloka' => tolokaBase.resolve('t$id'),
      'utp' => utpBase.resolve('torrents/$id'),
      'mazepa' => mazepaBase.resolve('viewtopic.php?t=$id'),
      _ => null,
    };
