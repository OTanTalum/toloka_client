#!/usr/bin/env python3
"""Складає список учасників кінонагород із номерами TMDB.

  TMDB_API_KEY=… python3 tool/awards.py assets/awards.json

Файл доповнюється на місці. Основа — відкриті набори film-awards-db (CC0,
github.com/fluzao/film-awards-db) та oscar_data (BSD-2-Clause,
github.com/DLu/oscar_data). Останні два роки кожної події звіряються зі
статтями англійської Вікіпедії: якщо набір відстав, дані беруться звідти.
Еммі є лише у Вікіпедії. Якщо джерело не відповіло або дало підозріло мало,
лишається попереднє. Звіт друкується у форматі Markdown.

Формат: {"updated": день, "events": {подія: {рік: [[номер TMDB, нагороди,
номінації, 1 для серіалу], …]}}}. На фестивалі нагорода — лише головний приз,
а «номінації» — участь у конкурсі та решта призів.
"""

import collections
import concurrent.futures
import csv
import datetime
import html.parser
import io
import json
import os
import pathlib
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

RAW = 'https://raw.githubusercontent.com/'
AWARDS = RAW + 'fluzao/film-awards-db/main/data/awards-db.csv'
OSCARS = RAW + 'DLu/oscar_data/main/oscars.csv'

CEREMONIES = {
    'Golden Globes': 'globes',
    'BAFTA': 'bafta',
    'European Film Awards': 'european',
    'César': 'cesar',
}
FESTIVALS = {
    'Cannes': ('cannes', {"Palme d'Or", 'Grand Prix du Festival International du Film'}),
    'Venice': ('venice', {'Golden Lion'}),
    'Berlin': ('berlin', {'Golden Bear'}),
}
FESTIVAL_EVENTS = {event for event, _ in FESTIVALS.values()}
# Перші церемонії Оскара відбувалися не раз на рік.
EARLY_OSCARS = {1: 1929, 2: 1930, 3: 1930, 4: 1931, 5: 1932}

# Стаття Вікіпедії: назва й рік, від якого рахується номер.
PAGES = {
    'oscars': ('{} Academy Awards', 1928),
    'globes': ('{} Golden Globe Awards', 1943),
    'bafta': ('{} British Academy Film Awards', 1947),
    'european': ('{} European Film Awards', 1988),
    'cesar': ('{} César Awards', 1975),
    'emmy': ('{} Primetime Emmy Awards', 1948),
    'cannes': ('{} Cannes Film Festival', None),
    'venice': ('{} Venice International Film Festival', 1943),
    'berlin': ('{} Berlin International Film Festival', 1950),
}
FIRST_EMMY = 2010
# Рік, за який відомо лише кілька фільмів, показувати нема сенсу.
FEWEST = 5


def fetch(url, patience=5):
    request = urllib.request.Request(url, headers={'User-Agent': 'awards-list/1.0'})
    for attempt in range(patience):
        try:
            with urllib.request.urlopen(request, timeout=90) as response:
                return response.read().decode('utf-8-sig')
        except (urllib.error.URLError, TimeoutError) as error:
            code = getattr(error, 'code', 0)
            if code in (401, 404) or attempt == patience - 1:
                raise
            wait = error.headers.get('retry-after') if code == 429 else None
            time.sleep(min(int(wait) + 1, 120) if wait and wait.isdigit() else 2 * (attempt + 1))


def find(imdb):
    """Номер IMDb → (номер TMDB, чи серіал) або None."""
    key = os.environ['TMDB_API_KEY']
    try:
        found = json.loads(
            fetch(f'https://api.themoviedb.org/3/find/{imdb}?external_source=imdb_id&api_key={key}')
        )
    except urllib.error.HTTPError as error:
        # Повний текст помилки містить адресу з ключем.
        raise RuntimeError(f'TMDB: {error.code}') from None
    for field, series in (('movie_results', 0), ('tv_results', 1)):
        if found.get(field):
            return found[field][0]['id'], series
    return None


