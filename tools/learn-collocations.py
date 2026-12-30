#!/usr/bin/env python3
"""Learns engine/tools/tatoeba.tsv, the words that often go together, from the sentences of Tatoeba.

usage: tools/learn-collocations.py <jpn_transcriptions.tsv> <day of the export>

The file with the sentences and their readings is at
https://downloads.tatoeba.org/exports/per_language/jpn/jpn_transcriptions.tsv.bz2
It is only needed to make the table again, for example after a change of the dictionary.

Every sentence is converted without the pairs. Where another word comes out than the sentence has, the
two words that follow each other there are kept, unless they say too little or do more harm than good.
10,000 sentences are left out of this, and scored at the end. It takes about half a minute.
"""
import collections
import concurrent.futures
import glob
import os
import random
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WORK = os.path.join(ROOT, 'build', 'collocations')
TABLE = os.path.join(ROOT, 'engine', 'tools', 'tatoeba.tsv')
OWN = os.path.join(ROOT, 'engine', 'tools', 'collocations.tsv')
HEAD = '''\
# Words that often go together, learned from the sentences of Tatoeba (https://tatoeba.org), which are
# under the licence CC BY 2.0 FR (https://creativecommons.org/licenses/by/2.0/fr/). This table is under
# it as well. Made by tools/learn-collocations.py from the export of {date}; do not edit.
#
# A word in front, the kana between the two, and the stems of the words behind. A word with several
# readings has the one that is meant behind a slash.
'''

KANJI = '一-鿿々〆'
HAS_KANJI = re.compile(f'[{KANJI}]')
ONLY_KANJI = re.compile(f'^[{KANJI}]+$')
STEM = re.compile(f'^(.*[{KANJI}])[ぁ-ゖ]+$')
HIRAGANA = re.compile('^[ぁ-ゖー]*$')
KATAKANA = re.compile('^[ァ-ヶー]+$')

# Kanji for much the same word. A single sentence does not settle which of them is meant.
ALIKE = '''超越 早速 見観診視 聞聴 長永 町街 良善好 暖温 作造創 止停留 探捜 歳年 真心 堅固硬 柔軟 丸円 影陰 足脚
皮革 油脂 上登昇 上挙揚 計測量 現表 匂臭 悲哀 寂淋 怖恐 初始 変替代換 返帰 取採捕 切斬 卵玉子 体身 合会遭 後跡痕
元基本 他外 又股 居入 書描 表面 延伸 収納 務勤努 直治 空開明 済住 勧薦進 込混 荒粗 下降 摂取撮 飲呑 喰食 逢会
唄歌詩 汚穢 訊聞 廻回巡 喋話 貼張 尋訪 想思憶 独一 謝誤 占閉締絞 値価 陽日 灯火 解溶 溜貯 効利 踊躍 渇乾 芸能
堪耐 絶断 盗取 産生'''.split()
# Words that are written in kana just as well.
EITHER = set('''分 触 良 善 出来 全 総 有 無 居 為 事 物 時 所 程 達 等 様 難 易 欲 貰 沢山 何処 此処 其処 共 毎 殆
勿論 多分 丁度 一杯 溜 掛 付 宜 致 頂 戴 下 御 我 又 既 未 尚 且 於 迄 位 僅 遂 更 是非 流石 折角 矢張 可愛 可笑 煩
旨 巧 上手 凄 酷 非道 辛 嬉 皆 貴方 貴女 此 其 彼処 如何 何故 何時 幾 余 殊 専 概 略 敢 強 恐 恰 宛 嘗 曾'''.split())
BEHIND = 'behind'
SAME = {(a, b) for group in ALIKE for a in group for b in group if a != b}


def hiragana(s):
    return ''.join(chr(ord(c) - 0x60) if 'ァ' <= c <= 'ヶ' else c for c in s)


def read_sentences(path):
    """The sentences that are all kana and kanji, as (reading, text, whether a person checked it)."""
    seen, out = set(), []
    for line in open(path, encoding='utf-8'):
        f = line.rstrip('\n').split('\t')
        if len(f) < 5 or f[2] != 'Hrkt':
            continue
        text = reading = ''
        whole, kanji = True, False
        for m in re.finditer(r'\[([^\]|]+)((?:\|[^\]|]*)+)\]|([^\[\]]+)', f[4]):
            if m.group(3) is not None:
                text += m.group(3)
                reading += hiragana(m.group(3))
                continue
            kana = hiragana(m.group(2).replace('|', ''))
            whole = whole and re.match('^[ぁ-ゖー]+$', kana) is not None
            kanji = True
            text += m.group(1)
            reading += kana
        body = text.rstrip('。？！')
        reading = reading[:len(reading) - (len(text) - len(body))]
        if whole and kanji and body not in seen and 4 <= len(reading) <= 28 \
                and re.match('^[ぁ-ゖー、]+$', reading) and re.match('^[ぁ-ゖァ-ヺー一-鿿々、]+$', body):
            seen.add(body)
            out.append((reading, body, bool(f[3])))
    return out


