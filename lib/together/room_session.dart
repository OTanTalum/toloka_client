import 'dart:async';

import 'package:flutter/foundation.dart';

import '../log.dart';
import 'room_secret.dart';
import 'room_view.dart';
import 'server_clock.dart';

enum RoomProblem {
  offline('немає зв’язку із сервером'),
  notFound('перегляд уже завершено або код застарів'),
  full('у кімнаті вже 10 глядачів'),
  limit('забагато спроб, зачекайте 10 хвилин'),
  clock('час на пристрої неправильний, перевірте годинник'),
  removed('цей пристрій від’єднано від акаунта'),
  nobody('ніхто з глядачів не відповів, спробуйте ще раз'),
  other('сервер відповів помилкою');

  const RoomProblem(this.text);

  final String text;
}

class RoomException implements Exception {
  const RoomException(this.problem);

  final RoomProblem problem;

  @override
  String toString() => problem.text;
}

/// Підписаний запит до сервера. Збої — [RoomException].
typedef RoomCall = Future<Map<String, Object?>> Function(
  String path,
  Map<String, Object?> body, {
  required Duration timeout,
});

/// Дія іншого глядача, про яку варто сказати.
typedef RoomNotice = ({RoomEventKind kind, String name, Duration position});

/// На кого всі чекають.
typedef RoomWait = ({
  /// Ті, хто ще не готовий, без цього глядача.
  List<RoomMember> others,

  /// Чекають і на цей пристрій.
  bool me,

  /// Чекають уже досить, щоб запропонувати дивитися далі.
  bool canSkip,
});

/// Зв'язок із кімнатою: тримає її останній стан і надсилає дії.
///
/// Запит «що нового» сервер тримає кілька секунд, доки щось не зміниться,
/// тому новини приходять одразу, а постійного з'єднання не треба.
class RoomSession extends ChangeNotifier {
  RoomSession._(this._call, this._name, this.clock);

  static const _hold = Duration(seconds: 3);
  static const _timeout = Duration(seconds: 6);

  /// Стільки людина з цифрами чекає, доки хтось передасть їй секрет.
  static const _admission = Duration(seconds: 15);
  static const _patience = Duration(seconds: 10);
  static const _shortPatience = Duration(seconds: 3);

  final RoomCall _call;
  final ServerClock clock;
  String _name;
  late RoomSecret secret;
  late RoomView _view;
  RoomFilm? _film;
  int _filmSeq = 0;

  final _names = <String, String>{};
  final _admitting = <int>{};
  final _notices = StreamController<RoomNotice>.broadcast();
  int _lastEvent = 0;

  ViewerReport? _report;
  ViewerReport? _sentReport;
  bool _reporting = false;
  bool _inviting = false;
  int _commands = 0;
  int _requests = 0;
  int _failures = 0;
  bool _closed = false;
  bool _disposed = false;

  RoomView get view => _view;

  /// null — опис зроблено новішою версією застосунку.
  RoomFilm? get film => _film;

  /// Номер фільму, якому відповідає [film].
  int get filmSeq => _filmSeq;
  Stream<RoomNotice> get notices => _notices.stream;
  String get name => _name;

  /// Кімнати вже немає: усі пішли або сервер перезапустили.
  bool get closed => _closed;
  bool get online => _failures < 2;

  /// Дія ще летить на сервер, тож [view] уже застарів.
  bool get busy => _commands > 0;

  String nameOf(RoomMember member) => _names[member.sealedName] ?? 'Глядач';

  /// Останнє місце кімнати в цю мить.
  Duration get position => _view.positionAt(clock.now);

  RoomWait? get wait {
    if (_closed || !_view.waiting) return null;
    final late = [
      for (final m in _view.members)
        if (m.awaited && !m.ready) m,
    ];
    final others = [
      for (final m in late)
        if (m.id != _view.me) m,
    ];
    final waited = Duration(milliseconds: clock.now - _view.waitSince);
    // Хто згорнув застосунок чи втратив зв'язок, повернеться нескоро.
    final soon = others.every(
      (m) =>
          m.lost ||
          m.state == ViewerState.away ||
          m.state == ViewerState.problem,
    );
    return (
      others: others,
      me: others.length < late.length,
      // Пропустити можна, лише коли є кому дивитися далі.
      canSkip:
          late.isNotEmpty &&
          _view.members.any((m) => m.ready) &&
          waited > (soon ? _shortPatience : _patience),
    );
  }

  static Future<RoomSession> create(
    RoomCall call, {
    required RoomFilm film,
    required Duration position,
    required String name,
    ServerClock? clock,
  }) async {
    final session = RoomSession._(call, name, clock ?? ServerClock())
      ..secret = RoomSecret.random();
    await session._enter('create', {
      'id': session.secret.id,
      'film': await session.secret.seal('film', film.toJson()),
      'positionMs': position.inMilliseconds,
      'name': await session.secret.seal('name', name),
    });
    return session.._start();
  }

