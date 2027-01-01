/// Якість відео. Порядок значень — від найгіршої до найкращої.
enum Quality {
  sd('SD'),
  hd720('720p'),
  fullHd1080('1080p'),
  uhd4k('4K');

  const Quality(this.label);
  final String label;
}

/// Українська доріжка чи субтитри. Порядок — від найменш до найбільш бажаного.
enum Ukrainian {
  subtitles('Субтитри UKR', 'SUB UKR'),
  audio('Аудіо UKR', 'UKR'),
  dub('Дубляж UKR', 'DUB UKR');

  const Ukrainian(this.label, this.badge);
  final String label;

  /// Коротка позначка для плитки.
  final String badge;
}

enum TitleKind {
  film('Фільм', 'Фільми'),
  series('Серіал', 'Серіали');

  const TitleKind(this.label, this.plural);
  final String label;
  final String plural;
}

/// Сезони включно з межами: один сезон або діапазон на зразок «Сезони 1–3».
typedef Seasons = ({int first, int last});

/// Роки включно з межами; null — межі немає.
typedef Years = ({int? from, int? to});

const Years anyYears = (from: null, to: null);

extension YearsRange on Years {
  bool get isAny => this == anyYears;

  /// Невідомий рік проходить, лише коли роки не обмежено.
  bool contains(int? year) =>
      isAny || (year != null && year >= (from ?? year) && year <= (to ?? year));
}

/// Порядок результатів. Без назви список іде з каталогу TMDB, який нічого
/// не знає про роздачі, тож там є не всі варіанти.
enum SortOrder {
  /// Як їх упорядкував пошук TMDB.
  match('За збігом', inCatalog: false),
  quality('За якістю', inCatalog: false),
  newest('За новизною'),
  popular('За популярністю'),
  imdb('За оцінкою IMDb'),
  rating('За оцінкою TMDB'),
  added('Нещодавно додані', inCatalog: false);

  const SortOrder(this.label, {this.inCatalog = true});
  final String label;
  final bool inCatalog;
}

/// Календарна дата без часу й часового поясу (зберігається як північ UTC).
DateTime calendarDate(DateTime value) =>
    DateTime.utc(value.year, value.month, value.day);

class Release {
  Release({
    required this.id,
    required this.source,
    required this.title,
    required this.sourceUrl,
    this.year,
    this.seasons,
    this.quality,
    this.ukrainian,
    this.sizeBytes,
    this.seeders,
    this.previewUrl,
    this.torrentUrl,
    this.titleId,
    TitleKind? kind,
    DateTime? addedOn,
  }) : kind = kind ?? (seasons == null ? TitleKind.film : TitleKind.series),
       addedOn = addedOn == null ? null : calendarDate(addedOn);

  /// Унікальний у межах [source].
  final String id;
  final String source;
  final String title;
  final Uri sourceUrl;

  /// Рік виходу фільму, не дата роздачі.
  final int? year;
  final Seasons? seasons;
  final TitleKind kind;
  final Quality? quality;

  /// null — у назві немає позначки українського звуку чи субтитрів.
  final Ukrainian? ukrainian;
  final int? sizeBytes;
  final int? seeders;

  /// Зображення, яке джерело віддало разом із результатом пошуку.
  final Uri? previewUrl;

  /// Magnet або адреса .torrent. Може містити особистий ключ користувача,
  /// тому не показується на екрані.
  final Uri? torrentUrl;

  /// Номер фільму на сайті джерела, спільний для всіх його роздач.
  /// Після [mergeTitles] буває й на роздачах інших сайтів.
  final String? titleId;

  /// Календарна дата публікації роздачі.
  final DateTime? addedOn;

  Release withTitleId(String titleId) => Release(
    id: id,
    source: source,
    title: title,
    sourceUrl: sourceUrl,
    year: year,
    seasons: seasons,
    kind: kind,
    quality: quality,
    ukrainian: ukrainian,
    sizeBytes: sizeBytes,
    seeders: seeders,
    previewUrl: previewUrl,
    torrentUrl: torrentUrl,
    titleId: titleId,
    addedOn: addedOn,
  );
}

class SearchQuery {
  SearchQuery({
    required this.title,
    this.years = anyYears,
    this.season,
    this.sources,
    this.qualities = const {},
    this.ukrainianAudio = false,
    DateTime? addedFrom,
    this.limit = 2000,
  }) : addedFrom = addedFrom == null ? null : calendarDate(addedFrom);

  final String title;
  final Years years;
  final int? season;

  /// Ідентифікатори джерел; null — усі підключені.
  final Set<String>? sources;

  /// Порожня множина — без фільтра.
  final Set<Quality> qualities;

  /// Лише релізи з українським звуком: дубляж або інша доріжка.
  final bool ukrainianAudio;

  /// Включно з цією датою.
  final DateTime? addedFrom;
  final int limit;
}

enum SourceStatus {
  pending,
  ok,
  empty,
  timeout,
  offline,
  authRequired,
  twoFactor,
  blocked,
  rateLimited,
  parseError,
  failed;

  bool get isError => index > empty.index;
}

class SourceReport {
  const SourceReport({
    required this.sourceId,
    required this.sourceName,
    required this.status,
    this.hasMore = false,
  });

  final String sourceId;
  final String sourceName;
  final SourceStatus status;

  /// Джерело має ще сторінки, які не завантажено.
  final bool hasMore;
}

class SearchResult {
  const SearchResult({
    required this.releases,
    required this.sources,
    this.truncated = false,
  });

  final List<Release> releases;
  final List<SourceReport> sources;

  /// Частину знайденого відкинуто через [SearchQuery.limit].
  final bool truncated;

  bool get isComplete => sources.every((s) => s.status != SourceStatus.pending);

  /// Видача неповна: помилка джерела, незавантажені сторінки або ліміт.
  bool get isPartial =>
      truncated || sources.any((s) => s.status.isError || s.hasMore);

  /// Підключені джерела показали все, тож повторний пошук нічого не додасть.
  bool get isExhaustive =>
      isComplete &&
      !truncated &&
      sources.every(
        (s) =>
            !s.hasMore &&
            (!s.status.isError || s.status == SourceStatus.authRequired),
      );
}
