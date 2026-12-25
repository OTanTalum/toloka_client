import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../search/models.dart';
import '../../search/title_group.dart';
import '../../sources/catalog.dart';
import '../../sources/tmdb.dart';
import '../common/device.dart';
import '../common/focus_cue.dart';
import '../common/motion.dart';
import '../common/theme.dart';
import '../providers.dart';
import '../search/catalog_page.dart';

/// Жанри з TMDB, кожен веде до своєї добірки. Якщо їх немає, блок не займає
/// місця.
class GenresBlock extends ConsumerWidget {
  const GenresBlock({super.key, required this.group});

  final TitleGroup group;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final genres = ref.watch(detailsProvider(group)).value?.genres ?? const [];
    if (genres.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final genre in genres)
            ActionChip(
              label: Text(genre.name),
              tooltip: 'Новинки жанру',
              onPressed: () => _open(context, genre),
            ),
        ],
      ),
    );
  }

  void _open(BuildContext context, TmdbTag genre) {
    final queries = {
      for (final kind in TitleKind.values)
        if (matchingGenres(genre.id, from: group.kind, to: kind) case final ids
            when ids.isNotEmpty)
          kind: CatalogQuery(kind: kind, genres: ids, anyGenre: true),
    };
    _openCatalog(context, genre.name, queries, group.kind);
  }
}

/// Ключові слова з TMDB, кожне веде до своєї добірки. Довгий список згорнуто.
class KeywordsBlock extends ConsumerStatefulWidget {
  const KeywordsBlock({super.key, required this.group});

  final TitleGroup group;

  @override
  ConsumerState<KeywordsBlock> createState() => _KeywordsBlockState();
}

class _KeywordsBlockState extends ConsumerState<KeywordsBlock> {
  static const _collapsed = 10;

  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final group = widget.group;
    final all = ref.watch(detailsProvider(group)).value?.keywords ?? const [];
    if (all.isEmpty) return const SizedBox.shrink();
    // Заради одного чи двох слів кнопка не потрібна.
    final expanded = _expanded || all.length <= _collapsed + 2;
    final shown = expanded ? all.length : _collapsed;
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Ключові слова',
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final (index, keyword) in all.take(shown).indexed)
                ActionChip(
                  // Після розгортання фокус пульта лишається на цьому місці.
                  key: ValueKey(index),
                  label: Text(keyword.name),
                  onPressed: () => _openCatalog(context, keyword.name, {
                    for (final kind in TitleKind.values)
                      kind: CatalogQuery(kind: kind, keywords: {keyword.id}),
                  }, group.kind),
                ),
              if (!expanded)
                ActionChip(
                  key: const ValueKey(_collapsed),
                  avatar: const ChipIcon(Icons.expand_more),
                  label: Text('Ще ${all.length - _collapsed}'),
                  onPressed: () => setState(() => _expanded = true),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

void _openCatalog(
  BuildContext context,
  String title,
  Map<TitleKind, CatalogQuery> queries,
  TitleKind kind,
) => Navigator.of(context).push<void>(
  fadeRoute(context, CatalogPage(title: title, queries: queries, kind: kind)),
);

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
