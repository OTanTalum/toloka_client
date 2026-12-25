import 'dart:async';

import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'player_controls.dart';

/// Вікно застосунку, зменшене до самого відео: без рамок, поверх усіх вікон.
abstract final class MiniWindow {
  static const _channel = MethodChannel('toloka_client/window');

  static Future<void> open(double aspect) =>
      _channel.invokeMethod('openMini', aspect);

  /// Повертає вікну попередні місце й розмір.
  static Future<void> close() => _channel.invokeMethod('closeMini');

  /// Далі вікно рухає система, доки кнопку миші не відпустять.
  static Future<void> drag(WindowHit hit) =>
      _channel.invokeMethod('dragMini', hit.code);
}

/// Частина рамки, за яку тягнуть вікно, з кодом Windows (`HTCAPTION` тощо).
enum WindowHit {
  caption(2),
  left(10),
  right(11),
  top(12),
  topLeft(13),
  topRight(14),
  bottom(15),
  bottomLeft(16),
  bottomRight(17);

  const WindowHit(this.code);

  final int code;
}

/// Керування в маленькому вікні: клік — пауза, подвійний клік повертає звичайне
/// вікно, а рух із натиснутою кнопкою переміщує його.
class MiniControls extends StatefulWidget {
  const MiniControls({
    super.key,
    required this.player,
    required this.shortcuts,
    required this.shown,
    required this.onSeekBy,
    required this.onMute,
    required this.onClose,
  });

  /// Висота повзунка внизу.
  static const barHeight = 44.0;

  final Player player;
  final Map<ShortcutActivator, VoidCallback> shortcuts;
  final ValueNotifier<int> shown;
  final ValueChanged<Duration> onSeekBy;
  final VoidCallback onMute;
  final VoidCallback onClose;

  @override
  State<MiniControls> createState() => _MiniControlsState();
}

class _MiniControlsState extends State<MiniControls> {
  static const _step = Duration(seconds: 10);
  static const _hideAfter = Duration(seconds: 3);

  bool _visible = true;
  bool _pressed = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _hideLater();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _hideLater() {
    _timer?.cancel();
    _timer = Timer(_hideAfter, _hide);
  }

  /// Повзунок не можна прибирати, поки його тягнуть.
  void _hide() {
    if (!_pressed && _visible) setState(() => _visible = false);
  }

  void _show() {
    if (!_visible) setState(() => _visible = true);
    _hideLater();
  }

  void _press(bool pressed) {
    _pressed = pressed;
    _show();
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: widget.shortcuts,
    child: Focus(
      autofocus: true,
      child: Listener(
        onPointerDown: (_) => _press(true),
        onPointerUp: (_) => _press(false),
        onPointerCancel: (_) => _press(false),
        child: MouseRegion(
          cursor: _visible ? SystemMouseCursors.basic : SystemMouseCursors.none,
          onEnter: (_) => _show(),
          onHover: (_) => _show(),
          onExit: (_) => _hide(),
          child: Stack(
            fit: StackFit.expand,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.player.playOrPause,
                onDoubleTap: widget.onClose,
                onPanStart: (_) => MiniWindow.drag(WindowHit.caption),
              ),
              if (_visible) ..._buttons(),
              ..._edges(),
            ],
          ),
        ),
      ),
    ),
  );

  // Без фокуса, бо пробіл має ставити паузу, а не натискати кнопки.
  List<Widget> _buttons() => [
    ControlsShown(widget.shown),
    Positioned(
      top: 4,
      right: 4,
      child: ExcludeFocus(
        child: _button(
          'Повернути вікно',
          Icons.open_in_full,
          widget.onClose,
          size: 20,
        ),
      ),
    ),
    Positioned(
      top: 4,
      left: 4,
      child: ExcludeFocus(
        child: StreamBuilder(
          stream: widget.player.stream.volume,
          initialData: widget.player.state.volume,
          builder: (_, volume) => _button(
            'Звук',
            volume.data! > 0 ? Icons.volume_up : Icons.volume_off,
            widget.onMute,
            size: 20,
          ),
        ),
      ),
    ),
    Center(
      child: ExcludeFocus(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            _button(
              '10 секунд назад',
              Icons.replay_10,
              () => widget.onSeekBy(-_step),
              size: 28,
            ),
            StreamBuilder(
              stream: widget.player.stream.playing,
              initialData: widget.player.state.playing,
              builder: (_, playing) => _button(
                playing.data! ? 'Пауза' : 'Дивитися',
                playing.data! ? Icons.pause : Icons.play_arrow,
                widget.player.playOrPause,
                size: 36,
              ),
            ),
            _button(
              '10 секунд уперед',
              Icons.forward_10,
              () => widget.onSeekBy(_step),
              size: 28,
            ),
          ],
        ),
      ),
    ),
    // Нижче повзунка лишається край, за який змінюють розмір.
    const Positioned(
      left: 0,
      right: 0,
      bottom: 8,
      child: MaterialDesktopSeekBar(),
    ),
  ];

  Widget _button(
    String tooltip,
    IconData icon,
    VoidCallback onPressed, {
    required double size,
  }) => IconButton(
    tooltip: tooltip,
    color: Colors.white,
    iconSize: size,
    icon: Icon(icon),
    onPressed: onPressed,
  );

  List<Widget> _edges() {
    const side = 6.0;
    const corner = 14.0;
    const vertical = SystemMouseCursors.resizeUpDown;
    const horizontal = SystemMouseCursors.resizeLeftRight;
    const falling = SystemMouseCursors.resizeUpLeftDownRight;
    const rising = SystemMouseCursors.resizeUpRightDownLeft;
    Widget edge(
      WindowHit hit,
      MouseCursor cursor, {
      double? left,
      double? top,
      double? right,
      double? bottom,
      double? width,
      double? height,
    }) => Positioned(
      left: left,
      top: top,
      right: right,
      bottom: bottom,
      width: width,
      height: height,
      child: MouseRegion(
        key: ValueKey(hit),
        cursor: cursor,
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (event) {
            if (event.buttons == kPrimaryButton) MiniWindow.drag(hit);
          },
        ),
      ),
    );
    return [
      edge(WindowHit.top, vertical, left: 0, right: 0, top: 0, height: side),
      edge(
        WindowHit.bottom,
        vertical,
        left: 0,
        right: 0,
        bottom: 0,
        height: side,
      ),
      edge(WindowHit.left, horizontal, left: 0, top: 0, bottom: 0, width: side),
      edge(
        WindowHit.right,
        horizontal,
        right: 0,
        top: 0,
        bottom: 0,
        width: side,
      ),
      edge(
        WindowHit.topLeft,
        falling,
        left: 0,
        top: 0,
        width: corner,
        height: corner,
      ),
      edge(
        WindowHit.topRight,
        rising,
        right: 0,
        top: 0,
        width: corner,
        height: corner,
      ),
      edge(
        WindowHit.bottomLeft,
        rising,
        left: 0,
        bottom: 0,
        width: corner,
        height: corner,
      ),
      edge(
        WindowHit.bottomRight,
        falling,
        right: 0,
        bottom: 0,
        width: corner,
        height: corner,
      ),
    ];
  }
}
