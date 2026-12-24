import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../search/title_group.dart';
import '../sources/release_source.dart';
import 'device.dart';
import 'poster_image.dart';
import 'providers.dart';
import 'theme.dart';
import 'tiles.dart';

/// Скріншоти з опису роздачі. Якщо їх немає, блок не займає місця.
class ScreenshotsBlock extends ConsumerWidget {
  const ScreenshotsBlock({super.key, required this.group});

  final TitleGroup group;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final supported = ref
        .watch(sourcesProvider)
        .whereType<ScreenshotSource>()
        .any((s) => group.releases.any((r) => r.source == s.id));
    if (!supported) return const SizedBox.shrink();
    final found = ref.watch(screenshotsProvider(group));
    final images = found.value ?? const <Screenshot>[];
    if (images.isEmpty && !found.isLoading) return const SizedBox.shrink();
    final width = TileMetrics.of(context, tv: ref.watch(isTvProvider)).wide;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 24, bottom: 12),
          child: Semantics(
            header: true,
            child: Text(
              'Скріншоти',
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
        ),
        SizedBox(
          height: width * 9 / 16,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            itemCount: images.isEmpty ? 3 : images.length,
            separatorBuilder: (_, _) => const SizedBox(width: TileMetrics.gap),
            itemBuilder: (context, index) => SizedBox(
              width: width,
              child: images.isEmpty
                  ? const _Placeholder()
                  : FocusableTile(
                      label: 'Скріншот ${index + 1} з ${images.length}',
                      onTap: () => _open(context, images, index),
                      builder: (_, focused) => TileFrame(
                        focused: focused,
                        child: RemoteImage(
                          url: images[index].thumbnail,
                          cacheWidth:
                              (width * MediaQuery.devicePixelRatioOf(context))
                                  .round(),
                          placeholder: const _Placeholder(),
                        ),
                      ),
                    ),
            ),
          ),
        ),
      ],
    );
  }

  void _open(BuildContext context, List<Screenshot> images, int index) =>
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => ScreenshotViewer(images: images, initial: index),
        ),
      );
}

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
        body: PageView.builder(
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
              child: RemoteImage(
                url: image.full,
                fit: BoxFit.contain,
                // Мініатюра вже в кеші й заповнює паузу.
                placeholder: RemoteImage(
                  url: image.thumbnail,
                  fit: BoxFit.contain,
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
}
