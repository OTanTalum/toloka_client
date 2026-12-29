import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../title/release_actions.dart';

enum WebCatalog {
  kinoVezha('KinoVezha', 'kinovezha.com', alias: 'kinovezha.tv'),
  klon('KlonTV', 'klon.tv', alias: 'klon.fun'),
  uaSerials('UASerials', 'uaserials.pro', alias: 'uaserials.my'),
  ufDub('UFDUB', 'ufdub.com'),
  bamboo('BambooUA', 'bambooua.com'),
  unimay('Unimay Media', 'www.unimay.media'),
  higo('HigoTV', 'higotv.fun'),
  aniTube('AniTube', 'anitube.in.ua'),
  animeUa('AnimeUA', 'animeua.club'),
  adult('HentaiUkr', 'hentaiukr.com');

  const WebCatalog(this.name, this.host, {this.alias});
  final String name;
  final String host;
  final String? alias;

  Uri get home => Uri.https(host, '/');

  Uri search(String title) {
    final query = title.trim();
    if (query.isEmpty) return home;
    final domains = alias == null ? 'site:$host' : '(site:$host OR site:$alias)';
    return Uri.https('www.google.com', '/search', {'q': '$domains $query'});
  }
}

Future<void> showWebCatalogs(WidgetRef ref, String title) async {
  final query = title.trim();
  final context = ref.context;
  final url = await showDialog<Uri>(
    context: context,
    builder: (context) => _CatalogDialog(query),
  );
  if (url != null && context.mounted) await ref.openPage(url);
}

class _CatalogDialog extends StatefulWidget {
  const _CatalogDialog(this.query);
  final String query;

  @override
  State<_CatalogDialog> createState() => _CatalogDialogState();
}

class _CatalogDialogState extends State<_CatalogDialog> {
  bool _adult = false;

  @override
  Widget build(BuildContext context) {
    final query = widget.query;
    return AlertDialog(
      title: const Text('Вебсайти'),
      scrollable: true,
      content: SizedBox(
        width: 460,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(query.isEmpty
                ? 'Виберіть сайт. Для пошуку за назвою спочатку введіть її у поле пошуку.'
                : 'Лупа відкриє пошук «$query» на вибраному сайті через Google. '
                  'Натисніть назву сайту, щоб відкрити його напряму.'),
            for (final site in WebCatalog.values)
              if (site != WebCatalog.adult || _adult)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(site.name),
                  subtitle: Text(site.host),
                  leading: const Icon(Icons.open_in_new),
                  onTap: () => Navigator.pop(context, site.home),
                  trailing: query.isEmpty ? null : IconButton(
                    tooltip: 'Шукати на ${site.name} через Google',
                    icon: const Icon(Icons.search),
                    onPressed: () => Navigator.pop(context, site.search(query)),
                  ),
                ),
            if (!_adult)
              TextButton(
                onPressed: () => setState(() => _adult = true),
                child: const Text('Мені є 18 · показати розділ 18+'),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Закрити'),
        ),
      ],
    );
  }
}
