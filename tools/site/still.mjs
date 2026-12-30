// Checks in a browser that nothing around the drawing moves: not while it plays, not while somebody types,
// converts and commits every example, and not when the page has something to say. And that the thread keeps off
// the words, and that nothing is wider than the screen. And what the page does with a field that was changed,
// which only a browser can tell. `make test-site` runs it.
// CHROME names another Chrome or Chromium.
import { spawn } from 'node:child_process'
import { existsSync, mkdtempSync, rmSync } from 'node:fs'
import { once } from 'node:events'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { BASE, serve } from './serve.mjs'

const CHROME = process.env.CHROME ?? '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
const PAGES = ['', 'en/'], SIZES = [[2560, 1350], [1680, 1050], [1280, 800], [1024, 768], [820, 1180], [390, 844], [360, 740], [320, 568]]

/// Runs in the page before anything else does. The timers hurry, and every change is looked at.
function watch() {
  const later = window.setTimeout, again = window.setInterval
  window.setTimeout = (f, t = 0, ...rest) => later(f, t / 40, ...rest)
  window.setInterval = (f, t = 0, ...rest) => again(f, t / 40, ...rest)
  // Nobody looks at the light here, and without a graphics processor it would take minutes to draw.
  for (const draw of ['clear', 'drawArrays', 'drawArraysInstanced']) WebGL2RenderingContext.prototype[draw] = () => {}
  const parts = ['.lead', '.get', '#status', '#done', '.surface', '#choices', '.samples', '.samples button:last-child', '.legend', '.hero + *', 'footer']
  const first = {}, wrong = window.wrong = new Map()
  window.doing = 'loading'
  window.looks = 0
  const look = () => {
    window.looks++
    const boxes = Object.fromEntries(parts.map(p => [p, document.querySelector(p).getBoundingClientRect()]))
    for (const [part, box] of Object.entries(boxes)) {
      if (!box.width) continue
      const now = [box.left + scrollX, box.top + scrollY].map(Math.round), then = first[part] ??= now
      if (now.some((v, i) => Math.abs(v - then[i]) > 1)) wrong.set(part, `${part} moves from ${then} to ${now} while ${window.doing}`)
    }
    // What has its room must not need more.
    for (const a of ['.lead', '.get', '#status', '#choices']) {
      for (const b of ['.lead', '.get', '#status', '#done', '.surface', '#choices', '.samples']) {
        const [p, q] = [boxes[a], boxes[b]]
        if (a !== b && Math.min(p.right, q.right) - Math.max(p.left, q.left) > 1 && Math.min(p.bottom, q.bottom) - Math.max(p.top, q.top) > 1) wrong.set(a + b, `${a} covers ${b} while ${window.doing}`)
      }
    }
    for (const e of document.querySelectorAll('#choices li')) {
      if (e.getBoundingClientRect().bottom > boxes['#choices'].bottom + 1) wrong.set('choice', `a choice is below its room while ${window.doing}`)
    }
  }
  addEventListener('DOMContentLoaded', async () => {
    // The browser waits a moment for the typeface of the headings before it shows anything.
    await document.fonts.ready
    look()
    new MutationObserver(look).observe(document.body, { subtree: true, childList: true, characterData: true, attributes: true })
  })
}

/// Where the thread runs, as the page itself reckons it, and where the words are.
async function follow() {
  await document.fonts.ready
  const { threadOf } = await import(document.querySelector('script[data-web]').src.replace('page.js', 'thread.js'))
  const width = document.documentElement.clientWidth, wrong = new Set(), AIR = 3
  const place = e => { const r = e.getBoundingClientRect(); return { x: r.left + scrollX, y: r.top + scrollY, w: r.width, h: r.height } }
  const points = threadOf(document.querySelectorAll('[data-knot]'), place, width).flatMap(l => l.points).filter(p => p[2] > .3)
  if (points.some(([x, , w]) => x < w || x > width - w)) wrong.add('the thread leaves the screen')
  const walk = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT), range = document.createRange()
  let words = 0
  while (walk.nextNode()) {
    const { parentElement: e, textContent: text } = walk.currentNode
    if (!text.trim() || !e.checkVisibility() || e.closest('svg, script, noscript, .unseen, .samples, .command')) continue
    const size = parseFloat(getComputedStyle(e).fontSize)
    range.selectNodeContents(walk.currentNode)
    for (const r of range.getClientRects()) {
      const middle = (r.top + r.bottom) / 2 + scrollY, name = `“${text.trim().slice(0, 30)}”`
      if (r.width < 1) continue
      words++
      if (r.right > width + 1 || r.left < -1) wrong.add(`${name} is wider than the screen`)
      if (e.closest('footer')) continue
      const hit = points.find(([x, y, w]) => x > r.left - w - AIR && x < r.right + w + AIR && Math.abs(y - middle) < size * .42 + w)
      if (hit) wrong.add(`the thread runs through ${name}, ${Math.round(hit[0] - r.left)} from its left and ${Math.round(hit[1] - middle)} from its middle`)
    }
  }
  for (const e of document.querySelectorAll('body *')) {
    const r = e.getBoundingClientRect()
    if (r.width && (r.right > width + 1 || r.left < -1) && !e.closest('svg, .layer, .samples, .command code, .choices, .status')) wrong.add(`${e.tagName} ${e.className} is wider than the screen`)
  }
  if (points.length < 2000 || words < 40) wrong.add(`only ${points.length} points and ${words} words were looked at`)
  return [...wrong]
}

