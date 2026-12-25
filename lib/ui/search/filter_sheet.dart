import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../search/models.dart';
import '../../sources/catalog.dart';
import '../common/device.dart';
import '../common/focus_cue.dart';
import '../common/formatting.dart';
import '../common/theme.dart';
import '../providers.dart';
import 'keyword_picker.dart';
import 'search_state.dart';

Future<void> showFilters(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  builder: (_) => const FilterSheet(),
);

/// Фільтри застосовуються одразу, без кнопки підтвердження.
class FilterSheet extends ConsumerWidget {
  const FilterSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final SearchState(:filters, :title) = ref.watch(searchProvider);
    // Без ключа TMDB жанрів і слів узяти ніде.
    final catalog = ref.watch(tmdbProvider) != null;
    final notifier = ref.read(searchProvider.notifier);
    final sources = ref.watch(sourcesProvider);

    Future<void> pickDate() async {
      final now = DateTime.now();
      final picked = await showDatePicker(
        context: context,
        initialDate: filters.addedFrom ?? now,
        firstDate: DateTime(2000),
        lastDate: now,
        helpText: 'Додано не раніше',
      );
      if (picked != null) notifier.setAddedFrom(picked);
    }

    Future<({int? value})?> pickYear(String title, int? selected) =>
        _pickNumber(
          context,
          title: title,
          any: 'Будь-який рік',
          // Наступний рік: релізи анонсованих фільмів.
          values: [for (var y = DateTime.now().year + 1; y >= 1900; y--) y],
          selected: selected,
        );

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Фільтри',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                if (!filters.isEmpty)
                  TextButton(
                    onPressed: notifier.clearFilters,
                    child: const Text('Скинути'),
                  ),
              ],
            ),
            if (catalog) ...[
              _heading(context, 'Жанри'),
              Wrap(
                spacing: 8,
                children: [
                  for (final MapEntry(key: id, value: name)
                      in filmGenres.entries)
                    _chip(
                      name,
                      filters.genres.contains(id),
                      () => notifier.toggleGenre(id),
                      autofocus: id == filmGenres.keys.first,
                    ),
                ],
              ),
              _heading(context, 'Ключові слова'),
              Wrap(
                spacing: 8,
                children: [
                  for (final keyword in filters.keywords)
                    _chip(
                      keyword.name,
                      true,
                      () => notifier.toggleKeyword(keyword),
                    ),
                  _choice(
                    icon: Icons.add,
                    label: 'Додати слово',
                    onPressed: () async {
                      final picked = await pickKeyword(context);
                      if (picked != null &&
                          !filters.keywords.contains(picked)) {
                        notifier.toggleKeyword(picked);
                      }
                    },
                  ),
                ],
              ),
            ],
            _heading(context, 'Роки виходу'),
            Wrap(
              spacing: 8,
              children: [
                _choice(
                  icon: Icons.movie_outlined,
                  label: switch (filters.years.from) {
                    null => 'Від року',
                    final year => 'Від $year',
                  },
                  onPressed: () async {
                    final picked = await pickYear(
                      'Від року',
                      filters.years.from,
                    );
                    if (picked == null) return;
                    final from = picked.value;
                    final to = filters.years.to;
                    // Межі не можуть помінятися місцями.
                    notifier.setYears((
                      from: from,
                      to: from != null && to != null && to < from ? from : to,
                    ));
                  },
                ),
                _choice(
                  icon: Icons.movie_outlined,
                  label: switch (filters.years.to) {
                    null => 'До року',
                    final year => 'До $year',
                  },
                  onPressed: () async {
                    final picked = await pickYear('До року', filters.years.to);
                    if (picked == null) return;
                    final from = filters.years.from;
                    final to = picked.value;
                    notifier.setYears((
                      from: from != null && to != null && from > to ? to : from,
                      to: to,
                    ));
                  },
                ),
              ],
            ),
            if (catalog && title.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 20),
                child: Text(
                  'Далі — властивості роздач. Вони діють, коли введено назву.',
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              ),
            _heading(context, 'Якість'),
            Wrap(
              spacing: 8,
              children: [
                for (final quality in Quality.values.reversed)
                  _chip(
                    quality.label,
                    filters.qualities.contains(quality),
                    () => notifier.toggleQuality(quality),
                    autofocus: !catalog && quality == Quality.values.last,
                  ),
              ],
            ),
            _heading(context, 'Звук'),
            Align(
              alignment: Alignment.centerLeft,
              child: _chip(
                'Українська',
                filters.ukrainianAudio,
                () =>
                    notifier.setUkrainianAudio(value: !filters.ukrainianAudio),
              ),
            ),
            _heading(context, 'Сезон'),
            _choice(
              icon: Icons.video_library_outlined,
              label: filters.season == null
                  ? 'Будь-який сезон'
                  : 'Сезон ${filters.season}',
              onPressed: () async {
                final picked = await _pickNumber(
                  context,
                  title: 'Сезон',
                  any: 'Будь-який сезон',
                  values: [for (var s = 1; s <= 50; s++) s],
                  selected: filters.season,
                );
                if (picked != null) notifier.setSeason(picked.value);
              },
            ),
            if (sources.length > 1) ...[
              _heading(context, 'Джерело'),
              Wrap(
                spacing: 8,
                children: [
                  for (final source in sources)
                    _chip(
                      source.displayName,
                      filters.sources.contains(source.id),
                      () => notifier.toggleSource(source.id),
                    ),
                ],
              ),
            ],
            _heading(context, 'Дата додавання'),
            _choice(
              icon: Icons.calendar_today,
              label: filters.addedFrom == null
                  ? 'Будь-яка дата'
                  : 'Від ${formatDate(filters.addedFrom)}',
              onPressed: pickDate,
            ),
          ],
        ),
      ),
    );
  }

  Widget _heading(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 8),
    child: Text(text, style: Theme.of(context).textTheme.titleSmall),
  );

  Widget _choice({
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
  }) => Align(
    alignment: Alignment.centerLeft,
    widthFactor: 1,
    child: ActionChip(
      avatar: ChipIcon(icon),
      label: Text(label),
      onPressed: onPressed,
    ),
  );

  Widget _chip(
    String label,
    bool selected,
    VoidCallback onTap, {
    bool autofocus = false,
  }) => FilterChip(
    autofocus: autofocus,
    label: Text(label),
    selected: selected,
    onSelected: (_) => onTap(),
  );
}

