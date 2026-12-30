#!/usr/bin/env python3
"""Makes engine/tools/names.tsv, the names that people write in letters, from Wikidata.

usage: tools/learn-names.py <wb_items_per_site.sql.gz> <day of the dump>

Wikidata is in the public domain (CC0). The file says which article of which Wikipedia is about the same
thing, and is at
https://dumps.wikimedia.org/wikidatawiki/latest/wikidatawiki-latest-wb_items_per_site.sql.gz (2 GB)
It is only needed to make the table again. The names of programs, companies and brands are asked for at
https://query.wikidata.org.

What counts are the English titles of the articles, and the Japanese ones that are written in letters. They
are cut into words. A word is known the better, the more of the large Wikipedias have an article with it in
its title, most of all the Japanese one. Few programs have articles, and for these it is how much Wikidata
says about them. It takes about three minutes, and 3 GB of memory.
"""
import array
import collections
import csv
import gzip
import io
import math
import os
import re
import subprocess
import sys
import unicodedata

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TABLE = os.path.join(ROOT, 'engine', 'tools', 'names.tsv')
OWN = os.path.join(ROOT, 'engine', 'tools', 'english.tsv')
HEAD = '''\
# Names of people, places, programs, companies and others that are in none of the lists of English words.
# They come from Wikidata (https://www.wikidata.org), which is in the public domain
# (https://creativecommons.org/publicdomain/zero/1.0/). Made by tools/learn-names.py from the dump of {date};
# do not edit.
#
# A name, and how well known it is (1: best).
'''
# How many names of each kind there are.
RANKS = 10000, 30000, 60000
# The Wikipedias that say how well known something is.
LARGE = 'en ja de fr es it ru zh ko pt nl pl uk cs fi da no hu tr id he el ro ca th sv et bg sk sl'.split()
# An item without a Japanese article needs as many others.
LEAST = 8

# Kinds of things, and how many statements about one are enough: programs whose source is public, other programs,
# languages and sites, companies, and brands. An answer has to come within a minute.
LISTS = (
    ('?item wdt:P1324 ?source .', 10),
    ('VALUES ?kind { wd:Q7397 wd:Q341 wd:Q35127 wd:Q193424 wd:Q620615 wd:Q9143 wd:Q166142 wd:Q1668024 wd:Q271680 wd:Q188860 '
     'wd:Q4505959 wd:Q3220391 } ?item wdt:P31 ?kind .', 12),
    ('?item wdt:P31 wd:Q4830453 .', 20),
    ('VALUES ?kind { wd:Q6881511 wd:Q891723 wd:Q783794 wd:Q431289 wd:Q167270 } ?item wdt:P31 ?kind .', 20),
)
QUERY = '''SELECT ?item ?label ?count WHERE {{ {which} ?item wikibase:statements ?count . FILTER(?count >= {least})
?item rdfs:label ?label . FILTER(lang(?label) = "en") }}'''

# A number, the item, the Wikipedia and the title.
ROW = re.compile(rb"\(\d+,(\d+),'(%s)wiki','((?:[^'\\]|\\.)*)'\)" % '|'.join(LARGE).encode())
SEPARATE = str.maketrans({
    'ø': 'o', 'Ø': 'O', 'ß': 'ss', 'ł': 'l', 'Ł': 'L', 'æ': 'ae', 'Æ': 'Ae', 'œ': 'oe', 'Œ': 'Oe', 'đ': 'd', 'Đ': 'D',
    'ð': 'd', 'þ': 'th', 'Þ': 'Th', 'ı': 'i', 'ħ': 'h', '’': "'",
})
WORD = re.compile(r"(?:O')?[A-Za-z]+(?:&[A-Z]+|\.[a-z]{2,})?")
# With a capital these keys are more often the blood types A型 and O型.
TAKEN = {'agata', 'ogata'}


def read_items(path):
    """How many of the large Wikipedias have each item, and its English and Japanese titles."""
    counts = array.array('B', bytes(200_000_000))
    titles = {b'en': {}, b'ja': {}}
    with gzip.open(path) as file:
        rest = b''
        while part := file.read(1 << 26):
            part = rest + part
            end = part.rfind(b'\n') + 1
            rest = part[end:]
            for item, language, title in ROW.findall(part, 0, end):
                item = int(item)
                counts[item] += 1
                # A colon stands behind Category and the like.
                if language in titles and b':' not in title:
                    titles[language][item] = title
    english, japanese = titles[b'en'], titles[b'ja']
    for item in sorted(english.keys() | japanese.keys()):
        if item in japanese or counts[item] >= LEAST:
            yield counts[item], text(english.get(item, b'')), text(japanese.get(item, b''))


