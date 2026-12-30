// Talks to the engine, and keeps what is being typed. It runs in the page and in node.
//
// `Engine` does what app/Sources/SururiEngine does: bytes go in, and bytes come out. `Line` is the part of
// app/Sources/SururiCore that a page needs: typing and taking away at the end of the text, suggestions and
// conversion, without a history. tools/site/test.mjs compares both with the app.

const text = new TextDecoder()

const OPEN = 0, KANA = 2
const ENDED = 1, ENGLISH = 2, OTHER = 4

const isLetter = c => (c | 32) >= 0x61 && (c | 32) <= 0x7a
const isDigit = c => c >= 0x30 && c <= 0x39
const isUpper = c => c >= 0x41 && c <= 0x5a
const isAlphanumeric = c => isLetter(c) || isDigit(c)

function fullWidth(c) {
  const odd = { 0x20: '\u3000', 0x22: '\u201d', 0x27: '\u2019', 0x60: '\u2018', 0x7e: '\u301c', 0x5c: '\uffe5' }
  return odd[c] ?? String.fromCharCode(0xff01 - 0x21 + c)
}

class Engine {
  /// `dictionary` is a Uint8Array. It is copied into the memory of the engine once.
  constructor(instance, dictionary) {
    this.x = instance.exports
    this.dic = this.x.blood_alloc(dictionary.length, 8)
    this.size = dictionary.length
    this.bytes().set(dictionary, this.dic)
    if (this.x.sururi_dic_check(this.dic, this.size) !== 1n) throw new Error('The dictionary is damaged')
    this.room = 1 << 18
    this.in = this.x.blood_alloc(1 << 14, 8)
    this.out = this.x.blood_alloc(this.room, 8)
    this.chars = Array.from({ length: 256 }, (_, i) => this.x.sururi_kana_char(i))
  }

  bytes() {
    if (this.view?.buffer !== this.x.memory.buffer) this.view = new Uint8Array(this.x.memory.buffer)
    return this.view
  }

  /// `tables` is the number of tables behind the dictionary: the user dictionary and the history, all empty here.
  call(name, tables, request) {
    this.bytes().set(request, this.in)
    const none = Array(tables * 2).fill(0)
    const n = Number(this.x[name](this.dic, this.size, ...none, this.in, request.length, this.out, this.room))
    if (n <= 0 || n > this.room) return null
    return this.bytes().slice(this.out, this.out + n)
  }

  kana(codes, katakana = false) {
    let s = ''
    for (const k of codes) {
      const c = this.chars[k]
      if (c) s += String.fromCodePoint(katakana && c >= 0x3041 && c <= 0x3096 ? c + 0x60 : c)
    }
    return s
  }

  few(bits) {
    if (BigInt.asUintN(64, bits) === 0xffffffffffffffffn) return []
    return Array.from({ length: Number(bits & 255n) }, (_, i) => Number((bits >> BigInt(8 * (i + 1))) & 255n))
  }
  flush(state) { return this.few(this.x.sururi_romaji_flush(this.dic, this.size, state)) }
  /// The state after a key, and the codes that came out.
  step(state, key) {
    const bits = BigInt.asUintN(64, this.x.sururi_romaji_step(this.dic, this.size, state, key))
    return bits === 0xffffffffffffffffn ? { state: 0, codes: [key] } : { state: Number(bits & 255n), codes: this.few(bits >> 8n) }
  }
  /// The usual keys for a code.
  spelling(code) { return code < 0x80 ? [code] : this.few(this.x.sururi_romaji_spelling(this.dic, this.size, code)) }

  split(keys, uses, { ended = false, english = true, other = false, before = 0, now = 0, cursor = keys.length } = {}) {
    const n = keys.length
    const r = new Uint8Array(12 + n * 2)
    const v = new DataView(r.buffer)
    v.setUint32(0, now, true)
    v.setUint16(4, before, true)
    v.setUint16(6, n, true)
    v.setUint16(8, cursor, true)
    r[10] = (ended ? ENDED : 0) | (english ? ENGLISH : 0) | (other ? OTHER : 0)
    r.set(keys, 12)
    r.set(uses, 12 + n)
    const d = this.call('sururi_split', 2, r)
    if (!d) return null
    const units = []
    let at = 4
    for (let i = d[2] | d[3] << 8; i > 0; i--) {
      const flags = d[at + 1], from = at + 3
      units.push({
        keys: d[at], codes: [...d.slice(from, from + d[at + 2])], english: !!(flags & 1), waiting: !!(flags & 4),
      })
      at = from + d[at + 2]
    }
    return { state: d[0], units }
  }

