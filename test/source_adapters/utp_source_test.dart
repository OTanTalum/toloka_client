import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/sources/release_source.dart';
import 'package:toloka_client/sources/site_client.dart';
import 'package:toloka_client/sources/site_gate.dart';
import 'package:toloka_client/source_adapters/utp_source.dart';
import 'package:toloka_client/storage/cookie_session.dart';
import 'package:toloka_client/torrent/torrent_data.dart';

import '../sources/fake_http.dart';

// Скорочений рядок шаблону components/torrent/row.blade.php з UNIT3D.
String row(
  String id, {
  String poster = '',
  String magnet = '',
  String category = 'Фільми',
}) =>
    '''
<tr data-torrent-id="$id"><td><a href="/torrents/similar/1.2">
<img src="$poster" class="torrent-search--list__poster-img"></a></td>
<td class="torrent-search--list__category"><i title="$category"></i></td>
<td><span class="torrent-search--list__resolution"> 1080p </span></td>
<td><a class="torrent-search--list__name" href="https://utp.to/torrents/$id">
  The Fountain  2006 BDRip Ukr </a></td>
<td><a href="https://utp.to/torrents/download/$id">d</a>$magnet</td>
<td class="torrent-search--list__size"><span>1.5&nbsp;GiB</span></td>
<td class="torrent-search--list__seeders"><a> 0 </a></td>
<td><time datetime="2026-12-10 12:00:00">тиждень тому</time></td></tr>''';

String list(String rows) => '<table class="data-table">$rows</table>';
const loginPage =
    '<form><input name="_token" value="csrf"><input type="password"></form>';

Matcher failsWith(SourceStatus status) =>
    throwsA(isA<SourceException>().having((e) => e.status, 'status', status));

UtpSource source(Dio dio, [MemoryStore? store]) => UtpSource(
  SiteClient(
    dio,
    CookieSession(store ?? MemoryStore('{"laravel_session":"s"}')),
    utpBase,
    gate: SiteGate(gap: Duration.zero),
  ),
  pageGap: Duration.zero,
);

