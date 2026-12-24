import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:toloka_client/storage/credentials.dart';

class MemoryStore implements TokenStore {
  MemoryStore([this.value]);
  String? value;

  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String? token) async => value = token;
}

typedef Seen = ({
  String method,
  Uri uri,
  Map<String, dynamic> headers,
  String body,
});

/// Dio, який замість мережі відповідає функцією та записує запити.
(Dio, List<Seen>) fakeDio(ResponseBody Function(Seen request) respond) {
  final seen = <Seen>[];
  return (Dio()..httpClientAdapter = _Adapter(respond, seen), seen);
}

ResponseBody reply(
  Object body, {
  int status = 200,
  Map<String, List<String>> headers = const {},
}) => ResponseBody.fromBytes(
  body is Uint8List ? body : utf8.encode('$body'),
  status,
  headers: headers,
);

class _Adapter implements HttpClientAdapter {
  _Adapter(this.respond, this.seen);

  final ResponseBody Function(Seen) respond;
  final List<Seen> seen;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final body = [
      if (requestStream != null)
        await for (final part in requestStream) ...part,
    ];
    final request = (
      method: options.method,
      uri: options.uri,
      headers: options.headers,
      body: utf8.decode(body),
    );
    seen.add(request);
    return respond(request);
  }

  @override
  void close({bool force = false}) {}
}

Uint8List sampleTorrent({
  bool private = false,
  String announce = 'https://t.test/ke',
}) => latin1.encode(
  'd8:announce${announce.length}:${announce}4:infod6:lengthi5e4:name5:a.mkv'
  '12:piece lengthi16384e6:pieces20:aaaaaaaaaaaaaaaaaaaa'
  '${private ? '7:privatei1e' : ''}ee',
);
