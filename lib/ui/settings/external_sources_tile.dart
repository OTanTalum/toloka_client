import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../sources/jackett_source.dart';
import '../../sources/release_source.dart';
import '../../sources/video_index_source.dart';
import '../providers.dart';
import 'external_settings.dart';

class ExternalSourcesTile extends ConsumerWidget {
  const ExternalSourcesTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(externalProvider);
    return ListTile(
      leading: const Icon(Icons.travel_explore),
      title: const Text('Додаткові джерела'),
      subtitle: Text(config.hasError ? 'Помилка захищеного сховища' :
          'Підключено джерел: ${ref.watch(externalSourcesProvider).length}'),
      trailing: const Icon(Icons.chevron_right),
      onTap: config.value == null ? null : () {
        Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => _Editor(config.value!),
        ));
      },
    );
  }
}

class _Editor extends ConsumerStatefulWidget {
  const _Editor(this.initial);
  final ExternalConfig initial;

  @override
  ConsumerState<_Editor> createState() => _EditorState();
}

class _EditorState extends ConsumerState<_Editor> {
  late final _url = TextEditingController(text: widget.initial.server?.base.toString());
  late final _key = TextEditingController(text: widget.initial.server?.key);
  late bool _uaKino = widget.initial.uaKino;
  late final _indexes = widget.initial.indexes.toSet();
  late bool _adult = widget.initial.adultVideo;
  late bool _noSeeds = widget.initial.noSeeds;
  late bool _yts = widget.initial.yts;
  late bool _myBit = widget.initial.myBit;
  late Jackett? _server = widget.initial.server;
  late Map<String, String> _options = widget.initial.selected;
  late final _selected = widget.initial.selected.keys.toSet();
  final _cancel = CancelSignal();
  bool _busy = false;
  String? _message;

  @override
  void dispose() {
    _cancel.cancel();
    _url.dispose();
    _key.dispose();
    super.dispose();
  }

  void _reset() => setState(() {
    _server = null;
    _options = {};
    _selected.clear();
    _message = null;
  });

