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
