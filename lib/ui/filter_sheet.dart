import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../search/models.dart';
import 'formatting.dart';
import 'providers.dart';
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
    final filters = ref.watch(searchProvider).filters;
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
            _heading(context, 'Якість'),
            Wrap(
              spacing: 8,
              children: [
                for (final quality in Quality.values.reversed)
                  _chip(
                    quality.label,
                    filters.qualities.contains(quality),
                    () => notifier.toggleQuality(quality),
                    autofocus: quality == Quality.values.last,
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
            Align(
              alignment: Alignment.centerLeft,
              child: ActionChip(
                avatar: const Icon(Icons.calendar_today, size: 18),
                label: Text(
                  filters.addedFrom == null
                      ? 'Будь-яка дата'
                      : 'Від ${formatDate(filters.addedFrom)}',
                ),
                onPressed: pickDate,
              ),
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

  Widget _chip(
    String label,
    bool selected,
    VoidCallback onTap, {
    bool autofocus = false,
  }) => FilterChip(
    autofocus: autofocus,
    label: Text(label),
    labelStyle: selected
        ? const TextStyle(color: Color(0xFF0B0D12), fontWeight: FontWeight.w700)
        : null,
    selected: selected,
    onSelected: (_) => onTap(),
  );
}
