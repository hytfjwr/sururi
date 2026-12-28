// The page: takes keys, shows what the engine makes of them, and plays a recording until somebody types.
import { open, Line } from './engine.js?v=dev'
import { frameOf, WIDE, SHORT, PHONE } from './weave.js?v=dev'
import { Loom } from './loom.js?v=dev'

const TEXT = {
  ja: {
    size: n => `${(n / 1e6).toFixed(1)} MB`,
    playing: '再生中です。エンジンが出した結果を記録したもので、打ち始めると本物に替わります。',
    loading: 'エンジンと辞書を読み込んでいます。打ったキーは覚えています。',
    failed: '読み込めませんでした。もう一度打つと、やり直します。',
    ready: 'エンジンが動いています。',
    time: ms => `1 打鍵の処理は、このブラウザで平均 ${ms} ミリ秒です。候補と変換を毎回作っています。`,
    small: '語を減らした辞書を使っています。',
    change: size => `アプリと同じ辞書に替える（${size}）`,
    whole: 'アプリと同じ辞書を使っています。',
    kana: 'お使いの日本語入力が、先に変換しています。英字の入力に替えて、ローマ字で打ってください。',
    slip: 'もしかして',
  },
  en: {
    size: n => `${(n / 1e6).toFixed(1)} MB`,
    playing: 'This is a recording of what the engine did. It gives way to the real one when you start typing.',
    loading: 'Loading the engine and the dictionary. Your keys are kept.',
    failed: 'That could not be loaded. Type again to retry.',
    ready: 'The engine is running.',
    time: ms => `A key takes ${ms} ms on average in this browser, with suggestions and a conversion each time.`,
    small: 'This is a dictionary with fewer words.',
    change: size => `Change to the one of the app (${size})`,
    whole: 'This is the dictionary of the app.',
    kana: 'Your own input method converts the keys first. Switch it to plain letters, and type Japanese in Latin letters.',
    slip: 'もしかして',
  },
}[document.documentElement.lang]

const $ = id => document.getElementById(id)
const hero = $('hero'), input = $('input'), choices = $('choices'), status = $('status'), notice = $('notice'), done = $('done'), said = $('said')
const script = document.querySelector('script[data-web]'), root = script.dataset.root, version = new URL(import.meta.url).search
const SMALL = { file: 'words.dic.gz', bytes: +script.dataset.web }, WHOLE = { file: 'sururi.dic.gz', bytes: +script.dataset.whole }
const LONGEST = 200

const calm = matchMedia('(prefers-reduced-motion: reduce)'), touch = matchMedia('(pointer: coarse)')
const size = () => (innerWidth <= 640 ? PHONE : innerHeight < 860 ? SHORT : WIDE)
/// The still drawing for narrow screens goes, and the other one becomes the live one.
function takeStill() {
  const [svg, ...others] = document.querySelectorAll('.surface .loom')
  for (const e of others) e.remove()
  svg.setAttribute('class', 'loom')
  return svg
}
const loom = new Loom(takeStill(), size())
addEventListener('resize', () => { if (loom.size !== size()) loom.resize(size()) })

// ---- The engine and its dictionary

let line = null, loaded = null, loading = null

/// A gzip file, with word of how much has come. Some servers unpack it on the way.
async function unpack(file, tell) {
  const answer = await fetch(root + file + version)
  if (!answer.ok || !answer.body) throw new Error(file)
  const parts = []
  let size = 0
  for (const reader = answer.body.getReader(); ;) {
    const { done, value } = await reader.read()
    if (done) break
    parts.push(value)
    tell(size += value.length)
  }
  const blob = new Blob(parts), head = new Uint8Array(await blob.slice(0, 2).arrayBuffer())
  if (head[0] !== 0x1f || head[1] !== 0x8b) return new Uint8Array(await blob.arrayBuffer())
  return new Uint8Array(await new Response(blob.stream().pipeThrough(new DecompressionStream('gzip'))).arrayBuffer())
}

