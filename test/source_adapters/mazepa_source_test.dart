import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/source_adapters/mazepa_source.dart';
import 'package:toloka_client/sources/release_source.dart';
import 'package:toloka_client/sources/site_client.dart';
import 'package:toloka_client/sources/site_gate.dart';
import 'package:toloka_client/storage/cookie_session.dart';
import 'package:toloka_client/torrent/torrent_data.dart';

import '../sources/fake_http.dart';

const guest =
    '<a href="login.php">Увійти</a>'
    '<a href="profile.php?mode=register" id="register_link">Реєстрація</a>';
const slug = 'topic-djuna-dune-2021-bdrip-1080p-ukr-eng-t=42.html';
const magnet =
    'magnet:?xt=urn:btih:b840a701b2c1003aa90cfd65d169935285e4e79e'
    '&tr=https%3A%2F%2Fmazepa.to%2Fbt%2Fannounce.php';

// Видачу бачать лише учасники, тому рядок відтворює стандартний шаблон
// TorrentPier; адреси тем і текст навігації — зі сторінок самого сайту.
const row =
    '<tr class="tCenter" id="tor_42"><td><img src="icon.gif"></td>'
    '<td><a class="gen" href="tracker.php?f=175">Новинки фільмів</a></td>'
    '<td><a class="genmed tLink" href="$slug"><b>Дюна / Dune (2021) '
    'BDRip 1<wbr>080p Ukr/Eng</b></a></td><td><a href="#">автор</a></td>'
    '<td><u>21807123456</u><a class="small tr-dl" href="dl.php?id=77">'
    '20.31&nbsp;GB</a></td>'
    '<td class="seedmed"><u>15</u><b>15</b></td><td class="leechmed"><b>7</b></td>'
    '<td>120</td><td><u>1766534400</u><p>00:00</p><p>24-Гру-25</p></td></tr>';

String results(String rows, {String nav = ''}) =>
    '<html><body><div class="nav">$nav</div>'
    '<table><tr><td><table id="tor-tbl"><tr><th>Форум</th></tr>$rows</table>'
    '</td></tr></table></body></html>';

// Розмітка сторінки теми з сайту.
const topicPage =
    '<div class="post_body"><div class="post_wrap">'
    '<var class="postImg postImgAligned img-right" title="https://a.test/p.jpg">'
    '</var><a href="#"><img src="./data/ratings/imdb.php?url=tt1"></a>'
    '<div class="sp-body" title="Скріншоти">'
    '<var class="postImg" title="https://a.test/1.th.png">&#10;</var>'
    '<a href="https://a.test/big/2.png"><var class="postImg" '
    'title="https://a.test/2.png">&#10;</var></a></div>'
    '<table><tr><td><a href="dl.php?id=77" class="seedmed"><p>'
    '<img src="./styles/images/icon_dn.gif"><a href="$magnet">'
    '<img src="./styles/images/magnet.png"></a></p></a></td></tr></table>'
    '</div></div><div class="post_body">'
    '<var class="postImg" title="https://a.test/reply.png"></var></div>';

const loginPage =
    '$guest<form action="login.php" method="post">'
    '<input type="hidden" name="redirect" value="index.php">'
    '<input type="text" name="login_username">'
    '<input type="password" name="login_password">'
    '<input type="checkbox" name="autologin" value="1">'
    '<input type="submit" name="login" value="Вхід"></form>';

Matcher failsWith(SourceStatus status) =>
    throwsA(isA<SourceException>().having((e) => e.status, 'status', status));

Release topic([String address = slug]) => Release(
  id: '42',
  source: 'mazepa',
  title: 'x',
  sourceUrl: mazepaBase.resolve(address),
);

MazepaSource source(dynamic dio, [String? cookies = '{"bb_data":"s"}']) =>
    MazepaSource(
      SiteClient(
        dio,
        CookieSession(MemoryStore(cookies)),
        mazepaBase,
        gate: SiteGate(gap: Duration.zero),
      ),
      pageGap: Duration.zero,
    );

