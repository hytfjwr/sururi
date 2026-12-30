// Checks the finished site without a browser: that the engine of the page answers as the app does, and that
// the pages are whole. `make test-site` builds what it needs and runs it.
import { spawnSync } from 'node:child_process'
import { existsSync, readFileSync, readdirSync } from 'node:fs'
import { dirname, join, normalize } from 'node:path'
import { gunzipSync, gzipSync } from 'node:zlib'
import { open, Line } from '../../build/site/engine.js'
import { fits, layout, SIZES } from '../../build/site/weave.js'
import { main, plays, written } from './examples.mjs'
import { headings } from './headings.mjs'

const SITE = 'build/site', METER = 'app/.build/release/Meter', LIMIT = 300_000
const wrong = []
const check = (isRight, what) => { if (!isRight) wrong.push(what) }
const read = file => readFileSync(join(SITE, file))
const unpack = file => new Uint8Array(gunzipSync(read(file)))

// ---- The page answers as the app

const engine = await open(unpack('sururi.wasm.gz'), unpack('sururi.dic.gz'))
const samples = [...read('index.html').toString().matchAll(/<button type="button">([!-~]+)<\/button>/g)].map(m => m[1])
check(samples.length > 0, 'the page has no examples')
const shown = [...Object.values(main), ...written, ...plays.wide, ...plays.narrow, ...samples]
// The first columns of the tables in the READMEs: the keys, and what becomes of them.
const promised = ['README.md', 'README.en.md'].flatMap(file => {
  const rows = [...readFileSync(file, 'utf8').matchAll(/^\| `([!-~]+)` \| ([^|]+) \|/gm)].map(m => [m[1], m[2].replace('<!-- -->', '')])
  check(rows.length > 4, `${file} has only ${rows.length} examples`)
  return rows
})
const days = ['kyouha', 'asita', 'kinou', 'asattemade']
const lines = [...new Set([
  ...days,
  ...readFileSync('tools/site/sentences.txt', 'utf8').split('\n').filter(Boolean), ...shown, ...promised.map(row => row[0]),
])]
const typed = (engine, keys) => {
  const line = new Line(engine)
  for (const key of keys) line.type(key.charCodeAt(0))
  return line
}
const converted = line => line.convert().map(p => p.choices[0]).join('')
// What Meter writes for each sentence: the lines, and the first page of the list of each phrase.
const ours = lines.map(keys => {
  const line = typed(engine, keys), choices = line.suggest(6).map(c => c.text + (c.corrected ? ' (corrected)' : '')).join('  ')
  const phrases = line.convert()
  return [
    `typing       ${line.text}`, ...(choices ? [`choices      ${choices}`] : []), `conversion   ${phrases.map(p => p.choices[0]).join('|')}`,
    ...phrases.map(p => `             ${p.choices[0]}: ${p.choices.slice(0, 9).join('  ')}`),
  ].join('\n')
})
const meter = spawnSync(METER, ['try'], { input: lines.join('\n') + '\n', encoding: 'utf8', timeout: 60_000 })
check(meter.status === 0, `Meter try ended with ${meter.status ?? meter.error}`)
const theirs = (meter.stdout ?? '').split('\n').filter(l => /^(typing|choices|conversion|committed| {12}) /.test(l))
  .join('\n').split(/\n(?=typing )/)
check(theirs.length === ours.length, `the app wrote ${theirs.length} sentences, and the page ${ours.length}`)
ours.forEach((l, i) => check(l === theirs[i], `${lines[i]}\n the page:\n${l}\n the app:\n${theirs[i]}`))

// The date that a word speaks of stands in the same place.
for (const keys of days) {
  const list = typed(engine, keys).convert()[0].choices.slice(0, 9).join('  ')
  check(/\d+\/\d+\/\d+/.test(list) && meter.stdout?.includes(`: ${list}\n`), `the page offers ${list} for ${keys}, and the app does not`)
}

// What people are shown is what one would want to write. The right texts are in shown.json and in the READMEs.
const right = JSON.parse(readFileSync('tools/site/shown.json', 'utf8'))
for (const [keys, text] of [...shown.map(keys => [keys, right[keys]]), ...promised]) {
  const line = typed(engine, keys), slip = line.suggest(6).find(c => c.corrected)?.text, result = converted(line)
  check(text && (result === text || slip === text), `${keys} becomes ${result}, and should be ${text ?? 'in tools/site/shown.json'}`)
}

