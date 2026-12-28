// words.mjs <mozc data> <folder>: copies the data with only the most frequent words, for a dictionary that a
// page can load. tools/build-site.sh gives the copy to the same mkdic that makes the dictionary of the app.
import { cpSync, chmodSync, existsSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs'

const COST = 6400 // The rarest word that stays. Names have to be more frequent than that.
const NAME = 1200
const SURFACES = 20 // How many ways to write one reading.
const KANJI = 8 // How many single kanji for one reading.
const STEP = 64 // Costs are rounded to this, which makes the file smaller once it is packed.

const [from, to] = process.argv.slice(2)
readdirSync(`${from}/dictionary_oss`) // Without the data, nothing is removed for them.
if (existsSync(to) && !existsSync(`${to}/dictionary_oss`)) throw new Error(`${to} is something else than an old copy.`)
rmSync(to, { recursive: true, force: true })
cpSync(from, to, { recursive: true })
for (const file of readdirSync(to, { recursive: true, withFileTypes: true })) {
  if (file.isFile()) chmodSync(`${file.parentPath}/${file.name}`, 0o644)
}
const linesOf = file => readFileSync(`${to}/${file}`, 'utf8').split('\n')
const put = (file, lines) => writeFileSync(`${to}/${file}`, lines.join('\n'))
const round = cost => Math.round(cost / STEP) * STEP

const isName = new Set(linesOf('dictionary_oss/id.def').filter(l => l.includes('固有名詞')).map(l => l.split(' ')[0]))
const byReading = new Map()
for (let i = 0; i < 10; i++) {
  for (const l of linesOf(`dictionary_oss/dictionary0${i}.txt`)) {
    if (!l) continue
    const word = l.split('\t')
    if (+word[3] > COST - (isName.has(word[1]) ? NAME : 0)) continue
    if (!byReading.has(word[0])) byReading.set(word[0], [])
    byReading.get(word[0]).push(word)
  }
}
const kept = []
for (const [reading, words] of byReading) {
  const surfaces = new Set()
  for (const word of words.sort((a, b) => a[3] - b[3])) {
    surfaces.add(word[4])
    if (surfaces.size > SURFACES && word[4] !== reading) continue
    word[3] = round(word[3])
    kept.push(word.join('\t'))
  }
}
put('dictionary_oss/dictionary00.txt', [...kept, ''])
for (let i = 1; i < 10; i++) put(`dictionary_oss/dictionary0${i}.txt`, [''])

const [size, ...costs] = linesOf('dictionary_oss/connection_single_column.txt')
put('dictionary_oss/connection_single_column.txt', [size, ...costs.map(c => (c ? Math.min(32767, round(c)) : c))])
put('single_kanji/single_kanji.tsv', linesOf('single_kanji/single_kanji.tsv').map(l => {
  const [reading, kanji] = l.split('\t')
  return kanji === undefined ? l : `${reading}\t${[...kanji].slice(0, KANJI).join('')}`
}))
console.log(`${kept.length} words for the dictionary of the site`)
