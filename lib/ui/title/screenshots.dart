import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../search/title_group.dart';
import '../../sources/release_source.dart';
import '../common/desktop.dart';
import '../common/device.dart';
import '../common/motion.dart';
import '../common/poster_image.dart';
import '../common/theme.dart';
import '../common/tiles.dart';
import '../providers.dart';

/// Скріншоти з опису роздачі. Якщо їх немає, блок не займає місця.
///
/// Під час пошуку роздач [group] змінюється, але показані скріншоти лишаються.
/// Нові роздачі перевіряються, лише якщо в попередніх скріншотів не було.
class ScreenshotsBlock extends ConsumerStatefulWidget {
  const ScreenshotsBlock({super.key, required this.group});

  final TitleGroup group;

  @override
  ConsumerState<ScreenshotsBlock> createState() => _ScreenshotsBlockState();
}

class _ScreenshotsBlockState extends ConsumerState<ScreenshotsBlock> {
  /// Група, чиї роздачі перевіряються або вже показані.
  TitleGroup? _asked;

  /// Перша перевірка нічого не дала, тож наступні не займають місця.
  bool _quiet = false;

  Set<(String, String)> _candidates(TitleGroup group) {
    final ids = {
      for (final s in ref.watch(sourcesProvider).whereType<ScreenshotSource>())
        s.id,
    };
    return {
      for (final r in group.releases)
        if (ids.contains(r.source)) (r.source, r.id),
    };
  }

  @override
  Widget build(BuildContext context) {
    final candidates = _candidates(widget.group);
    if (_asked == null && candidates.isEmpty) return const SizedBox.shrink();
    var asked = _asked ??= widget.group;
    var found = ref.watch(screenshotsProvider(asked));
    if (!found.isLoading &&
        (found.value ?? const []).isEmpty &&
        !_candidates(asked).containsAll(candidates)) {
      _quiet = true;
      asked = _asked = widget.group;
      found = ref.watch(screenshotsProvider(asked));
    }
    final images = found.value ?? const <Screenshot>[];
    if (images.isEmpty && (_quiet || !found.isLoading)) {
      return const SizedBox.shrink();
    }
    final width = TileMetrics.of(context, tv: ref.watch(isTvProvider)).wide;
    return TileRail(
      title: 'Скріншоти',
      itemCount: images.isEmpty ? 3 : images.length,
      itemWidth: width,
      itemHeight: width * 9 / 16,
      itemBuilder: (context, index) => images.isEmpty
          ? const Shimmer(
              color: AppColors.surface,
              highlight: AppColors.surfaceHigh,
            )
          : FocusableTile(
              label: 'Скріншот ${index + 1} з ${images.length}',
              onTap: () => _open(context, images, index),
              builder: (_, focused) => TileFrame(
                focused: focused,
                child: ImageHero(
                  tag: _heroTag(index),
                  child: RemoteImage(
                    url: images[index].thumbnail,
                    cacheWidth: (width * MediaQuery.devicePixelRatioOf(context))
                        .round(),
                    placeholder: const _Placeholder(),
                  ),
                ),
              ),
            ),
    );
  }

  void _open(BuildContext context, List<Screenshot> images, int index) =>
      Navigator.of(context).push<void>(
        fadeRoute(context, ScreenshotViewer(images: images, initial: index)),
      );
}

String _heroTag(int index) => 'screenshot/$index';

class _Placeholder extends StatelessWidget {
  const _Placeholder();

  @override
  Widget build(BuildContext context) => const DecoratedBox(
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: tileRadius,
    ),
    child: Center(
      child: Icon(Icons.image_outlined, color: AppColors.textSecondary),
    ),
  );
}

/// Перегляд на весь екран: гортання пальцем або стрілками, збільшення.
class ScreenshotViewer extends StatefulWidget {
  const ScreenshotViewer({
    super.key,
    required this.images,
    required this.initial,
  });

  final List<Screenshot> images;
  final int initial;

  @override
  State<ScreenshotViewer> createState() => _ScreenshotViewerState();
}

class _ScreenshotViewerState extends State<ScreenshotViewer> {
  late final _pages = PageController(initialPage: widget.initial);
  late int _index = widget.initial;
  final _zoom = TransformationController();
  bool _zoomed = false;

  @override
  void initState() {
    super.initState();
    _zoom.addListener(() {
      final zoomed = _zoom.value.getMaxScaleOnAxis() > 1.01;
      if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
    });
  }

  @override
  void dispose() {
    _pages.dispose();
    _zoom.dispose();
    super.dispose();
  }

  void _move(int step) {
    final target = _index + step;
    if (target < 0 || target >= widget.images.length) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      return _pages.jumpToPage(target);
    }
    _pages.animateToPage(
      target,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _move(-1),
      const SingleActivator(LogicalKeyboardKey.arrowRight): () => _move(1),
    },
    child: Focus(
      autofocus: true,
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          title: Text('${_index + 1} з ${widget.images.length}'),
        ),
        body: MouseDrag(
          child: PageView.builder(
            controller: _pages,
            // Збільшене зображення рухають, а не гортають.
            physics: _zoomed ? const NeverScrollableScrollPhysics() : null,
            onPageChanged: (index) {
              _zoom.value = Matrix4.identity();
              setState(() => _index = index);
            },
            itemCount: widget.images.length,
            itemBuilder: (_, index) {
              final image = widget.images[index];
              return InteractiveViewer(
                transformationController: index == _index ? _zoom : null,
                maxScale: 5,
                panEnabled: _zoomed,
                child: ImageHero(
                  tag: _heroTag(index),
                  child: RemoteImage(
                    url: image.full,
                    fit: BoxFit.contain,
                    // Мініатюра вже в кеші й заповнює паузу.
                    placeholder: RemoteImage(
                      url: image.thumbnail,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    ),
  );
}