/// What a visitor would do.
async function visit() {
  const until = async (what, isTrue) => {
    for (const start = Date.now(); !isTrue();) {
      if (Date.now() - start > 60000) throw new Error(`waited in vain for ${what}`)
      await new Promise(f => requestAnimationFrame(f))
    }
  }
  const key = key => dispatchEvent(new KeyboardEvent('keydown', { key, bubbles: true, cancelable: true }))
  await document.fonts.ready
  // Keys are for the drawing only while it is in sight, which it is not on the smallest phone.
  document.querySelector('.surface').scrollIntoView({ block: 'center' })
  window.doing = 'it plays'
  const choices = document.querySelector('#choices'), first = choices.textContent, played = new Set()
  await until('the recording to begin again', () => played.add(choices.textContent).size > 9 && choices.textContent === first)
  const input = document.querySelector('#input'), buttons = [...document.querySelectorAll('.samples button')]
  for (const button of buttons) {
    const keys = button.textContent
    window.doing = `${keys} is typed`
    button.dispatchEvent(new MouseEvent('click', { detail: 1, bubbles: true }))
    await until(keys, () => input.value === keys)
    window.doing = `${keys} is converted`
    for (const k of [' ', 'ArrowRight', 'ArrowDown', 'ArrowDown', 'ArrowDown', 'ArrowDown', 'Enter']) key(k)
  }
  window.doing = 'the page speaks of the input method'
  key('あ')
  await until('the notice', () => !document.querySelector('#notice').hidden)
  await new Promise(f => requestAnimationFrame(f))
  return { wrong: [...window.wrong.values()], looks: window.looks, examples: buttons.length }
}

if (!existsSync(CHROME)) {
  console.error(`No Chrome at ${CHROME}, so nobody has checked that the page stands still. CHROME can name another one.`)
  process.exit(process.env.CI ? 1 : 0)
}
/// Runs before the page does: the program cannot be had the first time, and what goes wrong is noted.
function spoil() {
  const get = window.fetch
  let isSpoilt = true
  window.fetch = (url, ...rest) => {
    if (!isSpoilt || !String(url).includes('sururi.wasm')) return get(url, ...rest)
    isSpoilt = false
    return Promise.resolve(new Response('no program'))
  }
  window.errors = []
  addEventListener('error', e => window.errors.push(e.message))
  addEventListener('unhandledrejection', e => window.errors.push(String(e.reason)))
}

/// What a paste or a touch keyboard does to the field.
async function paste() {
  const until = async (what, isTrue) => {
    for (const start = Date.now(); !isTrue();) {
      if (Date.now() - start > 30000) throw new Error(`waited in vain for ${what}`)
      await new Promise(f => setTimeout(f, 20))
    }
  }
  await document.fonts.ready
  document.querySelector('.surface').scrollIntoView({ block: 'center' })
  const input = document.querySelector('#input'), status = document.querySelector('#status'), done = document.querySelector('#done')
  const wrong = [], check = (isRight, what) => { if (!isRight) wrong.push(what) }
  const field = value => { input.value = value; input.dispatchEvent(new Event('input')) }
  const key = key => dispatchEvent(new KeyboardEvent('keydown', { key, bubbles: true, cancelable: true }))
  field('sakura')
  await until('the program to fail', () => status.childElementCount === 1 && !status.querySelector('progress'))
  field('sakuza')
  await until('the program to be fetched again', () => status.querySelector('button'))
  check(input.value === 'sakuza', `the field holds ${input.value} once the engine is there, and not sakuza`)
  const committed = (...values) => {
    field('')
    values.forEach(field)
    const before = done.textContent
    key('Enter')
    return done.textContent.slice(before.length)
  }
  const changed = committed('sakura', 'sakuza'), whole = committed('sakuza')
  check(changed === whole, `sakura changed to sakuza becomes ${changed}, and not ${whole}`)
  field('')
  field('a\tb c\u007f')
  check(input.value === 'abc', `a pasted tab and space leave ${JSON.stringify(input.value)}`)
  key(' ')
  field('a'.repeat(300))
  check(input.value.length === 200, `the field holds ${input.value.length} keys`)
  field('かな')
  check(input.value.length === 200 && !document.querySelector('#notice').hidden, 'kana in the field are not refused')
  // An emoji is two units of UTF-16, and no name of a key.
  field('')
  field('sakura')
  key(' ')
  const committedSoFar = done.textContent
  input.dispatchEvent(new InputEvent('beforeinput', { inputType: 'insertText', data: '\u{1f338}', cancelable: true }))
  check(done.textContent === committedSoFar && input.value === 'sakura', `an emoji in a conversion commits ${done.textContent.slice(committedSoFar.length)} and leaves ${input.value}`)
  check(!document.querySelector('#notice').hidden, 'an emoji is not refused')
  return [...wrong, ...window.errors]
}

