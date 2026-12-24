import '../search/title_group.dart';
import '../storage/library_store.dart';
import 'release_source.dart';
import 'tmdb.dart';

/// Шукає зображення фільму: збережене, далі TMDB, далі сторінки роздач.
class ArtworkFinder {
  const ArtworkFinder(this._store, this._sources, this._tmdb);

  /// Скільки сторінок роздач відкрити заради одного фільму.
  static const _attempts = 2;

  final LibraryStore _store;
  final Map<String, ArtworkSource> _sources;

  /// null — застосунок зібрано без ключа TMDB.
  final Tmdb? _tmdb;

  /// [wide] — потрібне ще й широке зображення, самого постера замало.
  /// Кидає [SourceException], якщо нічого не знайдено через збій: такий
  /// пошук варто повторити.
  Future<Artwork> find(
    TitleGroup group, {
    bool wide = false,
    required CancelSignal cancel,
  }) async {
    final saved = await _store.artwork(group, tmdb: _tmdb != null);
    if (saved != null) return saved;

    var poster = group.posterRelease.previewUrl;
    Uri? backdrop;
    SourceException? failure;
    bool enough() => poster != null && (!wide || backdrop != null);

    Future<void> ask(Future<Artwork> Function() request) async {
      if (enough() || cancel.isCancelled) return;
      try {
        final found = await request();
        poster ??= found.poster;
        backdrop ??= found.wide;
      } on SourceException catch (e) {
        failure = e;
      }
    }

    if (_tmdb case final tmdb?) {
      await ask(() => tmdb.findArtwork(group, cancel: cancel));
    }
    final releases = group.releases.where(
      (r) => _sources.containsKey(r.source),
    );
    for (final release in releases.take(_attempts)) {
      await ask(
        () => _sources[release.source]!.findArtwork(release, cancel: cancel),
      );
    }
    final artwork = (poster: poster, wide: backdrop);
    // Після збою пошук неповний, запам'ятовувати його не можна.
    if (failure == null && !cancel.isCancelled) {
      await _store.saveArtwork(group, artwork, tmdb: _tmdb != null);
    }
    if (failure case final error? when artwork == noArtwork) throw error;
    return artwork;
  }
}
