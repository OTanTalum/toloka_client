import 'package:flutter/material.dart';

import '../../search/models.dart';
import '../common/formatting.dart';
import '../common/theme.dart';

/// Вибір якості: по одній роздачі на кожну. null — нічого не вибрано.
///
/// [current] — роздача, яку вмикає головна кнопка.
Future<Release?> showQualitySheet(
  BuildContext context, {
  required List<Release> choices,
  required Release? current,
}) => showModalBottomSheet<Release>(
  context: context,
  isScrollControlled: true,
  builder: (context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (index, release) in choices.indexed)
            ListTile(
              autofocus: choices.contains(current)
                  ? release == current
                  : index == 0,
              leading: Icon(
                release == current
                    ? Icons.check_circle
                    : Icons.play_circle_outline,
                color: release == current
                    ? AppColors.accent
                    : AppColors.textSecondary,
              ),
              title: Text(
                [
                  release.quality?.label ?? 'Якість невідома',
                  ?release.ukrainian?.label,
                ].join(' · '),
              ),
              subtitle: Text(
                [
                  if (release.seasons case final seasons?)
                    formatSeasons(seasons),
                  formatSize(release.sizeBytes),
                  if (release.seeders case final seeders?) 'роздають: $seeders',
                ].join(' · '),
              ),
              onTap: () => Navigator.pop(context, release),
            ),
        ],
      ),
    ),
  ),
);
