import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart' as hash;

import 'account.dart';
import 'server_client.dart';

typedef AccountDevice = ({String id, String name, DateTime seenAt, bool own});

/// Історія та пристрої акаунта. Сервер не бачить ні назв фільмів, ні назв
/// пристроїв: усе запечатано ключем акаунта.
class AccountServer {
  AccountServer(this._client);

  /// Межа сервера для одного запису.
  static const _maxBlob = 48 * 1024;

  final ServerClient _client;
  late final _box = Box(_client.account.derive('records'));
  late final _ids = hash.Hmac(hash.sha256, _client.account.derive('ids'));

  /// Обмін у вигляді, який розуміє `LibraryStore`. [name] — назва пристрою,
  /// порожню сервер не змінює.
  Future<Map<String, Object?>> sync(
    Map<String, Object?> request, {
    String name = '',
  }) async {
    final now = request['now']! as int;
    // Записане з годинником, що поспішав, сервер не прийняв би.
    final clearedAt = min(request['clearedAt']! as int, now);
    final response = await _client.call(
      'POST',
      '/v2/sync',
      body: {
        'createdAt': request['createdAt'],
        'since': request['since'],
        'name': name.isEmpty ? '' : await _box.seal(name, 'name'),
        'cleared': {
          'at': clearedAt,
          'blob': clearedAt == 0
              ? ''
              : await _box.seal(true, _cleared(clearedAt)),
        },
        'records': [
          for (final entry in request['entries']! as List)
            await _record(entry as Map<String, Object?>, now),
        ],
      },
    );
    final cleared = response['cleared']! as Map<String, Object?>;
    final at = cleared['at']! as int;
    return {
      'createdAt': response['createdAt'],
      'revision': response['revision'],
      // Підмінена дорогою позначка стерла б історію.
      'clearedAt':
          at > 0 &&
              await _box.open(cleared['blob']! as String, _cleared(at)) == true
          ? at
          : 0,
      'entries': [
        for (final record in response['records']! as List)
          ?await _entry(record as Map<String, Object?>),
      ],
    };
  }

  static String _cleared(int at) => 'cleared|$at';

  Future<Map<String, Object?>> _record(
    Map<String, Object?> entry,
    int now,
  ) async {
    final id = encodeBytes(
      _ids
          .convert(
            utf8.encode(
              jsonEncode([
                entry['source'],
                entry['releaseId'],
                entry['fileName'],
              ]),
            ),
          )
          .bytes
          .take(16)
          .toList(),
    );
    final at = min(entry['watchedAt']! as int, now);
    var blob = await _box.seal(entry, 'record|$id|$at');
    if (blob.length > _maxBlob) {
      // Сотні роздач фільму завеликі; для продовження досить однієї, а решту
      // знайде сторінка фільму.
      blob = await _box.seal({
        ...entry,
        'data': jsonEncode([
          for (final release in jsonDecode(entry['data']! as String) as List)
            if (release case {'id': final id, 'source': final source}
                when id == entry['releaseId'] && source == entry['source'])
              release,
        ]),
      }, 'record|$id|$at');
    }
    return {'id': id, 'at': at, 'blob': blob};
  }

  Future<Map<String, Object?>?> _entry(Map<String, Object?> record) async {
    final {'id': id, 'at': at, 'blob': blob} = record;
    final entry = await _box.open(blob! as String, 'record|$id|$at');
    return entry is Map<String, Object?> ? {...entry, 'watchedAt': at} : null;
  }

  /// Цей пристрій перший.
  Future<List<AccountDevice>> devices() async {
    final response = await _client.call('GET', '/v2/devices');
    final devices = <AccountDevice>[];
    for (final item in response['devices']! as List) {
      final device = item as Map<String, Object?>;
      final name = await _box.open(device['name']! as String, 'name');
      final own = device['id'] == _client.account.device;
      devices.insert(own ? 0 : devices.length, (
        id: device['id']! as String,
        name: name is String ? name : 'Невідомий пристрій',
        seenAt: DateTime.fromMillisecondsSinceEpoch(
          (device['seenAt']! as int) * 1000,
        ),
        own: own,
      ));
    }
    return devices;
  }

  Future<void> remove(String device) async => _client.call(
    'DELETE',
    '/v2/devices/$device',
    body: {'mark': await _client.removalMark(device)},
  );
}
