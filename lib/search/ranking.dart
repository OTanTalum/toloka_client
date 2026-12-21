import 'models.dart';

/// Український дубляж, аудіо, субтитри; далі краща якість, більше роздавачів, новіша дата. Невідомі значення — в кінці.
/// Джерело та id роблять порядок стабільним.
int compareReleases(Release a, Release b) {
  final comparisons = [
    (b.ukrainian?.index ?? -1).compareTo(a.ukrainian?.index ?? -1),
    (b.quality?.index ?? -1).compareTo(a.quality?.index ?? -1),
    (b.seeders ?? -1).compareTo(a.seeders ?? -1),
    _compareDates(b.addedOn, a.addedOn),
    a.source.compareTo(b.source),
    a.id.compareTo(b.id),
  ];
  return comparisons.firstWhere((c) => c != 0, orElse: () => 0);
}

int _compareDates(DateTime? a, DateTime? b) {
  if (a == null || b == null) {
    return (a == null ? 0 : 1) - (b == null ? 0 : 1);
  }
  return a.compareTo(b);
}