/// Вибір числа із сітки, зручний і для пульта. null — вікно закрито без
/// вибору, value: null — вибрано [any].
Future<({int? value})?> _pickNumber(
  BuildContext context, {
  required String title,
  required String any,
  required List<int> values,
  required int? selected,
}) => showDialog<({int? value})>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text(title),
    contentPadding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
    content: SizedBox(
      width: 400,
      height: 360,
      child: _NumberGrid(values: values, selected: selected),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, (value: null)),
        child: Text(any),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Скасувати'),
      ),
    ],
  ),
);

class _NumberGrid extends ConsumerStatefulWidget {
  const _NumberGrid({required this.values, required this.selected});

  final List<int> values;
  final int? selected;

  @override
  ConsumerState<_NumberGrid> createState() => _NumberGridState();
}

class _NumberGridState extends ConsumerState<_NumberGrid> {
  static const _gap = 8.0;
  static const _compact = ButtonStyle(
    padding: WidgetStatePropertyAll(EdgeInsets.zero),
  );

  ScrollController? _scroll;

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      // На телефоні рамка фокуса виглядала б як вибране число.
      final tv = ref.watch(isTvProvider);
      final values = widget.values;
      final selected = widget.selected;
      final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
      final columns = (constraints.maxWidth / (80 * scale)).floor().clamp(2, 5);
      final height = 48.0 * (scale < 1 ? 1 : scale);
      final index = selected == null ? 0 : values.indexOf(selected);
      return GridView.builder(
        // Вибране число має бути видно й отримати фокус.
        controller: _scroll ??= ScrollController(
          initialScrollOffset: (index ~/ columns) * (height + _gap),
        ),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          crossAxisSpacing: _gap,
          mainAxisSpacing: _gap,
          mainAxisExtent: height,
        ),
        itemCount: values.length,
        itemBuilder: (context, i) {
          final value = values[i];
          void choose() => Navigator.pop(context, (value: value));
          return value == selected
              ? FilledButton(
                  autofocus: tv,
                  style: FilledButton.styleFrom(
                    padding: EdgeInsets.zero,
                    backgroundColor: AppColors.accent,
                    foregroundColor: AppColors.background,
                  ),
                  onPressed: choose,
                  child: Text('$value'),
                )
              : TextButton(
                  autofocus: tv && selected == null && i == 0,
                  style: _compact,
                  onPressed: choose,
                  child: Text('$value'),
                );
        },
      );
    },
  );
}