  static Future<RoomSession> join(
    RoomCall call, {
    required RoomSecret secret,
    required String name,
    ServerClock? clock,
  }) async {
    final session = RoomSession._(call, name, clock ?? ServerClock())
      ..secret = secret;
    await session._enter('join', await session._joining());
    return session.._start();
  }

  /// Цифри впускають до кімнати, а її секрет передає хтось із присутніх:
  /// сервер його не знає.
  static Future<RoomSession> joinByCode(
    RoomCall call, {
    required String code,
    required String name,
    ServerClock? clock,
  }) async {
    final session = RoomSession._(call, name, clock ?? ServerClock());
    final key = await GuestKey.create();
    var json = await session._send('join', {'code': code, 'key': key.text});
    final started = session.clock.local;
    while (true) {
      final view = RoomView.fromJson(json);
      if (view.box case final box?) {
        final secret = await key.open(box, id: view.id);
        if (secret == null) throw const RoomException(RoomProblem.other);
        session.secret = secret;
        await session._accept(view);
        await session.rename(name);
        return session.._start();
      }
      if (session.clock.local - started > _admission.inMilliseconds) {
        unawaited(
          session
              ._send('sync', {
                'id': view.id,
                'command': {'kind': 'leave'},
              })
              .then((_) {}, onError: (_) {}),
        );
        throw const RoomException(RoomProblem.nobody);
      }
      json = await session._send('sync', {
        'id': view.id,
        'seen': view.version,
        'holdMs': _hold.inMilliseconds,
      });
    }
  }

  Future<Map<String, Object?>> _joining() async => {
    'id': secret.id,
    'name': await secret.seal('name', _name),
  };

  Future<void> _enter(String path, Map<String, Object?> body) async =>
      _accept(RoomView.fromJson(await _send(path, body)));

  void _start() {
    _lastEvent = _view.events.lastOrNull?.seq ?? 0;
    unawaited(_listen());
  }

  Future<Map<String, Object?>> _send(
    String path,
    Map<String, Object?> body, {
    Duration timeout = _timeout,
  }) async {
    final sent = clock.local;
    final json = await _call('/v2/rooms/$path', body, timeout: timeout);
    if (json case {
      'received': final int received,
      'sent': final int answered,
    }) {
      clock.add(
        sent: sent,
        received: received,
        answered: answered,
        arrived: clock.local,
      );
    }
    return json;
  }

  Future<void> _listen() async {
    while (!_closed) {
      if (await _exchange(hold: _hold) || _closed) continue;
      await Future<void>.delayed(
        Duration(milliseconds: 500 * _failures.clamp(1, 6)),
      );
    }
  }

  /// false — сервер не відповів.
  Future<bool> _exchange({
    Map<String, Object?>? command,
    Duration hold = Duration.zero,
  }) async {
    final report = _report;
    try {
      final json = await _send('sync', {
        'id': secret.id,
        'seen': _view.version,
        'holdMs': hold.inMilliseconds,
        'filmSeq': _filmSeq,
        // Однакові запити за одну секунду сервер вважає повтором.
        'nonce': _requests++,
        if (_inviting) 'invite': true,
        if (report != null)
          'report': {
            'step': report.step,
            'state': report.state.name,
            'positionMs': report.position.inMilliseconds,
            'progress': report.progress,
          },
        'command': ?command,
      }, timeout: _timeout + hold);
      if (_closed) return true;
      _sentReport = report;
      await _accept(RoomView.fromJson(json));
      _setFailures(0);
      return true;
    } on RoomException catch (e) {
      if (_closed) return false;
      if (e.problem == RoomProblem.notFound) {
        // Дії сервер не виконав, тож [send] має її повторити.
        return await _rejoin() && command == null;
      }
      _setFailures(_failures + 1);
      return false;
    } on Object catch (e, stack) {
      appLog.add('Спільний перегляд', e, stack);
      _setFailures(_failures + 1);
      return false;
    }
  }

  /// Без зв'язку кілька хвилин сервер забуває глядача, але кімната ще є.
  Future<bool> _rejoin() async {
    try {
      await _enter('join', await _joining());
      _setFailures(0);
      return true;
    } on RoomException catch (e) {
      if (e.problem case RoomProblem.notFound || RoomProblem.removed) {
        _close();
      } else {
        _setFailures(_failures + 1);
      }
      return false;
    } on Object catch (e, stack) {
      appLog.add('Спільний перегляд', e, stack);
      _setFailures(_failures + 1);
      return false;
    }
  }

  void _setFailures(int value) {
    final before = online;
    _failures = value;
    if (before != online) _changed();
  }

