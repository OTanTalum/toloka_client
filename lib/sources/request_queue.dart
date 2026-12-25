import 'dart:async';

import '../search/models.dart';
import 'release_source.dart';

/// Запити до одного сайту по черзі, з паузою між ними. Відповіді лишаються
/// в пам'яті, а після відмови сайту черга на якийсь час зупиняється.
class RequestQueue<T extends Object> {
  RequestQueue(this._load, {required this.gap});

  static const _firstPause = Duration(minutes: 1);
  static const _longestPause = Duration(minutes: 32);

  final Future<T> Function(String id, CancelSignal cancel) _load;
  final Duration gap;

  final _loaded = <String, T>{};
  final _waiting = <_Job<T>>[];
  bool _running = false;
  Duration _pause = _firstPause;
  DateTime? _pausedUntil;

  /// [urgent] — людина чекає саме на це, тож запит іде першим у черзі.
  Future<T> get(String id, CancelSignal cancel, {bool urgent = false}) {
    if (_loaded[id] case final saved?) return Future.value(saved);
    final job = (id: id, cancel: cancel, result: Completer<T>());
    urgent ? _waiting.insert(0, job) : _waiting.add(job);
    unawaited(_run());
    return job.result.future;
  }

  /// Наступний [get] знову запитає сайт.
  void forget(String id) => _loaded.remove(id);

  Future<void> _run() async {
    if (_running) return;
    _running = true;
    while (_waiting.isNotEmpty) {
      final job = _waiting.removeAt(0);
      if (_loaded[job.id] case final saved?) {
        job.result.complete(saved);
        continue;
      }
      // Плитка могла зникнути з екрана, поки чекала черги.
      if (job.cancel.isCancelled) {
        job.result.completeError(const SourceException(SourceStatus.failed));
        continue;
      }
      if (_pausedUntil?.isAfter(DateTime.now()) ?? false) {
        job.result.completeError(
          const SourceException(SourceStatus.rateLimited),
        );
        continue;
      }
      try {
        final value = _loaded[job.id] = await _load(job.id, job.cancel);
        _pause = _firstPause;
        job.result.complete(value);
      } catch (error, stack) {
        if (error case SourceException(
          status: SourceStatus.rateLimited || SourceStatus.blocked,
        )) {
          _pausedUntil = DateTime.now().add(_pause);
          if (_pause < _longestPause) _pause *= 2;
        }
        job.result.completeError(error, stack);
      }
      await Future<void>.delayed(gap);
    }
    _running = false;
  }
}

typedef _Job<T> = ({String id, CancelSignal cancel, Completer<T> result});
