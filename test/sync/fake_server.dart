import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

/// Сервер Кінотолоки в пам'яті: ті самі правила, але без перевірки підпису.
class FakeServer implements HttpClientAdapter {
  static final url = Uri.parse('http://server.test:8787');

  final accounts = <String, FakeAccountData>{};
  final pairings = <String, Map<String, Object?>>{};
  final requests = <({String path, Object? body})>[];

  /// Відповідати цією помилкою; 0 — не відповідати зовсім.
  int? failure;
  int _codes = 123456;

  Dio get dio => Dio()..httpClientAdapter = this;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (failure == 0 || options.uri.host != url.host) {
      throw DioException.connectionError(requestOptions: options, reason: '');
    }
    final body = switch (options.data) {
      final String text => jsonDecode(text),
      _ => null,
    };
    requests.add((path: options.uri.path, body: body));
    final (status, value) = failure != null
        ? (failure!, null)
        : _handle(options, (body as Map?)?.cast() ?? const {});
    return ResponseBody.fromString(
      status == 200 ? jsonEncode(value) : '${value ?? 'error'}\n',
      status,
    );
  }

  (int, Object?) _handle(RequestOptions options, Map<String, Object?> body) {
    final id = options.headers['X-Account'] as String? ?? '';
    final device = options.headers['X-Device'] as String? ?? '';
    final account = accounts[id];
    if (account?.removed[device] case final mark?) return (403, mark);
    final path = options.uri.pathSegments.skip(1).toList();
    switch ((options.method, path)) {
      case ('POST', ['sync']):
        return (
          200,
          (accounts[id] ??= FakeAccountData(
            1000 + accounts.length,
          )).sync(device, body),
        );
      case ('GET', ['devices']):
        return (
          200,
          {
            'devices': [
              for (final MapEntry(:key, :value)
                  in (account?.devices ?? const <String, String>{}).entries)
                {
                  'id': key,
                  'name': value,
                  'addedAt': 0,
                  'seenAt': DateTime.now().millisecondsSinceEpoch ~/ 1000,
                },
            ],
          },
        );
      case ('DELETE', ['devices', final target]):
        account?.devices.remove(target);
        account?.removed[target] = body['mark']! as String;
        if (account?.devices.isEmpty ?? false) accounts.remove(id);
        return (200, {});
      case ('POST', ['pairing']):
        final code = '${_codes++}';
        pairings[code] = {'account': id};
        return (200, {'code': code, 'seconds': 300});
      case (final method, ['pairing', final code, ...final action]):
        final pairing = pairings[code];
        if (pairing == null) return (404, null);
        switch ((method, action)) {
          case ('GET', []):
            return (200, {'claim': pairing['claim']});
          case ('DELETE', []):
            if (pairing['answer'] == null) pairings.remove(code);
            return (200, {});
          case ('POST', ['claim']):
            if (pairing['claim'] != null) return (410, null);
            pairing['claim'] = body;
            return (200, {});
          case ('POST', ['answer']):
            pairing['answer'] = body['answer'];
            return (200, {});
          case ('GET', ['answer']):
            return (200, {'answer': pairing['answer']});
        }
    }
    return (404, null);
  }
}

class FakeAccountData {
  FakeAccountData(this.createdAt);

  final int createdAt;
  final records = <String, ({Map<String, Object?> record, int revision})>{};
  final devices = <String, String>{};

  /// Номер пристрою та доказ від'єднання.
  final removed = <String, String>{};
  int revision = 0;
  Map<String, Object?> cleared = {'at': 0, 'blob': ''};

  Map<String, Object?> sync(String device, Map<String, Object?> request) {
    final name = request['name']! as String;
    devices.update(
      device,
      (old) => name.isEmpty ? old : name,
      ifAbsent: () => name,
    );
    final before = revision++;
    int at(Map<String, Object?> value) => value['at']! as int;
    final mark = (request['cleared']! as Map).cast<String, Object?>();
    if (at(mark) > at(cleared)) {
      cleared = mark;
      records.removeWhere((_, e) => at(e.record) <= at(mark));
    }
    for (final item in request['records']! as List) {
      final record = (item as Map).cast<String, Object?>();
      final id = record['id']! as String;
      final saved = records[id];
      if (at(record) > at(cleared) &&
          (saved == null || at(record) > at(saved.record))) {
        records[id] = (record: record, revision: revision);
      }
    }
    final since = request['createdAt'] == createdAt
        ? request['since']! as int
        : 0;
    return {
      'createdAt': createdAt,
      'revision': revision,
      'cleared': cleared,
      'records': [
        for (final e in records.values)
          if (e.revision > since && e.revision <= before) e.record,
      ],
    };
  }
}
