import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Те, з чого можна почати завантаження: magnet або файл .torrent.
sealed class TorrentData {
  Uri get magnet;

  /// Торент приватний або в адресах його [magnet] може бути особистий ключ.
  bool get mayHoldKey;
}

/// Адреса без жодного місця для ключа, як у відкритих трекерів.
/// «/bt/» — звичайна тека TorrentPier, ключ там іде після знака питання.
final _publicPath = RegExp(r'^/?(?:(?:bt/)?announce(?:\.php)?/?)?$');

/// Формат ключа в кожного трекера свій, тому підозрілою вважається будь-яка
/// адреса, у якій є щось, крім сервера та звичного /announce.
bool _hasKeyedAddress(Uri magnet) {
  final Map<String, List<String>> parameters;
  try {
    parameters = magnet.queryParametersAll;
  } on Object {
    // Пошкоджене кодування: краще зайве попередження, ніж жодного.
    return true;
  }
  return parameters.entries
      // Трекери та адреси самого файлу .torrent, також із номером: «tr.1».
      .where((p) => const {'tr', 'xs', 'as'}.contains(p.key.split('.').first))
      .expand((p) => p.value)
      .where((address) => address.isNotEmpty && !address.startsWith('urn:'))
      .any((address) {
        final uri = Uri.tryParse(address);
        return uri == null ||
            uri.hasQuery ||
            uri.userInfo.isNotEmpty ||
            !_publicPath.hasMatch(uri.path);
      });
}

class MagnetData implements TorrentData {
  const MagnetData(this.magnet);

  @override
  final Uri magnet;
  @override
  bool get mayHoldKey => _hasKeyedAddress(magnet);
}

class TorrentFileData implements TorrentData {
  TorrentFileData._(
    this.bytes,
    this.magnet, {
    required this.hash,
    required this.name,
    required bool isPrivate,
  }) : mayHoldKey = isPrivate || _hasKeyedAddress(magnet);

  /// Кидає [FormatException], якщо це не торент-файл.
  factory TorrentFileData.parse(Uint8List bytes) {
    final reader = _Bencode(bytes);
    final root = reader.read();
    final span = reader.infoSpan;
    if (root is! Map || root['info'] is! Map || span == null) {
      throw const FormatException('Not a torrent');
    }
    final info = root['info'] as Map;
    if (!info.containsKey('pieces')) {
      throw const FormatException('BitTorrent v1 metadata is missing');
    }
    final trackers = {
      ?_text(root['announce']),
      if (root['announce-list'] case final List tiers)
        for (final tier in tiers)
          if (tier is List)
            for (final url in tier) ?_text(url),
    };
    final hash =
        '${sha1.convert(Uint8List.sublistView(bytes, span.$1, span.$2))}';
    final name = _text(info['name']);
    return TorrentFileData._(
      bytes,
      Uri.parse(
        [
          'magnet:?xt=urn:btih:$hash',
          if (name != null) 'dn=${Uri.encodeComponent(name)}',
          for (final url in trackers) 'tr=${Uri.encodeComponent(url)}',
        ].join('&'),
      ),
      hash: hash,
      name: name,
      isPrivate: info['private'] == 1,
    );
  }

  final Uint8List bytes;

  /// Номер торента: SHA-1 словника info.
  final String hash;

  /// Назва файлу або теки, яку дав автор роздачі.
  final String? name;
  @override
  final Uri magnet;
  @override
  final bool mayHoldKey;
}

String? _text(Object? value) =>
    value is Uint8List ? utf8.decode(value, allowMalformed: true) : null;

/// Мінімальний читач bencode. Запам'ятовує межі словника info для хешу.
class _Bencode {
  _Bencode(this._bytes);

  final Uint8List _bytes;
  int _at = 0;
  (int, int)? infoSpan;

  Object read([int depth = 0]) {
    if (depth > 32) throw const FormatException('Nesting is too deep');
    switch (_peek()) {
      case 0x69: // i
        _at++;
        return _int(0x65);
      case 0x6c: // l
        _at++;
        final list = <Object>[];
        while (_peek() != 0x65) {
          list.add(read(depth + 1));
        }
        _at++;
        return list;
      case 0x64: // d
        _at++;
        final map = <String, Object>{};
        while (_peek() != 0x65) {
          final key = latin1.decode(_string());
          final start = _at;
          map[key] = read(depth + 1);
          if (depth == 0 && key == 'info') infoSpan = (start, _at);
        }
        _at++;
        return map;
      default:
        return _string();
    }
  }

  int _peek() => _at < _bytes.length
      ? _bytes[_at]
      : throw const FormatException('Unexpected end');

  int _int(int terminator) {
    final end = _bytes.indexOf(terminator, _at);
    if (end < 0 || end - _at > 20) throw const FormatException('Bad number');
    final value = int.parse(latin1.decode(_bytes.sublist(_at, end)));
    _at = end + 1;
    return value;
  }

  Uint8List _string() {
    final length = _int(0x3a);
    if (length < 0 || _at + length > _bytes.length) {
      throw const FormatException('Bad string');
    }
    return Uint8List.sublistView(_bytes, _at, _at += length);
  }
}
