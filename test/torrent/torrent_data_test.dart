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
  });

  test('розпізнає magnet, що може містити ключ трекера', () {
    bool keyed(String parameters) =>
        MagnetData(Uri.parse('magnet:?xt=urn:btih:abc$parameters')).mayHoldKey;
    String tr(String address) => '&tr=${Uri.encodeComponent(address)}';

    expect(keyed(''), isFalse);
    expect(keyed(tr('udp://tracker.test:1337')), isFalse);
    expect(keyed(tr('udp://tracker.test:1337/announce')), isFalse);
    expect(keyed(tr('http://tracker.test/announce.php')), isFalse);

    expect(keyed(tr('https://t.test/announce/0123456789abcdef')), isTrue);
    expect(keyed(tr('https://t.test/0123456789abcdef/announce')), isTrue);
    expect(keyed(tr('http://t.test/announce?uk=abc')), isTrue);
    expect(keyed('&tr=http://t.test/announce?uk=abc'), isTrue);
    expect(
      keyed(tr('udp://open.test/announce') + tr('http://t.test/ann?uk=abc')),
      isTrue,
    );
    expect(keyed('&tr.1=http://t.test/key/announce'), isTrue);
    expect(keyed('&xs=https://t.test/download/1.key'), isTrue);
    expect(keyed('&tr=%FF'), isTrue);
  });

  test('торент-файл: приватний або з ключем в адресі трекера', () {
    bool keyed(String announce, {bool private = false}) =>
        TorrentFileData.parse(
          sampleTorrent(announce: announce, private: private),
        ).mayHoldKey;
    expect(keyed('udp://t.test/announce'), isFalse);
    expect(keyed('udp://t.test/announce', private: true), isTrue);
    expect(keyed('http://t.test/announce?uk=abc'), isTrue);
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
