// What both canvases lie on. They are a little higher than the window and are part of the page, so that they
// scroll with the text, and are put to their new place in the same frame in which they are drawn again.
import { Light } from './light.js?v=dev'
import { Cloth } from './cloth.js?v=dev'

const SPARE = 140

export class Stage {
  constructor() {
    const layer = document.createElement('div')
    layer.className = 'layer'
    layer.setAttribute('aria-hidden', 'true')
    const [a, b] = [0, 1].map(() => layer.appendChild(document.createElement('canvas')))
    this.light = new Light(a)
    this.cloth = new Cloth(b)
    this.canvases = [a, b]
    document.body.prepend(layer)
    this.layer = layer
    this.calm = matchMedia('(prefers-reduced-motion: reduce)')
    this.dark = matchMedia('(prefers-color-scheme: dark)')
    this.time = 3
    this.quiet = 0
    /// Called before each frame with the seconds that have passed. Returns true while something moves.
    this.each = () => false
    /// Called when the places on the page have changed.
    this.measure = () => {}
    const { signal } = this.off = new AbortController(), wake = () => this.wake()
    addEventListener('resize', () => this.resize(), { signal })
    this.watch = new ResizeObserver(() => { if (Math.abs(document.body.scrollHeight - this.whole) > 1) this.resize() })
    this.watch.observe(document.body)
    addEventListener('scroll', wake, { passive: true, signal })
    for (const m of [this.dark, this.calm]) m.addEventListener('change', wake, { signal })
    document.addEventListener('visibilitychange', wake, { signal })
  }

  /// Takes everything away again.
  end() {
    this.off.abort()
    this.watch.disconnect()
    cancelAnimationFrame(this.ticket)
    this.isOver = true
    this.layer.remove()
  }

  get now() { return performance.now() / 1000 }

  resize() {
    this.width = document.documentElement.clientWidth
    this.whole = document.body.scrollHeight
    this.height = Math.min(innerHeight + 2 * SPARE, this.whole)
    for (const c of this.canvases) { c.style.width = `${this.width}px`; c.style.height = `${this.height}px` }
    this.light.resize(this.width, this.height)
    this.cloth.resize(this.width, this.height, Math.min(2, devicePixelRatio))
    this.measure()
    this.wake()
  }

  /// Where an element is on the page.
  place(e) {
    const r = e.getBoundingClientRect()
    return { x: r.left + scrollX, y: r.top + scrollY, w: r.width, h: r.height }
  }

  wake() {
    this.quiet = 0
    this.show()
  }
  /// Draws what is new, and lets the light rest if it does.
  show() {
    if (this.ticket || this.isOver || document.hidden) return
    this.last = performance.now()
    this.ticket = requestAnimationFrame(t => this.step(t))
  }

  step(t) {
    this.ticket = 0
    const seconds = Math.min(.05, Math.max(0, t - this.last) / 1000)
    this.last = t
    const isMoving = this.each(seconds)
    this.quiet = isMoving ? 0 : this.quiet + seconds
    // It slows down before it rests.
    const flow = this.calm.matches ? 0 : 1 - Math.min(1, Math.max(0, (this.quiet - 3) / 2.5)) ** 2
    this.time += seconds * flow
    this.light.advance(seconds)
    this.paint()
    if (!this.ticket && !document.hidden && (flow > 0 || isMoving)) this.ticket = requestAnimationFrame(t => this.step(t))
  }

  paint() {
    const top = Math.round(Math.max(0, Math.min(scrollY - SPARE, this.whole - this.height)))
    if (top !== this.top) for (const c of this.canvases) c.style.transform = `translateY(${top}px)`
    this.top = top
    const view = [0, top, this.width, this.height]
    this.light.draw(view, this.time, this.dark.matches)
    this.cloth.draw(view, this.time, this.now, this.dark.matches)
  }
}
