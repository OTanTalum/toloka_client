import 'dart:async';
import 'dart:math';

import 'package:toloka_client/together/room_follower.dart';

/// Відео, яке справді йде за годинником і вантажиться з мережі.
/// [speed] — скільки секунд фільму докачується за секунду; 0 — мережі немає.
class SimVideo implements RoomVideo {
  SimVideo({required this.now, this.speed = 10}) {
    _timer = Timer.periodic(const Duration(milliseconds: 20), (_) => _tick());
    _last = now();
  }

  /// Мілісекунди.
  final int Function() now;
  double speed;
  int seeks = 0;
  int stalls = 0;

  static const _seekTime = 200;
  static const _resumeAt = 2.0;

  late final Timer _timer;
  late int _last;
  double _position = 0;
  double _buffered = 0;
  bool _playing = false;
  bool _buffering = false;
  double rate = 1;
  int? _seekEnds;
  double _seekTo = 0;

  void close() => _timer.cancel();

  void _tick() {
    final at = now();
    final passed = (at - _last) / 1000;
    _last = at;
    if (_seekEnds case final ends?) {
      if (at < ends) return;
      _seekEnds = null;
      _position = _seekTo;
      // Поза завантаженим усе качається наново.
      if (_buffered < _position || _buffered > _position + 600) {
        _buffered = _position;
      }
    }
    _buffered = min(_buffered + speed * passed, _position + 120);
    if (!_playing) return;
    if (_buffering) {
      if (_buffered - _position < _resumeAt) return;
      _buffering = false;
    }
    _position += passed * rate;
    if (_position >= _buffered) {
      _position = _buffered;
      _buffering = true;
      stalls++;
    }
  }

  static Duration _time(double seconds) =>
      Duration(milliseconds: (seconds * 1000).round());

  @override
  Duration get position => _time(_position);
  @override
  Duration get duration => const Duration(hours: 2);
  @override
  Duration get buffered => _time(_buffered);
  @override
  bool get playing => _playing;
  @override
  bool get buffering => _playing && _buffering;
  @override
  bool get completed => false;

  @override
  Future<void> play() async => _playing = true;
  @override
  Future<void> pause() async => _playing = false;
  @override
  Future<void> seek(Duration position) async {
    seeks++;
    _seekTo = position.inMilliseconds / 1000;
    _seekEnds = now() + _seekTime;
  }

  @override
  Future<void> setRate(double rate) async => this.rate = rate;
  @override
  Future<({bool seeking, bool full})> probe() async =>
      (seeking: _seekEnds != null, full: _buffered >= _position + 119);
}
