import 'dart:async';
import 'dart:math';

import '../log.dart';
import 'room_session.dart';
import 'room_view.dart';

/// Те, що спільному перегляду потрібно від плеєра.
abstract interface class RoomVideo {
  Duration get position;
  Duration get duration;

  /// Доки відео вже завантажено.
  Duration get buffered;
  bool get playing;
  bool get buffering;
  bool get completed;

  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> setRate(double rate);

  /// [seeking] — ще стає на нове місце, [full] — більше запасу плеєр не бере.
  Future<({bool seeking, bool full})> probe();
}

/// Веде відео на цьому пристрої за кімнатою і каже їй, чи все гаразд.
///
/// Малу розбіжність виправляє непомітною зміною швидкості, велику —
/// перемотуванням. Якщо відео зависло довше за [_hiccup], кімната спиняє всіх.
class RoomFollower {
  RoomFollower(this.session, {required this.isAway}) {
    session.addListener(_wake);
    _timer = Timer.periodic(_period, (_) => _wake());
  }

  static const _period = Duration(milliseconds: 250);

  /// Коротшу затримку надолужує швидкість, решту заради неї не спиняємо.
  static const _hiccup = 800;

  /// Плеєр не одразу каже, що перемотує.
  static const _seekStart = 300;

  /// Перемотування, яке не завершилося, не має блокувати назавжди.
  static const _jumpPause = 4000;
  static const _maxDrift = Duration(seconds: 2);
  static const _closeDrift = Duration(seconds: 1);
  static const _startReserve = 5;
  static const _maxReserve = 60;
  static const _stallMemory = 10 * 60 * 1000;

  /// Швидка перемотка пультом — це одна дія, а не десять.
  static const _seekDelay = Duration(milliseconds: 350);

  final RoomSession session;

  /// Застосунок згорнуто, відео спинила сама система.
  final bool Function() isAway;

  late final Timer _timer;
  RoomVideo? _video;
  int _filmSeq = 0;
  bool _failed = false;

  /// Місце кімнати, на яке відео вже стало або стає.
  int _step = 0;
  int _readyStep = 0;
  Duration? _seekingTo;
  int _seekingSince = 0;
  Timer? _start;
  Timer? _userSeek;
  int? _bufferingSince;
  final _stalls = <int>[];
  double? _rate;
  bool _correcting = false;

  /// Застосунок був згорнутий: годинник міг стояти, а кімната піти далі.
  bool _returning = false;
  bool _working = false;
  bool _again = false;
  bool _disposed = false;

  int get _now => session.clock.local;

  /// Відео кімнати [filmSeq] відкрито.
  void attach(RoomVideo video, {required int filmSeq}) {
    _video = video;
    _filmSeq = filmSeq;
    _failed = false;
    _step = _readyStep = 0;
    _seekingTo = null;
    _bufferingSince = null;
    _rate = null;
    _wake();
  }

  /// Відео закрито або ще відкривається.
  void detach({bool failed = false}) {
    _video = null;
    _failed = failed;
    _start?.cancel();
    _userSeek?.cancel();
    _userSeek = null;
    _wake();
  }

  void dispose() {
    _disposed = true;
    session.removeListener(_wake);
    _timer.cancel();
    _start?.cancel();
    _userSeek?.cancel();
  }

  /// Скільки секунд відео має бути попереду, перш ніж рушати. Кожне
  /// зависання подвоює запас, щоб не спинятися щохвилини.
  int get _reserve {
    final now = _now;
    _stalls.removeWhere((at) => now - at > _stallMemory);
    return min(_startReserve << min(_stalls.length, 4), _maxReserve);
  }

  Duration get _place => _seekingTo ?? _video!.position;

  Future<void> _wake() async {
    if (_working) {
      _again = true;
      return;
    }
    _working = true;
    try {
      do {
        _again = false;
        await _advance();
      } while (_again && !_disposed);
    } on Object catch (e, stack) {
      appLog.add('Спільний перегляд', e, stack);
    } finally {
      _working = false;
    }
  }

  Future<void> _advance() async {
    if (_disposed || session.closed) return;
    final video = _video;
    if (video == null || session.view.filmSeq != _filmSeq) {
      _start?.cancel();
      return _report(_failed ? ViewerState.problem : ViewerState.loading, 0);
    }
    // Без зв'язку або доки дія летить на сервер, кімната не підкаже, де бути.
    if (!session.online || session.busy || _userSeek != null) return;
    if (isAway()) {
      _returning = true;
      _start?.cancel();
      return _report(ViewerState.away, 0);
    }
    if (_returning) {
      if (!await session.refresh()) return;
      _returning = false;
      if (_disposed || session.closed || !identical(video, _video)) return;
    }
    final probe = await video.probe();
    if (_disposed || !identical(video, _video)) return;
    if (session.busy || _userSeek != null) return;
    if (_seekingTo != null &&
        _now - _seekingSince > _seekStart &&
        (!probe.seeking || _now - _seekingSince > _jumpPause * 5)) {
      _seekingTo = null;
    }
    final view = session.view;
    if (view.filmSeq != _filmSeq) return;
    await (view.running
        ? _follow(view, video, full: probe.full)
        : _hold(view, video, full: probe.full));
  }

  /// Фільм стоїть: стає на спільне місце й набирає запас.
  Future<void> _hold(
    RoomView view,
    RoomVideo video, {
    required bool full,
  }) async {
    _start?.cancel();
    _bufferingSince = null;
    if (video.playing) await video.pause();
    await _setRate(view.rate);
    if (_step != view.step) {
      _step = view.step;
      if ((_place - view.position).abs() > const Duration(milliseconds: 300)) {
        await _seek(view.position);
      }
    }
    if (_seekingTo == null && _reserveProgress(video, full: full) >= 100) {
      _readyStep = view.step;
    }
    _reportPlace(video, full: full);
  }

