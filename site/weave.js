// Where the typed keys, the kana and the conversion stand. Only numbers and strings here, so that the page can
// move them and the build can draw them into a file.

/// A frame is what there is after a key: `keys`, a string; `units`, each [text, number of keys, kind] with
/// kind 0 for kana, 1 for letters and 2 for keys that wait; and `phrases`, each [text, number of keys,
/// how many of them are an English word at its front].
export function frameOf(line, phrases) {
  return {
    keys: String.fromCharCode(...line.keys.map(k => k.key)),
    units: line.pieces().map(p => [p.text, p.keys.length, p.waiting ? 2 : p.english ? 1 : 0]),
    phrases: phrases.map(p => [p.choices[p.selected ?? 0], p.to - p.from, p.letters]),
  }
}

const WIDE = {
  key: 23, cell: 40, kana: 38, text: 68, rowKey: 48, rowKana: 58, rowText: 98, gap1: 66, gap2: 70, round: 24, min: .5, max: 1.2, edge: 72,
}
/// For a high window, for a low one and for a phone.
export const SIZES = [WIDE, { ...WIDE, text: 64, rowText: 92, gap1: 54, gap2: 58 }, {
  key: 17, cell: 22, kana: 23, text: 36, rowKey: 36, rowKana: 40, rowText: 64, gap1: 52, gap2: 56, round: 17, min: .74, max: 1, edge: 14,
}]

export const heightOf = s => s.rowKey + s.gap1 + s.rowKana + s.gap2 + s.rowText + 16

const isAscii = c => c.codePointAt(0) < 0x80

/// A phrase as pieces of one colour: an English word, and the particles behind it.
function cut([text, keys, letters]) {
  const chars = [...text]
  let n = 0
  while (n < chars.length && isAscii(chars[n])) n++
  if (letters && n && letters < keys && n < chars.length) {
    return [[chars.slice(0, n).join(''), letters, 1], [chars.slice(n).join(''), keys - letters, 0]]
  }
  return [[text, keys, letters >= keys && n === chars.length ? 1 : 0]]
}

const PAD = 14, END = 10, JOINT = 8, AIR = 7
/// Half of what is between two bands.
export const GAP = 3

/// The pieces of one colour, each with its keys from `a` up to `b`. Without a conversion each kind of unit is one.
export function piecesOf(frame) {
  const pieces = [], kinds = frame.units.flatMap(([, keys, kind]) => Array(keys).fill(kind))
  let at = 0, start = 0, last = -1
  // Phrases of the same keys have the same shade, so that one sees when their kanji differ.
  const shades = new Map()
  const shadeOf = (i, keys) => {
    const typed = frame.keys.slice(start, start += keys), known = shades.get(typed)
    last = known !== undefined && known !== last ? known : i % 3 === last ? (i + 1) % 3 : i % 3
    if (known === undefined) shades.set(typed, last)
    return last
  }
  frame.phrases.forEach((phrase, i) => {
    const shade = shadeOf(i, phrase[1])
    for (const [text, keys, kind] of cut(phrase)) {
      const waits = frame.focus === undefined && kinds.slice(at, at + keys).every(k => k === 2)
      pieces.push({ a: at, b: at += keys, text, look: waits ? 'waiting' : kind ? 'letters' : `tone${shade}`, focus: frame.focus === i })
    }
  })
  if (pieces.length) return pieces
  for (const [, keys, kind] of frame.units) {
    const look = kind === 2 ? 'waiting' : kind ? 'letters' : 'tone0', last = pieces.at(-1)
    if (last?.look === look) last.b = at += keys
    else pieces.push({ a: at, b: at += keys, look })
  }
  return pieces
}

/// The room on both sides of each kana, so that the gap between two pieces does not run through a letter.
function roomOf(frame, pieces) {
  const edges = new Set(pieces.map(p => p.a)), end = frame.keys.length
  let at = 0
  return frame.units.map(([, keys]) => {
    const from = at
    at += keys
    return [from === 0 ? END : edges.has(from) ? JOINT : 0, at === end ? END : edges.has(at) ? JOINT : 0]
  })
}