  request(reading, { state = 0, typed = [], spans = [], fixed = [], before = 0, now = 0, limit = 9 }) {
    const r = new Uint8Array(18 + reading.length + typed.length + (typed.length ? spans.length : 0) + fixed.length)
    const v = new DataView(r.buffer)
    v.setUint32(0, now, true)
    v.setUint32(4, limit, true)
    v.setUint16(8, before, true)
    r[10] = state
    r[11] = reading.length
    r[12] = typed.length
    r[13] = fixed.length
    let at = 18
    for (const part of [reading, typed, typed.length ? spans : [], fixed]) { r.set(part, at); at += part.length }
    return r
  }

  candidates(d, at, count) {
    const list = []
    for (; count > 0; count--) {
      const parts = d[at + 3]
      let reading = 0, size = 0
      const heads = []
      for (let p = at + 8; p < at + 8 + parts * 6; p += 6) {
        reading += d[p]
        size += d[p + 2] | d[p + 3] << 8
        heads.push({ reading: d[p], head: d[p + 1] })
      }
      const from = at + 8 + parts * 6, head = d[at + 12] | d[at + 13] << 8
      list.push({
        corrected: !!(d[at + 2] & 1), rid: d[at + 4] | d[at + 5] << 8, parts: heads,
        reading: [...d.slice(from, from + reading)], text: text.decode(d.subarray(from + reading, from + reading + size)),
        /// The text of the first part without its particles.
        headText: text.decode(d.subarray(from + reading, from + reading + head)),
      })
      at += d[at] | d[at + 1] << 8
    }
    return list
  }

  predict(reading, options) {
    const d = this.call('sururi_predict', 3, this.request(reading, options))
    return d ? this.candidates(d, 4, new DataView(d.buffer).getUint32(0, true)) : []
  }

  convert(reading, options = {}) {
    const d = this.call('sururi_convert', 3, this.request(reading, { limit: 60, ...options }))
    if (!d) return null
    const v = new DataView(d.buffer)
    const phrases = []
    let at = 4
    for (let i = v.getUint32(0, true); i > 0; i--) {
      phrases.push({
        start: v.getUint16(at, true), length: v.getUint16(at + 2, true),
        candidates: this.candidates(d, at + 12, v.getUint32(at + 4, true)),
      })
      at += 12 + v.getUint32(at + 8, true)
    }
    return phrases
  }
}

/// Which codes are written full width: marks, unless they belong to an English word or a number.
function fullOnes(codes, english) {
  const full = codes.map((c, i) => {
    if (c >= 0x80 || c === 0x20 || isAlphanumeric(c) || english[i]) return false
    return !(i > 0 && isDigit(codes[i - 1])) && !(i + 1 < codes.length && isDigit(codes[i + 1]))
  })
  const open = []
  codes.forEach((c, i) => {
    if ([0x28, 0x5b, 0x7b, 0x3c].includes(c)) open.push(i)
    else if ([0x29, 0x5d, 0x7d, 0x3e].includes(c) && open.length && codes[open.at(-1)] === (c === 0x29 ? 0x28 : c - 2)) {
      full[i] = full[open.pop()]
    }
  })
  return full
}

/// The ASCII characters that are full width everywhere in some of the codes, each with that form.
function widthsIn(codes, full, from = 0, to = codes.length) {
  const table = new Map(), half = new Set()
  for (let i = from; i < to; i++) {
    const c = codes[i]
    if (c >= 0x80) continue
    if (full[i]) table.set(String.fromCharCode(c), fullWidth(c))
    else half.add(String.fromCharCode(c))
  }
  for (const c of half) table.delete(c)
  return table
}

const restyle = (text, table) => Array.from(text, c => table.get(c) ?? c).join('')

