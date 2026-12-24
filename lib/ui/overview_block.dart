import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../search/title_group.dart';
import 'device.dart';
import 'providers.dart';
import 'theme.dart';

/// Жанри з TMDB. Якщо їх немає, рядок не займає місця.
class GenresLine extends ConsumerWidget {
  const GenresLine({super.key, required this.group});

  final TitleGroup group;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final genres = ref.watch(detailsProvider(group)).value?.genres ?? const [];
    if (genres.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(
        genres.join(', '),
        style: Theme.of(context).textTheme.bodyMedium
            ?.copyWith(color: AppColors.textSecondary),
      ),
    );
  }
}

/// Опис із TMDB. Довгий згорнуто, щоб не відсувати роздачі.
class OverviewBlock extends ConsumerStatefulWidget {
  const OverviewBlock({super.key, required this.group});

  final TitleGroup group;

  @override
  ConsumerState<OverviewBlock> createState() => _OverviewBlockState();
}

class _OverviewBlockState extends ConsumerState<OverviewBlock> {
  static const _collapsedLines = 4;

  /// Довші рядки на планшеті важко читати.
  static const _maxWidth = 720.0;

  final _toggle = GlobalKey();
  bool _expanded = false;

  void _switch() {
    setState(() => _expanded = !_expanded);
    // Кнопка з фокусом зсувається під текстом і могла б зникнути з екрана.
    if (!ref.read(isTvProvider)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_toggle.currentContext case final context?) {
        for (final policy in [
          ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        ]) {
          Scrollable.ensureVisible(context, alignmentPolicy: policy);
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final details = ref.watch(detailsProvider(widget.group)).value;
    final overview = details?.overview;
    if (details == null || overview == null) return const SizedBox.shrink();
    final tv = ref.watch(isTvProvider);
    final style = Theme.of(context).textTheme.bodyLarge!.copyWith(height: 1.45);
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _maxWidth),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final long = _isLong(context, overview, style, constraints);
            final text = Text(
              overview,
              style: style,
              maxLines: _expanded ? null : _collapsedLines,
              overflow: _expanded ? null : TextOverflow.ellipsis,
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // На телевізорі прокручування чекає на остаточний розмір.
                if (tv || MediaQuery.disableAnimationsOf(context))
                  text
                else
                  AnimatedSize(
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topLeft,
                    child: text,
                  ),
                // Рамка фокуса не має торкатися тексту.
                if (long && tv) const SizedBox(height: 6),
                if (long)
                  TextButton(
                    key: _toggle,
                    style: tv
                        ? null
                        : TextButton.styleFrom(padding: EdgeInsets.zero),
                    onPressed: _switch,
                    child: Text(_expanded ? 'Згорнути' : 'Показати повністю'),
                  ),
                Padding(
                  padding: EdgeInsets.only(top: long && !tv ? 0 : 6),
                  child: Text(
                    details.translated
                        ? 'Опис із TMDB'
                        : 'Опис із TMDB, українського ще немає',
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  static bool _isLong(
    BuildContext context,
    String text,
    TextStyle style,
    BoxConstraints constraints,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: _collapsedLines,
    )..layout(maxWidth: constraints.maxWidth);
    final long = painter.didExceedMaxLines;
    painter.dispose();
    return long;
  }
}
