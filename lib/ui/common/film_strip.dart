import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../advisor/film_advisor.dart';
import '../../search/models.dart';
import '../../sources/tmdb.dart';
import 'motion.dart';
import 'poster_image.dart';
import 'theme.dart';
import 'tiles.dart';

/// Постер фільму з каталогу. Без зображення показує назву.
class CatalogPoster extends StatelessWidget {
  const CatalogPoster({super.key, required this.title, this.cacheWidth = 500});

  final TmdbTitle title;
  final int cacheWidth;

  @override
  Widget build(BuildContext context) {
    final placeholder = TitlePlaceholder(name: title.title);
    return switch (title.artwork.poster) {
      null => placeholder,
      final url => RemoteImage(
        url: url,
        cacheWidth: cacheWidth,
        placeholder: placeholder,
      ),
    };
  }
}

/// Рік, а для серіалу ще й тип.
String kindAndYear(TmdbTitle title) => [
  if (title.year case final year?) '$year',
  if (title.kind == TitleKind.series) title.kind.label,
].join(' · ');

/// Кіноплівка з п'ятьма кадрами: вибране й вільні місця.
class FilmStrip extends ConsumerWidget {
  const FilmStrip({
    super.key,
    required this.picks,
    required this.edge,
    this.onRemove,
    this.onAdd,
  });

  static const _gap = 8.0;
  static const _maxFrame = 76.0;

  final List<TmdbTitle> picks;

  /// Відступ кадрів від краю плівки.
  final double edge;

  /// null — плівка лише показує вибір.
  final ValueChanged<TmdbTitle>? onRemove;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ColoredBox(
    color: AppColors.surfaceHigh,
    child: LayoutBuilder(
      builder: (context, constraints) {
        const count = FilmAdvisor.maxPicks;
        final frame =
            ((constraints.maxWidth - 2 * edge - _gap * (count - 1)) / count)
                .clamp(0.0, _maxFrame);
        const holes = SizedBox(
          height: 8,
          width: double.infinity,
          child: CustomPaint(painter: _Holes()),
        );
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            spacing: 8,
            children: [
              holes,
              Padding(
                padding: EdgeInsets.symmetric(horizontal: edge),
                child: Row(
                  spacing: _gap,
                  children: [
                    for (var i = 0; i < count; i++)
                      SizedBox(
                        width: frame,
                        height: frame * 1.5,
                        child: AnimatedSwitcher(
                          duration: motion(context, 260),
                          transitionBuilder: (child, animation) =>
                              ScaleTransition(
                                scale: animation.drive(
                                  Tween(begin: 0.8, end: 1),
                                ),
                                child: FadeTransition(
                                  opacity: animation,
                                  child: child,
                                ),
                              ),
                          child: i < picks.length
                              ? _picked(picks[i])
                              : _Empty(
                                  key: ValueKey('empty $i'),
                                  next: onAdd != null && i == picks.length,
                                  onTap: onAdd,
                                ),
                        ),
                      ),
                  ],
                ),
              ),
              holes,
            ],
          ),
        );
      },
    ),
  );

  Widget _picked(TmdbTitle title) {
    final remove = onRemove;
    final image = SizedBox.expand(
      child: CatalogPoster(title: title, cacheWidth: 240),
    );
    if (remove == null) {
      return Semantics(
        key: ValueKey((title.kind, title.id)),
        label: title.title,
        child: ClipRRect(borderRadius: BorderRadius.circular(6), child: image),
      );
    }
    return FocusableTile(
      key: ValueKey((title.kind, title.id)),
      label: 'Прибрати: ${title.title}',
      onTap: () => remove(title),
      builder: (_, focused) => TileFrame(
        focused: focused,
        child: Stack(
          fit: StackFit.expand,
          children: [
            image,
            const Positioned(
              right: 4,
              top: 4,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Color(0xD90B0D12),
                  shape: BoxShape.circle,
                ),
                child: Padding(
                  padding: EdgeInsets.all(4),
                  child: Icon(Icons.close, size: 14),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({super.key, required this.next, required this.onTap});

  /// Місце, куди стане наступний фільм.
  final bool next;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = next ? AppColors.accent : const Color(0xFF6B7485);
    final frame = CustomPaint(
      painter: _Dashes(color),
      child: Center(child: Icon(Icons.add, color: color, size: 22)),
    );
    // Пульт потрапляє до підказок і без порожніх кадрів.
    return ExcludeFocus(
      child: ExcludeSemantics(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          child: SizedBox.expand(child: frame),
        ),
      ),
    );
  }
}

class _Holes extends CustomPainter {
  const _Holes();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = AppColors.background;
    for (var x = 6.0; x + 10 <= size.width; x += 22) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, 0, 10, size.height),
          const Radius.circular(2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_Holes oldDelegate) => false;
}

class _Dashes extends CustomPainter {
  const _Dashes(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final outline = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(1),
          const Radius.circular(6),
        ),
      );
    for (final metric in outline.computeMetrics()) {
      for (var at = 0.0; at < metric.length; at += 10) {
        canvas.drawPath(metric.extractPath(at, at + 6), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Dashes oldDelegate) => oldDelegate.color != color;
}
