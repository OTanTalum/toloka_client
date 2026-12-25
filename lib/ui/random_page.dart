import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../advisor/random_film.dart';
import '../search/models.dart';
import 'device.dart';
import 'film_strip.dart';
import 'formatting.dart';
import 'home_page.dart';
import 'kind_chips.dart';
import 'motion.dart';
import 'poster_image.dart';
import 'providers.dart';
import 'random_state.dart';
import 'release_actions.dart';
import 'theme.dart';

/// Випадковий фільм чи серіал, який зараз добре роздають.
class RandomPage extends ConsumerStatefulWidget {
  const RandomPage({super.key});

  @override
  ConsumerState<RandomPage> createState() => _RandomPageState();
}

class _RandomPageState extends ConsumerState<RandomPage> {
  static const _twoColumns = 800.0;

  final _result = GlobalKey();
  final _roll = FocusNode();
  final _open = FocusNode();

  @override
  void initState() {
    super.initState();
    _focusRoll();
  }

  /// Інакше з меню телевізора фокус потрапив би на найближчий настрій.
  /// Чекає, доки меню саме пересуне фокус.
  void _focusRoll() {
    if (!ref.read(isTvProvider)) return;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => scheduleMicrotask(() {
        if (mounted) _roll.requestFocus();
      }),
    );
  }

  @override
  void dispose() {
    _roll.dispose();
    _open.dispose();
    super.dispose();
  }

  /// На телефоні знайдене стоїть нижче за вибір настрою, а опис, що
  /// завантажився згодом, відсуває кнопку ще нижче.
  void _showResult() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (_result.currentContext case final context? when context.mounted) {
      Scrollable.ensureVisible(
        context,
        duration: motion(context, 300),
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    }
  });

  @override
  Widget build(BuildContext context) {
    ref.listen(homeTabProvider, (_, tab) {
      if (tab == HomeTab.random) _focusRoll();
    });
    final edge = TileMetrics.of(context, tv: ref.watch(isTvProvider)).edge;
    final result = NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (_) {
        _showResult();
        return true;
      },
      child: SizeChangedLayoutNotifier(
        key: _result,
        child: _Result(open: _open),
      ),
    );
    final found = ref.watch(randomProvider.select((s) => s.pick != null));
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (_, constraints) => SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(edge, 16, edge, 24),
            child: constraints.maxWidth >= _twoColumns
                // Інакше пульт переходив би з кнопки на найближчий настрій.
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 32,
                    children: [
                      // Настрої на телевізорі мають стати у три рядки, інакше
                      // кнопка під ними не вміщується.
                      Expanded(
                        flex: 6,
                        child: _Choice(
                          roll: _roll,
                          onRight: found ? _open.requestFocus : null,
                        ),
                      ),
                      Expanded(
                        flex: 5,
                        child: CallbackShortcuts(
                          bindings: {
                            const SingleActivator(LogicalKeyboardKey.arrowLeft):
                                _roll.requestFocus,
                          },
                          child: result,
                        ),
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 24,
                    children: [
                      _Choice(roll: _roll),
                      result,
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _Choice extends ConsumerWidget {
  const _Choice({required this.roll, this.onRight});

  final FocusNode roll;

  /// Перехід пультом із кнопки до знайденого, якщо воно праворуч.
  final VoidCallback? onRight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(randomProvider);
    final notifier = ref.read(randomProvider.notifier);
    final text = Theme.of(context).textTheme;
    final skipped = state.kind == null && state.mood == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text('Рандом', style: text.headlineMedium),
        ),
        const SizedBox(height: 4),
        const Text(
          'Можна нічого не вибирати, тоді випаде будь-що. '
          'Лише те, що роздають від ${RandomPicker.minSeeders} людей.',
          style: TextStyle(color: AppColors.textSecondary),
        ),
        const SizedBox(height: 20),
        Text('Що дивимось', style: text.titleLarge),
        const SizedBox(height: 8),
        KindChips(selected: state.kind, onSelected: notifier.setKind),
        // Настрій визначають жанри з каталогу.
        if (ref.watch(tmdbProvider) != null) ...[
          const SizedBox(height: 20),
          Text('Настрій', style: text.titleLarge),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final mood in [null, ...Mood.values])
                ChoiceChip(
                  label: Text(mood?.label ?? 'Будь-який'),
                  selected: mood == state.mood,
                  showCheckmark: false,
                  labelStyle: TextStyle(
                    color: mood == state.mood
                        ? AppColors.background
                        : AppColors.text,
                    fontWeight: FontWeight.w700,
                  ),
                  onSelected: (_) => notifier.setMood(mood),
                ),
            ],
          ),
        ],
        const SizedBox(height: 20),
        CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.arrowRight): ?onRight,
          },
          child: FilledButton.icon(
            focusNode: roll,
            // Вимкнена кнопка втратила б фокус пульта, повторне натискання
            // під час пошуку нічого не робить.
            onPressed: notifier.roll,
            icon: const Icon(Icons.casino_outlined),
            label: Text(
              state.searching
                  ? 'Шукаємо…'
                  : state.pick != null
                  ? 'Інший варіант'
                  : skipped
                  ? 'Здивуй мене'
                  : 'Вибрати навмання',
            ),
          ),
        ),
      ],
    );
  }
}