def stem(word):
    m = STEM.match(word)
    return m.group(1) if m else word


def named(word, reading):
    """The stem of a word with its reading."""
    s = stem(word)
    return s + '/' + reading[:len(reading) - (len(word) - len(s))]


def plain(token):
    return token.split('/')[0]


def only_kana(word):
    return not HAS_KANJI.search(word) and not KATAKANA.match(word)


def another(want, got):
    """Whether `got` is another word than `want`, and not another way to write it."""
    if want == got:
        return False
    if got is None:
        return True
    a, b = set(HAS_KANJI.findall(want)), set(HAS_KANJI.findall(got))
    if a and KATAKANA.match(got):
        return not ONLY_KANJI.match(want)
    return bool(a and b) and not (a <= b or b <= a)


def alike(a, b):
    if a == b or not a or not b:
        return False
    x, y = HAS_KANJI.findall(a), HAS_KANJI.findall(b)
    if len(x) != len(y):
        return bool(set(x) & set(y))
    return all(p == q or (p, q) in SAME for p, q in zip(x, y)) or {a, b} <= {'意思', '意志'}


def run(*command):
    subprocess.run(command, cwd=ROOT, check=True, stdout=subprocess.DEVNULL)


def output(*command):
    return subprocess.run(command, cwd=ROOT, check=True, capture_output=True, text=True).stdout


def build(name, own, table):
    """A dictionary with these tables."""
    folder = os.path.join(WORK, name)
    os.makedirs(folder, exist_ok=True)
    with open(os.path.join(ROOT, 'engine', 'tools', 'english.tsv'), encoding='utf-8') as f:
        english = f.read()
    for file, text in (('english.tsv', english), ('collocations.tsv', own), ('tatoeba.tsv', table)):
        with open(os.path.join(folder, file), 'w', encoding='utf-8') as f:
            f.write(text)
    mozc = output('tools/fetch-mozc-data.sh').strip() + '/src/data'
    # Rare words and names change nothing here.
    run('build/mkdic', mozc, folder, output('tools/fetch-scowl.sh').strip(), os.path.join(folder, 'dic'), 'usual')
    return os.path.join(folder, 'dic')


def paths(dic, sentences):
    """For each sentence the words of the text, and those of the conversion: (start, end, content, surface)."""
    size = len(sentences) // 6 + 1

    def part(i):
        file = os.path.join(WORK, f'part-{i}')
        with open(file, 'w', encoding='utf-8') as f:
            for reading, text, _ in sentences[i * size:(i + 1) * size]:
                f.write(f'{reading}\t{text}\n')
        return output('build/paths', dic, file).split('\n')[:-1]

    def words(s):
        out = []
        for w in s.split(' ')[1:]:
            start, end, kind, surface = w.split(':', 3)
            start, end = int(start), int(end)
            if start != (out[-1][1] if out else 0):
                sys.exit(f'the words of a conversion leave a gap or overlap:{s}')
            kanji = HAS_KANJI.search(surface)
            # に勤めて is one word in the dictionary, a particle with a verb in it. The verb can only be
            # the word behind of a pair.
            if kind == 'F' and kanji and kanji.start() and HIRAGANA.match(surface[:kanji.start()]):
                out.append((start, start + kanji.start(), False, surface[:kanji.start()]))
                out.append((start + kanji.start(), end, BEHIND, surface[kanji.start():]))
            else:
                out.append((start, end, kind == 'C', surface))
        return out

    with concurrent.futures.ThreadPoolExecutor(6) as pool:
        lines = [line for some in pool.map(part, range(6)) for line in some]
    if len(lines) != len(sentences):
        sys.exit(f'{len(lines)} conversions of {len(sentences)} sentences')
    for line in lines:
        yield [words(s) for s in line.split('\t')[1:]] if line else None


def pairs(words, reading):
    """The content words that follow each other with at most 5 kana between them."""
    out, left = [], None
    for start, end, content, surface in words:
        if content:
            if left and start - left[1] <= 5:
                out.append((left, reading[left[1]:start], (start, end, surface)))
            if content != BEHIND:
                left = (start, end, surface)
    return out


