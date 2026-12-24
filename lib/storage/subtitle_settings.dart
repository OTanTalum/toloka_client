enum SubtitleSize {
  small('Малий', 0.8),
  medium('Середній', 1),
  large('Великий', 1.3),
  huge('Найбільший', 1.6);

  const SubtitleSize(this.label, this.scale);

  final String label;
  final double scale;
}

enum SubtitleColor {
  white('Білий', 0xFFFFFFFF),
  yellow('Жовтий', 0xFFFFE14D),
  gray('Сірий', 0xFFB8B8B8);

  const SubtitleColor(this.label, this.argb);

  final String label;
  final int argb;
}

enum SubtitleBackground {
  outline('Без фону', 0x00000000),
  translucent('Напівпрозорий', 0xAA000000),
  black('Чорний', 0xFF000000);

  const SubtitleBackground(this.label, this.argb);

  final String label;
  final int argb;
}

enum SubtitleHeight {
  bottom('Внизу', 0.04),
  raised('Вище', 0.12),
  high('Ще вище', 0.22);

  const SubtitleHeight(this.label, this.fraction);

  final String label;

  /// Відступ від низу як частка висоти кадру.
  final double fraction;

  /// 100 — місце, яке задав сам файл; менше — вище.
  int get mpvPosition => 100 - ((fraction - bottom.fraction) * 100).round();
}

/// Доріжка, яку користувач вибрав минулого разу.
class SubtitleChoice {
  const SubtitleChoice({
    this.language,
    this.title,
    this.forced = false,
    this.external = false,
  });

  /// Код із [languageCode]; null — у файлі мову не вказано.
  final String? language;
  final String? title;
  final bool forced;

  /// Окремий файл із роздачі, а не вбудована доріжка.
  final bool external;
}

/// Налаштування субтитрів, спільні для всіх відео.
class SubtitleSettings {
  const SubtitleSettings({
    this.size = SubtitleSize.medium,
    this.color = SubtitleColor.white,
    this.background = SubtitleBackground.translucent,
    this.height = SubtitleHeight.bottom,
    this.off = false,
    this.choice,
  });

  /// Невідомі значення замінюються типовими.
  factory SubtitleSettings.fromJson(Map<String, Object?> json) {
    T read<T extends Enum>(String key, List<T> values, T fallback) =>
        values.where((v) => v.name == json[key]).firstOrNull ?? fallback;
    const defaults = SubtitleSettings();
    return SubtitleSettings(
      size: read('size', SubtitleSize.values, defaults.size),
      color: read('color', SubtitleColor.values, defaults.color),
      background: read(
        'background',
        SubtitleBackground.values,
        defaults.background,
      ),
      height: read('height', SubtitleHeight.values, defaults.height),
      off: json['off'] == true,
      choice: switch (json['choice']) {
        final Map choice => SubtitleChoice(
          language: choice['language'] as String?,
          title: choice['title'] as String?,
          forced: choice['forced'] == true,
          external: choice['external'] == true,
        ),
        _ => null,
      },
    );
  }

  final SubtitleSize size;
  final SubtitleColor color;
  final SubtitleBackground background;
  final SubtitleHeight height;

  /// Субтитри вимкнено. Інакше без [choice] доріжку визначає сам файл.
  final bool off;
  final SubtitleChoice? choice;

  bool get hasDefaultLook =>
      size == SubtitleSize.medium &&
      color == SubtitleColor.white &&
      background == SubtitleBackground.translucent &&
      height == SubtitleHeight.bottom;

  SubtitleSettings withLook({
    SubtitleSize? size,
    SubtitleColor? color,
    SubtitleBackground? background,
    SubtitleHeight? height,
  }) => SubtitleSettings(
    size: size ?? this.size,
    color: color ?? this.color,
    background: background ?? this.background,
    height: height ?? this.height,
    off: off,
    choice: choice,
  );

  /// null вимикає субтитри й надалі.
  SubtitleSettings withChoice(SubtitleChoice? choice) => SubtitleSettings(
    size: size,
    color: color,
    background: background,
    height: height,
    off: choice == null,
    choice: choice,
  );

  /// Вигляд стає типовим, вибір доріжки лишається.
  SubtitleSettings withDefaultLook() =>
      SubtitleSettings(off: off, choice: choice);

  Map<String, Object?> toJson() => {
    'size': size.name,
    'color': color.name,
    'background': background.name,
    'height': height.name,
    'off': off,
    if (choice case final choice?)
      'choice': {
        'language': choice.language,
        'title': choice.title,
        'forced': choice.forced,
        'external': choice.external,
      },
  };
}

/// Файли позначають мову дво- або трилітерним кодом, інколи з країною.
const _languages = {
  'uk': (['ukr'], 'Українська'),
  'en': (['eng'], 'Англійська'),
  'pl': (['pol'], 'Польська'),
  'de': (['ger', 'deu'], 'Німецька'),
  'fr': (['fre', 'fra'], 'Французька'),
  'es': (['spa'], 'Іспанська'),
  'it': (['ita'], 'Італійська'),
  'pt': (['por'], 'Португальська'),
  'nl': (['dut', 'nld'], 'Нідерландська'),
  'cs': (['cze', 'ces'], 'Чеська'),
  'sk': (['slo', 'slk'], 'Словацька'),
  'ro': (['rum', 'ron'], 'Румунська'),
  'hu': (['hun'], 'Угорська'),
  'bg': (['bul'], 'Болгарська'),
  'hr': (['hrv'], 'Хорватська'),
  'sr': (['srp'], 'Сербська'),
  'sl': (['slv'], 'Словенська'),
  'el': (['gre', 'ell'], 'Грецька'),
  'tr': (['tur'], 'Турецька'),
  'lt': (['lit'], 'Литовська'),
  'lv': (['lav'], 'Латиська'),
  'et': (['est'], 'Естонська'),
  'fi': (['fin'], 'Фінська'),
  'sv': (['swe'], 'Шведська'),
  'no': (['nor', 'nob', 'nb'], 'Норвезька'),
  'da': (['dan'], 'Данська'),
  'is': (['ice', 'isl'], 'Ісландська'),
  'ru': (['rus'], 'Російська'),
  'ja': (['jpn'], 'Японська'),
  'ko': (['kor'], 'Корейська'),
  'zh': (['chi', 'zho'], 'Китайська'),
  'ar': (['ara'], 'Арабська'),
  'he': (['heb'], 'Іврит'),
  'hi': (['hin'], 'Гінді'),
  'th': (['tha'], 'Тайська'),
  'vi': (['vie'], 'В’єтнамська'),
  'id': (['ind'], 'Індонезійська'),
  'ms': (['may', 'msa'], 'Малайська'),
};

/// Єдиний код для «ukr», «uk» та «uk-UA». null — мову не вказано.
String? languageCode(String? tag) {
  final base = tag?.toLowerCase().split(RegExp('[-_]')).first;
  if (base == null || base.isEmpty || base == 'und') return null;
  return knownLanguage(base) ?? base;
}

/// Код мови для «uk» чи «ukr», null — такого коду немає в переліку.
String? knownLanguage(String code) {
  if (_languages.containsKey(code)) return code;
  for (final MapEntry(:key, value: (aliases, _)) in _languages.entries) {
    if (aliases.contains(code)) return key;
  }
  return null;
}

/// Назва мови українською, а для рідкісної — код із файлу.
String? languageName(String? tag) {
  final code = languageCode(tag);
  return code == null ? null : _languages[code]?.$2 ?? tag;
}
