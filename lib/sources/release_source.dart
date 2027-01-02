import 'dart:async';

import '../search/models.dart';
import '../torrent/torrent_data.dart';

/// Контракт адаптера. Адаптер шукає за назвою й перетворює дані на релізи.
/// Решту фільтрів, дедуплікацію та сортування застосовує SearchService.
abstract interface class ReleaseSource {
  String get id;
  String get displayName;
  Duration get timeout;

  /// Повертає одну сторінку. Без [cursor] — першу.
  /// Очікувані збої передає через [SourceException].
  Future<SourcePage> search(
    SearchQuery query, {
    String? cursor,
    required CancelSignal cancel,
  });
}

/// Постер і широке зображення без тексту. null — такого зображення немає.
typedef Artwork = ({Uri? poster, Uri? wide});

const Artwork noArtwork = (poster: null, wide: null);

/// Джерело, на сторінках роздач якого є зображення.
abstract interface class ArtworkSource implements ReleaseSource {
  /// Збій передає через [SourceException], щоб його не сплутали
  /// зі сторінкою без зображень.
  Future<Artwork> findArtwork(Release release, {required CancelSignal cancel});
}

/// Знімок екрана з опису роздачі. [full] — більша копія, якщо вона є.
typedef Screenshot = ({Uri thumbnail, Uri full});

/// Джерело, в описах якого є скріншоти.
abstract interface class ScreenshotSource implements ReleaseSource {
  /// Порожній список — скріншотів немає або їх не вдалося отримати.
  Future<List<Screenshot>> findScreenshots(
    Release release, {
    required CancelSignal cancel,
  });
}

/// Джерело, де є лише частина фільмів. Його «немає» не означає, що фільму
/// немає ніде, а про решту питати його не варто.
abstract interface class PartialSource implements ReleaseSource {
  bool mayHave({required TitleKind kind, required int year});
}

/// Джерело, яке віддає найновіші роздачі без назви у запиті.
abstract interface class LatestSource implements ReleaseSource {
  Future<SourcePage> latest({required CancelSignal cancel});
}

/// Джерело, яке віддає й старіші роздачі, сторінка за сторінкою. Перша сторінка —
/// [latest], її [SourcePage.nextCursor] веде до наступної.
abstract interface class PagedLatestSource implements LatestSource {
  Future<SourcePage> latestAfter(String cursor, {required CancelSignal cancel});
}

/// Джерело, якому потрібен вхід користувача.
abstract interface class AccountSource implements ReleaseSource {
  /// Пароль лише надсилається сайту. Невдачу передає [SourceException].
  Future<void> login(String username, String password);
  Future<void> logout();

  /// Кидає [SourceException], якщо сесія не діє.
  Future<void> verify();
}

/// Джерело, яке вміє віддати торент релізу.
abstract interface class TorrentSource implements ReleaseSource {
  Future<TorrentData> loadTorrent(
    Release release, {
    required CancelSignal cancel,
  });
}

class SourcePage {
  const SourcePage(this.releases, {this.nextCursor});

  final List<Release> releases;

  /// null — сторінок більше немає.
  final String? nextCursor;
}

class SourceException implements Exception {
  const SourceException(this.status, [this.message]);

  final SourceStatus status;
  final String? message;

  @override
  String toString() => 'SourceException($status, $message)';
}

/// Сигнал скасування, не прив'язаний до конкретного HTTP-клієнта.
class CancelSignal {
  CancelSignal() : this._(Completer(), background: false);

  CancelSignal._(this._completer, {required this.background});

  final Completer<void> _completer;

  /// Людина не чекає саме на цей запит, тож він поступається іншим.
  final bool background;

  /// Той самий сигнал, але для фонового запиту.
  CancelSignal inBackground() => CancelSignal._(_completer, background: true);

  bool get isCancelled => _completer.isCompleted;
  Future<void> get whenCancelled => _completer.future;

  void cancel() {
    if (!isCancelled) _completer.complete();
  }
}

/// Додаткові джерела перевіряються на запит, поза фоновим скануванням.
abstract interface class OptionalSource implements ReleaseSource {}

abstract interface class SearchPolicy implements ReleaseSource {
  String get cacheKey;
  bool get supportsImdb;
}

abstract interface class LocalSource implements ReleaseSource {}