def years_table():
    """рік → (номер, серіал) → [нагороди, номінації]"""
    return collections.defaultdict(lambda: collections.defaultdict(lambda: [0, 0]))


def add(years, year, film, won):
    count = years[year][film]
    count[0] += won
    count[1] += 1


def ranked(works):
    return [
        [id, won, total] + ([1] if series else [])
        for (id, series), (won, total) in sorted(
            works.items(), key=lambda work: (-work[1][0], -work[1][1], work[0])
        )
    ]


def film_awards():
    events = collections.defaultdict(years_table)
    for row in csv.DictReader(io.StringIO(fetch(AWARDS))):
        if row['tmdb_tv']:
            film = (int(row['tmdb_tv']), 1)
        elif row['tmdb']:
            film = (int(row['tmdb']), 0)
        else:
            continue
        award, year = row['award'], int(row['ceremony_year'])
        won = row['result'] == 'won'
        if award in FESTIVALS:
            event, top = FESTIVALS[award]
            if row['scope'] == 'main' and row['section'] == 'In Competition':
                add(events[event], year, film, won and row['category'] in top)
        elif award in CEREMONIES and (
            row['scope'] == 'main' or (award == 'Golden Globes' and row['scope'] == 'television')
        ):
            add(events[CEREMONIES[award]], year, film, won)
    return events


def oscars():
    rows = [
        (int(row['Ceremony']), imdb, row['Winner'] == 'True')
        for row in csv.DictReader(io.StringIO(fetch(OSCARS)), delimiter='\t')
        if row['Class'] not in ('SciTech', 'Special')
        for imdb in set(row['FilmId'].split('|'))
        if imdb.startswith('tt')
    ]
    ids = sorted({imdb for _, imdb, _ in rows})
    with concurrent.futures.ThreadPoolExecutor(12) as pool:
        films = dict(zip(ids, pool.map(find, ids)))
    years = years_table()
    for number, imdb, won in rows:
        if films[imdb]:
            add(years, EARLY_OSCARS.get(number, 1928 + number), films[imdb], won)
    return {'oscars': years}


def ordinal(n):
    if n % 100 in (11, 12, 13):
        return f'{n}th'
    return f"{n}{ {1: 'st', 2: 'nd', 3: 'rd'}.get(n % 10, 'th') }"


def page_name(event, year):
    name, start = PAGES[event]
    return name.format(year if start is None else ordinal(year - start))


def wiki(**parameters):
    parameters |= {'format': 'json', 'formatversion': 2, 'redirects': 1}
    url = 'https://en.wikipedia.org/w/api.php?' + urllib.parse.urlencode(parameters)
    return json.loads(fetch(url, patience=40))


def find_section(sections, festival):
    """Номер розділу з учасниками або None."""
    named = [(s['index'], s['toclevel'], re.sub('<[^>]*>', '', s['line']).strip()) for s in sections]
    if not festival:
        wanted = re.compile(r'(winners and )?nominees\b|winners and nominations\b', re.I)
        return next((index for index, _, name in named if wanted.match(name)), None)
    # «Main Competition» є також серед журі та нагород.
    official = False
    for index, level, name in named:
        if level == 1:
            official = bool(re.match(r'official (selection|section|program)', name, re.I))
        elif official and re.match(r'(in|main|official) competition\b', name, re.I):
            return index
    return None