let program = null
function load(which) {
  if (loading) return
  const bar = document.createElement('progress')
  bar.max = which.bytes
  bar.value = 0
  bar.setAttribute('aria-label', TEXT.loading)
  status.replaceChildren(paragraph(TEXT.loading), bar)
  loading = which
  Promise.all([program ?? unpack('sururi.wasm.gz', () => {}), unpack(which.file, n => { bar.value = Math.min(n, which.bytes) })])
    .then(async ([wasm, dictionary]) => {
      const engine = await open(program = wasm, dictionary)
      const next = new Line(engine)
      if (line) {
        next.keys = line.keys
        if (next.keys.length) next.read()
      }
      line = next
      loaded = which
      loading = null
      for (const key of waiting.splice(0)) press(key)
      refresh()
    })
    .catch(() => {
      loading = null
      if (loaded) refresh()
      status.prepend(paragraph(TEXT.failed))
      if (!loaded) status.replaceChildren(paragraph(TEXT.failed))
    })
}

// ---- Typing

/// 'typing', 'choosing' a suggestion, or 'converting' with a phrase in focus.
let stage = 'typing', at = 0, list = [], phrases = []
/// Keys that came before the engine did.
const waiting = []
let count = 0, sum = 0
/// What was committed last was picked and ends in an English word. The next one needs a space.
let wantsSpace = false

/// Long suggestions, and those on phones, take a line or more each.
const limit = () => (size() === PHONE || line.keys.length > 24 ? 3 : 6)
const isBusy = () => (line ? line.keys.length : waiting.length) > 0
const chosen = () => (stage === 'choosing' ? list[at].text : phrases.map(p => p.choices[p.selected ?? 0]).join(''))

function start() {
  if (hero.classList.contains('live')) return
  clearTimeout(ticket)
  hero.classList.add('live')
  done.textContent = ''
  status.replaceChildren()
  show({ keys: '', units: [], phrases: [] })
  offer([])
}

function press(key) {
  start()
  notice.hidden = true
  if (!line) {
    if (key === 'Backspace') waiting.pop()
    else if (key === 'Escape') waiting.length = 0
    else if (waiting.length < LONGEST) waiting.push(key)
    const keys = waiting.filter(k => k.length === 1 && k !== ' ')
    show({ keys: keys.join(''), units: keys.map(k => [k, 1, 2]), phrases: [] })
    offer([])
    return load(SMALL)
  }
  const from = performance.now()
  if (key === 'Enter') return commit()
  if (key === 'Escape' || key === 'Backspace') {
    if (stage !== 'typing') stage = 'typing'
    else if (key === 'Escape') line.clear()
    else line.backspace()
    return refresh()
  }
  if (!line.keys.length && (key === ' ' || key.length > 1)) return
  if (stage === 'converting') {
    const p = phrases[at], n = p.choices.length
    const turn = { ' ': 1, ArrowDown: 1, ArrowUp: -1 }[key], move = { ArrowRight: 1, ArrowLeft: -1 }[key]
    if (turn) p.selected = ((p.selected ?? 0) + turn + n) % n
    else if (move) at = (at + move + phrases.length) % phrases.length
    else if (/^[1-9]$/.test(key)) pick(Math.floor((p.selected ?? 0) / 9) * 9 + +key - 1)
    else return goOn(key)
    return refresh()
  }
  if (stage === 'choosing') {
    if (key === 'ArrowDown' || key === ' ') at = (at + 1) % list.length
    else if (key === 'ArrowUp') at ? at-- : (stage = 'typing')
    else if (/^[1-9]$/.test(key)) at = Math.min(+key, list.length) - 1
    else if (key.length === 1) return goOn(key)
    else stage = 'typing'
    return refresh()
  }
  if (key === ' ') [stage, at] = ['converting', 0]
  else if (key === 'ArrowDown') { if (list.length) [stage, at] = ['choosing', 0] }
  else if (key.length > 1) return
  else {
    if (line.keys.length >= LONGEST) commit()
    line.type(key.charCodeAt(0))
    phrases = line.convert() ?? []
    list = line.suggest(limit())
    count++
    sum += performance.now() - from
    return refresh(false)
  }
  refresh()
}

