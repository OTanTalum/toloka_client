import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../sources/keywords.dart';
import '../../sources/release_source.dart';
import '../../sources/tmdb.dart';
import '../common/device.dart';
import '../common/focus_cue.dart';
import '../common/remote_field.dart';
import '../common/theme.dart';
import '../providers.dart';

/// null — вікно закрито без вибору.
Future<TmdbTag?> pickKeyword(BuildContext context) =>
    showModalBottomSheet<TmdbTag>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _KeywordPicker(),
    );

/// Слова кирилицею шукаються у словнику застосунку, латиницею — ще й у TMDB.
class _KeywordPicker extends ConsumerStatefulWidget {
  const _KeywordPicker();

  @override
  ConsumerState<_KeywordPicker> createState() => _KeywordPickerState();
}

class _KeywordPickerState extends ConsumerState<_KeywordPicker> {
  static const _typingPause = Duration(milliseconds: 400);
  static final _latin = RegExp('[a-zA-Z]{2}');

  /// Від найчастішого, без однакових перекладів.
  static final List<TmdbTag> _common = readableKeywords([
    for (final id in ukrainianKeywords.keys) (id: id, name: ''),
  ]);

  List<TmdbTag> _found = _common;
  bool _searching = false;
  bool _failed = false;
  Timer? _timer;
  CancelSignal _cancel = CancelSignal();

  @override
  void dispose() {
    _timer?.cancel();
    _cancel.cancel();
    super.dispose();
  }

  void _search(String text) {
    _timer?.cancel();
    _cancel.cancel();
    final query = text.trim().toLowerCase();
    final online = _latin.hasMatch(query);
    setState(() {
      _found = [
        for (final tag in _common)
          if (tag.name.toLowerCase().contains(query)) tag,
      ];
      _searching = online;
      _failed = false;
    });
    if (online) _timer = Timer(_typingPause, () => _searchOnline(query));
  }

  Future<void> _searchOnline(String query) async {
    final cancel = _cancel = CancelSignal();
    var found = const <TmdbTag>[];
    var failed = false;
    try {
      found =
          await ref.read(tmdbProvider)?.searchKeywords(query, cancel: cancel) ??
          const [];
    } on SourceException {
      failed = true;
    }
    if (!mounted || cancel.isCancelled) return;
    setState(() {
      final known = {for (final tag in _found) tag.id};
      _found = [
        ..._found,
        for (final tag in found)
          if (known.add(tag.id)) tag,
      ];
      _searching = false;
      _failed = failed;
    });
  }

  @override
  Widget build(BuildContext context) => Padding(
    // Клавіатура не має закривати список.
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.6,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: RemoteField(
                autofocus: ref.watch(isTvProvider),
                onChanged: _search,
                decoration: const InputDecoration(
                  hintText: 'Слово українською або англійською',
                  prefixIcon: Icon(Icons.search),
                  fillColor: AppColors.surfaceHigh,
                ),
              ),
            ),
            Expanded(
              child: _found.isEmpty
                  ? Center(
                      child: _searching
                          ? const CircularProgressIndicator()
                          : Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(
                                _failed
                                    ? 'Не вдалося отримати слова з TMDB'
                                    : 'Такого слова немає. '
                                          'Спробуйте англійською.',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ),
                    )
                  : ListView.builder(
                      itemCount: _found.length,
                      itemBuilder: (context, index) => FocusFrame(
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 24,
                          ),
                          title: Text(_found[index].name),
                          onTap: () => Navigator.pop(context, _found[index]),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    ),
  );
}