const PRINTABLE = Array.from({ length: 0x7f - 0x20 }, (_, i) => 0x20 + i)
const TO_HALF = new Map(PRINTABLE.map(c => [fullWidth(c), String.fromCharCode(c)]))
const TO_FULL = new Map(PRINTABLE.map(c => [String.fromCharCode(c), fullWidth(c)]))

/// The ways to write a phrase that has ASCII in its reading: in its widths, without the duplicates this
/// makes, and with the first one in half and in full width.
function inWidths(texts, codes, full, from = 0, to = codes.length) {
  const table = widthsIn(codes, full, from, to)
  const list = [...new Set(texts.map(t => restyle(t, table)))]
  // The other width of a number is often wanted, and that of a word hardly ever.
  let place = codes.slice(from, to).every(c => c < 0x80 && !isLetter(c)) ? 1 : list.length
  for (const other of [TO_HALF, TO_FULL]) {
    const variant = restyle(list[0], other)
    if (!list.includes(variant)) list.splice(place++, 0, variant)
  }
  return list
}

/// Adds those that are not there yet, the first at `index`, or at the end of a shorter list.
function add(list, texts, index) {
  index = Math.min(index, list.length)
  for (const t of texts) if (!list.includes(t)) list.splice(index++, 0, t)
}

/// How everything begins that follows a noun, but not the endings of 見た and 寝よう.
const BEHIND_NOUNS = [
  'を', 'が', 'は', 'に', 'へ', 'と', 'で', 'も', 'の', 'や', 'か', 'まで', 'より', 'だ', 'なら', 'など', 'じゃ', 'って',
  'こそ', 'しか', 'さえ', 'ばかり', 'くらい', 'ぐらい',
]

const isHiragana = c => c >= 'ぁ' && c <= 'ゖ'

/// How many days it is from today to the day that a word speaks of.
const DAYS = {
  きょう: 0, ほんじつ: 0, ひづけ: 0, あした: 1, あす: 1, みょうにち: 1, あさって: 2, しあさって: 3,
  きのう: -1, さくじつ: -1, おととい: -2, いっさくじつ: -2,
}

/// The date or the time that such a word stands for, in figures.
function written(word, now) {
  const at = new Date(now * 1000)
  if (word === 'いま' || word === 'じこく') {
    const minute = at.getMinutes()
    return [`${at.getHours()}:${minute < 10 ? 0 : ''}${minute}`, `${at.getHours()}時${minute}分`]
  }
  if (!Object.hasOwn(DAYS, word)) return []
  at.setDate(at.getDate() + DAYS[word])
  const month = at.getMonth() + 1, day = at.getDate()
  return [`${at.getFullYear()}/${month}/${day}`, `${month}月${day}日(${'日月火水木金土'[at.getDay()]})`]
}

/// The date or the time that a phrase such as 今日は or 今 speaks of, with the same particles.
function figures(first, engine, now) {
  const [part] = first.parts
  if (first.parts.length !== 1) return []
  const tail = first.text.slice(first.headText.length)
  return written(engine.kana(first.reading.slice(0, part.head)), now).map(head => {
    // Only the ASCII codes and what stands beside them matter for the widths.
    const codes = [...Array.from(head, c => (c < '\x80' ? c.charCodeAt(0) : 0x80)), ...first.reading.slice(part.head)]
    return restyle(head + tail, widthsIn(codes, fullOnes(codes, [])))
  })
}

/// What has been typed, with the cursor always at its end.
export class Line {
  constructor(engine) {
    this.engine = engine
    this.clear()
  }

  clear() {
    this.keys = []
    this.units = []
    this.state = 0
  }

  get now() { return Math.floor(Date.now() / 1000) }

  type(key) {
    this.keys.push({ key, use: OPEN })
    // A kana that stood still may turn out to be a part of the word that is typed.
    for (const k of this.keys) if (!k.spelled) k.use = OPEN
    this.read()
  }

  /// Takes the keys of a field that was changed elsewhere than at its end. Those in front of the change
  /// stay what they are.
  retype(keys) {
    if (!keys.length) return this.clear()
    let same = 0
    while (same < keys.length && this.keys[same]?.key === keys[same]) same++
    this.keys.length = same
    for (const key of keys.slice(same)) this.keys.push({ key, use: OPEN })
    for (const k of this.keys) if (!k.spelled) k.use = OPEN
    this.read()
  }

