import 'dart:async';

import '../search/models.dart';
import 'release_source.dart';

/// Спільний ліміт запитів до одного сайту: пошук, новинки, зображення й
/// перевірка наявності стартують по черзі. Те, на що чекає людина, іде першим,
/// а після відмови сайту фонові запити на якийсь час зупиняються.
class SiteGate {
  SiteGate({
    this.gap = const Duration(milliseconds: 300),
    this._now = DateTime.now,
  });

  static const _firstPause = Duration(minutes: 1);
  static const _longestPause = Duration(minutes: 32);

  /// Найменший час між початками двох запитів.
  final Duration gap;
  final DateTime Function() _now;

  final _urgent = <_Waiter>[];
  final _background = <_Waiter>[];
  Timer? _timer;
  DateTime? _lastStart;
  DateTime? _pausedUntil;
  Duration _pause = _firstPause;

  bool get _paused => _pausedUntil?.isAfter(_now()) ?? false;

  /// Завершується, коли запит можна починати.
  Future<void> enter(CancelSignal cancel) {
    final waiter = (cancel: cancel, ready: Completer<void>());
    (cancel.background ? _background : _urgent).add(waiter);
    _next();
    return waiter.ready.future;
  }

  /// Сайт відповів як слід.
  void succeeded() {
    _pause = _firstPause;
    _pausedUntil = null;
  }

  /// Сайт просить не надсилати стільки запитів.
  void refused() {
    // Відмови на запити, надіслані до паузи, її не подовжують.
    if (_paused) return;
    _pausedUntil = _now().add(_pause);
    if (_pause < _longestPause) _pause *= 2;
  }

  void _next() {
    if (_timer != null) return;
    while (_urgent.isNotEmpty || _background.isNotEmpty) {
      final last = _lastStart;
      final wait = last == null ? Duration.zero : gap - _now().difference(last);
      // Годинник могли перевести назад.
      if (wait > Duration.zero && wait <= gap) {
        _timer = Timer(wait, () {
          _timer = null;
          _next();
        });
        return;
      }
      final waiter = (_urgent.isNotEmpty ? _urgent : _background).removeAt(0);
      if (waiter.cancel.isCancelled) {
        waiter.ready.completeError(const SourceException(SourceStatus.failed));
      } else if (waiter.cancel.background && _paused) {
        waiter.ready.completeError(const SitePausedException());
      } else {
        _lastStart = _now();
        waiter.ready.complete();
      }
    }
  }
}

typedef _Waiter = ({CancelSignal cancel, Completer<void> ready});

/// Запит не надіслано, тож і паузи після нього не треба.
sealed class NotSentException extends SourceException {
  const NotSentException(super.status);
}

/// Сайт нещодавно відмовив іншому запиту.
class SitePausedException extends NotSentException {
  const SitePausedException() : super(SourceStatus.rateLimited);
}

/// Людина не ввійшла в акаунт.
class SignedOutException extends NotSentException {
  const SignedOutException() : super(SourceStatus.authRequired);
}
