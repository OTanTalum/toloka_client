import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../search/models.dart';
import '../sources/release_source.dart';
import '../torrent/torrent_data.dart';
import 'formatting.dart';
import 'home_page.dart';
import 'player_page.dart';
import 'providers.dart';
import 'release_card.dart';
import 'search_state.dart';

const _gap = 12.0;
const _minCardWidth = 320.0;

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key});

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    FocusScope.of(context).unfocus();
    ref.read(searchProvider.notifier).submit(_text.text);
  }

  Future<void> _pickDate(DateTime? current) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: current ?? now,
      firstDate: DateTime(2000),
      lastDate: now,
      helpText: 'Додано не раніше',
    );
    if (picked != null && mounted) {
      ref.read(searchProvider.notifier).setAddedFrom(picked);
    }
  }

  void _connect() => ref.read(homeTabProvider.notifier).open(HomeTab.accounts);

  Future<void> _showMagnet(Release release) async {
    final TorrentData torrent;
    try {
      torrent = await ref.read(torrentLoaderProvider)(release);
    } on SourceException catch (e) {
      _notify('Не вдалося отримати торент: ${statusText(e.status)}');
      return;
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (torrent.isPrivate)
                const ListTile(
                  leading: Icon(Icons.lock_outline),
                  title: Text('Не передавайте це посилання іншим'),
                  subtitle: Text('Воно може містити ваш ключ трекера.'),
                ),
              ListTile(
                leading: const Icon(Icons.download),
                title: const Text('Відкрити в торент-клієнті'),
                onTap: () {
                  Navigator.pop(context);
                  _launch(torrent.magnet, 'Не знайдено торент-клієнта');
                },
              ),
              ListTile(
                leading: const Icon(Icons.copy),
                title: const Text('Копіювати magnet'),
                onTap: () {
                  Navigator.pop(context);
                  Clipboard.setData(ClipboardData(text: '${torrent.magnet}'));
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _watch(Release release) => Navigator.of(
    context,
  ).push<void>(MaterialPageRoute(builder: (_) => PlayerPage(release: release)));

  void _notify(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _launch(Uri uri, String failure) async {
    var opened = false;
    try {
      opened = await ref.read(linkOpenerProvider)(uri);
    } catch (_) {
      // Платформа кидає виняток, коли відкрити нічим; показуємо те саме.
    }
    if (!opened) _notify(failure);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(searchProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Пошук релізів')),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.all(_gap),
                sliver: SliverToBoxAdapter(child: _controls(state)),
              ),
              ..._results(state, constraints.maxWidth),
            ],
          ),
        ),
      ),
    );
  }

  Widget _controls(SearchState state) {
    final notifier = ref.read(searchProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _text,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            labelText: 'Назва фільму або серіалу',
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              tooltip: 'Шукати',
              icon: const Icon(Icons.search),
              onPressed: _submit,
            ),
          ),
        ),
        const SizedBox(height: _gap),
        Wrap(
          spacing: 8,
          children: [
            for (final quality in Quality.values.reversed)
              FilterChip(
                label: Text(quality.label),
                selected: state.qualities.contains(quality),
                onSelected: (_) => notifier.toggleQuality(quality),
              ),
            InputChip(
              avatar: const Icon(Icons.calendar_today, size: 18),
              label: Text(
                state.addedFrom == null
                    ? 'Дата додавання'
                    : 'Від ${formatDate(state.addedFrom)}',
              ),
              onPressed: () => _pickDate(state.addedFrom),
              onDeleted: state.addedFrom == null
                  ? null
                  : () => notifier.setAddedFrom(null),
              deleteButtonTooltipMessage: 'Скинути дату',
            ),
          ],
        ),
      ],
    );
  }

  List<Widget> _results(SearchState state, double width) {
    final result = state.result;
    if (result == null) {
      return [_message('Введіть назву, щоб знайти релізи')];
    }
    final names = {for (final s in result.sources) s.sourceId: s.sourceName};
    final releases = result.releases;
    final columns = ((width - _gap) / (_minCardWidth + _gap)).floor().clamp(
      1,
      4,
    );

    return [
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: _gap),
        sliver: SliverToBoxAdapter(child: _statuses(result)),
      ),
      if (releases.isEmpty)
        _message(result.isComplete ? 'Нічого не знайдено' : 'Шукаємо…')
      else
        SliverPadding(
          padding: const EdgeInsets.all(_gap),
          // Рядки замість GridView: висота картки залежить від тексту
          // та системного розміру шрифту.
          sliver: SliverList.separated(
            itemCount: (releases.length / columns).ceil(),
            separatorBuilder: (_, _) => const SizedBox(height: _gap),
            itemBuilder: (context, row) => Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: _gap,
              children: [
                for (var column = 0; column < columns; column++)
                  Expanded(
                    child: _card(releases, row * columns + column, names),
                  ),
              ],
            ),
          ),
        ),
    ];
  }

  Widget _card(List<Release> releases, int index, Map<String, String> names) {
    if (index >= releases.length) return const SizedBox.shrink();
    final release = releases[index];
    final hasTorrents = ref
        .read(sourcesProvider)
        .any((s) => s is TorrentSource && s.id == release.source);
    return ReleaseCard(
      key: ValueKey((release.source, release.id)),
      release: release,
      sourceName: names[release.source] ?? release.source,
      onOpen: () => _launch(
        release.sourceUrl,
        'Не вдалося відкрити ${release.sourceUrl}',
      ),
      onWatch: hasTorrents ? () => _watch(release) : null,
      onMagnet: hasTorrents ? () => _showMagnet(release) : null,
    );
  }

  Widget _statuses(SearchResult result) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Знайдено: ${result.releases.length}'),
      for (final s in result.sources)
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('${s.sourceName}: ${statusText(s.status)}'),
            if (s.status == SourceStatus.authRequired)
              TextButton(onPressed: _connect, child: const Text('Підключити')),
          ],
        ),
      if (result.isPartial)
        const Text('Показано не всі результати: видача часткова'),
    ],
  );

  Widget _message(String text) => SliverFillRemaining(
    hasScrollBody: false,
    child: Center(
      child: Padding(padding: const EdgeInsets.all(24), child: Text(text)),
    ),
  );
}
