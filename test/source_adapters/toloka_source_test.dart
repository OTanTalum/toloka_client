import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/sources/release_source.dart';
import 'package:toloka_client/sources/site_client.dart';
import 'package:toloka_client/sources/site_gate.dart';
import 'package:toloka_client/source_adapters/toloka_source.dart';
import 'package:toloka_client/storage/cookie_session.dart';
import 'package:toloka_client/torrent/torrent_data.dart';

import '../sources/fake_http.dart';

const logout = '<a href="/login.php?logout=true&sid=1">Вихід [ me ]</a>';
const guest = '<a href="/login.php">Вхід</a>';

// Заголовки колонок узято зі сторінки tracker.php.
const columns = [
  '',
  'Розділ',
  'Тема',
  'Автор',
  'Статус перевірки',
  'Завантажити торрент',
  'Розмір',
  'Статус',
  'Завантажено',
  'Роздають',
  'Завантажують',
  'Відповіді',
  'Написане',
];

String searchPage(String rows, {String auth = logout, String nav = ''}) =>
    '<html><body>$auth<table>'
    '<tr>${columns.map((c) => '<th title="$c">x</th>').join()}</tr>'
    '$rows</table><span class="navigation">$nav</span></body></html>';

const row =
    '<tr><td></td><td><a class="gen" href="f16">Фільми</a></td>'
    '<td><a class="genmed" href="t42"><b>Дюна / Dune (2021) 1080p Ukr</b></a></td>'
    '<td><a href="u1">user</a></td><td></td>'
    '<td><a href="download.php?id=777">[T]</a></td><td>14.2 GB</td><td></td>'
    '<td>100</td><td><span><b>12</b></span></td><td>3</td><td>5</td>'
    '<td>2026-12-10</td></tr>';

Matcher failsWith(SourceStatus status) =>
    throwsA(isA<SourceException>().having((e) => e.status, 'status', status));

Release topic(String id) => Release(
  id: id,
  source: 'toloka',
  title: 'x',
  sourceUrl: Uri.parse('https://toloka.to/t$id'),
);

TolokaSource source(dynamic dio, [String? cookies = '{"toloka_sid":"s"}']) =>
    TolokaSource(
      SiteClient(
        dio,
        CookieSession(MemoryStore(cookies)),
        tolokaBase,
        gate: SiteGate(gap: Duration.zero),
      ),
      pageGap: Duration.zero,
    );

