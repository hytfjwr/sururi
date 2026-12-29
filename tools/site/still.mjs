// Checks in a browser that nothing around the drawing moves: not while it plays, not while somebody types,
// converts and commits every example, and not when the page has something to say. `make test-site` runs it.
// CHROME names another Chrome or Chromium.
import { spawn } from 'node:child_process'
import { existsSync, mkdtempSync, rmSync } from 'node:fs'
import { once } from 'node:events'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { BASE, serve } from './serve.mjs'

const CHROME = process.env.CHROME ?? '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
const PAGES = ['', 'en/'], SIZES = [[1680, 1050], [1280, 800], [1024, 768], [820, 1180], [390, 844], [320, 568]]

/// Runs in the page before anything else does. The timers hurry, and every change is looked at.
function watch() {
  const later = window.setTimeout, again = window.setInterval
  window.setTimeout = (f, t = 0, ...rest) => later(f, t / 40, ...rest)
  window.setInterval = (f, t = 0, ...rest) => again(f, t / 40, ...rest)
  const parts = ['.lead', '#done', '.surface', '#choices', '#status', '.samples', '.samples button:last-child', '.legend', '.hero + *', 'footer']
  const first = {}, wrong = window.wrong = new Map()
  window.doing = 'loading'
  window.looks = 0
  const look = () => {
    window.looks++
    const boxes = Object.fromEntries(parts.map(p => [p, document.querySelector(p).getBoundingClientRect()]))
    for (const [part, box] of Object.entries(boxes)) {
      const now = [box.left + scrollX, box.top + scrollY].map(Math.round), then = first[part] ??= now
      if (now.some((v, i) => Math.abs(v - then[i]) > 1)) wrong.set(part, `${part} moves from ${then} to ${now} while ${window.doing}`)
    }
    // What has its room must not need more.
    const isAbove = (a, b) => boxes[a].bottom <= boxes[b].top + 1
    if (!isAbove('#choices', '#status') && boxes['#choices'].right > boxes['#status'].left) wrong.set('room', `the choices cover the status while ${window.doing}`)
    if (!isAbove('#status', '.samples')) wrong.set('status', `the status covers the examples while ${window.doing}`)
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

async function check(page, [width, height]) {
  const { targetId } = await send('Target.createTarget', { url: 'about:blank', newWindow: true })
  const { sessionId } = await send('Target.attachToTarget', { targetId, flatten: true })
  const tell = (method, params) => send(method, params, sessionId)
  await tell('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: 1, mobile: width < 500 })
  await tell('Emulation.setFocusEmulationEnabled', { enabled: true })
  // A Mac that is set to reduce motion, as those of GitHub are, would not see it play.
  await tell('Emulation.setEmulatedMedia', { features: [{ name: 'prefers-reduced-motion', value: 'no-preference' }] })
  await tell('Page.enable')
  await tell('Page.addScriptToEvaluateOnNewDocument', { source: `(${watch})()` })
  await tell('Page.navigate', { url: `http://127.0.0.1:${server.address().port}${BASE}${page}` })
  // The navigation takes the context of a script with it that comes too early.
  for (let isThere = false; !isThere;) {
    const answer = await tell('Runtime.evaluate', { expression: `document.readyState === 'complete' && !!window.wrong`, returnByValue: true })
    isThere = answer.result.value
  }
  const { result, exceptionDetails } = await tell('Runtime.evaluate', { expression: `(${visit})()`, awaitPromise: true, returnByValue: true })
  if (exceptionDetails) return { wrong: [exceptionDetails.exception?.description ?? exceptionDetails.text], looks: 0 }
  return result.value
}

const wrong = []
let looks = 0
try {
  await Promise.all(PAGES.flatMap(page => SIZES.map(async size => {
    const seen = await check(page, size)
    looks += seen.looks
    wrong.push(...seen.wrong.map(w => `/${page} at ${size.join('x')}: ${w}`))
  })))
} finally {
  chrome.kill()
  await once(chrome, 'exit')
  server.close()
  rmSync(profile, { recursive: true, force: true, maxRetries: 5 })
}
if (wrong.length) {
  console.error(wrong.sort().join('\n'))
  console.error(`${wrong.length} things move.`)
  process.exit(1)
}
console.log(`Nothing moves around the drawing, in ${looks} looks at ${PAGES.length} pages in ${SIZES.length} sizes.`)