class Works(html.parser.HTMLParser):
    """Назви творів у таблицях стоять курсивом, переможці — жирним."""

    def __init__(self):
        super().__init__()
        self.stack = []
        self.tables = []  # [(назва, стаття або None, чи жирна)], лише зовнішні
        self.skip = set()
        self.name = None
        self.header = None

    def handle_starttag(self, tag, attributes):
        if tag in ('br', 'img', 'hr', 'input', 'link', 'meta', 'wbr', 'col'):
            return
        attributes = dict(attributes)
        if tag == 'table' and 'table' not in self.stack:
            self.tables.append([])
        self.stack.append(tag)
        if 'table' not in self.stack:
            return
        if tag == 'th':
            self.header = ''
        if tag == 'i' and self.name is None:
            self.name = ['', None, 'b' in self.stack]
        if self.name is not None:
            if tag == 'b':
                self.name[2] = True
            # Решта посилань — неіснуючі статті та інші вікі.
            if tag == 'a' and (attributes.get('href') or '').startswith('/wiki/'):
                self.name[1] = self.name[1] or attributes.get('title')

    def handle_endtag(self, tag):
        if tag not in self.stack:
            return
        while self.stack.pop() != tag:
            pass
        if tag == 'i' and 'i' not in self.stack and self.name is not None:
            self.tables[-1].append(tuple(self.name))
            self.name = None
        if tag == 'th' and self.header is not None:
            # Підсумок «скільки номінацій має фільм» повторює основну таблицю.
            if re.fullmatch(r'(nominations?|awards?|wins?)', self.header.strip(), re.I):
                self.skip.add(len(self.tables) - 1)
            self.header = None

    def handle_data(self, data):
        if self.name is not None:
            self.name[0] += data
        if self.header is not None:
            self.header += data


def parse_works(text):
    """стаття → [нагороди, номінації]"""
    parser = Works()
    parser.feed(text)
    names = [
        name for i, table in enumerate(parser.tables) if i not in parser.skip for name in table
    ]
    # Двічі в тій самій категорії посилання ставлять лише на першу назву.
    articles = {text.strip(): article for text, article, _ in names if article}
    works = collections.defaultdict(lambda: [0, 0])
    for text, article, bold in names:
        article = article or articles.get(text.strip())
        if article:
            works[article][0] += bold
            works[article][1] += 1
    return works


def wiki_items(articles):
    """стаття → номер у Wikidata"""
    items = {}
    for i in range(0, len(articles), 50):
        query = wiki(
            action='query', prop='pageprops', ppprop='wikibase_item', titles='|'.join(articles[i : i + 50])
        )['query']
        known = {p['title']: p['pageprops']['wikibase_item'] for p in query['pages'] if 'pageprops' in p}
        moved = {m['from']: m['to'] for m in query.get('normalized', []) + query.get('redirects', [])}
        for article in articles[i : i + 50]:
            title = article
            for _ in range(3):
                title = moved.get(title, title)
            if title in known:
                items[article] = known[title]
    return items


def tmdb_numbers(items):
    """номер у Wikidata → (номер TMDB, чи серіал)"""
    if not items:
        return {}
    # P4947 — фільм у TMDB, P4983 — серіал.
    query = (
        f"SELECT ?i ?m ?s WHERE{{VALUES ?i{{{' '.join('wd:' + i for i in sorted(items))}}}"
        '{?i wdt:P4947 ?m}UNION{?i wdt:P4983 ?s}}'
    )
    url = 'https://query.wikidata.org/sparql?' + urllib.parse.urlencode({'query': query, 'format': 'json'})
    numbers = {}
    for row in json.loads(fetch(url))['results']['bindings']:
        item = row['i']['value'].rsplit('/', 1)[-1]
        value = row.get('m') or row['s']
        if value['value'].isdigit():
            numbers.setdefault(item, (int(value['value']), int('m' not in row)))
    return numbers


def from_wikipedia(event, year):
    """Учасники за статтею; порожньо, якщо її чи розділу ще немає."""
    page = page_name(event, year)
    found = wiki(action='parse', page=page, prop='sections')
    if 'parse' not in found:
        if found.get('error', {}).get('code') == 'missingtitle':
            return []
        raise RuntimeError(f'Вікіпедія: {found}')
    section = find_section(found['parse']['sections'], event in FESTIVAL_EVENTS)
    if section is None:
        return []
    text = wiki(action='parse', page=page, section=section, prop='text', disabletoc=1)['parse']['text']
    works = parse_works(text)
    items = wiki_items(list(works))
    numbers = tmdb_numbers(set(items.values()))
    films = collections.defaultdict(lambda: [0, 0])
    for article, (won, total) in works.items():
        film = numbers.get(items.get(article))
        # Люди, пісні й книжки не мають номера в TMDB.
        if film and (event == 'globes' or film[1] == (event == 'emmy')):
            films[film][0] += won
            films[film][1] += total
    return ranked(films)