  /// Фільм іде: тримається спільної хвилини.
  Future<void> _follow(
    RoomView view,
    RoomVideo video, {
    required bool full,
  }) async {
    final awaited = view.self?.awaited ?? false;
    _step = view.step;
    final now = session.clock.now;
    final lead = view.at - now;
    if (lead > 0) {
      // Усі рушають в одну мить.
      _start?.cancel();
      _start = Timer(Duration(milliseconds: lead), () {
        if (identical(session.view, view) && identical(video, _video)) {
          video.play();
        }
      });
      if (awaited) _reportPlace(video, full: full);
      return;
    }
    final expected = view.positionAt(now);
    final end = video.duration;
    if (video.completed || end > Duration.zero && expected >= end) {
      _readyStep = view.step;
      return _reportPlace(video, full: full);
    }
    if (!video.playing) await video.play();
    if (video.buffering || _seekingTo != null) {
      final since = _bufferingSince ??= _now;
      if (_now - since > _hiccup) {
        if (_readyStep == view.step) {
          _readyStep = 0;
          _stalls.add(_now);
        }
        _reportPlace(video, full: full, stalled: true);
      }
      // Той, хто наздоганяє, міг відстати ще більше: перемотує далі.
      if (awaited || _seekingTo != null) return;
    } else {
      _bufferingSince = null;
    }
    final drift = expected - _place;
    if (drift.abs() > (awaited ? _maxDrift : _closeDrift)) {
      if (_now - _seekingSince > _jumpPause) {
        await _setRate(view.rate);
        // Поки перемотує, решта теж не стоїть.
        await _seek(expected + const Duration(milliseconds: 300));
      }
    } else {
      await _correct(view.rate, drift);
    }
    if (_bufferingSince != null) return;
    if (awaited ||
        drift.abs() < _closeDrift &&
            _reserveProgress(video, full: full) >= 100) {
      _readyStep = view.step;
    }
    _reportPlace(video, full: full);
  }

  Future<void> _correct(double rate, Duration drift) async {
    final off = drift.inMilliseconds.abs();
    _correcting = off > (_correcting ? 40 : 150);
    // До 5%: голоси й музика при цьому звучать природно.
    final change = _correcting
        ? (drift.inMilliseconds / 4000).clamp(-0.05, 0.05)
        : 0.0;
    await _setRate(rate * (1 + (change * 100).round() / 100));
  }

  Future<void> _setRate(double rate) async {
    if (_rate == rate) return;
    _rate = rate;
    await _video?.setRate(rate);
  }

  Future<void> _seek(Duration position) async {
    _seekingTo = position;
    _seekingSince = _now;
    await _video?.seek(position);
  }

  int _reserveProgress(RoomVideo video, {required bool full}) {
    if (full) return 100;
    final place = _place;
    var need = Duration(seconds: _reserve);
    if (video.duration > Duration.zero) {
      final left = video.duration - place - const Duration(seconds: 1);
      if (left < need) need = left;
    }
    if (need <= Duration.zero) return 100;
    final ahead = video.buffered - place;
    return (ahead.inMilliseconds * 100 ~/ need.inMilliseconds).clamp(0, 100);
  }

  void _reportPlace(
    RoomVideo video, {
    required bool full,
    bool stalled = false,
  }) {
    final ready = !stalled && _readyStep == _step;
    _report(
      ready
          ? ViewerState.ready
          : stalled || _stalls.lastOrNull != null && _now - _stalls.last < 60000
          ? ViewerState.stalled
          : ViewerState.loading,
      ready
          ? 100
          : _seekingTo != null
          ? 0
          : _reserveProgress(video, full: full),
    );
  }

  void _report(ViewerState state, int progress) => session.report((
    step: _step,
    state: state,
    position: _video?.position ?? Duration.zero,
    progress: progress,
  ));

  bool get _alone =>
      session.closed || !session.online || _video == null || isAway();

  /// Глядач натиснув «Грати».
  Future<void> play() async {
    if (_alone) return _video?.play();
    final view = session.view;
    if (!view.playing) {
      if (_video!.completed) await session.seek(Duration.zero);
      await session.play();
    } else if (session.wait?.canSkip ?? false) {
      await session.skip();
    }
  }

  /// Глядач натиснув «Пауза»: тут вона діє одразу, в інших — за мить.
  Future<void> pause() async {
    final video = _video;
    if (_alone) return video?.pause();
    if (!session.view.playing) return;
    _start?.cancel();
    final sent = session.pause(_place);
    await video!.pause();
    await sent;
  }

  Future<void> playOrPause() async {
    final video = _video;
    if (_alone) return (video?.playing ?? false) ? pause() : play();
    // Доки всі чекають, відео стоїть, і кнопка показує «Грати».
    return session.view.running ? pause() : play();
  }

  Future<void> seek(Duration position) async {
    if (_alone) return _video?.seek(position);
    if (position.isNegative) position = Duration.zero;
    _start?.cancel();
    _userSeek?.cancel();
    _userSeek = Timer(_seekDelay, () {
      _userSeek = null;
      session.seek(position);
    });
    await _seek(position);
  }

  Future<void> setRate(double rate) async {
    if (_alone) return _video?.setRate(rate);
    await session.setRate(rate);
  }
}