def there(words, start, end):
    """What stands between two places of the reading. None if a word reaches over an end of it in kanji."""
    out = ''
    for lo, hi, _, w in words:
        if hi <= start or lo >= end:
            continue
        if lo >= start and hi <= end:
            out += w
            continue
        head = tail = 0
        while head < len(w) and not HAS_KANJI.match(w[head]) and lo + head < hi:
            head += 1
        while tail < len(w) - head and not HAS_KANJI.match(w[len(w) - 1 - tail]):
            tail += 1
        if head == len(w):
            out += w[max(start, lo) - lo:min(end, hi) - lo]
        elif start <= lo + head and end >= hi - tail:
            out += w[max(start, lo) - lo:len(w) - max(0, hi - end)]
        else:
            return None
    return out


class Seen:
    """What the sentences say about the pairs of words in them."""

    def __init__(self, sentences, base):
        count = collections.Counter
        self.times, self.wrong, self.kana, self.checked = count(), count(), count(), count()
        self.instead = collections.defaultdict(count)
        # Everything that is read the same at the same place.
        self.groups, self.groups_of = collections.defaultdict(count), collections.defaultdict(set)
        self.fronts, self.behinds = collections.defaultdict(set), collections.defaultdict(set)
        self.readings_front, self.readings_behind = collections.defaultdict(count), collections.defaultdict(count)
        written, spelled = count(), count()
        inflected = collections.defaultdict(set)
        for (reading, _, sure), both in zip(sentences, base):
            if not both:
                continue
            text, got = both
            at = {(w[0], w[1]): w[3] for w in got}
            for (a, b, left), gap, (c, d, right) in pairs(text, reading):
                if '、' in (left, right):
                    continue
                p = (left + '/' + reading[a:b], gap, named(right, reading[c:d]))
                group = (reading[a:b], gap, reading[c:d])
                self.times[p] += 1
                self.groups[group][p] += 1
                self.groups_of[p].add(group)
                self.fronts[gap, p[2]].add(p[0])
                self.behinds[p[0], gap].add(p[2])
                written[plain(p[2])] += 1
                spelled[plain(p[2]), reading[c:d]] += 1
                inflected[plain(p[2])].add(reading[c:d])
                if sure:
                    self.checked[p] += 1
                    self.readings_front[left][p[0]] += 1
                    self.readings_behind[plain(p[2])][p[2]] += 1
                got_right = at.get((c, d)) or there(got, c, d)
                got_left = at.get((a, b)) or there(got, a, b)
                other_right, other_left = another(right, got_right), another(left, got_left)
                if other_right or other_left:
                    self.wrong[p] += 1
                    self.instead[p][got_left if other_left else left,
                                    stem(got_right) if other_right and got_right else plain(p[2])] += 1
                elif HAS_KANJI.search(right) and got_right and HIRAGANA.match(got_right) and got_left == left:
                    self.kana[p] += 1
        self.mostly_kana = {w for w in written if HAS_KANJI.search(w)
                            and sum(spelled[r, r] for r in inflected[w]) > 3 * written[w]}

    def is_sure(self, p):
        """Most readings were made by a program. One that nobody checked has to be the usual one."""
        def usual(token, of):
            return not of or 2 * of[token] >= sum(of.values())
        return self.checked[p] > 0 or usual(p[0], self.readings_front[plain(p[0])]) \
            and usual(p[2], self.readings_behind[plain(p[2])])

    def either(self, p):
        left, right = plain(p[0]), plain(p[2])
        return right in EITHER or stem(left) in EITHER or right in self.mostly_kana or left in self.mostly_kana

    def choose(self):
        out = set()
        for p in set(self.wrong) | set(self.kana):
            left, gap, right = p
            n = self.times[p]
            # Words that go with nearly everything say nothing.
            front, behind = len(self.fronts[gap, right]), len(self.behinds[left, gap])
            if front > (40 if only_kana(plain(right)) else 500) or behind > (40 if only_kana(plain(left)) else 1500):
                continue
            if not self.is_sure(p) or self.either(p):
                continue
            rivals = collections.Counter()
            for g in self.groups_of[p]:
                rivals.update(self.groups[g])
            del rivals[p]
            if self.wrong[p]:
                if n * 3 < max(rivals.values(), default=0):
                    continue
                if n < 3 and any(alike(plain(right), b) or alike(plain(left), a) for a, b in self.instead[p]):
                    continue
            elif n < 2 or 8 * sum(c for o, c in rivals.items() if only_kana(plain(o[2]))) > n:
                continue
            out.add(p)
            # Where both are used, both are known, and the costs decide.
            out.update(o for o, c in rivals.items() if c * 3 >= n and self.is_sure(o) and not self.either(o))
        return out


