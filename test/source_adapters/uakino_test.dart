import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/source_adapters/uakino_source.dart';

void main() {
  final page = Uri.parse('https://uakino.best/filmy/genre/123-title/download.html');

  test('UAKino only follows local title results', () {
    expect(uaKinoPages('''
      <div id="dle-content">
        <a class="movie-title" href="/filmy/genre/123-title.html">Title</a>
        <a class="movie-title" href="//other.test/456-wrong.html">Other</a>
      </div>'''), {page});
    expect(uaKinoId('https://uakino.best/download/456/torrent/'), '456');
    expect(uaKinoId('https://uakino.best.other.test/download/456/torrent/'), isNull);
    expect(uaKinoId('https://uakino.best/download/456/movie/'), isNull);
  });

  test('UAKino only reads torrent links and maps sizes and seeds', () {
    final rows = uaKinoRows('''
      <tr><th>Title (2020) 1080p</th><th>2.02 GB</th><th>4</th><th>0</th>
        <th><a href="/download/456/torrent/">Скачати</a></th></tr>
      <tr><td>Other</td><td><a href="/online/">Дивитися</a></td></tr>
    ''', page);
    expect(rows.single.id, '456');
    expect(rows.single.seeders, 4);
    expect(rows.single.sizeBytes, 2020000000);
    expect(rows.single.sourceUrl, page);
  });

  test('Only the torrent table endpoint is used for dynamic results', () {
    const body = """url: '/engine/ajax/toloka.php', data: {id: 123, title: 'Title'}""";
    final request = uaKinoTableRequest(body, page)!;
    expect(request.url.host, 'uakino.best');
    expect(request.form, {'id': '123', 'title': 'Title'});
    expect(uaKinoTableRequest('<script>other()</script>', page), isNull);
  });
}
