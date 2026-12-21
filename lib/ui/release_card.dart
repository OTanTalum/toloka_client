import 'package:flutter/material.dart';

import '../search/models.dart';
import 'formatting.dart';
import 'release_preview.dart';

class ReleaseCard extends StatelessWidget {
  const ReleaseCard({
    super.key,
    required this.release,
    required this.sourceName,
    required this.onOpen,
    this.onWatch,
    this.onMagnet,
  });

  final Release release;
  final String sourceName;
  final VoidCallback onOpen;

  /// null, якщо джерело не віддає торентів.
  final VoidCallback? onWatch;
  final VoidCallback? onMagnet;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(release.title, style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                ReleasePreview(release: release),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _field('Джерело', sourceName),
                      _field('Рік', release.year?.toString() ?? unknown),
                      _field('Якість', release.quality?.label ?? unknown),
                      _field('Українська', release.ukrainian?.label ?? unknown),
                      _field('Розмір', formatSize(release.sizeBytes)),
                      _field('Додано', formatDate(release.addedOn)),
                      _field(
                        'Роздають',
                        release.seeders?.toString() ?? unknown,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                if (onWatch != null)
                  FilledButton.icon(
                    onPressed: onWatch,
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('Дивитися'),
                  ),
                if (onMagnet != null)
                  FilledButton.tonalIcon(
                    onPressed: onMagnet,
                    icon: const Icon(Icons.link),
                    label: const Text('Magnet'),
                  ),
                TextButton.icon(
                  onPressed: onOpen,
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('Відкрити сторінку'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Text('$label: $value'),
  );
}
