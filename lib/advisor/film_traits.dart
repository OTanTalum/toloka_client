import 'dart:convert';

import '../search/models.dart';
import '../sources/keywords.dart';
import '../sources/release_source.dart';
import '../sources/tmdb.dart';

/// Хто, крім режисера, формує стиль.
enum CrewRole {
  camera('оператор', {'Director of Photography'}),
  music('композитор', {'Original Music Composer'}),
  writing('сценарист', {'Screenplay', 'Writer'});

  const CrewRole(this.label, this.jobs);
  final String label;

  /// Назви посад у TMDB.
  final Set<String> jobs;
}

/// Ознаки фільму чи серіалу, за якими його порівнюють з іншими.
/// Ключі — номери TMDB.
class FilmTraits {
  const FilmTraits({
    required this.title,
    this.genres = const {},
    this.keywords = const {},
    this.moods = const {},
    this.directors = const {},
    this.crew = const {},
    this.language = 'en',
    this.rating = 0,
    this.votes = 0,
    this.runtime,
  });

  final TmdbTitle title;
  final Map<int, String> genres;

  /// Про що фільм, без службових позначок. Рідкісні слова лишаються
  /// англійською, див. [ukrainianKeywords].
  final Map<int, String> keywords;

  /// Настрій і манера, українською.
  final Map<int, String> moods;

  /// Режисери фільму або автори серіалу: серії знімають різні люди.
  final Map<int, String> directors;
  final Map<int, ({String name, CrewRole role})> crew;

  /// Мова оригіналу.
  final String language;
  final double rating;
  final int votes;

  /// Хвилин; null — невідомо.
  final int? runtime;
}

/// Фільм чи серіал зі списку TMDB. Ключових слів і режисера списки не мають.
typedef FilmCandidate = ({TmdbTitle title, int votes, String language});

/// Відповідь `movie/{id}` або `tv/{id}` разом із `keywords` і `credits`.
FilmTraits parseFilmTraits(String body, TitleKind kind) {
  try {
    final root = jsonDecode(body) as Map<String, Object?>;
    final title = parseTmdbTitle(root, kind);
    if (title == null) throw const SourceException(SourceStatus.parseError);
    final keywords = <int, String>{};
    final moods = <int, String>{};
    for (final (id, name) in _named(
      root['keywords'],
      kind == TitleKind.series ? 'results' : 'keywords',
    )) {
      if (_moods[name] case final mood?) {
        moods[id] = mood;
      } else if (!_service.contains(name) && !isServiceKeyword(id)) {
        keywords[id] = ukrainianKeywords[id] ?? name;
      }
    }
    final directors = <int, String>{};
    final crew = <int, ({String name, CrewRole role})>{};
    if (kind == TitleKind.series) {
      for (final (id, name) in _named(root, 'created_by')) {
        directors[id] = name;
        crew[id] = (name: name, role: CrewRole.writing);
      }
    }
    if (root['credits'] case {'crew': final List<Object?> people}) {
      for (final person in people) {
        if (person case {
          'id': final int id,
          'name': final String name,
          'job': final String job,
        }) {
          if (job == 'Director' && kind == TitleKind.film) directors[id] = name;
          for (final role in CrewRole.values) {
            if (role.jobs.contains(job)) {
              crew.putIfAbsent(id, () => (name: name, role: role));
            }
          }
        }
      }
    }
    return FilmTraits(
      title: title,
      genres: {for (final (id, name) in _named(root, 'genres')) id: name},
      keywords: keywords,
      moods: moods,
      directors: directors,
      crew: crew,
      language: _language(root),
      rating: _number(root['vote_average']).toDouble(),
      votes: _number(root['vote_count']).toInt(),
      runtime: switch (root['runtime']) {
        final int minutes when minutes > 0 => minutes,
        _ => null,
      },
    );
  } on FormatException {
    throw const SourceException(SourceStatus.parseError);
  } on TypeError {
    throw const SourceException(SourceStatus.parseError);
  }
}

