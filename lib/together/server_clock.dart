/// Час сервера на цьому пристрої, щоб усі рахували хвилину фільму однаково.
class ServerClock {
  ServerClock([int Function()? now]) : _now = now ?? _stopwatch();

  static int Function() _stopwatch() {
    // Годинник пристрою під час фільму можуть підвести.
    final watch = Stopwatch()..start();
    return () => watch.elapsedMilliseconds;
  }

  static const _kept = 12;

  /// Годинники трохи розходяться, а час округлено до мілісекунди.
  static const _slack = 5;

  final int Function() _now;
  final _samples = <({int offset, int delay})>[];

  /// Мілісекунди за годинником цього пристрою.
  int get local => _now();

  bool get isSet => _samples.isNotEmpty;

  int get now => _now() + _offset;

  /// Найточніший той замір, де запит і відповідь ішли найшвидше.
  int get _offset => _samples.isEmpty
      ? 0
      : _samples.reduce((a, b) => b.delay < a.delay ? b : a).offset;

  /// [sent] і [arrived] — місцевий час запиту й відповіді, [received] і
  /// [answered] — коли сервер отримав запит і відповів. Скільки сервер
  /// тримав запит, на точність не впливає.
  void add({
    required int sent,
    required int received,
    required int answered,
    required int arrived,
  }) {
    final delay = (arrived - sent) - (answered - received);
    if (delay < 0) return;
    final offset = ((received - sent) + (answered - arrived)) ~/ 2;
    // Справжній час відрізняється від заміру щонайбільше на половину його
    // затримки. Якщо старий замір із новим не сходиться, годинник пристрою
    // стояв, доки той спав.
    _samples
      ..removeWhere(
        (s) => (s.offset - offset).abs() > (s.delay + delay) ~/ 2 + _slack,
      )
      ..add((offset: offset, delay: delay));
    if (_samples.length > _kept) _samples.removeAt(0);
  }

  /// Сервер почав відлік заново.
  void reset() => _samples.clear();
}