def read_labels():
    """The names of programs and companies, and how many statements there are about each."""
    found = {}
    for which, least in LISTS:
        answer = subprocess.run(
            ['curl', '-sSf', '-A', 'word-list/1.0', '-H', 'Accept: text/csv', '--data-urlencode',
             'query=' + QUERY.format(which=which, least=least), 'https://query.wikidata.org/sparql'],
            check=True, capture_output=True, text=True).stdout
        for row in csv.DictReader(io.StringIO(answer)):
            if not row['count']:
                sys.exit('Wikidata has stopped in the middle of an answer. Try again later.')
            found[row['item']] = int(row['count']), row['label']
    return found.values()


def text(title):
    return re.sub(rb'\\(.)', rb'\1', title).decode('utf-8', 'replace').replace('_', ' ')


def ascii_letters(word):
    parts = unicodedata.normalize('NFKD', word.translate(SEPARATE))
    return ''.join(c for c in parts if not unicodedata.combining(c))


def words_of(title):
    # What is in parentheses only tells things of the same name apart.
    title = re.sub(r'\s*\([^()]*\)\s*$', '', title)
    words = (ascii_letters(w.strip(".'")) for w in re.split(r"[^A-Za-z0-9.'’&\u0080-\u024f]+", title))
    return [w for w in words if w]


class Names:
    def __init__(self):
        self.score = collections.Counter()
        self.forms = collections.defaultdict(collections.Counter)

    def add(self, title, weight, is_title=True):
        words = words_of(title)
        for i, word in enumerate(words):
            if len(word) < 3 or not WORD.fullmatch(word):
                continue
            part = weight / len(words) ** 0.7
            self.score[word.lower()] += part
            # Every title starts with a capital, which says nothing about the word.
            first = is_title and i == 0 and word[0].isupper() and word[1:].islower()
            self.forms[word.lower()][word] += part * (0.2 if first else 1)

    def form(self, key):
        """How a word is written most often."""
        forms = self.forms[key]
        best, weight = forms.most_common(1)[0]
        # Signs and covers are often all in capitals.
        if best.isupper() and (len(best) > 5 or weight < 0.6 * sum(forms.values())):
            return best.capitalize()
        return best


def known_words():
    """The words of the other lists, in small letters."""
    known = set(TAKEN)
    with open(OWN, encoding='utf-8') as file:
        for line in file:
            if line.strip() and not line.startswith('#'):
                fields = line.rstrip('\n').split('\t')
                known.update(w.replace(' ', '').lower() for w in [fields[0], *(fields[2].split(',') if len(fields) > 2 else [])])
    lists = os.path.join(subprocess.run([os.path.join(ROOT, 'tools', 'fetch-scowl.sh')], check=True, capture_output=True, text=True).stdout.strip(), 'final')
    for name in os.listdir(lists):
        kind, size = name.rsplit('.', 1)
        if kind in KINDS and int(size) <= 70:
            with open(os.path.join(lists, name), encoding='latin-1') as file:
                known.update(line.strip().lower() for line in file)
    return known


# As in engine/tools/src/mkdic.blood.
KINDS = 'english-words', 'american-words', 'english-upper', 'american-upper', 'english-proper-names', 'special-hacker'


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__.split('\n\n')[1])
    names = Names()
    for count, english, japanese in read_items(sys.argv[1]):
        weight = math.log2(1 + count)
        if japanese.isascii():
            names.add(japanese, weight + 1)
        names.add(english, weight if japanese else 0.4 * weight)
    for count, label in read_labels():
        names.add(label, math.log2(1 + count), is_title=False)
    known = known_words()
    chosen = []
    for key, score in names.score.most_common():
        form = names.form(key)
        # Of the short ones only what is written in capitals, and well known.
        if key not in known and (len(key) > 3 or (form.isupper() and score > 12)):
            chosen.append(form)
        if len(chosen) == sum(RANKS):
            break
    ranks = [rank for rank, count in enumerate(RANKS, 1) for _ in range(count)]
    with open(TABLE, 'w', encoding='utf-8') as file:
        file.write(HEAD.format(date=sys.argv[2]))
        for form, rank in sorted(zip(chosen, ranks), key=lambda row: (row[0].lower(), row[0])):
            file.write(f'{form}\t{rank}\n')
    print(len(chosen), 'names')


if __name__ == '__main__':
    main()