def harmful(sentences, base, new, chosen):
    """The pairs that made more than a third as many sentences wrong as right."""
    good, bad = collections.Counter(), collections.Counter()
    for (reading, text, _), before, after in zip(sentences, base, new):
        if not before or before[1] == after[1]:
            continue
        was, now = (''.join(w[3] for w in words) for words in (before[1], after[1]))
        if was == now or text not in (was, now):
            continue
        fresh, old = ({(left[2] + '/' + reading[left[0]:left[1]], gap, named(right[2], reading[right[0]:right[1]]))
                       for left, gap, right in pairs(words, reading)} for words in (after[1], before[1]))
        for p in fresh - old:
            (good if now == text else bad)[p] += 1
    return {p for p, n in bad.items() if n * 3 > good[p]} & chosen


def read_own():
    """The pairs of the table that is written by hand, each word with its readings if it has some."""
    out = collections.defaultdict(set)
    for line in open(OWN, encoding='utf-8'):
        if line.strip() and line[0] != '#':
            left, gap, right = line.rstrip('\n').split('\t')
            for a in left.split():
                out[plain(a), gap].update(right.split())
    return out


def readings_of_dictionary():
    """The readings that the dictionary has for each surface, and for each stem."""
    surfaces, stems = collections.defaultdict(set), collections.defaultdict(set)
    folder = output('tools/fetch-mozc-data.sh').strip()
    for file in glob.glob(folder + '/src/data/dictionary_oss/dictionary0*.txt'):
        for line in open(file, encoding='utf-8'):
            f = line.rstrip('\n').split('\t')
            surfaces[f[4]].add(f[0])
            s = stem(f[4])
            stems[s].add(f[0][:len(f[0]) - (len(f[4]) - len(s))])
    return surfaces, stems


def table_of(chosen, surfaces, stems, date):
    def short(token, readings):
        return token if len(readings[plain(token)]) > 1 else plain(token)
    lines = collections.defaultdict(set)
    for left, gap, right in chosen:
        lines[short(left, surfaces), gap].add(short(right, stems))
    return HEAD.format(date=date) + ''.join(
        f'{left}\t{gap}\t{" ".join(sorted(lines[left, gap]))}\n' for left, gap in sorted(lines))


def score(dic, sentences):
    """How many sentences are converted without another word than they have."""
    right = 0
    for (reading, _, _), both in zip(sentences, paths(dic, sentences)):
        if both:
            text, got = both
            right += not any(another(w, there(got, a, b)) for a, b, _, w in text if HAS_KANJI.search(w))
    return 100 * right / len(sentences)


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    date = sys.argv[2]
    os.makedirs(WORK, exist_ok=True)
    blood = output('tools/fetch-blood.sh').strip() + '/blood'
    for name in ('tools.mkdic', 'bench.paths'):
        subprocess.run([blood, 'build', name + '.main', '-o', '../build/' + name.split('.')[1]],
                       cwd=os.path.join(ROOT, 'engine'), check=True, stdout=subprocess.DEVNULL)
    sentences = read_sentences(sys.argv[1])
    random.Random(20261228).shuffle(sentences)
    test = [s for s in sentences if s[2]][:10000]
    out = set(test)
    sentences = [s for s in sentences if s not in out]
    print(f'{len(sentences)} sentences to learn from, {len(test)} to score with')

    own_text = open(OWN, encoding='utf-8').read()
    # A word that any word can follow is no pair, but an adverb.
    without = build('without', ''.join(re.findall(r'^[^#\n]*\t\*\n', own_text, re.M)), '')
    base = list(paths(without, sentences))
    seen = Seen(sentences, base)
    own = read_own()
    surfaces, stems = readings_of_dictionary()
    # What is written by hand goes first about words that are read the same.
    chosen = {(left, gap, right) for left, gap, right in seen.choose()
              if not any(right.split('/')[1] in stems[plain(b)] and plain(b) != plain(right)
                         for b in own.get((plain(left), gap), ()))
              or plain(right) in map(plain, own[plain(left), gap])}
    for _ in range(2):
        dic = build('with', own_text, table_of(chosen, surfaces, stems, date))
        bad = harmful(sentences, base, paths(dic, sentences), chosen)
        print(f'{len(chosen)} pairs, {len(bad)} of them do more harm than good')
        chosen -= bad
    with open(TABLE, 'w', encoding='utf-8') as f:
        f.write(table_of(chosen, surfaces, stems, date))
    dic = build('with', own_text, table_of(chosen, surfaces, stems, date))
    print(f'sentences without a wrong word: {score(without, test):.2f}% before, {score(dic, test):.2f}% after')


if __name__ == '__main__':
    main()