/// How wide each row is at a scale of 1.
function widthsOf(frame, s, measure, pieces = piecesOf(frame), room = roomOf(frame, pieces)) {
  return {
    top: frame.keys.length * s.cell + pieces.length * 2 * AIR,
    mid: frame.units.reduce((w, u, i) => w + measure(u[0]) * s.kana + room[i][0] + room[i][1], 0),
    low: frame.phrases.flatMap(cut).reduce((w, p) => w + measure(p[0]) * s.text + PAD * 2, 0),
  }
}

/// How much there is between the margins, which are those of the page.
const between = (s, width) => width - 2 * Math.min(s.edge, width / 20)

/// Whether a frame can be seen from end to end.
export function fits(frame, s, width, measure) {
  return Math.max(...Object.values(widthsOf(frame, s, measure))) * s.min <= between(s, width)
}

/// Where each row has the boundary in front of each key, and in `spot` where the keys stand. `k` is the scale.
/// `end` is the frame that this one is on its way to: every row begins where it will begin then, so that no key
/// moves the ones before it. That is of no use for one that will not fit.
export function layout(frame, s, width, measure, end = frame) {
  if (end !== frame && !fits(end, s, width, measure)) return layout(frame, s, width, measure)
  const n = frame.keys.length, pieces = piecesOf(frame), room = roomOf(frame, pieces)
  const last = end === frame ? pieces : piecesOf(end)
  const rows = widthsOf(end, s, measure, last, end === frame ? room : roomOf(end, last))
  const wide = Math.max(rows.top, rows.mid, rows.low, 1)
  const space = between(s, width), k = width ? Math.min(s.max, Math.max(s.min, space / wide)) : 1
  // The end stays in sight when it does not fit.
  const place = w => (!width ? 0 : w > space ? (width + space) / 2 - w : (width - w) / 2)
  const fill = (row, from, to, keys) => { for (let i = 0; i < keys; i++) row.push(from + (to - from) * i / keys) }

  const top = [], spot = [], mid = [], low = [], edges = new Set(last.flatMap(p => [p.a, p.b]))
  let x = place(rows.top * k)
  // The keys at both ends of a phrase keep away from its edge.
  for (let i = 0; i <= n; i++) {
    const air = edges.has(i) ? AIR * k : 0
    if (i) x += air
    top.push(x)
    x += air
    if (i < n) spot.push(x + s.cell * k / 2)
    x += s.cell * k
  }
  x = place(rows.mid * k)
  frame.units.forEach(([text, keys], i) => {
    const w = (measure(text) * s.kana + room[i][0] + room[i][1]) * k
    fill(mid, x, x + w, keys)
    x += w
  })
  mid.push(x)
  x = place(rows.low * k)
  for (const [text, keys] of frame.phrases.flatMap(cut)) {
    const w = (measure(text) * s.text + PAD * 2) * k
    fill(low, x, x + w, keys)
    x += w
  }
  while (low.length <= n) low.push(x)
  return { k: [k], top, spot, mid, low: frame.phrases.length ? low : [...mid], wide }
}

const ON = { letters: 'on-letters', waiting: 'on-waiting' }

const r = v => Math.round(v * 10) / 10

/// A curve that leaves and arrives upright, as the line of the mark does.
const flow = (y, x2, y2) => `C${r(y[0])} ${r((y[1] + y2) / 2)} ${r(x2)} ${r((y[1] + y2) / 2)} ${r(x2)} ${r(y2)}`

