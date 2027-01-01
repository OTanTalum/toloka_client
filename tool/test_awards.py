"""python3 -m unittest discover tool"""

import datetime
import unittest

import awards

TABLE = '''
<p><i><a href="/wiki/Cat" title="Cat">Cat</a></i></p>
<table><tr><td>
<b><i><a href="/wiki/Dune" title="Dune (2021 film)">Dune</a></i> – <a href="/wiki/V" title="V">V</a></b>
<i><a href="/wiki/Wonka" title="Wonka">Wonka</a></i><br>
</td><td>
<i><b><a href="/wiki/Dune" title="Dune (2021 film)">Dune</a></b></i>
<i>Wonka</i>
<i><a href="/w/index.php?title=X" class="new" title="X (page does not exist)">X</a></i>
</td></tr></table>
<table><tr><th>Nominations</th><th>Film</th></tr>
<tr><td>9</td><td><i><a href="/wiki/Wonka" title="Wonka">Wonka</a></i></td></tr></table>
'''

TODAY = datetime.date(2027, 1, 1)


def films(count, won=1):
    return [[i, int(i < won), 1] for i in range(count)]


def table(count, won=1):
    return {(i, 0): [int(i < won), 1] for i in range(count)}


class AwardsTest(unittest.TestCase):
    def run_update(self, before=None, source=None, wiki=None):
        def read(event, year):
            if isinstance(wiki, Exception):
                raise wiki
            return (wiki or {}).get((event, year), [])

        def load():
            if isinstance(source, Exception):
                raise source
            return source or {}

        return awards.update(before or {}, {'набір': load}, read, TODAY)

    def test_page_names(self):
        self.assertEqual(awards.page_name('oscars', 2026), '98th Academy Awards')
        self.assertEqual(awards.page_name('berlin', 2011), '61st Berlin International Film Festival')
        self.assertEqual(awards.page_name('cannes', 2025), '2025 Cannes Film Festival')
        self.assertEqual(awards.page_name('globes', 2026), '83rd Golden Globe Awards')

    def test_competition_is_not_jury_or_prizes(self):
        lines = [
            (1, 'Juries'), (2, 'Main Competition'), (1, 'Official Selection'),
            (2, '<i>Un Certain Regard</i>'), (2, 'In Competition (<i>Venezia 82</i>)'),
            (1, 'Official Awards'), (2, 'In Competition'),
        ]
        sections = [{'index': str(i), 'toclevel': level, 'line': line} for i, (level, line) in enumerate(lines)]
        self.assertEqual(awards.find_section(sections, True), '4')
        self.assertIsNone(awards.find_section(sections, False))

    def test_counts_wins_without_summary_table(self):
        self.assertEqual(dict(awards.parse_works(TABLE)), {'Dune (2021 film)': [2, 2], 'Wonka': [0, 2]})

    def test_wikipedia_fills_missing_year(self):
        events, _ = self.run_update(
            source={'oscars': {2026: table(40)}}, wiki={('oscars', 2027): films(45)}
        )
        self.assertEqual(list(events['oscars']), ['2027', '2026'])

    def test_wikipedia_replaces_nominees_without_winners(self):
        events, _ = self.run_update(
            source={'oscars': {2026: table(40, won=0)}}, wiki={('oscars', 2026): films(41)}
        )
        self.assertEqual(len(events['oscars']['2026']), 41)

    def test_dataset_wins_when_both_are_complete(self):
        events, report = self.run_update(
            source={'oscars': {2026: table(40)}}, wiki={('oscars', 2026): films(42)}
        )
        self.assertEqual(len(events['oscars']['2026']), 40)
        self.assertIn('перше місце те саме', '\n'.join(report))

    def test_failures_and_losses_keep_old_data(self):
        before = {'oscars': {'2026': films(40), '2010': films(50)}}
        events, report = self.run_update(before, OSError('404'), OSError('429'))
        self.assertEqual(events, before)
        self.assertIn('⚠️', '\n'.join(report))
        events, report = self.run_update(before, {'oscars': {2010: table(10)}})
        self.assertEqual(events['oscars'], before['oscars'])
        self.assertIn('лишаю старе', '\n'.join(report))

    def test_report_does_not_hide_missing_winners(self):
        before = {'oscars': {'2026': films(40)}}
        events, _ = self.run_update(before, {'oscars': {2026: table(40, won=0)}})
        self.assertEqual(events['oscars'], before['oscars'])


if __name__ == '__main__':
    unittest.main()
