import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../together/room_secret.dart';
import '../../together/room_session.dart';
import '../providers.dart';

/// Сервер спільного перегляду: як до нього звертатися і яка адреса стоїть
/// у посиланнях.
typedef RoomServer = ({RoomCall call, Uri url});

/// null — адреси сервера немає, тоді й кнопок спільного перегляду не видно.
final roomServerProvider = FutureProvider<RoomServer?>((ref) => null);

final viewerNameProvider = AsyncNotifierProvider<ViewerNameNotifier, String>(
  ViewerNameNotifier.new,
);

/// Ім'я, яке бачать інші. Доки людина його не змінить, воно випадкове:
/// щоб дивитися разом, нічого вводити не треба.
class ViewerNameNotifier extends AsyncNotifier<String> {
  static const _animals = [
    'Лис',
    'Сова',
    'Їжак',
    'Кіт',
    'Бобер',
    'Рись',
    'Ведмідь',
    'Білка',
    'Лелека',
    'Борсук',
    'Видра',
    'Зубр',
  ];

  @override
  Future<String> build() async {
    final store = ref.watch(libraryStoreProvider);
    if (await store.viewerName() case final saved?) return saved;
    final name = _animals[Random().nextInt(_animals.length)];
    await store.saveViewerName(name);
    return name;
  }

  Future<void> save(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed == state.value) return;
    await ref.read(libraryStoreProvider).saveViewerName(trimmed);
    if (ref.mounted) state = AsyncData(trimmed);
  }
}

/// Кімната, яку закрили разом із плеєром. До неї можна повернутися, доки
/// там хтось є.
typedef LeftRoom = ({RoomSecret secret, String title});

final leftRoomProvider = NotifierProvider<LeftRoomNotifier, LeftRoom?>(
  LeftRoomNotifier.new,
);

class LeftRoomNotifier extends Notifier<LeftRoom?> {
  @override
  LeftRoom? build() => null;

  void remember(LeftRoom? room) => state = room;
}