  Future<void> _check() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final url = jackettBase(_url.text);
      if (_key.text.trim().isEmpty) throw const FormatException();
      final server = Jackett(url, _key.text.trim());
      final found = await server.discover(ref.read(dioProvider), _cancel);
      if (!mounted) return;
      _server = server;
      _options = found;
      _selected.retainAll(found.keys);
      if (found.isEmpty) _message = 'У Jackett немає підключених джерел із переліку.';
    } on FormatException {
      _message = 'Вкажіть адресу HTTPS та ключ. HTTP доступний лише на цьому пристрої.';
    } catch (_) {
      _message = 'Не вдалося отримати перелік. Перевірте адресу Jackett і ключ.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (_server == null && (_url.text.isNotEmpty || _key.text.isNotEmpty)) {
      setState(() => _message = 'Спочатку перевірте Jackett або очистьте обидва поля.');
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(externalProvider.notifier).save(ExternalConfig(
        adultVideo: _adult,
        noSeeds: _noSeeds,
        indexes: Set.unmodifiable(_indexes),
        myBit: _myBit, yts: _yts, uaKino: _uaKino, server: _server,
        selected: {for (final id in _selected) id: _options[id]!},
      ));
      if (mounted) {
        ref.invalidate(knownSearchesProvider);
        await ref.read(libraryStoreProvider).clearAvailability();
      }
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _message = 'Не вдалося зберегти налаштування на пристрої.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Додаткові джерела')),
    body: SafeArea(child: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        SwitchListTile(
          title: const Text('myBit'),
          subtitle: const Text('Український архів · без акаунта'),
          value: _myBit,
          onChanged: _busy ? null : (v) => setState(() => _myBit = v),
        ),
        SwitchListTile(
          title: const Text('UAKino'),
          subtitle: const Text('Пошук торентів за назвою. Пряме посилання на торент можна вставити в поле пошуку.'),
          value: _uaKino,
          onChanged: _busy ? null : (v) => setState(() => _uaKino = v),
        ),
        SwitchListTile(
          title: const Text('YTS'),
          subtitle: const Text('Фільми без Jackett · пошук за оригінальною назвою через movies-api.accel.li'),
          value: _yts,
          onChanged: _busy ? null : (v) => setState(() => _yts = v),
        ),
        for (final index in VideoIndex.values)
          SwitchListTile(
            title: Text(index.label),
            subtitle: Text(switch (index) {
              VideoIndex.uindex => 'Прямий пошук відео на UIndex · без категорії 18+',
              VideoIndex.torrentsCsv => 'Прямий пошук відео за назвою · від 3 символів',
              VideoIndex.eztv => 'Серіали · пошук через TVmaze та EZTV',
              VideoIndex.nyaa => 'Аніме · через Knaben',
              VideoIndex.one337 => 'Прямий пошук на 1337x.to · резервний пошук через Knaben',
              VideoIndex.pirateBay => 'Відео з усіх категорій · через Knaben',
            }),
            value: _indexes.contains(index.key),
            onChanged: _busy ? null : (on) => setState(() {
              if (on) {
                _indexes.add(index.key);
              } else {
                _indexes.remove(index.key);
              }
            }),
          ),
        if (_indexes.contains(VideoIndex.pirateBay.key) ||
            _selected.any((id) => _options[id] == 'The Pirate Bay')) ...[
          SwitchListTile(
            title: const Text('The Pirate Bay · відео 18+'),
            value: _adult,
            onChanged: _busy ? null : (on) => setState(() => _adult = on),
          ),
          if (_indexes.contains(VideoIndex.pirateBay.key)) SwitchListTile(
            title: const Text('The Pirate Bay · показувати також без сідів'),
            subtitle: const Text('Такі роздачі можуть не відтворюватися.'),
            value: _noSeeds,
            onChanged: _busy ? null : (on) => setState(() => _noSeeds = on),
          ),
        ],
        const Divider(),
        Text('Jackett', style: Theme.of(context).textTheme.titleLarge),
        const Text('Додайте трекери у власний Jackett. Запити пошуку отримають '
            'цей сервер і вибрані нижче індексатори. Для приватних потрібен вхід у Jackett на відповідний трекер.'),
        TextField(
          controller: _url, enabled: !_busy,
          decoration: const InputDecoration(labelText: 'Адреса сервера', hintText: 'https://example.org/jackett/'),
          keyboardType: TextInputType.url, autocorrect: false,
          onChanged: (_) {
            _key.clear();
            _reset();
          },
        ),
        TextField(
          controller: _key, enabled: !_busy, obscureText: true,
          autocorrect: false, enableSuggestions: false,
          decoration: const InputDecoration(labelText: 'API-ключ Jackett'),
          onChanged: (_) => _reset(),
        ),
        Wrap(spacing: 12, children: [
          OutlinedButton(onPressed: _busy ? null : _check, child: const Text('Отримати джерела')),
          TextButton(onPressed: _busy ? null : () {
            _url.clear();
            _key.clear();
            _reset();
          }, child: const Text('Від’єднати Jackett')),
        ]),
        if (_busy) const LinearProgressIndicator(),
        if (_message case final message?) Text(message),
        if (_options.isNotEmpty)
          CheckboxListTile(
            title: Text('Вибрати всі (${_options.length})'),
            value: _selected.length == _options.length,
            onChanged: _busy ? null : (v) => setState(() {
              _selected.clear();
              if (v == true) _selected.addAll(_options.keys);
            }),
          ),
        for (final e in _options.entries)
          CheckboxListTile(
            title: Text(e.value), value: _selected.contains(e.key),
            onChanged: _busy ? null : (v) => setState(() {
              if (v == true) {
                _selected.add(e.key);
              } else {
                _selected.remove(e.key);
              }
            }),
          ),
        ExpansionTile(
          title: Text('Сумісні з Jackett, підключаються окремо (${jackettNames.length})'),
          children: [Text(jackettNames.join(' · '))],
        ),
        FilledButton(onPressed: _busy ? null : _save, child: const Text('Зберегти')),
      ],
    )),
  );
}