  read(ended = false) {
    const s = this.engine.split(this.keys.map(k => k.key), this.keys.map(k => k.use), { ended, now: this.now })
    if (!s) return
    this.units = s.units
    this.state = s.state
  }

  /// Takes away the last character that is shown. The others stay what they are.
  backspace() {
    const unit = this.units.at(-1)
    if (!unit) return
    if (unit.waiting) {
      this.keys.pop()
      unit.keys--
      unit.codes.pop()
      this.state = unit.codes.reduce((state, key) => this.engine.step(state, key).state, 0)
      if (!unit.codes.length) this.units.pop()
    } else {
      this.replace(unit.codes.slice(0, -1))
      this.settle()
    }
    if (!this.keys.length) this.clear()
  }

  /// Puts codes with their usual keys in the place of the last unit.
  replace(codes) {
    this.keys.length -= this.units.pop().keys
    if (!codes.length) return
    const keys = codes.flatMap(c => this.engine.spelling(c))
    for (const key of keys) this.keys.push({ key, use: KANA, spelled: true })
    this.units.push({ keys: keys.length, codes, english: false, waiting: false })
  }

  /// The n of nka made ん only thanks to the k. Once that is gone it needs the keys that make it alone.
  settle() {
    const unit = this.units.at(-1)
    if (!unit || unit.english || unit.waiting) return
    let state = 0
    for (const k of this.keys.slice(-unit.keys)) state = this.engine.step(state, k.key).state
    if (state === 0) return
    this.units.pop()
    const own = this.keys.splice(-unit.keys)
    this.settle()
    this.keys.push(...own)
    this.units.push(unit)
    this.replace(unit.codes)
  }

  /// The pieces that are shown, each with the keys that made it.
  pieces() {
    const codes = this.units.flatMap(u => u.codes)
    const english = this.units.flatMap(u => u.codes.map(() => u.english))
    const full = fullOnes(codes, english)
    let code = 0, key = 0, last = null
    return this.units.map(u => {
      const from = code, keyFrom = key
      code += u.codes.length
      key += u.keys
      const behindWord = last?.english && isLetter(last.codes.at(-1))
      last = u
      let shown = ''
      for (let i = from; i < code; i++) {
        const c = codes[i]
        shown += u.waiting ? (behindWord ? String.fromCharCode(c) : fullWidth(c))
          : c < 0x80 ? (full[i] ? fullWidth(c) : String.fromCharCode(c)) : this.engine.kana([c])
      }
      return {
        text: shown, english: u.english, waiting: u.waiting,
        keys: String.fromCharCode(...this.keys.slice(keyFrom, key).map(k => k.key)),
      }
    })
  }

  get text() { return this.pieces().map(p => p.text).join('') }

  suggest(limit = 9) {
    const settled = this.units.filter(u => !u.waiting)
    const reading = settled.flatMap(u => u.codes)
    if (reading.length > 250 || this.keys.length > 255) return []
    const spans = settled.flatMap(u => u.codes.map((_, i) => (i ? 0 : u.keys)))
    const list = this.engine.predict(reading, {
      state: this.state, typed: this.keys.map(k => k.key), spans, now: this.now, limit,
    })
    const shown = this.units.flatMap(u => u.codes)
    const shownEnglish = this.units.flatMap(u => u.codes.map(() => u.english))
    for (const c of list) if (c.reading.some(k => k < 0x80)) c.text = this.widths(c.text, c.reading, shown, shownEnglish)
    const words = this.units.filter(u => u.english && u.codes.every(isLetter)).length
    if (list[0]?.corrected && words > 1) {
      const text = this.text
      return [{ text, reading, corrected: false, parts: [] }, ...list.filter(c => c.text !== text)].slice(0, limit)
    }
    return list
  }

  /// A suggestion with its marks as wide as they are in the input that it goes on from.
  widths(text, codes, shown, shownEnglish) {
    const english = codes.map((c, i) => c < 0x80 && i > 0 && i + 1 < codes.length && isAlphanumeric(codes[i - 1]) && isAlphanumeric(codes[i + 1]))
    const lower = c => (isUpper(c) ? c | 32 : c)
    for (let i = 0; i < shown.length && i < codes.length && lower(shown[i]) === lower(codes[i]); i++) english[i] = shownEnglish[i]
    return restyle(text, widthsIn(codes, fullOnes(codes, english)))
  }