/// Picks a way to write the phrase in focus, and goes on to the next phrase.
function pick(i) {
  if (i >= phrases[at].choices.length) return
  phrases[at].selected = i
  if (at + 1 < phrases.length) at++
}

function goOn(key) {
  commit()
  wantsSpace = /[A-Za-z][0-9+#]*$/.test(done.textContent)
  press(key)
}

function commit() {
  if (!line.keys.length) return
  if (stage === 'typing' && !phrases.length) return
  const text = chosen()
  done.textContent = (done.textContent + (wantsSpace && /^[A-Za-z0-9]/.test(text) ? ' ' : '') + text).slice(-200)
  wantsSpace = false
  say(text)
  line.clear()
  stage = 'typing'
  refresh()
}

function refresh(again = true) {
  if (again && stage === 'typing') {
    phrases = line.convert() ?? []
    list = line.keys.length ? line.suggest(limit()) : []
  }
  const frame = frameOf(line, phrases)
  if (stage === 'converting') frame.focus = at
  show(frame)
  if (stage === 'converting') {
    const p = phrases[at], selected = p.selected ?? 0, page = Math.floor(selected / 9) * 9
    offer(p.choices.slice(page, page + 9).map(text => ({ text })), selected - page, i => { pick(page + i); refresh() })
    say(p.choices[selected])
  } else {
    offer(list, stage === 'choosing' ? at : -1, i => { [stage, at] = ['choosing', i]; commit() })
    if (stage === 'choosing') say(list[at].text)
    else if (phrases.length) say(chosen(), 900)
  }
  // The field holds the keys, so that a touch keyboard that works on whole words sees what it expects.
  const keys = String.fromCharCode(...line.keys.map(k => k.key))
  if (input.value !== keys) input.value = keys
  if (!loading) tell()
}

// ---- What is shown

function show(frame) {
  loom.show(frame)
}

function paragraph(...content) {
  const p = document.createElement('p')
  p.append(...content)
  return p
}

function tell() {
  const time = count > 4 ? TEXT.time((sum / count).toFixed(1)) : TEXT.ready
  if (loaded === WHOLE) return status.replaceChildren(paragraph(time), paragraph(TEXT.whole))
  if (status.dataset.is === 'small') { status.firstChild.textContent = time; if (status.childElementCount === 2 && status.querySelector('button')) return }
  const button = document.createElement('button')
  button.type = 'button'
  button.textContent = TEXT.change(TEXT.size(WHOLE.bytes))
  button.onclick = () => load(WHOLE)
  status.replaceChildren(paragraph(time), paragraph(TEXT.small, ' ', button))
  status.dataset.is = 'small'
}

function offer(items, current = -1, take = null) {
  choices.replaceChildren(...items.map(({ text, corrected }, i) => {
    const li = document.createElement('li'), e = document.createElement(take ? 'button' : 'span')
    e.append(text)
    if (corrected) {
      const mark = document.createElement('small')
      mark.textContent = TEXT.slip
      e.append(mark)
    }
    if (i === current) e.setAttribute('aria-current', 'true')
    if (take) {
      e.type = 'button'
      e.onclick = () => { take(i); if (document.activeElement === document.body && touch.matches) input.focus({ preventScroll: true }) }
    }
    li.append(e)
    return li
  }))
}

/// For who listens: only once the typing rests.
let talk = 0
function say(text, after = 250) {
  clearTimeout(talk)
  talk = setTimeout(() => { said.textContent = text }, after)
}

// ---- Keys
//
// With a keyboard no field has the focus, so that the input method of the visitor stays out of it. The field
// is for touch, and for who comes to it with Tab or with a screen reader.

const COMMANDS = ['Enter', 'Escape', 'Backspace', 'ArrowLeft', 'ArrowRight', 'ArrowUp', 'ArrowDown', ' ']

function ask() {
  start()
  notice.textContent = TEXT.kana
  notice.hidden = false
}

addEventListener('keydown', e => {
  if (e.metaKey || e.ctrlKey || e.altKey || e.defaultPrevented) return
  const inField = e.target === input
  // An input method is at work. On touch keyboards that is so with plain letters too.
  if (e.isComposing || e.keyCode === 229) return inField ? undefined : ask()
  if (!inField) {
    // Buttons, links and what scrolls keep their keys, and so does the page once the drawing is out of sight.
    if (e.target.closest?.('a, pre') || (e.target.closest?.('button') && COMMANDS.includes(e.key) && e.key !== 'Escape')) return
    const box = loom.svg.getBoundingClientRect()
    if (box.bottom < 60 || box.top > innerHeight - 60) return
  }
  const isKey = e.key.length === 1 && e.key > ' ' && e.key <= '~'
  if (isKey || (isBusy() && COMMANDS.includes(e.key))) {
    e.preventDefault()
    stopSample()
    press(e.key)
  } else if (e.key.length === 1 && e.key > '~') {
    e.preventDefault()
    ask()
  }
})

input.addEventListener('beforeinput', e => {
  // A touch keyboard may leave words unfinished in the field. Those are seen to below.
  if (!e.cancelable || e.isComposing) return
  const keys = e.inputType === 'deleteContentBackward' ? ['Backspace'] : e.inputType === 'insertLineBreak' ? ['Enter']
    : e.inputType === 'insertText' ? [...e.data ?? ''] : null
  if (!keys) return
  e.preventDefault()
  take(keys)
})

/// Whatever else has changed the field: the difference to the keys it had.
input.addEventListener('input', () => {
  const old = line ? String.fromCharCode(...line.keys.map(k => k.key)) : waiting.join(''), now = input.value
  let same = 0
  while (same < old.length && old[same] === now[same]) same++
  take([...Array(old.length - same).fill('Backspace'), ...now.slice(same)])
})

function take(keys) {
  stopSample()
  if (keys.some(k => k.length === 1 && k > '~')) {
    ask()
    input.value = line ? String.fromCharCode(...line.keys.map(k => k.key)) : waiting.join('')
    return
  }
  for (const key of keys) press(key)
}

// ---- Examples

let sample = 0
function stopSample() { clearInterval(sample) }
for (const button of document.querySelectorAll('.samples button')) {
  button.onclick = e => {
    stopSample()
    // The keys that follow are for the drawing and not for the button.
    e.detail ? button.blur() : input.focus({ preventScroll: true })
    if (line) { line.clear(); stage = 'typing' } else waiting.length = 0
    const keys = [...button.textContent]
    if (calm.matches) return keys.forEach(press)
    sample = setInterval(() => { press(keys.shift()); if (!keys.length) stopSample() }, 65)
  }
}

// ---- Before anybody types

let ticket = 0
async function play() {
  const answer = await fetch(root + 'recording.json' + version)
  const recording = (await answer.json())[size() === PHONE ? 'narrow' : 'wide']
  const run = (which, i) => {
    if (hero.classList.contains('live')) return
    const frames = recording[which], isLast = i + 1 === frames.length
    show(frames[i])
    offer(frames[i].suggestions.map(([text, corrected]) => ({ text, corrected })))
    ticket = setTimeout(() => (isLast ? run((which + 1) % recording.length, 0) : run(which, i + 1)), isLast ? 3600 : 80 + 70 * Math.random())
  }
  if (hero.classList.contains('live')) return
  const last = recording[0].at(-1)
  loom.show(last, true)
  offer(last.suggestions.map(([text, corrected]) => ({ text, corrected })))
  status.replaceChildren(paragraph(TEXT.playing))
  if (!calm.matches) ticket = setTimeout(() => run(1, 0), 4500)
}

$('trial').hidden = false
input.hidden = false
input.value = ''
for (const e of document.querySelectorAll('[data-for]')) e.hidden = e.dataset.for !== (touch.matches ? 'touch' : 'keys')
if (!touch.matches) input.style.pointerEvents = 'none'
play().catch(() => {})