def wins(entries):
    return sum(entry[1] for entry in entries)


def choose(ours, theirs):
    """Чи кращі дані Вікіпедії [theirs] за набір [ours]."""
    if len(theirs) < FEWEST:
        return False
    if len(ours) < FEWEST:
        return True
    if wins(theirs) and not wins(ours):
        return True
    return wins(theirs) >= wins(ours) and len(theirs) > 1.3 * len(ours)


def shrunk(before, after):
    """Чи зникло підозріло багато: таке не публікується."""
    return len(after) < 0.8 * len(before) or (wins(before) and not wins(after))


def compare(ours, theirs):
    films = {(e[0], len(e) > 3) for e in ours}
    others = {(e[0], len(e) > 3) for e in theirs}
    share = round(100 * len(films & others) / max(len(films | others), 1))
    same = bool(ours and theirs and ours[0][0] == theirs[0][0])
    return f"збіг {share}%, перше місце {'те саме' if same else 'ІНШЕ'}"


def update(before, sources, read_wiki, today):
    """Новий вміст і рядки звіту. Без мережі, тож перевіряється тестами."""
    events = {event: dict(years) for event, years in before.items()}
    report = []

    def put(event, year, entries, origin):
        if len(entries) < FEWEST:
            return
        years = events.setdefault(event, {})
        old = years.get(str(year), [])
        if old and shrunk(old, entries):
            report.append(f'- ⚠️ {event} {year}: {origin} дає {len(entries)} замість {len(old)}, лишаю старе')
            return
        if old != entries:
            report.append(f'- {event} {year}: {len(old)} → {len(entries)} ({origin})')
        years[str(year)] = entries

    fresh = collections.defaultdict(dict)
    for name, load in sources.items():
        try:
            for event, years in load().items():
                fresh[event] = {year: ranked(works) for year, works in years.items()}
        except Exception as error:
            report.append(f'- ⚠️ набір {name} недоступний: {type(error).__name__}: {error}')

    for event in PAGES:
        recent = [today.year - 1, today.year]
        if event == 'emmy':
            known = events.get(event, {})
            recent = [y for y in range(FIRST_EMMY, today.year - 1) if str(y) not in known] + recent
        for year, entries in fresh[event].items():
            if year not in recent:
                put(event, year, entries, 'набір')
        for year in recent:
            ours = fresh[event].get(year, [])
            try:
                theirs = read_wiki(event, year)
            except Exception as error:
                report.append(f'- ⚠️ {event} {year}: Вікіпедія не відповіла ({type(error).__name__})')
                theirs = []
            if ours and theirs:
                report.append(f'- {event} {year}: звірено, {compare(ours, theirs)}')
            if choose(ours, theirs):
                put(event, year, theirs, 'Вікіпедія')
            else:
                put(event, year, ours, 'набір')
        if event in events:
            events[event] = dict(sorted(events[event].items(), key=lambda y: -int(y[0])))
    return events, report


def main():
    target = pathlib.Path(sys.argv[1])
    before = json.loads(target.read_text())['events'] if target.exists() else {}
    today = datetime.datetime.now(datetime.timezone.utc).date()
    events, report = update(
        before, {'film-awards-db': film_awards, 'oscar_data': oscars}, from_wikipedia, today
    )
    print('\n'.join(report) or 'Нічого нового')
    target.write_text(
        json.dumps({'updated': today.isoformat(), 'events': events}, separators=(',', ':')) + '\n'
    )
    if any('⚠️' in line for line in report):
        # Решту вже записано; код 2 повідомляє, що варто глянути у звіт.
        sys.exit(2)


if __name__ == '__main__':
    main()
