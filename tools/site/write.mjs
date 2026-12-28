// Writes the finished site into build/site from site/, and from the engine and the dictionaries in build/web.
// tools/build-site.sh runs it.
import { createHash } from 'node:crypto'
import { cpSync, existsSync, mkdirSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs'
import { gzipSync } from 'node:zlib'
import { open, Line } from '../../site/engine.js'
import { draw, frameOf, SMALL, WIDE, PHONE } from '../../site/weave.js'
import { drawings, plays } from './examples.mjs'

const OUT = 'build/site'
rmSync(OUT, { recursive: true, force: true })
cpSync('site', OUT, { recursive: true, filter: f => !f.endsWith('.DS_Store') && !f.endsWith('sentences.txt') })
const mark = name => readFileSync(`art/mark/${name}.svg`, 'utf8')
for (const f of ['favicon.svg', 'favicon-32.png', 'touch-icon-180.png']) cpSync(`art/mark/${f}`, `${OUT}/${f}`)

// The window that searches the history, drawn by the app. The section about it waits until both pictures are there.
const pictures = ['light', 'dark'].map(look => [`docs/images/history-${look}.png`, `${OUT}/history-${look}.png`])
const hasPictures = pictures.every(([from]) => existsSync(from))
if (hasPictures) for (const [from, to] of pictures) cpSync(from, to)
else console.error('docs/images/history-light.png or history-dark.png is missing, so the site does not show the window of the history.')
const preview = 'docs/images/social-preview.png'
if (existsSync(preview)) cpSync(preview, `${OUT}/social-preview.png`)
else console.error(`${preview} is missing, so links to the site will have no picture.`)

const pack = (from, to) => {
  const packed = gzipSync(readFileSync(from), { level: 9 })
  writeFileSync(`${OUT}/${to}`, packed)
  return packed.length
}
const sizes = {
  wasm: pack('build/web/sururi.wasm', 'sururi.wasm.gz'),
  web: pack('build/web/words.dic', 'words.dic.gz'),
  whole: pack('build/sururi.dic', 'sururi.dic.gz'),
}

// What the engine of the site does with the examples, with the dictionary of the app.
const engine = await open(readFileSync('build/web/sururi.wasm'), new Uint8Array(readFileSync('build/sururi.dic')))
function record(keys) {
  const line = new Line(engine)
  return [...keys].map(key => {
    line.type(key.charCodeAt(0))
    return { ...frameOf(line, line.convert()), suggestions: line.suggest(3).map(c => [c.text, c.corrected]) }
  })
}
writeFileSync(`${OUT}/recording.json`, JSON.stringify({ wide: plays.wide.map(record), narrow: plays.narrow.map(record) }))

// About as wide as the letters of the typeface. The drawing tells every text its width.
const ASCII = { i: .28, l: .28, j: .3, '.': .3, ',': .3, ':': .3, '/': .42, t: .36, f: .34, r: .4, m: .88, w: .78, '-': .4, '@': .95 }
const measure = text => [...text].reduce((w, c) => w + (c > '~' ? 1 : ASCII[c] ?? (/[A-Z]/.test(c) ? .7 : .57)), 0)

const inline = (svg, name, attributes) => svg.replace(/<svg [^>]*viewBox="([^"]*)"[^>]*>\s*<title>[^<]*<\/title>/, `<svg class="${name}" viewBox="$1" ${attributes}>`).trim()
const html = s => s.replace(/[&<>"]/g, c => `&#${c.charCodeAt(0)};`)

// Everything that was measured comes from docs/numbers.json, as in the README.
const measured = JSON.parse(readFileSync('docs/numbers.json', 'utf8'))
const rows = measured.groups.flatMap(g => g.rows)
function result(en, value) {
  const row = en === 'unbroken' ? measured.unbroken : rows.find(r => r.en === en)
  if (!row?.[value]) throw new Error(`docs/numbers.json has no ${value} for: ${en}`)
  const n = row[value].result
  // The hundredth of a millisecond counts where there is one.
  return row.unit === 'ms' && n < 1 && Number.isInteger(+(n * 100).toFixed(6)) ? n.toFixed(2) : String(n)
}
const [year, month, day] = measured.date.split('-').map(Number)
const numbers = {
  'key-median': result('One key, history of 1,000,000', 'median'),
  'key-most': result('One key, history of 1,000,000', 'p99'),
  'long-most': result('unbroken', 'p99'),
  start: result('Start to first conversion, history of 100,000', 'single'),
  memory: result('Memory, history of 100,000', 'single'),
  app: result('Size of the app', 'single'),
  'machine-ja': measured.machine.ja, 'machine-en': measured.machine.en,
  'date-ja': `${year} 年 ${month} 月 ${day} 日`,
  'date-en': new Date(Date.UTC(year, month - 1, day)).toLocaleDateString('en-GB', { day: 'numeric', month: 'long', year: 'numeric', timeZone: 'UTC' }),
}
const png = hasPictures ? readFileSync(pictures[0][0]) : null
const parts = {
  ...numbers, 'history-width': png && png.readUInt32BE(16) / 2, 'history-height': png && png.readUInt32BE(20) / 2,
  mark: inline(mark('mark-line'), 'mark', 'aria-hidden="true"').replace('<path ', '<path pathLength="1" '),
  'name-ja': inline(mark('name-ja'), 'name', 'role="img" aria-label="するり"'),
  'name-en': inline(mark('name-en'), 'name', 'role="img" aria-label="Sururi"'),
  'web-bytes': sizes.web, 'whole-bytes': sizes.whole,
  'web-size': `${(sizes.web / 1e6).toFixed(1)} MB`, 'whole-size': `${(sizes.whole / 1e6).toFixed(1)} MB`,
}

const edit = (file, change) => writeFileSync(`${OUT}/${file}`, change(readFileSync(`${OUT}/${file}`, 'utf8')))
const fill = s => s.replace(/{{([\w-]+)}}/g, (all, name) => parts[name] ?? all)
edit('style.css', fill)

const version = createHash('sha256')
for (const f of readdirSync(OUT, { recursive: true }).sort()) {
  if (/\.(js|css|gz|json|woff2)$/.test(f)) version.update(readFileSync(`${OUT}/${f}`))
}
const stamp = version.digest('hex').slice(0, 10)
for (const f of ['page.js', 'loom.js']) edit(f, s => s.replaceAll('?v=dev', `?v=${stamp}`))

const pages = ['index.html', 'en/index.html', 'licenses.html']
for (const page of pages) {
  edit(page, s => fill(s
    .replace(/<!-- if history -->\n([^]*?)<!-- end -->\n\n/g, hasPictures ? '$1' : '')
    .replaceAll('?v=dev', `?v=${stamp}`)
    .replace(/<!-- draw (\w+) -->/g, (_, name) => {
      const { wide, narrow } = drawings[name], last = keys => record(keys).at(-1)
      return draw(last(wide), name === 'main' ? WIDE : SMALL, measure, narrow ? 'wide' : '', name === 'main')
        + (narrow ? draw(last(narrow), PHONE, measure, 'narrow', name === 'main') : '')
    })
    .replace(/<!-- choices (\w+) (\S+) -->/g, (_, name, slip) => '<ol class="choices" lang="ja">'
      + record(drawings[name].wide).at(-1).suggestions.map(([t, c]) => `<li><span>${html(t)}${c ? `<small>${slip}</small>` : ''}</span></li>`).join('') + '</ol>')))
}

// What a visitor loads before typing, packed as GitHub Pages does it.
const loads = ['style.css', 'page.js', 'engine.js', 'weave.js', 'loom.js', 'recording.json', 'favicon.svg', 'fonts/zen-maru-gothic.css']
const packed = f => gzipSync(readFileSync(`${OUT}/${f}`)).length
const before = loads.reduce((n, f) => n + packed(f), readFileSync(`${OUT}/fonts/zen-maru-gothic.woff2`).length)
for (const page of pages) {
  const kilobytes = `${Math.ceil((before + packed(page)) / 1000)} KB`
  edit(page, s => s.replaceAll('{{before-size}}', kilobytes))
  console.log(`${page}: ${kilobytes} before anybody types`)
}
console.log(`engine ${sizes.wasm} bytes, dictionary ${sizes.web}, dictionary of the app ${sizes.whole}`)