class _Result extends ConsumerWidget {
  const _Result({required this.open});

  final FocusNode open;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(randomProvider);
    return AnimatedSwitcher(
      duration: motion(context, 300),
      child: switch (state) {
        RandomState(searching: true) => const Padding(
          padding: EdgeInsets.all(48),
          child: Center(child: CircularProgressIndicator()),
        ),
        RandomState(:final pick?) => _PickCard(
          key: ValueKey(pick.group.key),
          pick: pick,
          open: open,
        ),
        RandomState(:final failure?) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Text(switch (failure) {
            SourceStatus.empty =>
              'Цього разу нічого не випало. Спробуйте ще або змініть настрій.',
            SourceStatus.authRequired =>
              'Щоб перевірити роздачі, увійдіть у трекер у «Налаштуваннях».',
            _ => 'Не вдалося вибрати: ${statusText(failure)}',
          }),
        ),
        _ => const SizedBox.shrink(),
      },
    );
  }
}

class _PickCard extends ConsumerWidget {
  const _PickCard({super.key, required this.pick, required this.open});

  final RandomPick pick;
  final FocusNode open;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:group, :title) = pick;
    final text = Theme.of(context).textTheme;
    final details = ref.watch(detailsProvider(group)).value;
    final year = title?.year ?? group.year;
    final genres = details?.genres.map((g) => g.name).take(3).join(', ') ?? '';
    final tag = 'random/${group.key}';
    void openTitle() => ref.openTitle(group, heroTag: tag);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: tileRadius,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 16,
        children: [
          SizedBox(
            width: 120,
            child: GestureDetector(
              onTap: openTitle,
              child: ImageHero(
                tag: tag,
                child: ClipRRect(
                  borderRadius: tileRadius,
                  child: AspectRatio(
                    aspectRatio: 2 / 3,
                    child: title == null
                        ? PosterImage(group: group)
                        : CatalogPoster(title: title),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Text(title?.title ?? group.name, style: text.titleLarge),
                Text(
                  [
                    group.kind.label,
                    if (year != null) '$year',
                    if (genres.isNotEmpty) genres,
                  ].join(' · '),
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
                Text(
                  'Роздають: ${group.seeders}',
                  style: const TextStyle(
                    color: AppColors.accent,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (details?.overview case final overview?)
                  Text(overview, maxLines: 4, overflow: TextOverflow.ellipsis),
                FilledButton(
                  focusNode: open,
                  onPressed: openTitle,
                  child: const Text('Відкрити'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