const server = serve(0, process.argv[2])
await once(server, 'listening')
const profile = mkdtempSync(join(tmpdir(), 'sururi-site-'))
const chrome = spawn(CHROME, [
  '--headless=new', '--remote-debugging-pipe', `--user-data-dir=${profile}`, '--no-first-run', '--disable-extensions',
  '--disable-background-timer-throttling', '--disable-renderer-backgrounding', '--disable-backgrounding-occluded-windows', 'about:blank',
], { stdio: ['ignore', 'ignore', 'ignore', 'pipe', 'pipe'] })

// The pipe takes and gives JSON, each message with a zero behind it.
const waiting = new Map()
let id = 0, rest = ''
chrome.stdio[4].setEncoding('utf8').on('data', data => {
  const messages = (rest + data).split('\0')
  rest = messages.pop()
  for (const message of messages.map(m => JSON.parse(m))) {
    if (!waiting.has(message.id)) continue
    const [done, fail] = waiting.get(message.id)
    waiting.delete(message.id)
    message.error ? fail(new Error(message.error.message)) : done(message.result)
  }
})
const send = (method, params = {}, sessionId) => new Promise((done, fail) => {
  waiting.set(++id, [done, fail])
  chrome.stdio[3].write(JSON.stringify({ id, method, params, sessionId }) + '\0')
})

/// A new window with the page in it, once it is `ready`. `before` runs in it before anything else does.
async function visitor(page, [width, height], before, ready) {
  const { targetId } = await send('Target.createTarget', { url: 'about:blank', newWindow: true })
  const { sessionId } = await send('Target.attachToTarget', { targetId, flatten: true })
  const tell = (method, params) => send(method, params, sessionId)
  await tell('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: 1, mobile: width < 500 })
  await tell('Emulation.setFocusEmulationEnabled', { enabled: true })
  // A Mac that is set to reduce motion, as those of GitHub are, would not see it play.
  await tell('Emulation.setEmulatedMedia', { features: [{ name: 'prefers-reduced-motion', value: 'no-preference' }] })
  await tell('Page.enable')
  await tell('Page.addScriptToEvaluateOnNewDocument', { source: `(${before})()` })
  await tell('Page.navigate', { url: `http://127.0.0.1:${server.address().port}${BASE}${page}` })
  // The navigation takes the context of a script with it that comes too early.
  for (let isThere = false; !isThere;) {
    const answer = await tell('Runtime.evaluate', { expression: `document.readyState === 'complete' && !!window.${ready}`, returnByValue: true })
    isThere = answer.result.value
  }
  return async f => {
    const { result, exceptionDetails: e } = await tell('Runtime.evaluate', { expression: `(${f})()`, awaitPromise: true, returnByValue: true })
    return e ? { wrong: [e.exception?.description ?? e.text], looks: 0 } : result.value
  }
}

async function check(page, size) {
  const ask = await visitor(page, size, watch, 'wrong')
  const way = await ask(follow), seen = await ask(visit)
  return { ...seen, wrong: [...way.wrong ?? way, ...seen.wrong] }
}

const wrong = []
let looks = 0
try {
  await Promise.all(PAGES.flatMap(page => SIZES.map(async size => {
    const seen = await check(page, size)
    looks += seen.looks
    wrong.push(...seen.wrong.map(w => `/${page} at ${size.join('x')}: ${w}`))
  })))
  const pasted = await (await visitor('', [1280, 800], spoil, 'errors'))(paste)
  wrong.push(...(pasted.wrong ?? pasted).map(w => `/ with a changed field: ${w}`))
} finally {
  chrome.kill()
  await once(chrome, 'exit')
  server.close()
  rmSync(profile, { recursive: true, force: true, maxRetries: 5 })
}
if (wrong.length) {
  console.error(wrong.sort().join('\n'))
  console.error(`${wrong.length} things move, are in the way or go wrong.`)
  process.exit(1)
}
console.log(`Nothing moves around the drawing and the thread keeps off the words, in ${looks} looks at ${PAGES.length} pages in ${SIZES.length} sizes.`)
