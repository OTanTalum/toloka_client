import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/torrent/torrent_data.dart';

import '../sources/fake_http.dart';

void main() {
  test('будує magnet із хешу словника info', () {
    final bytes = sampleTorrent(private: true);
    final text = latin1.decode(bytes);
    final info = text.substring(text.indexOf('4:info') + 6, text.length - 1);
    final data = TorrentFileData.parse(bytes);
    expect(
      data.magnet.queryParameters['xt'],
      'urn:btih:${sha1.convert(latin1.encode(info))}',
    );
    expect(data.magnet.queryParameters['dn'], 'a.mkv');
    expect(data.magnet.queryParameters['tr'], 'https://t.test/ke');
    expect(data.isPrivate, isTrue);
    expect(TorrentFileData.parse(sampleTorrent()).isPrivate, isFalse);
  });

  test('відкидає сторінку входу й пошкоджені файли', () {
    final broken = [
      utf8.encode('<html>login</html>'),
      utf8.encode('d4:infoe'),
      utf8.encode('d4:infodee'),
      utf8.encode('l' * 100),
      Uint8List(0),
      sampleTorrent().sublist(0, 60),
    ];
    for (final bytes in broken) {
      expect(() => TorrentFileData.parse(bytes), throwsFormatException);
    }
  });
}
