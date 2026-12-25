import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../storage/library_store.dart';
import '../../storage/subtitle_settings.dart';
import '../providers.dart';

final subtitleSettingsProvider =
    AsyncNotifierProvider<SubtitleSettingsNotifier, SubtitleSettings>(
      SubtitleSettingsNotifier.new,
    );

class SubtitleSettingsNotifier extends AsyncNotifier<SubtitleSettings> {
  LibraryStore get _store => ref.read(libraryStoreProvider);

  @override
  Future<SubtitleSettings> build() =>
      ref.watch(libraryStoreProvider).subtitleSettings();

  /// Нове значення видно одразу, запис іде слідом.
  Future<void> change(
    SubtitleSettings Function(SubtitleSettings settings) edit,
  ) async {
    final next = edit(await future);
    if (!ref.mounted) return;
    state = AsyncData(next);
    await _store.saveSubtitleSettings(next);
  }
}
