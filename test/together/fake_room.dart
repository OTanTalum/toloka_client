import 'dart:async';

import 'package:toloka_client/search/title_group.dart';
import 'package:toloka_client/search/title_parser.dart';
import 'package:toloka_client/together/room_secret.dart';
import 'package:toloka_client/together/room_session.dart';
import 'package:toloka_client/together/room_view.dart';
import 'package:toloka_client/together/server_clock.dart';

final roomRelease = describeRelease(
  id: '1',
  source: 'demo',
  title: 'Дюна / Dune (2021) 1080p',
  sourceUrl: Uri.parse('https://example.com/1'),
);

final roomFilm = RoomFilm(
  group: groupReleases([roomRelease]).single,
  release: roomRelease,
  fileName: 'Film.mkv',
);

/// Кімната, станом якої керує тест. Запитів «що нового» не відпускає, доки
/// тест не викличе [push].
class FakeRoom {
  FakeRoom({this.names = const ['Оля', 'Тарас']});

  final List<String> names;
  final secret = RoomSecret.random();

  /// Дії, які надіслав застосунок.
  final commands = <Map<String, Object?>>[];
  final reports = <Map<String, Object?>>[];

  /// Збій замість відповіді.
  RoomProblem? problem;

  /// Сервер більше не знає глядача, доки той не приєднається знову.
  bool forgotten = false;

  /// Мілісекунди сервера.
  int now = 100000;

  /// Скільки з них годинник пристрою проспав.
  int slept = 0;
  int version = 1;
  int filmSeq = 1;
  RoomFilm film = roomFilm;
  int step = 1;
  bool playing = false;
  bool running = false;
  Duration position = Duration.zero;
  int waitSince = 0;

  /// Чим глядачі з [names] відрізняються від готових.
  Map<int, Map<String, Object?>> members = {};
  List<Map<String, Object?>> events = [];
  var _news = Completer<void>();
  late List<String> _sealedNames;
  late String _film;

  late final clock = ServerClock(() => now - slept);

  /// Сеанс першого з [names].
  Future<RoomSession> join() async {
    _sealedNames = [for (final n in names) await secret.seal('name', n)];
    await show(film);
    return RoomSession.join(
      call,
      secret: secret,
      name: names.first,
      clock: clock,
    );
  }

  Future<void> show(RoomFilm film) async =>
      _film = await secret.seal('film', film.toJson());

  Future<void> event(String kind, {int member = 2}) async {
    events = [
      ...events,
      {
        'seq': events.length + 1,
        'kind': kind,
        'member': member,
        'name': _sealedNames[member - 1],
        'positionMs': 3730000,
      },
    ];
    push();
  }

  void push() {
    version++;
    final news = _news;
    _news = Completer();
    news.complete();
  }

  Future<Map<String, Object?>> call(
    String path,
    Map<String, Object?> body, {
    required Duration timeout,
  }) async {
    if (problem case final problem?) throw RoomException(problem);
    if (path.endsWith('/join')) forgotten = false;
    if (forgotten) throw const RoomException(RoomProblem.notFound);
    if (body['report'] case final Map<String, Object?> report) {
      reports.add(report);
    }
    if (body['command'] case final Map<String, Object?> command) {
      commands.add(command);
    }
    if (body['holdMs'] case final int hold
        when hold > 0 && body['seen'] == version) {
      await _news.future;
    }
    if (problem case final problem?) throw RoomException(problem);
    return {
      'id': secret.id,
      'version': version,
      'me': 1,
      'film': _film,
      'filmSeq': filmSeq,
      'step': step,
      'playing': playing,
      'running': running,
      'positionMs': position.inMilliseconds,
      'at': 0,
      'rate': 1,
      'waitSince': waitSince,
      'stay': false,
      'members': [
        for (var i = 0; i < names.length; i++)
          {
            'id': i + 1,
            'name': _sealedNames[i],
            'state': 'ready',
            'progress': 100,
            'ready': true,
            'awaited': true,
            'lost': false,
            ...?members[i + 1],
          },
      ],
      'events': events,
      if (body['invite'] == true) ...{'code': '482913', 'codeUntil': 900000},
      'received': now,
      'sent': now,
    };
  }
}
