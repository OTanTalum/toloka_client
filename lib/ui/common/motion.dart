import 'dart:math';

import 'package:flutter/material.dart';

import 'theme.dart';

/// Анімації, спільні для всіх екранів. Усі вони зникають, коли в системі
/// вимкнено анімації.
Duration motion(BuildContext context, int milliseconds) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : Duration(milliseconds: milliseconds);

/// Нова сторінка проявляється, а постер тим часом перелітає на своє місце.
Route<void> fadeRoute(BuildContext context, Widget page) => PageRouteBuilder(
  transitionDuration: motion(context, 300),
  reverseTransitionDuration: motion(context, 220),
  pageBuilder: (_, _, _) => page,
  transitionsBuilder: (_, animation, _, child) => FadeTransition(
    opacity: animation.drive(CurveTween(curve: Curves.easeOut)),
    child: child,
  ),
);

/// Зображення, яке перелітає між сторінками. Під час польоту змінює розмір
/// уже розкодоване зображення плитки: інакше кожен кадр декодував би нове.
class ImageHero extends StatelessWidget {
  const ImageHero({super.key, required this.tag, required this.child});

  final Object tag;
  final Widget child;

  @override
  Widget build(BuildContext context) => Hero(
    tag: tag,
    flightShuttleBuilder: (_, _, direction, from, to) {
      final tile = direction == HeroFlightDirection.push ? from : to;
      final box = tile.findRenderObject()! as RenderBox;
      return ClipRRect(
        borderRadius: tileRadius,
        child: FittedBox(
          fit: BoxFit.cover,
          clipBehavior: Clip.hardEdge,
          child: SizedBox.fromSize(
            size: box.size,
            child: (tile.widget as Hero).child,
          ),
        ),
      );
    },
    child: child,
  );
}

/// Нове зображення проявляється поверх попереднього, а не крізь тло.
class CrossFade extends StatelessWidget {
  const CrossFade({super.key, this.milliseconds = 250, required this.child});

  final int milliseconds;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: motion(context, milliseconds),
    switchInCurve: Curves.easeOut,
    // Попереднє лишається непрозорим, доки нове не закриє його.
    switchOutCurve: const Threshold(0),
    layoutBuilder: (current, previous) =>
        Stack(fit: StackFit.expand, children: [...previous, ?current]),
    child: child,
  );
}

typedef CascadeItem = Widget Function(int index, Widget child);

/// Елементи випливають знизу один за одним, коли блок з'являється вперше.
/// Елементи, які додалися згодом, видно одразу.
class Cascade extends StatefulWidget {
  const Cascade({super.key, this.enabled = true, required this.builder});

  final bool enabled;
  final Widget Function(BuildContext context, CascadeItem item) builder;

  @override
  State<Cascade> createState() => _CascadeState();
}

class _CascadeState extends State<Cascade> with SingleTickerProviderStateMixin {
  static const _step = 45;
  static const _single = 300;
  static const _lastOrder = 8;
  static const _total = _single + _step * _lastOrder;

  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: _total),
  );
  late final _animations = [
    for (var i = 0; i <= _lastOrder; i++)
      _controller.drive(
        CurveTween(
          curve: Interval(
            _step * i / _total,
            (_step * i + _single) / _total,
            curve: Curves.easeOutCubic,
          ),
        ),
      ),
  ];
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = !widget.enabled || MediaQuery.disableAnimationsOf(context);
    if (still) {
      _controller.value = 1;
    } else if (!_started) {
      _controller.forward();
    }
    _started = true;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  // Обгортка лишається й після анімації, щоб елемент не втратив стану.
  Widget _item(int index, Widget child) {
    final animation = _animations[min(index, _lastOrder)];
    return FadeTransition(
      opacity: animation,
      child: AnimatedBuilder(
        animation: animation,
        builder: (_, child) => Transform.translate(
          offset: Offset(0, 24 * (1 - animation.value)),
          child: child,
        ),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _item);
}

/// Дуже повільне наближення зображення. Одноразове, тож згодом екран
/// знову не перемальовується.
class SlowZoom extends StatefulWidget {
  const SlowZoom({super.key, this.enabled = true, required this.child});

  final bool enabled;
  final Widget child;

  @override
  State<SlowZoom> createState() => _SlowZoomState();
}

class _SlowZoomState extends State<SlowZoom>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 9),
  );
  late final _scale = _controller.drive(
    Tween(begin: 1.0, end: 1.08).chain(CurveTween(curve: Curves.easeOut)),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!widget.enabled || MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
    } else if (!_controller.isCompleted) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ScaleTransition(scale: _scale, child: widget.child);
}

/// Зсуває вміст повільніше чи швидше за прокручування: [factor] — частка
/// прокрученої відстані.
class Parallax extends StatelessWidget {
  const Parallax({
    super.key,
    required this.scroll,
    required this.factor,
    required this.child,
  });

  final ScrollController scroll;
  final double factor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return AnimatedBuilder(
      animation: scroll,
      builder: (_, child) => Transform.translate(
        offset: Offset(
          0,
          still || !scroll.hasClients ? 0 : max(0, scroll.offset) * factor,
        ),
        child: child,
      ),
      child: RepaintBoundary(child: child),
    );
  }
}

/// Відблиск, що пробігає контурами плиток, поки дані вантажаться.
/// Лише зафарбовує прямокутники, без окремих шарів.
class Shimmer extends StatefulWidget {
  const Shimmer({super.key, required this.color, required this.highlight});

  final Color color;
  final Color highlight;

  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller
        ..stop()
        ..value = 0;
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    builder: (_, _) {
      // На початку й наприкінці відблиск повністю за межами плитки.
      final x = _controller.value * 6 - 3;
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: tileRadius,
          gradient: LinearGradient(
            begin: Alignment(x - 1, -0.3),
            end: Alignment(x + 1, 0.3),
            colors: [widget.color, widget.highlight, widget.color],
          ),
        ),
      );
    },
  );
}