void main() {
  test('розбирає рядок списку', () {
    final [first, second] = parseUtpSearch(
      list(
        row('42', poster: 'https://image.tmdb.org/t/p/w92/a.jpg') +
            row(
              '43',
              poster: 'https://via.placeholder.com/90x135',
            ),
      ),
    ).releases;
    expect(first.title, 'The Fountain 2006 BDRip Ukr');
    expect(first.year, 2006);
    expect(first.quality, Quality.fullHd1080);
    expect(first.ukrainian, Ukrainian.audio);
    expect(first.sizeBytes, 1610612736);
    expect(first.seeders, 0);
    expect(first.addedOn, DateTime.utc(2026, 12, 10));
    expect('${first.sourceUrl}', 'https://utp.to/torrents/42');
    expect('${first.previewUrl}', 'https://image.tmdb.org/t/p/w92/a.jpg');
    expect(first.titleId, 'utp:1.2');
    expect(second.previewUrl, isNull);
  });

  test('серіал видно з категорії', () {
    final [film, series, mixed] = parseUtpSearch(
      list(
        row('1') +
            row('2', category: 'Серіали') +
            row('3', category: 'Фільми та серіали'),
      ),
    ).releases;
    expect(film.kind, TitleKind.film);
    expect(series.kind, TitleKind.series);
    expect(mixed.kind, TitleKind.film);
  });

  test('зображення сторінки: шапка TMDB, без неї — опис', () {
    const description =
        '<div class="panel__body bbcode-rendered">'
        '<img src="https://a.test/1.jpg"><img src="https://a.test/2.jpg"></div>';
    final full = parseUtpImages(
      '<img class="meta__backdrop" src="https://image.tmdb.org/t/p/w1280/b.jpg">'
      '<img class="meta__poster" src="https://image.tmdb.org/t/p/w500/p.jpg">'
      '$description',
    );
    expect('${full.artwork.poster}', 'https://image.tmdb.org/t/p/w500/p.jpg');
    expect('${full.artwork.wide}', 'https://image.tmdb.org/t/p/w1280/b.jpg');
    final plain = parseUtpImages(
      '<img class="meta__poster" src="https://via.placeholder.com/400x600">'
      '$description',
    );
    expect('${plain.artwork.poster}', 'https://a.test/1.jpg');
    expect('${plain.artwork.wide}', 'https://a.test/2.jpg');
    expect(plain.screenshots, hasLength(2));
    expect(parseUtpImages('').artwork, noArtwork);
  });

  test('розрізняє порожній список, вхід і незнайому сторінку', () {
    expect(parseUtpSearch(list('')).releases, isEmpty);
    expect(
      () => parseUtpSearch(loginPage),
      failsWith(SourceStatus.authRequired),
    );
    expect(
      () => parseUtpSearch('<p>?</p>'),
      failsWith(SourceStatus.parseError),
    );
  });

  test('кнопка «Далі» веде на сторінку після поточної', () async {
    final body =
        '${list(row('42'))}<nav class="pagination">'
        '<button rel="next">Далі</button></nav>';
    final (dio, seen) = fakeDio((_) => reply(body));
    Future<String?> next(String? cursor) async => (await source(dio).search(
      SearchQuery(title: 'a'),
      cursor: cursor,
      cancel: CancelSignal(),
    )).nextCursor;
    expect(await next(null), '2');
    expect(await next('2'), '3');
    expect(seen.last.uri.queryParameters['page'], '2');
  });

  test('вхід передає CSRF-токен і зберігає лише cookies', () async {
    final store = MemoryStore();
    final (dio, seen) = fakeDio(
      (r) => switch ((r.method, r.uri.path)) {
        ('GET', '/login') => reply(
          loginPage,
          headers: {
            'set-cookie': ['laravel_session=a; Max-Age=7200'],
          },
        ),
        ('POST', _) => reply(
          '',
          status: 302,
          headers: {
            'location': ['https://utp.to'],
            'set-cookie': ['laravel_session=b', 'remember_web=r'],
          },
        ),
        _ => reply(list('')),
      },
    );
    await source(dio, store).login('me', 'p&ss');
    expect(seen.map((r) => r.uri.path), ['/login', '/login', '/torrents']);
    expect(Uri.splitQueryString(seen[1].body), {
      '_token': 'csrf',
      'username': 'me',
      'password': 'p&ss',
      'remember': 'on',
    });
    expect(seen[1].headers['Cookie'], 'laravel_session=a');
    expect(store.value, '{"laravel_session":"b","remember_web":"r"}');
  });

  test('хибний пароль і 2FA мають різні статуси', () async {
    Future<void> login(String location) {
      final (dio, _) = fakeDio(
        (r) => r.uri.path == '/login' && r.method == 'GET'
            ? reply(
                loginPage,
                headers: {
                  'set-cookie': ['laravel_session=a'],
                },
              )
            : reply(
                '',
                status: 302,
                headers: {
                  'location': [location],
                },
              ),
      );
      return source(dio, MemoryStore()).login('a', 'b');
    }

    await expectLater(
      login('https://utp.to/login'),
      failsWith(SourceStatus.authRequired),
    );
    await expectLater(
      login('https://utp.to/two-factor-challenge'),
      failsWith(SourceStatus.twoFactor),
    );
  });

  test('торент завантажується із сесією, помилки мають статуси', () async {
    final (dio, seen) = fakeDio((_) => reply(sampleTorrent()));
    // Приватний торент за magnet не відкрити, тож він має лишитися осторонь.
    const magnet = '<a href="magnet:?xt=urn:btih:abc">m</a>';
    final release = parseUtpSearch(
      list(row('42', magnet: magnet)),
    ).releases.single;
    expect(
      await source(dio).loadTorrent(release, cancel: CancelSignal()),
      isA<TorrentFileData>(),
    );
    expect('${seen.single.uri}', 'https://utp.to/torrents/download/42');
    expect(seen.single.headers['Cookie'], 'laravel_session=s');

    for (final (code, status) in [
      (429, SourceStatus.rateLimited),
      (403, SourceStatus.blocked),
      (500, SourceStatus.failed),
    ]) {
      final (failing, _) = fakeDio((_) => reply('', status: code));
      await expectLater(source(failing).verify(), failsWith(status));
    }
    final (unused, requests) = fakeDio((_) => reply(''));
    await expectLater(
      source(unused, MemoryStore()).verify(),
      failsWith(SourceStatus.authRequired),
    );
    expect(requests, isEmpty);
  });

  test('новинки запитуються без назви, від найновіших', () async {
    final (dio, seen) = fakeDio((_) => reply(list(row('42'))));
    final page = await source(dio).latest(cancel: CancelSignal());
    expect(page.releases.single.id, '42');
    final query = seen.single.uri.queryParameters;
    expect(query.containsKey('name'), isFalse);
    expect(query['sortField'], 'created_at');
    expect(query['sortDirection'], 'desc');
  });

  test('скріншоти беруться з опису, а не з коментарів', () async {
    const comment =
        '<div class="comment__content bbcode-rendered">'
        '<img src="https://a.test/c.jpg"></div>';
    const description =
        '<div class="panel__body bbcode-rendered"><details>'
        '<a href="https://a.test/full.png"><img src="https://a.test/1.jpg"></a>'
        '</details><img src="https://utp.to/img/own.png"></div>';
    expect(
      [
        for (final s in parseUtpImages('$description$comment').screenshots)
          ('${s.thumbnail}', '${s.full}'),
      ],
      [('https://a.test/1.jpg', 'https://a.test/full.png')],
    );
    expect(parseUtpImages(comment).screenshots, isEmpty);
    // Збій сторінки не має ламати екран фільму.
    final (dio, _) = fakeDio((_) => reply('', status: 500));
    final [release] = parseUtpSearch(list(row('42'))).releases;
    expect(
      await source(dio).findScreenshots(release, cancel: CancelSignal()),
      isEmpty,
    );
  });
}
