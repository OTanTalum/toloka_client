import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../search/title_group.dart';
import '../providers.dart';
import 'motion.dart';
import 'theme.dart';
import 'wide_image.dart';

final _tmdbSize = RegExp(r'^/t/p/w\d+/');

/// Джерело може надати мініатюри TMDB завширшки 92 px. Той самий файл є й більшим.
Uri largePoster(Uri url) => url.host == 'image.tmdb.org'
    ? url.replace(path: url.path.replaceFirst(_tmdbSize, '/t/p/w500/'))
    : url;

/// Зображення на всю площу; [placeholder] видно до завантаження і в разі збою.
class RemoteImage extends ConsumerWidget {
  const RemoteImage({
    super.key,
    required this.url,
    this.cacheWidth,
    this.fit = BoxFit.cover,
    this.placeholder = const SizedBox.shrink(),
  });

  final Uri url;
  final int? cacheWidth;
  final BoxFit fit;
  final Widget placeholder;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Image(
    image: ResizeImage.resizeIfNeeded(
      cacheWidth,
      null,
      ref.watch(imageLoaderProvider)(url),
    ),
    fit: fit,
    width: double.infinity,
    height: double.infinity,
    gaplessPlayback: true,
    excludeFromSemantics: true,
    // Зображення з пам'яті видно одразу, решта проявляється.
    frameBuilder: (_, child, frame, _) =>
        CrossFade(child: frame == null ? placeholder : child),
    errorBuilder: (_, _, _) => placeholder,
  );
}

/// Адреса постера: зі списку джерела або знайдена окремо.
Uri? _watchPoster(WidgetRef ref, TitleGroup group) =>
    group.previewUrl ??
    ref.watch(artworkProvider(ArtworkRequest(group))).value?.poster;

/// Постер на всю доступну площу. Без зображення показує назву.
class PosterImage extends ConsumerWidget {
  const PosterImage({super.key, required this.group});

  final TitleGroup group;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = _watchPoster(ref, group);
    final placeholder = TitlePlaceholder(name: group.name);
    if (url == null) return placeholder;
    return LayoutBuilder(
      builder: (context, constraints) => RemoteImage(
        url: largePoster(url),
        cacheWidth: constraints.hasBoundedWidth
            ? (constraints.maxWidth * MediaQuery.devicePixelRatioOf(context))
                  .round()
            : null,
        placeholder: placeholder,
      ),
    );
  }
}

/// Тло кольору, сталого для кожної назви.
class TitleColor extends StatelessWidget {
  const TitleColor({super.key, required this.name, this.child});

  static const _colors = [
    Color(0xFF31506B),
    Color(0xFF5A3F6B),
    Color(0xFF2F5D62),
    Color(0xFF6B4A3A),
    Color(0xFF3F5F4A),
    Color(0xFF5C4F2A),
  ];

  final String name;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    // Сума кодів замість hashCode: колір не змінюється між запусками.
    final color = _colors[name.runes.fold(0, (a, b) => a + b) % _colors.length];
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [color, Color.lerp(color, AppColors.background, 0.6)!],
        ),
      ),
      child: child,
    );
  }
}

/// Назва замість зображення.
class TitlePlaceholder extends StatelessWidget {
  const TitlePlaceholder({super.key, required this.name});

  static const _padding = 12.0;

  final String name;

  @override
  Widget build(BuildContext context) => TitleColor(
    name: name,
    child: LayoutBuilder(
      builder: (context, constraints) => Center(
        child: Padding(
          padding: const EdgeInsets.all(_padding),
          // Назва вже є в підписі плитки, тут вона лише частина зображення.
          child: ExcludeSemantics(
            child: Text(
              name,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              textScaler: TextScaler.noScaling,
              style: _fit(
                Theme.of(context).textTheme.titleLarge!,
                constraints.maxWidth - 2 * _padding,
              ),
            ),
          ),
        ),
      ),
    ),
  );

  /// Зменшує шрифт, щоб найдовше слово вмістилося в рядок без розриву.
  TextStyle _fit(TextStyle style, double width) {
    var longest = 0.0;
    for (final word in name.split(' ')) {
      final painter = TextPainter(
        text: TextSpan(text: word, style: style),
        textDirection: TextDirection.ltr,
      )..layout();
      if (painter.width > longest) longest = painter.width;
      painter.dispose();
    }
    if (longest <= width) return style;
    // Невеликий запас: ширина тексту не зовсім пропорційна розміру.
    final size = style.fontSize! * width / longest * 0.97;
    return style.copyWith(fontSize: size < 9 ? 9 : size);
  }
}

/// Тло під текстом: широке зображення, якщо воно є, інакше розмитий постер.
class PosterBackdrop extends ConsumerWidget {
  const PosterBackdrop({super.key, required this.group, this.wide = false});

  final TitleGroup group;

  /// Шукати широке зображення.
  final bool wide;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final image = wide ? ref.watch(wideImageProvider(group)).value : null;
    final poster = image == null ? _watchPoster(ref, group) : null;
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          TitleColor(name: group.name),
          if (image != null)
            RemoteImage(url: image, cacheWidth: wideImageWidth)
          else if (poster != null)
            ImageFiltered(
              imageFilter: ImageFilter.blur(
                sigmaX: 24,
                sigmaY: 24,
                tileMode: TileMode.clamp,
              ),
              // Під розмиттям вистачає маленької копії.
              child: RemoteImage(url: largePoster(poster), cacheWidth: 120),
            ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x660B0D12), AppColors.background],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