void main() {
  test('розбирає рядок видачі', () {
    final release = parseMazepaSearch(results(row)).releases.single;
    expect(release.id, '42');
    expect(release.title, 'Дюна / Dune (2021) BDRip 1080p Ukr/Eng');
    expect('${release.sourceUrl}', 'https://www.mazepa.to/$slug');
    expect('${release.torrentUrl}', 'https://www.mazepa.to/dl.php?id=77');
    expect(release.quality, Quality.fullHd1080);
    expect(release.sizeBytes, 20310000000);
    expect(release.seeders, 15);
    expect(release.addedOn?.year, 2025);
    expect(release.kind, TitleKind.film);

    final series = row
        .replaceFirst('фільмів', 'серіалів')
        .replaceFirst('<u>1766534400</u>', '');
    final other = parseMazepaSearch(results(series)).releases.single;
    expect(other.kind, TitleKind.series);
    expect(other.addedOn, DateTime.utc(2025, 12, 24));
  });

  test('розрізняє порожню видачу, гостя й незнайому сторінку', () {
    expect(
      parseMazepaSearch(results('<tr><td>Нічого не знайдено</td></tr>'))
          .releases,
      isEmpty,
    );
    expect(
      () => parseMazepaSearch('$guest${results(row)}'),
      failsWith(SourceStatus.authRequired),
    );
    expect(
      () => parseMazepaSearch(results('')),
      failsWith(SourceStatus.parseError),
    );
  });

  test('шукає формою, а далі йде за посиланням «Наступ.»', () async {
    final (dio, seen) = fakeDio(
      (request) => reply(
        results(
          row,
          nav: request.method == 'POST'
              ? '<b>1</b> <a href="tracker.php?search_id=Ab&amp;start=50">2</a>'
                    ' <a href="tracker.php?search_id=Ab&amp;start=50">Наступ.</a>'
              : '<a href="tracker.php?search_id=Ab">Попер.</a> <b>2</b>',
        ),
      ),
    );
    final mazepa = source(dio);
    final query = SearchQuery(title: 'Дюна');
    final first = await mazepa.search(query, cancel: CancelSignal());
    expect(Uri.splitQueryString(seen[0].body), {
      'max': '1',
      'to': '1',
      'nm': 'Дюна',
    });
    final second = await mazepa.search(
      query,
      cursor: first.nextCursor,
      cancel: CancelSignal(),
    );
    expect(seen[1].method, 'GET');
    expect(
      '${seen[1].uri}',
      'https://www.mazepa.to/tracker.php?search_id=Ab&start=50',
    );
    expect(second.nextCursor, isNull);
  });

  test('без входу сайт переспрямовує, це authRequired', () async {
    final (dio, _) = fakeDio(
      (_) => reply(
        '',
        status: 302,
        headers: {
          'location': ['https://mazepa.to:443/login.php?redirect=/tracker.php'],
        },
      ),
    );
    await expectLater(
      source(dio).latest(cancel: CancelSignal()),
      failsWith(SourceStatus.authRequired),
    );
  });

  test('вхід заповнює форму сайту й лишає тільки cookies', () async {
    final store = MemoryStore();
    final (dio, seen) = fakeDio((request) {
      if (request.uri.path == '/tracker.php') return reply(results(row));
      return request.method == 'GET'
          ? reply(loginPage)
          : reply(
              '',
              status: 302,
              headers: {
                'set-cookie': ['bb_data=new; path=/; httponly'],
              },
            );
    });
    await MazepaSource(
      SiteClient(
        dio,
        CookieSession(store),
        mazepaBase,
        gate: SiteGate(gap: Duration.zero),
      ),
    ).login('я', 'p&ss');
    expect(Uri.splitQueryString(seen[1].body), {
      'redirect': 'index.php',
      'login_username': 'я',
      'login_password': 'p&ss',
      'autologin': '1',
      'login': 'Вхід',
    });
    expect(store.value, '{"bb_data":"new"}');
  });

  test('код із картинки зупиняє вхід', () {
    expect(
      () => mazepaLoginForm(
        loginPage.replaceFirst(
          '</form>',
          '<input type="text" name="cap_code"></form>',
        ),
        'a',
        'b',
      ),
      failsWith(SourceStatus.blocked),
    );
  });

  test('постер і скріншоти — зображення першого повідомлення', () {
    final images = parseMazepaTopic(topicPage);
    expect('${images.artwork.poster}', 'https://a.test/p.jpg');
    expect(
      [for (final s in images.screenshots) ('${s.thumbnail}', '${s.full}')],
      [
        ('https://a.test/1.th.png', 'https://a.test/1.th.png'),
        ('https://a.test/2.png', 'https://a.test/big/2.png'),
      ],
    );
    expect(parseMazepaTopic('<p>x</p>').artwork, noArtwork);
  });

  test('magnet береться з теми, зокрема за короткою адресою', () async {
    final (dio, seen) = fakeDio(
      (request) => request.uri.path == '/viewtopic.php'
          ? reply(
              '',
              status: 302,
              headers: {
                'location': ['https://mazepa.to:443/$slug'],
              },
            )
          : reply(topicPage),
    );
    final data = await source(dio)
        .loadTorrent(topic('viewtopic.php?t=42'), cancel: CancelSignal());
    expect('${data.magnet}', magnet);
    // Адреса трекера без ключа попередження не потребує.
    expect(data.mayHoldKey, isFalse);
    expect(MagnetData(Uri.parse('$magnet%3Fuk%3Dsecret')).mayHoldKey, isTrue);
    expect('${seen.last.uri}', 'https://www.mazepa.to/$slug');
  });
}
