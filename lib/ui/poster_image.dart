import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../search/title_group.dart';
import 'providers.dart';
import 'theme.dart';

final _tmdbSize = RegExp(r'^/t/p/w\d+/');

/// Утопія дає мініатюри TMDB завширшки 92 px. Той самий файл є й більшим.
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
    frameBuilder: (_, child, frame, _) => frame == null ? placeholder : child,
    errorBuilder: (_, _, _) => placeholder,
  );
}

/// Постер на всю доступну площу. Без зображення показує назву.
class PosterImage extends ConsumerWidget {
  const PosterImage({super.key, required this.group});

  final TitleGroup group;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = ref.watch(previewProvider(group.posterRelease)).value;
    final placeholder = _TitlePlaceholder(name: group.name);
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

class _TitlePlaceholder extends StatelessWidget {
  const _TitlePlaceholder({required this.name});

  static const _colors = [
    Color(0xFF31506B),
    Color(0xFF5A3F6B),
    Color(0xFF2F5D62),
    Color(0xFF6B4A3A),
    Color(0xFF3F5F4A),
    Color(0xFF5C4F2A),
  ];

  final String name;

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
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(12),
          // Назва вже є в підписі плитки, тут вона лише частина зображення.
          child: ExcludeSemantics(
            child: Text(
              name,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              textScaler: TextScaler.noScaling,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
        ),
      ),
    );
  }
}

/// Розмитий постер під текстом: джерела не дають широких зображень.
class PosterBackdrop extends ConsumerWidget {
  const PosterBackdrop({super.key, required this.group});

  final TitleGroup group;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = ref.watch(previewProvider(group.posterRelease)).value;
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: AppColors.surface),
          if (url != null)
            ImageFiltered(
              imageFilter: ImageFilter.blur(
                sigmaX: 24,
                sigmaY: 24,
                tileMode: TileMode.clamp,
              ),
              // Під розмиттям вистачає маленької копії.
              child: RemoteImage(url: largePoster(url), cacheWidth: 120),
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