void main() {
  test('розбирає рядок пошуку за заголовками колонок', () {
    final page = parseTolokaSearch(
      searchPage(
        row,
        nav: '<b>1</b> <a href="tracker.php?nm=a&start=50">2</a>',
      ),
    );
    final release = page.releases.single;
    expect(release.id, '42');
    expect(release.title, 'Дюна / Dune (2021) 1080p Ukr');
    expect(release.year, 2021);
    expect(release.quality, Quality.fullHd1080);
    expect(release.sizeBytes, 14200000000);
    expect(release.seeders, 12);
    expect(release.addedOn, DateTime.utc(2026, 12, 10));
    expect(release.kind, TitleKind.film);
    expect(
      parseTolokaSearch(searchPage(row.replaceFirst('Фільми', 'Серіали')))
          .releases
          .single
          .kind,
      TitleKind.series,
    );
    expect('${release.torrentUrl}', 'https://toloka.to/download.php?id=777');
    expect(page.nextCursor, '50');
  });

  test('розрізняє порожню видачу, гостя й незнайому сторінку', () {
    final empty = searchPage('<tr><td>За пошуком нічого не знайдено</td></tr>');
    expect(parseTolokaSearch(empty).releases, isEmpty);
    expect(
      () => parseTolokaSearch(searchPage(row, auth: guest)),
      failsWith(SourceStatus.authRequired),
    );
    expect(
      () => parseTolokaSearch(searchPage('')),
      failsWith(SourceStatus.parseError),
    );
    expect(
      () => parseTolokaSearch(
        searchPage(row, auth: '<a href="/t32">Вихід (2020)</a>$guest'),
      ),
      failsWith(SourceStatus.authRequired),
    );
  });

  test('бере перше зображення першого посту без оформлення', () {
    const page =
        '<table><tr><td><img src="images/avatars/1.jpg"></td>'
        '<td><span class="postbody">a <img src="images/smiles/x.gif"></span>'
        '<div><img src="//thumb.hurtom.com/image/a.test/p.png"></div></td></tr>'
        '<tr><td><span class="postbody"><img src="https://b.test/2.png"></span>'
        '</td></tr></table>';
    expect(
      '${parseTolokaPost(page).artwork.poster}',
      'https://thumb.hurtom.com/image/a.test/p.png',
    );
    expect(
      parseTolokaPost('<span class="postbody">текст</span>').artwork,
      noArtwork,
    );
  });

  test('скріншоти — зображення після постера без рейтингів і оформлення', () {
    final post = parseTolokaPost(
      '<table><tr><td><span class="postbody"><img src="https://a.test/p.jpg">'
      '<img src="https://a.test/imdb/7.png"><img src="/images/x.png">'
      '<a href="https://a.test/big/1.png"><img src="https://a.test/1.jpg"></a>'
      '<a href="https://host.test/view/2"><img src="https://a.test/2.jpg"></a>'
      '<img src="https://a.test/2.jpg"><img src="https://a.test/s.png" width="20">'
      '</span></td></tr><tr><td><span class="postbody">'
      '<img src="https://a.test/reply.jpg"></span></td></tr></table>',
    );
    expect('${post.artwork.poster}', 'https://a.test/p.jpg');
    expect('${post.artwork.wide}', 'https://a.test/big/1.png');
    expect(
      [for (final s in post.screenshots) ('${s.thumbnail}', '${s.full}')],
      [
        ('https://a.test/1.jpg', 'https://a.test/big/1.png'),
        ('https://a.test/2.jpg', 'https://a.test/2.jpg'),
      ],
    );
  });

  test('вхід надсилає форму й лишає тільки cookies', () async {
    final store = MemoryStore();
    final (dio, seen) = fakeDio((request) {
      if (request.uri.path == '/tracker.php') return reply(searchPage(''));
      return reply(
        guest,
        status: request.method == 'POST' ? 302 : 200,
        headers: {
          'set-cookie': [
            request.method == 'POST'
                ? 'toloka_sid=new; path=/; secure; httponly'
                : 'toloka_sid=old; path=/',
            'toloka_tmp=x; Max-Age=-5; path=/',
          ],
        },
      );
    });
    await TolokaSource(
      SiteClient(
        dio,
        CookieSession(store),
        tolokaBase,
        gate: SiteGate(gap: Duration.zero),
      ),
    ).login('я', 'p&ss');
    expect(seen.map((r) => r.method), ['GET', 'POST', 'GET']);
    expect('${seen[1].uri}', 'https://toloka.to/login.php');
    expect(Uri.splitQueryString(seen[1].body)['password'], 'p&ss');
    expect(Uri.splitQueryString(seen[1].body)['username'], 'я');
    expect(seen[2].headers['Cookie'], 'toloka_sid=new');
    expect(store.value, '{"toloka_sid":"new"}');
  });

  test('хибний пароль дає authRequired', () async {
    final (dio, _) = fakeDio(
      (_) => reply(
        searchPage('', auth: guest),
        headers: {
          'set-cookie': ['toloka_sid=a; path=/'],
        },
      ),
    );
    await expectLater(
      source(dio, null).login('a', 'b'),
      failsWith(SourceStatus.authRequired),
    );
  });

  test('торент береться за посиланням або зі сторінки теми', () async {
    final (dio, seen) = fakeDio(
      (request) => request.uri.path == '/download.php'
          ? reply(sampleTorrent())
          : reply('$logout<a href="download.php?id=9">x</a>'),
    );
    final data = await source(dio)
        .loadTorrent(topic('5'), cancel: CancelSignal());
    expect(data, isA<TorrentFileData>());
    expect(seen.map((r) => r.uri.path), ['/t5', '/download.php']);

    final (loginDio, _) = fakeDio((_) => reply('<html>login</html>'));
    await expectLater(
      source(loginDio).loadTorrent(
        parseTolokaSearch(searchPage(row)).releases.single,
        cancel: CancelSignal(),
      ),
      failsWith(SourceStatus.parseError),
    );
  });

  test('постер кешується, а після 429 запити зупиняються', () async {
    var status = 200;
    final (dio, seen) = fakeDio(
      (_) => reply(
        '<td><span class="postbody"><img src="https://a.test/1.png"></span></td>',
        status: status,
      ),
    );
    final toloka = source(dio);
    Future<Uri?> preview(String id) async =>
        (await toloka.findArtwork(topic(id), cancel: CancelSignal())).poster;

    expect(await preview('1'), isNotNull);
    expect(await preview('1'), isNotNull);
    // Скріншоти беруться з тієї самої сторінки.
    expect(
      await toloka.findScreenshots(topic('1'), cancel: CancelSignal()),
      isEmpty,
    );
    expect(seen, hasLength(1));

    await expectLater(
      toloka.findArtwork(topic('2'), cancel: CancelSignal()..cancel()),
      failsWith(SourceStatus.failed),
    );
    expect(seen, hasLength(1));

    status = 429;
    await expectLater(preview('3'), failsWith(SourceStatus.rateLimited));
    await expectLater(preview('4'), failsWith(SourceStatus.rateLimited));
    expect(seen, hasLength(2));
  });
}
