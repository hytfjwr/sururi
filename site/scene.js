// What is behind the page: the light, and the thread that begins in what is typed and leads through the page.
// Without a graphics processor the thread is a drawing of its own.
import { loom } from './page.js?v=dev'
import { leave, sheets } from './cloth.js?v=dev'
import { threadOf } from './thread.js?v=dev'

const $ = id => document.getElementById(id), root = document.documentElement
/// The line that joins the phrases to the thread.
const joint = () => {
  const { frame, now, size } = loom
  return frame.keys ? leave(frame, size, now, place(loom.svg), place($('gather')), innerWidth < 641) : []
}
const knots = () => document.querySelectorAll('[data-knot]')
const place = e => { const r = e.getBoundingClientRect(); return { x: r.left + scrollX, y: r.top + scrollY, w: r.width, h: r.height } }

const COPIED = { ja: 'コピーしました', en: 'Copied' }[root.lang]
for (const copy of document.querySelectorAll('.copy')) {
  const command = copy.previousElementSibling, words = copy.textContent
  let later = 0
  copy.hidden = !navigator.clipboard
  copy.onclick = async () => {
    try { await navigator.clipboard.writeText(command.textContent) } catch { return getSelection().selectAllChildren(command) }
    copy.textContent = COPIED
    clearTimeout(later)
    later = setTimeout(() => { copy.textContent = words }, 2400)
  }
}

/// When each key was typed, so that its light can run down.
let keys = '', births = []
function bear(next, now) {
  let same = 0
  while (same < keys.length && keys[same] === next[same]) same++
  births = births.slice(0, same)
  const isNew = next.length > same
  while (births.length < next.length) births.push(now)
  keys = next
  return isNew
}

async function light() {
  const [{ Stage }] = await Promise.all([import('./stage.js?v=dev'), document.fonts.ready])
  const stage = new Stage(), { cloth, light } = stage, box = {}

  /// The light moves with the first sentences that are played, and then only for who types.
  const calmsAt = stage.now + 20
  let isLate = false
  const isSeen = () => scrollY < box.foot + 200
  const weave = () => {
    const { frame, now, size } = loom
    if (!frame || !box.surface) return
    isLate = !isSeen()
    if (isLate) return
    const isNew = bear(frame.keys, stage.now)
    cloth.put(sheets(frame, size, now, box.surface, births))
    cloth.ink(joint())
    if (stage.now > calmsAt && !$('hero').classList.contains('live')) return stage.show()
    if (isNew) light.kick(box.surface.x + now.top.at(-2), box.foot)
    stage.wake()
  }
  loom.painted = weave

  /// How far down the page the thread has come at each of its points, at the most.
  let reach = [], goal = 0, head = 0
  stage.measure = () => {
    const w = stage.width, isSmall = w < 641, hero = place($('hero')), night = place($('night')), end = stage.whole, k = isSmall ? .55 : 1
    box.surface = place(loom.svg)
    box.foot = hero.y + hero.h
    const lines = threadOf(knots(), place, w)
    cloth.lay(lines)
    let most = 0
    reach = lines[0].points.map(p => (most = Math.max(most, p[1])))
    light.bands = [
      { base: box.foot + (isSmall ? 0 : 30), rise: isSmall ? 70 : w < 901 ? 90 : w < 1200 ? 280 : Math.min(620, hero.h * .52), x: w * (isSmall ? .7 : 1.02), wide: w * .36, thick: isSmall ? 190 : 540, kind: 0, gives: w < 901 ? 45 : 80, bends: .8 },
      { base: night.y + 60 * k, rise: 130 * k, x: w * .8, wide: w * .42, thick: 430 * k, kind: 1, gives: 0, bends: .9 },
      { base: night.y + night.h - 300 * k, rise: 90 * k, x: w * .24, wide: w * .36, thick: 430 * k, kind: 2, gives: 0, bends: .9 },
      { base: end - 150 * k, rise: 190 * k, x: w * .74, wide: w * .4, thick: 640, kind: 0, gives: 0, bends: .8 },
    ]
    const { x, y, w: a, h: b } = place($('choices'))
    light.calm = [[x + a / 2, y + b / 2, a / 2, b / 2]]
    light.write([...document.querySelectorAll('.giant > *')].map(e => ({ text: e.textContent, style: getComputedStyle(e), ...place(e) })))
    weave()
  }
  stage.each = seconds => {
    loom.hurry(stage.last)
    if (isLate && isSeen()) weave()
    const main = cloth.cords[0], all = Math.max(...cloth.cords.map(c => (c.from ?? 0) + c.total)) + 480
    const at = y => {
      let low = 0, high = reach.length
      while (low < high) { const m = (low + high) >> 1; reach[m] <= y ? low = m + 1 : high = m }
      return low
    }
    const low = at(scrollY + innerHeight * .9), isEnd = scrollY + innerHeight > stage.whole - 40 || low >= reach.length - 1
    // Who jumps down the page does not wait for it, and what has been drawn stays.
    head = Math.max(head, at(scrollY - 60) * 2)
    goal = Math.max(goal, 420, isEnd ? all : low * 2)
    const left = goal - head
    if (stage.calm.matches) head = all
    else head += Math.min(left, Math.max(left * 3, 60) * seconds, (1500 + left * 1.5) * seconds)
    for (const c of cloth.cords) c.head = c === main ? head : Math.max(0, Math.min(c.total + 440, (head - c.from) * 1.02))
    return left > 1 && !stage.calm.matches
  }
  root.classList.add('lit', 'threaded')
  stage.resize()
  // The browser may take the graphics processor away.
  for (const c of stage.canvases) c.addEventListener('webglcontextlost', () => { stage.end(); root.classList.remove('lit'); draw() }, { once: true })
}

/// The thread as a drawing.
function draw() {
  const make = name => document.createElementNS('http://www.w3.org/2000/svg', name), svg = make('svg'), way = make('g'), first = make('g')
  svg.setAttribute('class', 'thread')
  svg.setAttribute('aria-hidden', 'true')
  svg.append(way, first)
  document.body.append(svg)
  // A path has one width and one colour, so a line is cut where they change.
  const cut = (points, step, look = () => '') => {
    const parts = []
    for (let i = 0; i < points.length - 1; i += step) {
      const w = Math.round(points[i + (step > 1 ? 0 : 1)][2] * 4) / 2, c = look(points[i]), at = p => `${p[0].toFixed(1)} ${p[1].toFixed(1)}`
      const some = points.slice(i, i + step + 1).filter((_, j, all) => j % 4 === 0 || j === all.length - 1).map(at)
      if (parts.at(-1)?.w === w && parts.at(-1).c === c) parts.at(-1).p.push(...some.slice(1)); else parts.push({ w, c, p: some })
    }
    return parts.map(({ w, c, p }) => {
      const e = make('path')
      e.setAttribute('d', `M${p.join('L')}`)
      e.setAttribute('stroke-width', w)
      if (c) e.setAttribute('class', c)
      return e
    })
  }
  const write = () => {
    if (loom.frame) first.replaceChildren(...cut(joint(), 1, p => p[3][+(p[3][2] > .5)]))
  }
  const lay = () => {
    way.replaceChildren(...threadOf(knots(), place, root.clientWidth).flatMap(l => cut(l.points, 12)))
    write()
  }
  loom.painted = write
  root.classList.add('threaded')
  document.fonts.ready.then(lay)
  new ResizeObserver(lay).observe(document.body)
}
light().catch(() => { document.querySelector('.layer')?.remove(); draw() })