  void _close() {
    _closed = true;
    _changed();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  /// Відповіді на одночасні запити можуть прийти не за порядком.
  bool _outdated(RoomView view) =>
      _filmSeq != 0 && view.version < _view.version && view.me == _view.me;

  Future<void> _accept(RoomView view) async {
    if (_outdated(view)) return;
    for (final sealed in {
      for (final m in view.members) m.sealedName,
      for (final e in view.events) e.sealedName,
    }) {
      if (sealed.isEmpty || _names.containsKey(sealed)) continue;
      final name = await secret.open('name', sealed);
      _names[sealed] = name is String && name.trim().isNotEmpty
          ? name.trim().characters(24)
          : 'Глядач';
    }
    RoomFilm? film;
    if (view.sealedFilm case final sealed? when view.filmSeq != _filmSeq) {
      film = RoomFilm.fromJson(await secret.open('film', sealed));
    }
    // Поки розшифровували, могла прийти новіша відповідь.
    if (_disposed || _outdated(view)) return;
    if (view.sealedFilm != null && view.filmSeq != _filmSeq) {
      _film = film;
      _filmSeq = view.filmSeq;
    }
    _view = view;
    _admit(view);
    _announce(view);
    _changed();
  }

  void _announce(RoomView view) {
    for (final event in view.events) {
      if (event.seq <= _lastEvent) continue;
      _lastEvent = event.seq;
      if (event.kind case final kind? when event.member != view.me) {
        _notices.add((
          kind: kind,
          name: _names[event.sealedName] ?? 'Глядач',
          position: event.position,
        ));
      }
    }
  }

  /// Передає секрет тому, хто набрав 6 цифр. Досить першої відповіді.
  void _admit(RoomView view) {
    for (final member in view.members) {
      final key = member.guestKey;
      if (key == null || member.id == view.me || !_admitting.add(member.id)) {
        continue;
      }
      unawaited(() async {
        final box = await secret.sealFor(key);
        if (box == null) return;
        final sent = await send({
          'kind': 'admit',
          'member': member.id,
          'box': box,
        });
        if (!sent) _admitting.remove(member.id);
      }());
    }
  }

  /// Дія глядача для всіх. false — сервер її не отримав.
  Future<bool> send(Map<String, Object?> command) async {
    if (_closed) return false;
    _commands++;
    try {
      return await _exchange(command: command) ||
          !_closed && await _exchange(command: command);
    } finally {
      _commands--;
      _changed();
    }
  }

  Future<bool> play() => send(const {'kind': 'play'});
  Future<bool> pause(Duration at) =>
      send({'kind': 'pause', 'positionMs': at.inMilliseconds});
  Future<bool> seek(Duration to) =>
      send({'kind': 'seek', 'positionMs': to.inMilliseconds});
  Future<bool> setRate(double rate) => send({'kind': 'rate', 'rate': rate});

  /// Дивитися далі без тих, хто відстав.
  Future<bool> skip() => send(const {'kind': 'skip'});

  /// Наступної серії не вмикати.
  Future<bool> stay() => send({'kind': 'stay', 'filmSeq': _filmSeq});

  /// Вмикає всім інший файл. Якщо хтось устиг раніше, нічого не змінюється.
  Future<bool> show(RoomFilm film) async => send({
    'kind': 'film',
    'filmSeq': _filmSeq,
    'film': await secret.seal('film', film.toJson()),
  });

  Future<bool> rename(String name) async {
    _name = name;
    return send({'kind': 'name', 'name': await secret.seal('name', name)});
  }

  /// Стан цього глядача. Важливе йде на сервер одразу, решта — з наступним
  /// запитом.
  void report(ViewerReport report) {
    _report = report;
    final sent = _sentReport;
    if (sent == null ||
        sent.step != report.step ||
        sent.state != report.state ||
        (sent.progress - report.progress).abs() >= 10) {
      unawaited(_pushReport());
    }
  }

  Future<void> _pushReport() async {
    if (_reporting || _closed || !online) return;
    _reporting = true;
    try {
      await _exchange();
    } finally {
      _reporting = false;
    }
  }

  /// Звіряє час і стан кімнати після сну пристрою. false — сервер не
  /// відповів.
  Future<bool> refresh() async => !_closed && await _exchange();

  /// Поки показано запрошення, сервер поновлює 6 цифр.
  set inviting(bool value) {
    if (_inviting == value) return;
    _inviting = value;
    if (value && !_closed) unawaited(_exchange());
  }

  Future<void> leave() async {
    if (_closed) return;
    _closed = true;
    try {
      await _send('sync', {
        'id': secret.id,
        'command': {'kind': 'leave'},
      });
    } on RoomException {
      // Сервер сам помітить, що глядача немає.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _closed = true;
    _notices.close();
    super.dispose();
  }
}

extension on String {
  String characters(int limit) =>
      runes.length <= limit ? this : String.fromCharCodes(runes.take(limit));
}