// What the text of the pages says about its examples is what the engine makes of them.
for (const page of ['index.html', 'en/index.html']) {
  const html = read(page).toString(), part = name => html.match(new RegExp(`<section class="${name}">[^]*?</section>`))?.[0].replace(/<p class="gloss">.*?<\/p>|<span class="gloss">.*?<\/span>/g, '') ?? ''
  const plain = s => s.replace(/<[^>]*>/g, ''), [address, same, slip] = written
  check(plain(part('letters')).includes(address) && plain(part('letters')).includes(right[address]), `${page}: the address is not what ${address} becomes`)
  check([...right[same]].every(c => part('same').includes(c)), `${page}: the two kanji are not what ${same} becomes`)
  const list = typed(engine, slip).suggest(3).map(c => c.text + (c.corrected ? 'もしかして' : '')), items = [...part('slip').matchAll(/<li>(.*?)<\/li>/g)].map(m => plain(m[1]))
  check(plain(part('slip')).includes(slip) && String(list) === String(items), `${page}: ${items} is written for ${slip}, and the engine offers ${list}`)
}

// Backspace, which `Meter try` cannot type. `<` stands for it. What is expected is what the app shows.
for (const [keys, expected] of JSON.parse(readFileSync('tools/site/backspace.json', 'utf8'))) {
  const line = new Line(engine)
  for (const key of keys) key === '<' ? line.backspace() : line.type(key.charCodeAt(0))
  check(line.text === expected, `${keys} shows ${line.text}, and the app ${expected}`)
}

// What a field of the page holds is given to the line at once. The keys that stay keep what they are.
for (const [before, after] of [['sakura', 'sakuza'], ['sakura', 'sakurasaku'], ['Rustwo', 'Rubywo'], ['kakka', 'kakk'], ['ka', '']]) {
  const line = typed(engine, before)
  line.retype?.([...after].map(c => c.charCodeAt(0)))
  const [a, b] = [line, typed(engine, after)].map(l => `${l.text} of ${l.keys.map(k => String.fromCharCode(k.key)).join('')}`)
  check(a === b, `${before} changed to ${after} shows ${a}, and not ${b}`)
}

// The time of a conversion grows with the phrases times the kana, and not with the kana once more.
{
  let reads = 0
  const counted = Object.create(engine)
  counted.split = (...request) => {
    const split = engine.split(...request)
    for (const unit of split?.units ?? []) {
      const { codes } = unit
      Object.defineProperty(unit, 'codes', { get: () => (reads++, codes) })
    }
    return split
  }
  const line = typed(counted, 'kyouhaiitenkidesune'.repeat(10))
  reads = 0
  const phrases = line.convert()
  const most = 10 * phrases.length * line.units.length
  check(reads < most, `a conversion of ${line.units.length} kana into ${phrases.length} phrases reads them ${reads} times, more than ${most}`)
}

// The dictionary with fewer words has to do for the examples of the page.
const small = await open(unpack('sururi.wasm.gz'), unpack('words.dic.gz'))
for (const keys of samples) {
  const [a, b] = [small, engine].map(e => converted(typed(e, keys)))
  check(a === b, `${keys} becomes ${a} with fewer words, and ${b} in the app`)
}

// While a sentence is played, its keys stay where they are. Only those that fit are played, and some always do.
const recording = JSON.parse(read('recording.json')), measure = text => [...text].reduce((w, c) => w + (c > '~' ? 1 : .6), 0)
const [WIDE, SHORT, PHONE] = SIZES
for (const [kind, size, width] of [['wide', WIDE, 1680], ['wide', SHORT, 1024], ['wide', SHORT, 641], ['narrow', PHONE, 390], ['narrow', PHONE, 320]]) {
  const played = recording[kind].filter(frames => fits(frames.at(-1), size, width, measure))
  check(played.length > 3, `only ${played.length} sentences can be played ${width} wide`)
  for (const frames of played) {
    const end = frames.at(-1), places = frames.map(f => layout(f, size, width, measure, end).top)
    check(places.every(row => row.every((x, i) => Math.abs(x - places.at(-1)[i]) < .01)), `${end.keys} moves aside while it is played ${width} wide`)
  }
}