/// Відповіді `discover` та `recommendations`.
List<FilmCandidate> parseFilmList(String body, TitleKind kind) {
  try {
    final results = (jsonDecode(body) as Map)['results'] as List;
    return [
      for (final item in results)
        if (item is Map<String, Object?>)
          if (parseTmdbTitle(item, kind) case final title?)
            (
              title: title,
              votes: _number(item['vote_count']).toInt(),
              language: _language(item),
            ),
    ];
  } on FormatException {
    throw const SourceException(SourceStatus.parseError);
  } on TypeError {
    throw const SourceException(SourceStatus.parseError);
  }
}

Iterable<(int, String)> _named(Object? parent, String field) sync* {
  if (parent is! Map || parent[field] is! List) return;
  for (final item in parent[field] as List) {
    if (item case {'id': final int id, 'name': final String name}) {
      yield (id, name);
    }
  }
}

num _number(Object? value) => value is num ? value : 0;

String _language(Map<String, Object?> m) =>
    m['original_language'] is String ? m['original_language']! as String : 'en';

/// Позначки, які не описують сам фільм: формат, першоджерело, місце й час дії.
/// Через них схожими здавалися б фільми, що мають спільне лише місто.
const _service = {
  'incredulous',
  'wistful',
  '3d',
  'imax',
  'short film',
  'sequel',
  'prequel',
  'remake',
  'reboot',
  'part of trilogy',
  'live action remake',
  'anime',
  'biography',
  'woman director',
  'female protagonist',
  'male protagonist',
  'based on novel',
  'based on novel or book',
  'based on short story',
  'based on comic',
  'based on manga',
  'based on true story',
  'based on play or musical',
  'based on memoir or autobiography',
  'based on video game',
  'usa',
  'new york city',
  'los angeles, california',
  'london, england',
  'paris, france',
  '1970s',
  '1980s',
  '1990s',
};

/// Ключові слова TMDB про настрій і манеру. Вони належать до стилю,
/// а не до сюжету.
const _moods = {
  'absurd': 'абсурд',
  'aggressive': 'агресивний',
  'amused': 'кумедний',
  'anxious': 'тривожний',
  'awestruck': 'захопливий',
  'baffled': 'заплутаний',
  'black and white': 'чорно-білий',
  'bleak': 'похмурий',
  'bold': 'сміливий',
  'campy': 'кітч',
  'cautionary': 'застережний',
  'complex': 'складний',
  'cyberpunk': 'кіберпанк',
  'cynical': 'цинічний',
  'dark comedy': 'чорна комедія',
  'dark fantasy': 'темне фентезі',
  'disturbed': 'бентежний',
  'dramatic': 'драматичний',
  'dreamlike': 'наче сон',
  'dystopia': 'антиутопія',
  'epic': 'епічний',
  'film noir': 'нуар',
  'foreboding': 'зловісний',
  'frantic': 'шалений',
  'gritty': 'жорсткий',
  'hopeful': 'обнадійливий',
  'horrified': 'моторошний',
  'inspirational': 'надихає',
  'intense': 'напружений',
  'introspective': 'споглядальний',
  'lighthearted': 'легкий',
  'magic realism': 'магічний реалізм',
  'melancholy': 'меланхолійний',
  'mind-bending': 'головоломка',
  'minimalism': 'мінімалізм',
  'mysterious': 'загадковий',
  'neo-noir': 'неонуар',
  'noir': 'нуар',
  'nonlinear timeline': 'нелінійна оповідь',
  'ominous': 'зловісний',
  'parody': 'пародія',
  'philosophical': 'філософський',
  'playful': 'грайливий',
  'provocative': 'провокативний',
  'psychological thriller': 'психологічний трилер',
  'reflective': 'роздумливий',
  'romantic': 'романтичний',
  'satire': 'сатира',
  'sentimental': 'сентиментальний',
  'slow burn': 'неквапливий',
  'somber': 'похмурий',
  'surrealism': 'сюрреалізм',
  'suspenseful': 'тримає в напрузі',
  'tense': 'напружений',
  'thoughtful': 'вдумливий',
  'thrilled': 'гостросюжетний',
  'tragic': 'трагічний',
  'whimsical': 'химерний',
  'witty': 'дотепний',
};
