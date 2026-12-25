import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../search/models.dart';
import '../home/home_page.dart';
import 'device.dart';
import 'formatting.dart';
import 'theme.dart';

/// Короткий рядок про джерело, яке не відповіло.
class SourceNotice extends ConsumerWidget {
  const SourceNotice({super.key, required this.report});

  final SourceReport report;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final edge = TileMetrics.of(context, tv: ref.watch(isTvProvider)).edge;
    return Padding(
      padding: EdgeInsets.fromLTRB(edge, 12, edge, 0),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          color: AppColors.surface,
          borderRadius: tileRadius,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
          child: Row(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    '${report.sourceName}: ${statusText(report.status)}',
                  ),
                ),
              ),
              if (report.status == SourceStatus.authRequired)
                TextButton(
                  onPressed: () =>
                      ref.read(homeTabProvider.notifier).open(HomeTab.settings),
                  child: const Text('Підключити'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
