import '../search/models.dart';
import '../search/title_group.dart';
import '../sources/release_page.dart';
import '../storage/release_json.dart';

/// Чи може глядач дивитися просто зараз.
enum ViewerState {
  ready,

  /// Відкриває фільм або стає на нове місце.
  loading,

  /// Відео не встигає завантажитися.
  stalled,

  /// Застосунок згорнуто.
  away,

  /// Фільм не відкривається: немає входу на трекер або роздача не працює.
  problem,
}

/// Що глядач каже про себе. [step] — місце, на яке він уже став.
typedef ViewerReport = ({
  int step,
  ViewerState state,
  Duration position,

  /// Скільки відсотків потрібного запасу вже завантажено.
  int progress,
});

class RoomMember {
  const RoomMember({
    required this.id,
    required this.sealedName,
    required this.state,
    required this.progress,
    required this.ready,
    required this.awaited,
    required this.lost,
    this.guestKey,
  });

  factory RoomMember.fromJson(Map<String, Object?> json) => RoomMember(
    id: json['id']! as int,
    sealedName: json['name']! as String,
    state: ViewerState.values.asNameMap()[json['state']] ?? ViewerState.loading,
    progress: json['progress']! as int,
    ready: json['ready']! as bool,
    awaited: json['awaited']! as bool,
    lost: json['lost']! as bool,
    guestKey: json['key'] as String?,
  );

  final int id;
  final String sealedName;
  final ViewerState state;
  final int progress;

  /// Стоїть на спільному місці й може грати.
  final bool ready;

  /// Без цього глядача фільм не йде далі.
  final bool awaited;

  /// Від глядача давно нічого не чути.
  final bool lost;

  /// Глядач прийшов за цифрами й чекає на секрет кімнати.
  final String? guestKey;
}

enum RoomEventKind {
  play,
  pause,
  seek,
  rate,
  film,
  skip,
  join,
  leave,
  lost,
  back,
  gone,
}

typedef RoomEvent = ({
  int seq,
  RoomEventKind? kind,
  int member,
  String sealedName,
  Duration position,
});

/// Кімната, якою її бачить сервер. Однакова в усіх глядачів.
class RoomView {
  const RoomView({
    required this.id,
    required this.version,
    required this.me,
    required this.filmSeq,
    required this.step,
    required this.playing,
    required this.running,
    required this.position,
    required this.at,
    required this.rate,
    required this.waitSince,
    required this.stay,
    required this.members,
    required this.events,
    this.sealedFilm,
    this.box,
    this.code,
    this.codeUntil = 0,
  });

  factory RoomView.fromJson(Map<String, Object?> json) => RoomView(
    id: json['id']! as String,
    version: json['version']! as int,
    me: json['me']! as int,
    filmSeq: json['filmSeq']! as int,
    step: json['step']! as int,
    playing: json['playing']! as bool,
    running: json['running']! as bool,
    position: _ms(json['positionMs']),
    at: json['at']! as int,
    rate: (json['rate']! as num).toDouble(),
    waitSince: json['waitSince']! as int,
    stay: json['stay']! as bool,
    members: [
      for (final m in json['members']! as List)
        RoomMember.fromJson((m as Map).cast()),
    ],
    events: [
      for (final e in (json['events']! as List).cast<Map<Object?, Object?>>())
        (
          seq: e['seq']! as int,
          kind: RoomEventKind.values.asNameMap()[e['kind']],
          member: e['member']! as int,
          sealedName: e['name']! as String,
          position: _ms(e['positionMs']),
        ),
    ],
    sealedFilm: json['film'] as String?,
    box: json['box'] as String?,
    code: json['code'] as String?,
    codeUntil: json['codeUntil'] as int? ?? 0,
  );

  static Duration _ms(Object? value) => Duration(milliseconds: value! as int);

  final String id;
  final int version;

  /// Номер цього глядача.
  final int me;

  /// Номер фільму чи серії, які зараз дивляться.
  final int filmSeq;

  /// Змінюється, коли всім треба стати на [position].
  final int step;

  /// Чого хочуть глядачі. Коли [running] при цьому false, усі когось чекають.
  final bool playing;
  final bool running;

  /// Місце у відео в мить [at] за годинником сервера.
  final Duration position;
  final int at;
  final double rate;
  final int waitSince;

  /// Наступної серії не вмикати.
  final bool stay;
  final List<RoomMember> members;
  final List<RoomEvent> events;

  /// Лише якщо фільм змінився.
  final String? sealedFilm;
  final String? box;

  /// 6 цифр для запрошення, якщо їх просили.
  final String? code;
  final int codeUntil;

  bool get waiting => playing && !running;

  RoomMember? get self => members.where((m) => m.id == me).firstOrNull;

  Duration positionAt(int now) => !running || now <= at
      ? position
      : position + Duration(milliseconds: ((now - at) * rate).round());
}

/// Що дивляться: роздача й файл у ній.
class RoomFilm {
  const RoomFilm({
    required this.group,
    required this.release,
    required this.fileName,
  });

  final TitleGroup group;
  final Release release;
  final String fileName;

  Map<String, Object?> toJson() => {
    'release': releaseToJson(release),
    'file': fileName,
  };

  /// null — опис зроблено новішою версією або він пошкоджений.
  static RoomFilm? fromJson(Object? json) {
    if (json case {
      'release': final Map<String, Object?> data,
      'file': final String fileName,
    }) {
      try {
        final {'id': id as String, 'source': source as String} = data;
        // Номер потрапляє в адресу запиту з сесією трекера.
        if (!RegExp(r'^[\w-]+$').hasMatch(id)) return null;
        final page = releasePage(source: source, id: id);
        if (page == null) return null;
        final release = releaseFromJson({
          ...data,
          // Чужим адресам не довіряємо: їх відкрили б з нашої мережі й
          // сесії. Постер застосунок знайде сам.
          'sourceUrl': '$page',
          'previewUrl': null,
        });
        return RoomFilm(
          group: groupReleases([release]).single,
          release: release,
          fileName: fileName,
        );
      } on Object {
        return null;
      }
    }
    return null;
  }
}
