import '../search/models.dart';

const unknown = '—';

String formatDate(DateTime? date) {
  if (date == null) return unknown;
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(date.day)}.${two(date.month)}.${date.year}';
}

String formatSize(int? bytes) {
  if (bytes == null) return unknown;
  // Десяткові одиниці, як у toloka-mcp.
  const mb = 1000 * 1000;
  const gb = 1000 * mb;
  return bytes >= gb
      ? '${(bytes / gb).toStringAsFixed(1).replaceAll('.', ',')} ГБ'
      : '${(bytes / mb).round()} МБ';
}

/// «1 год 5 хв» або «12 хв».
String formatDuration(Duration value) {
  final minutes = value.inMinutes;
  if (minutes < 60) return '$minutes хв';
  return '${minutes ~/ 60} год ${minutes % 60} хв';
}

/// Позиція у відео: «1:05:09» або «5:09».
String formatPosition(Duration value) {
  String two(int n) => n.toString().padLeft(2, '0');
  final tail = '${two(value.inMinutes % 60)}:${two(value.inSeconds % 60)}';
  return value.inHours > 0
      ? '${value.inHours}:$tail'
      : '${value.inMinutes}:${two(value.inSeconds % 60)}';
}

String formatSeasons(Seasons seasons) => seasons.first == seasons.last
    ? 'Сезон ${seasons.first}'
    : 'Сезони ${seasons.first}–${seasons.last}';

String statusText(SourceStatus status) => switch (status) {
  SourceStatus.pending => 'шукаємо…',
  SourceStatus.ok => 'готово',
  SourceStatus.empty => 'нічого не знайдено',
  SourceStatus.timeout => 'не відповіло вчасно',
  SourceStatus.offline => 'немає підключення',
  SourceStatus.authRequired => 'потрібен вхід',
  SourceStatus.twoFactor => 'вхід із кодом 2FA ще не підтримується',
  SourceStatus.blocked => 'доступ обмежено',
  SourceStatus.rateLimited => 'забагато запитів, спробуйте пізніше',
  SourceStatus.parseError => 'незрозуміла відповідь',
  SourceStatus.failed => 'помилка',
};