/// The shapes and the texts for a frame: { bands: [[class, path]], texts: [[class, x, y, size, text]],
/// caret: [x, from y, to y, class] }. A band holds a phrase together from its keys to the conversion.
export function shapes(frame, s, { k: [k], top, spot, mid, low }) {
  const y1 = s.rowKey, y2 = y1 + s.gap1, y3 = y2 + s.rowKana, y4 = y3 + s.gap2, y5 = y4 + s.rowText
  const bands = [], texts = [], pieces = piecesOf(frame), room = roomOf(frame, pieces)
  for (const { a, b, text, look } of pieces) {
    const [[t0, t1], [m0, m1], [l0, l1]] = [top, mid, low].map(row => [row[a], row[b]])
    const c = Math.min(s.round * .6, (t1 - t0) / 2), q = Math.min(s.round, (l1 - l0) / 2)
    bands.push([`band ${look}`, `M${r(t0)} ${r(c)}Q${r(t0)} 0 ${r(t0 + c)} 0L${r(t1 - c)} 0Q${r(t1)} 0 ${r(t1)} ${r(c)}L${r(t1)} ${y1}${flow([t1, y1], m1, y2)}L${r(m1)} ${y3}${flow([m1, y3], l1, y4)}`
      + `L${r(l1)} ${r(y5 - q)}Q${r(l1)} ${y5} ${r(l1 - q)} ${y5}L${r(l0 + q)} ${y5}Q${r(l0)} ${y5} ${r(l0)} ${r(y5 - q)}L${r(l0)} ${y4}${flow([l0, y4], m0, y3)}L${r(m0)} ${y2}${flow([m0, y2], t0, y1)}Z`])
    if (text) texts.push([ON[look] ?? 'on-kana', (low[a] + low[b]) / 2, y4 + s.rowText / 2 + s.text * k * .36, s.text * k, text])
  }
  const focused = pieces.filter(p => p.focus)
  if (focused.length) bands.push(['focus', `M${r(low[focused[0].a] + s.round)} ${y5 + 10}L${r(low[focused.at(-1).b] - s.round)} ${y5 + 10}`])
  let at = 0
  const lookOf = i => pieces.find(p => i >= p.a && i < p.b)?.look
  frame.units.forEach(([text, keys], i) => {
    const from = at
    at += keys
    const x0 = mid[from] + room[i][0] * k, x1 = mid[at] - room[i][1] * k
    const look = lookOf(from)
    texts.push([ON[look] ?? 'on-kana', (x0 + x1) / 2, y2 + s.rowKana / 2 + s.kana * k * .36, s.kana * k, text])
    for (let j = from; j < at; j++) {
      const size = s.key * Math.max(k, .7)
      texts.push([ON[look] ?? 'on-kana', spot[j], y1 / 2 + size * .36 + 2, size, frame.keys[j]])
    }
  })
  return { bands, texts, caret: [r((mid.at(-1) ?? 0) - END * k + 3), y2 + 10, y3 - 10, /tone/.test(pieces.at(-1)?.look) ? 'caret' : 'caret dark'] }
}

const escape = s => s.replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c])

/// The whole drawing as SVG, with its rows in the middle if `isCentered`. The widths of the letters are not known here, so every text is told its own.
export function draw(frame, s, measure, className, isCentered) {
  let l = layout(frame, s, 0, measure)
  if (isCentered) l = layout(frame, { ...s, edge: 0, min: 1, max: 1 }, l.wide, measure)
  const { bands, texts } = shapes(frame, s, l)
  const kinds = new Map()
  for (const [look, x, y, size, text] of texts) {
    const key = `${look}" font-size="${r(size)}`
    const w = [...text].length > 1 ? ` textLength="${r(measure(text) * size)}" lengthAdjust="spacingAndGlyphs"` : ''
    kinds.set(key, (kinds.get(key) ?? '') + `<text x="${r(x)}" y="${r(y)}"${w}>${escape(text)}</text>`)
  }
  return `<svg class="loom ${className}" viewBox="0 0 ${Math.ceil(l.wide)} ${heightOf(s) - 14}" width="${Math.ceil(l.wide)}" aria-hidden="true">`
    + bands.map(([look, d]) => `<path class="${look}" d="${d}"/>`).join('')
    + [...kinds].map(([k, t]) => `<g class="${k}">${t}</g>`).join('') + '</svg>'
}
