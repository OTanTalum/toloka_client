import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';

import '../../log.dart';

/// Те, що виводу на телевізорі потрібно від плеєра.
abstract interface class VideoEngine {
  Future<String> get(String property);
  Future<void> set(String property, String value);
  Future<void> observe(String property, VoidCallback onChange);
  Future<void> pause();
  bool get playing;
  Stream<bool> get playingChanges;

  /// Розмір кадру з урахуванням пропорцій пікселя.
  Stream<Size> get frameSizes;
}

class MpvVideoEngine implements VideoEngine {
  const MpvVideoEngine(this._player, this._native);

  final Player _player;
  final NativePlayer _native;

  @override
  Future<String> get(String property) => _native.getProperty(property);

  @override
  Future<void> set(String property, String value) =>
      _native.setProperty(property, value);

  @override
  Future<void> observe(String property, VoidCallback onChange) =>
      _native.observeProperty(property, (_) async => onChange());

  @override
  Future<void> pause() => _player.pause();

  @override
  bool get playing => _player.state.playing;

  @override
  Stream<bool> get playingChanges => _player.stream.playing;

  @override
  Stream<Size> get frameSizes => _player.stream.videoParams
      .where((p) => (p.dw ?? 0) > 0 && (p.dh ?? 0) > 0)
      .map((p) => Size(p.dw!.toDouble(), p.dh!.toDouble()));
}

/// Відео на телевізорі.
///
/// `media_kit_video` копіює кожен кадр процесором у відеопам'ять, а тоді ще
/// й двічі малює його GPU. Слабкий TV-стік на це не встигає, тому тут декодер
/// віддає кадри просто поверхні `TvVideoSurface.kt` під інтерфейсом. Малює
/// mpv, лише коли інакше не можна: формат не має апаратного декодера або
/// ввімкнено субтитри-зображення.
class TvVideo with WidgetsBindingObserver {
  TvVideo(this._engine);

  static const _channel = MethodChannel('toloka_client/video');

  final VideoEngine _engine;
  final _subscriptions = <StreamSubscription<Object?>>[];

  /// Поверхня існує, доки застосунок видно. 0 — її немає.
  int _surface = 0;
  Size _size = Size.zero;
  bool _drawsSubtitles = false;
  bool _unsupported = false;

  /// Те, що вже налаштовано в mpv.
  int _attached = 0;
  bool _drawn = false;

  /// Перемикання не можна змішувати: порядок властивостей важливий.
  Future<void> _queue = Future.value();
  final _ready = Completer<void>();
  bool _disposed = false;

  /// Субтитри-зображення може додати до кадру лише mpv.
  set drawsSubtitles(bool value) {
    if (_drawsSubtitles == value) return;
    _drawsSubtitles = value;
    _update();
  }

  /// Завершується, коли є куди виводити відео.
  Future<void> start() async {
    WidgetsBinding.instance.addObserver(this);
    _channel.setMethodCallHandler(_onSurface);
    _subscriptions.addAll([
      _engine.playingChanges.listen(_keepAwake),
      _engine.frameSizes.listen(
        (size) => _channel.invokeMethod<void>('aspect', {
          'width': size.width.round(),
          'height': size.height.round(),
        }),
      ),
    ]);
    await _engine.set('gpu-context', 'android');
    await _engine.set('opengl-es', 'yes');
    await _engine.set('hwdec-codecs', 'h264,hevc,mpeg4,mpeg2video,vp8,vp9,av1');
    // Про збій декодера mpv сповіщає лише цією властивістю, а не vid.
    await _engine.observe('vo-configured', _checkDecoder);
    await _channel.invokeMethod<void>('create');
    // Застосунок могли згорнути, тоді поверхня з'явиться пізніше.
    await _ready.future.timeout(const Duration(seconds: 2), onTimeout: () {});
    await _queue;
  }

  Future<void> dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _surface = 0;
    return _update().whenComplete(() {
      _channel.setMethodCallHandler(null);
      return _channel.invokeMethod<void>('remove');
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _engine.pause();
    }
  }

  void _keepAwake(bool playing) =>
      _channel.invokeMethod<void>('awake', playing);

  Future<void> _onSurface(MethodCall call) async {
    if (_disposed) return;
    final arguments = call.arguments as Map;
    _surface = arguments['id'] as int;
    _size = Size(
      (arguments['width'] as int).toDouble(),
      (arguments['height'] as int).toDouble(),
    );
    await _update();
    if (_surface == 0) return;
    if (!_ready.isCompleted) _ready.complete();
    _keepAwake(_engine.playing);
  }

  Future<void> _update() => _queue = _queue.then((_) => _apply());

  Future<void> _apply() async {
    final surface = _surface;
    final drawn = _drawsSubtitles || _unsupported;
    if (surface != 0) {
      await _engine.set(
        'android-surface-size',
        '${_size.width.round()}x${_size.height.round()}',
      );
    }
    if (surface == _attached && drawn == _drawn) return;
    final previous = _attached;
    await _engine.set('vid', 'no');
    await _engine.set('vo', 'null');
    _attached = surface;
    _drawn = drawn;
    if (previous != 0 && previous != surface) {
      await _channel.invokeMethod<void>('release', previous);
    }
    if (surface == 0) return;
    await _engine.set('wid', '$surface');
    await _engine.set(
      'hwdec',
      drawn ? 'mediacodec,mediacodec-copy' : 'mediacodec',
    );
    await _engine.set('vo', drawn ? 'gpu' : 'mediacodec_embed');
    await _engine.set('vid', 'auto');
  }

  /// Без апаратного декодера mpv не має що віддати поверхні й сам вимикає
  /// відеодоріжку.
  void _checkDecoder() {
    if (_disposed) return;
    _queue = _queue.then((_) async {
      if (_attached == 0 || _drawn || _unsupported) return;
      if (await _engine.get('vid') != 'no') return;
      appLog.add('Відео', 'немає апаратного декодера, малює mpv');
      _unsupported = true;
      await _apply();
    });
  }
}
