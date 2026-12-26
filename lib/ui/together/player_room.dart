import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../together/room_follower.dart';
import '../../together/room_session.dart';
import '../../together/room_view.dart';
import '../common/formatting.dart';

/// Спільний перегляд у відкритому плеєрі. Без [session] людина дивиться сама.
class PlayerRoom extends ChangeNotifier {
  PlayerRoom({required this.isAway});

  static const _messageTime = Duration(seconds: 4);

  /// Коротке очікування буває після кожного перемотування.
  static const _waitDelay = 700;

  final bool Function() isAway;

  RoomSession? _session;
  RoomFollower? _follower;
  StreamSubscription<RoomNotice>? _notices;
  RoomVideo? _video;
  Timer? _messageTimer;
  Timer? _ticker;
  String? _message;
  bool _disposed = false;

  RoomSession? get session => _session;
  RoomFollower? get follower => _follower;
  bool get active => _session != null;

  /// Що щойно зробив хтось інший.
  String? get message => _message;

  /// null — ніхто нікого не чекає або очікування ще непомітне.
  RoomWait? get wait {
    final session = _session;
    if (session == null || !session.online) return null;
    final waited = session.clock.now - session.view.waitSince;
    return waited < _waitDelay ? null : session.wait;
  }

  /// Далі відео веде кімната. [leave] припиняє це.
  void enter(RoomSession session) {
    _drop();
    _session = session;
    _follower = RoomFollower(session, isAway: isAway);
    _notices = session.notices.listen((n) => say(_describe(n)));
    session.addListener(_onSession);
    // Кнопка «Не чекати» з'являється від самого часу, без новин із сервера.
    _ticker = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (_session?.view.waiting ?? false) notifyListeners();
    });
    if (_video case final video?) {
      _follower!.attach(video, filmSeq: session.filmSeq);
    }
    notifyListeners();
  }

  /// Відео відкрито й готове до керування.
  void attach(RoomVideo video) {
    _video = video;
    if (_session case final session?) {
      _follower!.attach(video, filmSeq: session.filmSeq);
    }
  }

  void detach({bool failed = false}) {
    _video = null;
    _follower?.detach(failed: failed);
  }

  void _onSession() {
    if (_session?.closed ?? false) {
      _drop();
      say('Спільний перегляд завершено. Далі ви дивитеся самі.');
      return;
    }
    notifyListeners();
  }

  /// Дивитися далі самому.
  Future<void> leave() async {
    final session = _session;
    if (session == null) return;
    final left = session.leave();
    _drop();
    notifyListeners();
    await left;
  }

  void _drop() {
    final session = _session;
    final rate = session?.view.rate;
    _follower?.dispose();
    _notices?.cancel();
    _ticker?.cancel();
    session?.removeListener(_onSession);
    // Сеанс саме може повідомляти слухачів.
    if (session != null) scheduleMicrotask(session.dispose);
    _session = null;
    _follower = null;
    if (rate != null) _video?.setRate(rate);
  }

  void say(String text) {
    if (_disposed) return;
    _message = text;
    _messageTimer?.cancel();
    _messageTimer = Timer(_messageTime, () {
      _message = null;
      notifyListeners();
    });
    notifyListeners();
  }

  /// Ім'я стоїть на початку: ні роду, ні відмінка ми не знаємо.
  static String _describe(RoomNotice notice) {
    final name = notice.name;
    return switch (notice.kind) {
      RoomEventKind.play => '$name: далі',
      RoomEventKind.pause => '$name: пауза',
      RoomEventKind.seek =>
        '$name: перемотування на ${formatPosition(notice.position)}',
      RoomEventKind.rate => '$name: інша швидкість',
      RoomEventKind.film => '$name: наступна серія',
      RoomEventKind.skip => '$name: дивимося далі без очікування',
      RoomEventKind.join => '$name тепер дивиться з вами',
      RoomEventKind.leave || RoomEventKind.gone => '$name більше не дивиться',
      RoomEventKind.lost => '$name: зник зв’язок',
      RoomEventKind.back => '$name знову на зв’язку',
    };
  }

  @override
  void dispose() {
    _disposed = true;
    _messageTimer?.cancel();
    unawaited(_session?.leave());
    _video = null;
    _drop();
    super.dispose();
  }
}

/// Чому глядач ще не готовий.
String describeState(RoomMember member) => member.lost
    ? 'немає зв’язку'
    : switch (member.state) {
        ViewerState.ready => 'дивиться',
        ViewerState.loading => 'фільм завантажується',
        ViewerState.stalled => 'відео не встигає завантажитися',
        ViewerState.away => 'застосунок згорнуто',
        ViewerState.problem => 'фільм не відкривається',
      };
