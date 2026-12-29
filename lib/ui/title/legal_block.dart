import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../search/title_group.dart';
import '../common/theme.dart';
import '../providers.dart';
import 'release_actions.dart';

/// Українські сервіси, яких немає в даних JustWatch. Чи є там фільм,
/// невідомо, тож кнопка лише відкриває сервіс, а Takflix — одразу з пошуком.
final _ukrainianServices = <(String, Uri Function(String name))>[
  ('Takflix', (name) => Uri.https('takflix.com', '/uk/search', {'q': name})),
  ('Megogo', (_) => Uri.https('megogo.net', '/ua')),
  ('Київстар ТБ', (_) => Uri.https('tv.kyivstar.ua', '/')),
];

/// «Де дивитися легально»: сервіси, де фільм є за даними TMDB, і українські
/// сервіси, де його варто пошукати.
class LegalBlock extends ConsumerWidget {
  const LegalBlock({super.key, required this.group});

  final TitleGroup group;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Без каталогу невідомо, чи це взагалі фільм.
    if (ref.watch(tmdbProvider) == null) return const SizedBox.shrink();
    final found = ref.watch(watchServicesProvider(group)).value;
    const secondary = TextStyle(color: AppColors.textSecondary, fontSize: 12);
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Де дивитися легально',
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          if (found != null) ...[
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final service in found.services)
                  ActionChip(
                    avatar: service.logo == null
                        ? null
                        : ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: Image(
                              image: ref.watch(imageLoaderProvider)(
                                service.logo!,
                              ),
                              errorBuilder: (_, _, _) =>
                                  const SizedBox.shrink(),
                            ),
                          ),
                    label: Text('${service.name} · ${service.terms.label}'),
                    onPressed: () => ref.openPage(found.page),
                  ),
              ],
            ),
            const Text('В Україні, за даними JustWatch', style: secondary),
          ],
          const Text('Пошукати на українських сервісах:', style: secondary),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final (name, page) in _ukrainianServices)
                ActionChip(
                  label: Text(name),
                  onPressed: () => ref.openPage(page(group.name)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