// ---- The pages are whole

const files = new Set(readdirSync(SITE, { recursive: true }))
const pages = [...files].filter(f => f.endsWith('.html'))
check(pages.length === 3, `there are ${pages.length} pages`)
for (const page of pages) {
  const html = read(page).toString()
  check(!/{{|<!-- (draw|if|end)|v=dev/.test(html), `${page}: something was not filled in`)
  const policy = html.match(/http-equiv="Content-Security-Policy" content="([^"]*)"/)?.[1] ?? ''
  check(policy.startsWith("default-src 'none'") && !/https?:|\*|unsafe-inline|'unsafe-eval'|data:/.test(policy), `${page}: the security policy is too wide`)
  check(!/<style|\sstyle="|\son\w+="|<script(?![^>]*\ssrc=)/.test(html), `${page}: a style or a script is written into the page, which the policy stops`)
  for (const [whole, tag, name, url] of html.matchAll(/<(\w+)[^>]*?\s(href|src)="([^"]*)"/g)) {
    const isOutside = /^[a-z]+:/.test(url)
    // An address may be written down for others to follow, but nothing may be loaded from there.
    if (isOutside) { check(tag === 'a' || /rel="(canonical|alternate)"/.test(whole), `${page}: loads ${url}`); continue }
    check(!url.startsWith('/'), `${page}: ${url} is not relative`)
    const [path, id] = url.replace(/\?.*?(?=#|$)/, '').split('#')
    const target = path ? normalize(join(dirname(page), path)) : page
    const file = target === '.' || target === './' ? 'index.html' : target.endsWith('/') ? target + 'index.html' : target
    check(files.has(file), `${page}: ${url} (${name}) leads nowhere`)
    if (id && files.has(file)) check(read(file).toString().includes(`id="${id}"`), `${page}: nothing has the name ${url}`)
  }
  const weight = [...files].filter(f => /\.(js|css|json|svg|woff2)$/.test(f)).reduce((n, f) => n + gzipSync(read(f)).length, gzipSync(html).length)
  check(weight < LIMIT, `${page}: weighs ${weight} before anybody types`)
  check(html.includes('licenses.html') || page === 'licenses.html', `${page}: does not lead to the licences`)
}
check(!read('style.css').includes('{{'), 'style.css: something was not filled in')
if (files.has('history-dark.png')) check(read('history-dark.png').length < 200_000, `history-dark.png: weighs ${read('history-dark.png').length}`)
for (const f of [...files].filter(f => f.endsWith('.js'))) {
  for (const [, path] of read(f).toString().matchAll(/(?:from|import\() ?'([^'?]+)/g)) check(files.has(normalize(join(dirname(f), path))), `${f}: takes from ${path}, which is not there`)
}
const code = [...files].filter(f => f.endsWith('.js')).map(f => read(f).toString()).join('\n')
check(!/cookie|localStorage|sessionStorage|indexedDB|sendBeacon|XMLHttpRequest|WebSocket|serviceWorker/.test(code), 'the code keeps or sends something')
check(code.match(/\bfetch\(/g).length === 2, 'something else than the engine, the dictionaries and the recording is fetched')

const range = new Set(read('fonts/zen-maru-gothic.css').toString().match(/U\+[0-9A-F]+/g).map(c => parseInt(c.slice(2), 16)))
const missing = headings().filter(c => !range.has(c)).map(c => String.fromCodePoint(c))
check(!missing.length, `the font of the headings has no ${missing.join('')}: run tools/site/font.sh`)
for (const f of ['Sururi', 'mozc-program', 'mozc', 'mozc-dictionary', 'SCOWL', 'Tatoeba', 'Blood', 'Blood-third-party', 'Unicode', 'ZenMaruGothic']) {
  check(existsSync(`${SITE}/licenses/${f}.txt`) && read(`licenses/${f}.txt`).length > 400, `the licence ${f} is missing`)
}

if (wrong.length) {
  console.error(wrong.slice(0, 30).join('\n'))
  console.error(`${wrong.length} things are wrong with the site.`)
  process.exit(1)
}
console.log(`The site is fine: ${lines.length} sentences come out as in the app.`)
