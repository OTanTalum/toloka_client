import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../advisor/similarity.dart';
import '../search/models.dart';
import 'advisor_results.dart';
import 'advisor_state.dart';
import 'device.dart';
import 'film_strip.dart';
import 'providers.dart';
import 'release_actions.dart';
import 'theme.dart';

String formatScore(double score) => '${(score * 100).round()}%';

/// Чим фільм чи серіал схожий на вибрані, від найвагомішого.
List<String> matchReasons(FilmMatch match) => [
  for (final MapEntry(key: name, value: films) in match.directors.entries)
    '${_author(match)} $name, як у ${_films(films)}',
  if (match.keywords.isNotEmpty) match.keywords.take(3).join(', '),
  if (match.moods.isNotEmpty) match.moods.take(3).join(', '),
  if (match.crew.isNotEmpty) _crew(match),
  if (match.genres.isNotEmpty) match.genres.join(', '),
];

String _author(FilmMatch match) =>
    match.film.title.kind == TitleKind.series ? 'Автор' : 'Режисер';

String _films(List<String> films) => films.map((f) => '«$f»').join(' та ');

String _crew(FilmMatch match) => match.crew
    .take(2)
    .map((person) => '${person.role.label} ${person.name}')
    .join(', ');

/// Вага ознак. Діє одразу, без кнопки підтвердження.
Future<void> showPreferences(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _PreferencesSheet(),
    );

class _PreferencesSheet extends ConsumerWidget {
  const _PreferencesSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preferences = ref.watch(advisorProvider).preferences;
    final notifier = ref.read(advisorProvider.notifier);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'На що зважати',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            for (final trait in Trait.values) ...[
              const SizedBox(height: 16),
              Text.rich(
                TextSpan(
                  text: trait.label,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                  children: [
                    if (trait.hint case final hint?)
                      TextSpan(
                        text: '  $hint',
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              SegmentedButton<Importance>(
                showSelectedIcon: false,
                style: SegmentedButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  selectedBackgroundColor: AppColors.accent,
                  selectedForegroundColor: AppColors.background,
                ),
                segments: [
                  for (final importance in Importance.values)
                    ButtonSegment(
                      value: importance,
                      label: Text(
                        importance.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                selected: {preferences[trait] ?? Importance.normal},
                onSelectionChanged: (selected) =>
                    notifier.setImportance(trait, selected.single),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// З чого складається схожість фільму.
Future<void> showMatch(BuildContext context, FilmMatch match) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _MatchSheet(match: match),
    );

class _MatchSheet extends ConsumerWidget {
  const _MatchSheet({required this.match});

  final FilmMatch match;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final film = match.film;
    final title = film.title;
    final request = availabilityProvider(CatalogRequest(title));
    final availability = ref.watch(request);
    final group = availability.value;
    final preferences = ref.watch(advisorProvider).preferences;
    final traits = [
      for (final trait in Trait.values)
        if ((match.traits[trait]! * 100).round() > 0) trait,
    ]..sort((a, b) => match.traits[b]!.compareTo(match.traits[a]!));
    // Пультом вікно не прокрутити, тож на телевізорі воно вміщується цілком.
    final tv = ref.watch(isTvProvider);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: tv ? 8 : 14,
          children: [
            Row(
              spacing: 14,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    width: tv ? 48 : 64,
                    height: tv ? 72 : 96,
                    child: CatalogPoster(title: title, cacheWidth: 200),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Text(
                        title.title,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      Text(
                        [
                          kindAndYear(title),
                          availabilityText(availability),
                        ].join(' · '),
                        style: const TextStyle(color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
                Text(
                  formatScore(match.score(preferences)),
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    color: AppColors.accent,
                  ),
                ),
              ],
            ),
            if (group != null)
              FilledButton.icon(
                autofocus: tv,
                onPressed: () {
                  Navigator.of(context).pop();
                  ref.openTitle(
                    group,
                    heroTag: 'advisor/${title.kind.name}/${title.id}',
                  );
                },
                icon: const Icon(Icons.info_outline),
                label: const Text('Докладніше'),
              ),
            for (final trait in traits) _bar(trait, maxLines: tv ? 1 : null),
            if (group == null && !availability.isLoading)
              FilledButton(
                autofocus: tv,
                onPressed: () async {
                  await ref.read(availabilityFinderProvider).forget(title);
                  if (context.mounted) ref.invalidate(request);
                },
                child: const Text('Перевірити ще раз'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _bar(Trait trait, {int? maxLines}) {
    final value = match.traits[trait]!;
    final details = switch (trait) {
      Trait.genres => match.genres.join(', '),
      Trait.keywords => match.keywords.take(6).join(', '),
      Trait.director => [
        for (final MapEntry(key: name, value: films) in match.directors.entries)
          '$name: ${_films(films)}',
      ].join('; '),
      Trait.style => [
        ...match.moods,
        if (match.crew.isNotEmpty) _crew(match),
      ].join(', '),
      Trait.years => '${match.film.title.year ?? ''}',
    };
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  trait == Trait.director ? _author(match) : trait.label,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              Text(
                formatScore(value),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ],
          ),
          ExcludeSemantics(
            child: LinearProgressIndicator(
              value: value,
              minHeight: 6,
              borderRadius: BorderRadius.circular(3),
              backgroundColor: AppColors.surfaceHigh,
            ),
          ),
          if (details.isNotEmpty)
            Text(
              details,
              maxLines: maxLines,
              overflow: maxLines == null ? null : TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.textSecondary,
              ),
            ),
        ],
      ),
    );
  }
}
