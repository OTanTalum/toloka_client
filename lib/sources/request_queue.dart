import 'dart:async';

import '../search/models.dart';
import 'release_source.dart';
import 'site_gate.dart';

/// Запити до одного сайту по черзі, з паузою між ними. Відповіді лишаються
/// якийсь час у пам'яті, а після відмови сайту черга на якийсь час зупиняється.
class RequestQueue<T extends Object> {
  RequestQueue(
    this._load, {
    required this.gap,
    this.limit = 200,
    this.maxAge = const Duration(hours: 6),
    this._now = DateTime.now,
  });

  static const _firstPause = Duration(minutes: 1);
  static const _longestPause = Duration(minutes: 32);

  final Future<T> Function(String id, CancelSignal cancel) _load;
  final Duration gap;

  /// Скільки відповідей пам'ятати й як довго.
  final int limit;
  final Duration maxAge;
  final DateTime Function() _now;

  /// Від найдавнішої.
  final _loaded = <String, ({T value, DateTime at})>{};
  final _waiting = <_Job<T>>[];
  bool _running = false;
  Duration _pause = _firstPause;
  DateTime? _pausedUntil;

  /// [urgent] — людина чекає саме на це, тож запит іде першим у черзі.
  Future<T> get(String id, CancelSignal cancel, {bool urgent = false}) {
    if (_saved(id) case final saved?) return Future.value(saved);
    final job = (
      id: id,
      cancel: urgent ? cancel : cancel.inBackground(),
      result: Completer<T>(),
    );
    urgent ? _waiting.insert(0, job) : _waiting.add(job);
    unawaited(_run());
    return job.result.future;
  }

  /// Наступний [get] знову запитає сайт.
  void forget(String id) => _loaded.remove(id);

  T? _saved(String id) {
    final saved = _loaded[id];
    if (saved == null) return null;
    if (_now().difference(saved.at) < maxAge) return saved.value;
    _loaded.remove(id);
    return null;
  }

  void _save(String id, T value) {
    _loaded.remove(id);
    _loaded[id] = (value: value, at: _now());
    if (_loaded.length > limit) _loaded.remove(_loaded.keys.first);
  }

  Future<void> _run() async {
    if (_running) return;
    _running = true;
    while (_waiting.isNotEmpty) {
      final job = _waiting.removeAt(0);
      if (_saved(job.id) case final saved?) {
        job.result.complete(saved);
        continue;
      }
      // Плитка могла зникнути з екрана, поки чекала черги.
      if (job.cancel.isCancelled) {
        job.result.completeError(const SourceException(SourceStatus.failed));
        continue;
      }
      if (_pausedUntil?.isAfter(_now()) ?? false) {
        job.result.completeError(
          const SourceException(SourceStatus.rateLimited),
        );
        continue;
      }
      try {
        final value = await _load(job.id, job.cancel);
        _save(job.id, value);
        _pause = _firstPause;
        job.result.complete(value);
      } on SitePausedException catch (error, stack) {
        // Запит не дійшов до сайту: ні паузи черги, ні чекання.
        job.result.completeError(error, stack);
        continue;
      } catch (error, stack) {
        if (error case SourceException(
          status: SourceStatus.rateLimited || SourceStatus.blocked,
        )) {
          _pausedUntil = _now().add(_pause);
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
