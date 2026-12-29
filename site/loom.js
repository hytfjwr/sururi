// Shows the drawing of weave.js in the page and lets it glide from one frame to the next.
import { fits, layout, shapes } from './weave.js?v=dev'

const NS = 'http://www.w3.org/2000/svg'

export class Loom {
  /// Called after each step.
  painted = null

  constructor(svg, size) {
    this.svg = svg
    this.calm = matchMedia('(prefers-reduced-motion: reduce)')
    svg.replaceChildren()
    svg.removeAttribute('viewBox')
    this.bands = svg.appendChild(document.createElementNS(NS, 'g'))
    this.texts = svg.appendChild(document.createElementNS(NS, 'g'))
    this.caret = svg.appendChild(document.createElementNS(NS, 'path'))
    this.caret.setAttribute('class', 'caret')
    this.ruler = document.createElement('canvas').getContext('2d')
    this.ruler.font = `100px ${getComputedStyle(svg).getPropertyValue('--font-type')}`
    this.widths = new Map()
    this.measure = text => {
      if (!this.widths.has(text)) this.widths.set(text, this.ruler.measureText(text).width / 100)
      return this.widths.get(text)
    }
    this.resize(size)
    new ResizeObserver(() => this.show(this.frame, this.end, true)).observe(svg)
  }

  resize(size) {
    this.size = size
    if (this.frame) this.show(this.frame, this.end, true)
  }

  fits(frame) {
    return fits(frame, this.size, this.svg.clientWidth, this.measure)
  }

  /// `end` is the frame that this one is on its way to, if that is known.
  show(frame, end = null, atOnce = false) {
    if (!frame) return
    this.frame = frame
    this.end = end
    this.goal = layout(frame, this.size, this.svg.clientWidth, this.measure, end ?? frame)
    // Nothing glides to or from an empty line: the first key comes out of the middle.
    if (atOnce || !frame.keys || !this.now?.top.length || this.calm.matches) {
      cancelAnimationFrame(this.ticket)
      this.ticket = 0
      this.now = structuredClone(this.goal)
    } else {
      this.follow()
      if (!this.ticket) {
        this.last = performance.now()
        this.ticket = requestAnimationFrame(t => this.step(t))
      }
    }
    this.paint()
  }

  /// Only the beginnings of the rows and the scale glide. The rest of a row keeps to its beginning, so that the
  /// letters, which are there at once, are never outside their bands.
  follow() {
    const { goal, now } = this, k = now.k[0] / goal.k[0]
    const row = (all, name) => all.map(x => now[name][0] + (x - goal[name][0]) * k)
    this.now = { ...goal, k: now.k, top: row(goal.top, 'top'), spot: row(goal.spot, 'top'), mid: row(goal.mid, 'mid'), low: row(goal.low, 'low') }
  }

  /// Takes the step of this frame now, for who draws after it: the letters and the bands are then of the same one.
  hurry(t) {
    if (!this.ticket) return
    cancelAnimationFrame(this.ticket)
    this.step(t)
  }

  step(t) {
    const part = 1 - Math.exp(-Math.min(50, Math.max(0, t - this.last)) / 45)
    this.last = t
    let left = 0
    for (const row of ['k', 'top', 'mid', 'low']) {
      const way = this.goal[row][0] - this.now[row][0]
      // The scale moves the end of a row by as much as the row is long.
      left = Math.max(left, Math.abs(way) * (row === 'k' ? this.goal.wide : 1))
      this.now[row][0] += way * part
    }
    this.follow()
    const isDone = left < .3
    if (isDone) this.now = structuredClone(this.goal)
    this.paint()
    this.ticket = isDone ? 0 : requestAnimationFrame(t => this.step(t))
  }

  paint() {
    const { bands, texts, caret } = shapes(this.frame, this.size, this.now)
    const fit = (group, name, count) => {
      while (group.childElementCount < count) group.append(document.createElementNS(NS, name))
      while (group.childElementCount > count) group.lastChild.remove()
      return group.children
    }
    const set = (e, name, value) => { if (e.getAttribute(name) !== String(value)) e.setAttribute(name, value) }
    const paths = fit(this.bands, 'path', bands.length)
    bands.forEach(([look, d], i) => { set(paths[i], 'class', look); set(paths[i], 'd', d) })
    const letters = fit(this.texts, 'text', texts.length)
    texts.forEach(([look, x, y, size, text], i) => {
      const e = letters[i]
      set(e, 'class', look); set(e, 'x', x.toFixed(1)); set(e, 'y', y.toFixed(1)); set(e, 'font-size', size.toFixed(1))
      if (e.textContent !== text) e.textContent = text
    })
    const x = this.frame.keys ? caret[0] : this.svg.clientWidth / 2
    set(this.caret, 'class', caret[3])
    set(this.caret, 'd', `M${x} ${caret[1]}L${x} ${caret[2]}`)
    this.painted?.()
  }
}
