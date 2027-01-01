import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Каже [builder], чи блок уже був на екрані. Список готує блоки ще до того,
/// як вони з'являться, а плитки каталогу питають трекери, тож до цього
/// замість них має бути порожнє місце того самого розміру.
class SeenBuilder extends ConsumerStatefulWidget {
  const SeenBuilder({super.key, this.margin = 0, required this.builder});

  /// За скільки пікселів до краю екрана блок уже вважається видимим.
  final double margin;
  final Widget Function(BuildContext context, WidgetRef ref, bool seen) builder;

  @override
  ConsumerState<SeenBuilder> createState() => _SeenBuilderState();
}

class _SeenBuilderState extends ConsumerState<SeenBuilder> {
  ScrollPosition? _scroll;
  bool _seen = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scroll = Scrollable.of(context).position;
    if (scroll == _scroll) return;
    _scroll?.removeListener(_check);
    _scroll = scroll;
    if (!_seen) scroll.addListener(_check);
  }

  @override
  void dispose() {
    _scroll?.removeListener(_check);
    super.dispose();
  }

  void _check() {
    final box = context.findRenderObject();
    final scroll = _scroll;
    if (_seen || scroll == null || box is! RenderBox || !box.hasSize) return;
    if (box.size.isEmpty) return;
    final top = RenderAbstractViewport.of(box).getOffsetToReveal(box, 0).offset;
    if (top >= scroll.pixels + scroll.viewportDimension + widget.margin) return;
    scroll.removeListener(_check);
    setState(() => _seen = true);
  }

  @override
  Widget build(BuildContext context) {
    if (!_seen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _check();
      });
    }
    return widget.builder(context, ref, _seen);
  }
}