  /// Cuts everything into phrases, each with the ways to write it.
  convert(fixed = []) {
    if (!this.keys.length) return []
    const keep = [this.units, this.state]
    this.read(true)
    const units = this.units.flatMap(u => {
      if (!u.waiting) return [u]
      const made = this.engine.flush(this.state)
      return (made.length === u.keys ? made : u.codes).map(c => ({ keys: 1, codes: [c], english: c < 0x80, waited: true }))
    })
    ;[this.units, this.state] = keep
    const codes = units.flatMap(u => u.codes)
    const english = units.flatMap(u => u.codes.map(() => u.english))
    const phrases = this.engine.convert(codes, { fixed, now: this.now })
    if (!phrases) return null
    // Where the keys of each code begin, and where the codes of each unit do.
    const starts = [], firsts = []
    let key = 0
    for (const u of units) { firsts.push(starts.length); u.codes.forEach(() => starts.push(key)); key += u.keys }
    starts.push(key)
    const full = fullOnes(codes, english)
    // The keys that the person has typed for some of the codes.
    const keysIn = (from, to) => units.flatMap((u, i) => {
      const first = firsts[i], end = first + u.codes.length
      if (from <= first && end <= to) return this.keys.slice(starts[first], starts[first] + u.keys).map(k => k.key)
      return u.codes.slice(Math.max(0, from - first), Math.max(0, to - first)).flatMap(c => this.engine.spelling(c))
    })
    // Some of the codes as they are shown.
    const shown = (from, to) => codes.slice(from, to)
      .map((c, i) => (c >= 0x80 ? this.engine.kana([c]) : full[from + i] ? fullWidth(c) : String.fromCharCode(c))).join('')
    // The right id of the word in front.
    let before = 0
    return phrases.map(p => {
      const end = p.start + p.length, [first] = p.candidates, [part] = first.parts
      const texts = p.candidates.map(c => c.text)
      const list = codes.slice(p.start, end).some(c => c < 0x80) ? inWidths(texts, codes, full, p.start, end) : texts
      const own = units.filter((_, i) => firsts[i] >= p.start && firsts[i] < end)
      add(list, this.other(keysIn(p.start, end), own.some(u => u.english && !u.waited), before), 2)
      before = first.rid
      add(list, figures(first, this.engine, this.now), 2)
      // The keys as they were typed, with what stands behind a noun in kana: mozcを, but neyou.
      let split = end
      if (part && part.head < p.length) {
        const head = [...first.headText]
        const isInflected = isHiragana(head.at(-1)) && !head.every(isHiragana)
        const at = p.start + part.head
        if (!isInflected && BEHIND_NOUNS.some(noun => shown(at, end).startsWith(noun))) split = at
      }
      add(list, [String.fromCharCode(...keysIn(p.start, split)) + shown(split, end)], 8)
      const kana = own.findIndex(u => !u.english)
      return { from: starts[p.start], to: starts[end],
        letters: kana < 0 ? starts[end] - starts[p.start] : own.slice(0, kana).reduce((n, u) => n + u.keys, 0),
        choices: list }
    })
  }

  /// What a phrase can be when its keys are read in the other language, such as demo for でも.
  other(keys, isEnglish, before) {
    const s = this.engine.split(keys, keys.map(() => OPEN), {
      ended: true, english: !isEnglish, other: !isEnglish, before, now: this.now,
    })
    if (!s?.units.length || (isEnglish && s.units.some(u => u.english))) return []
    const codes = s.units.flatMap(u => u.codes)
    const limit = codes.some(isLetter) ? 1 : 3
    const phrases = this.engine.convert(codes, { fixed: [codes.length], now: this.now, limit })
    if (phrases?.length !== 1) return []
    let list = phrases[0].candidates.map(c => c.text)
    if (codes.some(c => c < 0x80)) {
      list = inWidths(list, codes, fullOnes(codes, s.units.flatMap(u => u.codes.map(() => u.english))))
    }
    return list.slice(0, limit)
  }
}

export async function open(wasm, dictionary) {
  const { instance } = await WebAssembly.instantiate(wasm, {})
  return new Engine(instance, dictionary)
}
