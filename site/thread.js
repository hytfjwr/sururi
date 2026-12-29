// The way of the thread down the page, taken from where things are. Every element with data-knot says what the
// thread does there, and between them it swings from one to the next.

const TURN = Math.PI * 2
const MARK = 'M634 719 C619 649 604 579 588 509 C569 428 549 348 520 259 C506 215 490 169 472 169 C456 169 438 209 424 249 C397 326 385 399 368 469 C354 527 335 583 310 639 C291 680 269 722 234 731 C208 737 176 726 160 705 C141 680 144 641 158 609 C175 570 209 541 248 519 C297 491 355 474 414 463 C476 452 539 447 602 453 C661 458 719 473 768 503 C809 528 844 565 856 607 C866 642 861 680 848 713 C837 741 820 766 798 783 C779 798 757 806 734 815'

const curve = ([ax, ay], [bx, by], [cx, cy], [dx, dy], n = 60) => Array.from({ length: n + 1 }, (_, i) => {
  const t = i / n, m = 1 - t, [a, b, c, d] = [m * m * m, 3 * m * m * t, 3 * m * t * t, t * t * t]
  return [a * ax + b * bx + c * cx + d * dx, a * ay + b * by + c * cy + d * dy]
})
/// An SVG path of M, L and C with absolute numbers.
function trace(d, x, y, k) {
  const out = [], n = d.match(/[MLC]|-?[\d.]+/g)
  const at = i => [x + n[i] * k, y + n[i + 1] * k]
  for (let i = 0; i < n.length;) {
    if (n[i] === 'C') { out.push(...curve(out.at(-1), at(i + 1), at(i + 3), at(i + 5), 24).slice(1)); i += 7 } else { out.push(at(i + 1)); i += 3 }
  }
  return out
}
function smooth(points) {
  const n = points.length
  return points.map((_, i) => [Math.max(0, i - 1), i, Math.min(n - 1, i + 1)].reduce((s, j) => [s[0] + points[j][0] / 3, s[1] + points[j][1] / 3], [0, 0]))
}

/// What the thread does at each kind of knot: its points and half of its width there.
const KNOTS = {
  gather: r => ({ points: [[r.x, r.y], [r.x, r.y + 40]], brush: 2.6 }),
  via: r => ({ points: [[r.x, r.y - 20], [r.x, r.y + 20]] }),
  ring(r, e, place, width) {
    const [px, py] = e.dataset.pad.split(' ').map(v => r.h * v), a = r.w / 2 + Math.min(px, (width - r.w) / 2 - 10), b = r.h / 2 + py
    return { points: Array.from({ length: 121 }, (_, i) => {
      const isLeft = e.dataset.from === 'left', t = isLeft ? .49 - i / 120 * 1.0 : -.07 + i / 120 * 1.08, grow = 1 + .035 * i / 120
      // Fuller than an ellipse, so that it keeps off the corners of the word.
      const [x, y] = [Math.cos(t * TURN), Math.sin(t * TURN)].map(v => Math.sign(v) * Math.abs(v) ** (isLeft ? .86 : .62))
      return [r.x + r.w / 2 + x * a * grow, r.y + r.h / 2 + y * b * grow]
    }), brush: r.w > 500 ? 5 : 3.2 }
  },
  under(r, e, place, width) {
    // Along the whole line, and stronger under what it is about.
    const line = place(e.parentElement), all = document.createRange(), y = r.y + r.h + (r.h > 40 ? 9 : 5), thick = r.h > 40 ? 3.6 : 2.6
    all.selectNodeContents(e.parentElement)
    const { left, right } = all.getBoundingClientRect(), from = left + scrollX - Math.max(12, r.h * .6 - 12), to = Math.min(right + scrollX + 12, width - 30)
    const points = Array.from({ length: 81 }, (_, i) => {
      const x = from + (to - from) * i / 80, near = Math.min(1, Math.max(0, (Math.min(x - r.x, r.x + r.w - x) + 20) / 40))
      return [x, y + Math.sin(i / 80 * TURN) * line.h * .03, 2 + (thick - 2) * near]
    })
    return { points: e.dataset.way === 'left' ? points.reverse() : points, brush: 2 }
  },
  fork(r, e, place) {
    const [read, one, two] = [...e.children].map(place), c = r.x + r.w / 2, y0 = read.y + read.h + 6
    const branch = p => {
      const x = p.x + p.w / 2, y = p.y, end = p.y + p.h
      return [[c, y0 - 8], ...curve([c, y0], [c, y0 + (y - y0) * .75], [x, y - (y - y0) * .75], [x, y - 4]), [x, y + 3], [x, end - 1], ...curve([x, end + 6], [x, end + 90], [c, end + 10], [c, end + 120])]
    }
    return { points: branch(one), other: branch(two), gap: [one.y + 2, one.y + one.h], brush: 3.4 }
  },
  scale(r, e, place) {
    const all = place(e.closest('section'))
    const w = r.w * e.dataset.share / 16.7, x = r.x + w / 2
    return { points: [[x, r.y - (r.w > 700 ? 450 : 230)], [x, all.y + all.h - 10]], brush: Math.max(1, w / 2) }
  },
  short(r, e, place) {
    // Under the short reading, a loop, and under what it stands for. Then the same again.
    const rows = [...e.children].map(place), points = [], left = r.x + r.w * .02, right = r.x + r.w * .97
    rows.forEach((row, i) => {
      const y = row.y + row.h + 7, q = Math.min(34, (rows[1].y - rows[0].y) * .4)
      if (i % 2 === 0) {
        const x = Math.min(right - 120, left + r.w * .36)
        points.push(...curve([left, y], [left + 40, y - 2], [x - 40, y], [x, y]).slice(i ? 1 : 0), ...curve([x, y], [x + 38, y], [x + 54, y - 25], [x + 36, y - 37], 30).slice(1),
          ...curve([x + 36, y - 37], [x + 18, y - 47], [x + 2, y - 23], [x + 22, y - 5], 30).slice(1), ...curve([x + 22, y - 5], [x + 50, y + 18], [right - 60, y - 2], [right, y + 6]).slice(1),
          ...curve([right, y + 6], [right + q, y + 12], [right + q, rows[i + 1].y + rows[i + 1].h + 5], [right, rows[i + 1].y + rows[i + 1].h + 7], 30).slice(1))
      } else {
        points.push(...curve([right, y], [right - 80, y + 5], [left + 120, y - 3], [left, y]).slice(1))
        if (rows[i + 1]) { const to = rows[i + 1].y + rows[i + 1].h + 7; points.push(...curve([left, y], [left - q, y], [left - q, to], [left, to], 30).slice(1)) }
      }
    })
    return { points, brush: 2.9 }
  },
  behind: r => ({ points: [[r.x - 2, r.y + r.h * .1], [r.x + 40, r.y + r.h * .11], [r.x + r.w * .8, r.y + r.h * .7], [r.x + r.w * .8, r.y + r.h + 40]].flatMap((p, i, a) => (i === 1 ? curve(p, [p[0] + r.w * .5, p[1] + 20], [a[2][0], p[1] + 60], a[2], 40) : [p])), brush: 3 }),
  lock(r) {
    const b = r.w * .06, x0 = r.x + b, x1 = r.x + r.w - b, y0 = r.y + r.h * .45, y1 = r.y + r.h - b, q = r.w * .17
    const corner = (from, over, to) => curve(from, from.map((v, i) => v + (over[i] - v) * .56), to.map((v, i) => v + (over[i] - v) * .56), to, 16)
    const points = [[x0 + q * .6, y1], [x0 + q, y1], ...corner([x1 - q, y1], [x1, y1], [x1, y1 - q]), ...corner([x1, y0 + q], [x1, y0], [x1 - q, y0]), ...corner([x0 + q, y0], [x0, y0], [x0, y0 + q]), ...corner([x0, y1 - q], [x0, y1], [x0 + q, y1]), [x1 - q * .5, y1]]
    const s = r.w * .24, c = r.x + r.w / 2, top = r.y + s + b
    const other = [[c - s, y0], [c - s, top], ...Array.from({ length: 41 }, (_, i) => [c - Math.cos(i / 40 * Math.PI) * s, top - Math.sin(i / 40 * Math.PI) * s]), [c + s, y0]]
    const turn = p => [2 * c - p[0], p[1]]
    return { points: points.map(turn), other: other.map(turn), late: true, brush: b * .62, out: r.w * .7 }
  },
  mark(r, e, place, width) {
    // The thread comes from below to where the mark begins, and the mark is one stroke of its own.
    const k = r.w / 804, mark = trace(MARK, r.x - 102 * k, r.y - 125 * k, k), [x, y] = mark[0], low = r.y + r.h, left = width < 901 ? 11 : r.x - 68 * k
    const points = curve([left, r.y + r.h * .3], [left, low + r.h * .22], [x + 40 * k, low + r.h * .34], [x, y], 80)
    return { points, other: mark, thick: 44 * k, late: true, all: true, brush: 2.6 }
  },
}

const far = (a, b) => Math.hypot(a[0] - b[0], a[1] - b[1])
/// Points at a distance of 2 from each other, each [x, y, half of the width].
function even(points) {
  const out = [points[0]]
  let left = 2
  for (let i = 1; i < points.length; i++) {
    let a = points[i - 1]
    const b = points[i]
    for (let d = far(a, b); d >= left; d = far(a, b)) {
      const t = left / d
      a = a.map((v, j) => v + (b[j] - v) * t)
      out.push(a)
      left = 2
    }
    left -= far(a, b)
  }
  return out
}

export function threadOf(knots, place, width) {
  let line = [], brush = 2.6, was = 2.6, out = 620
  const others = [], fine = width < 641 ? .68 : 1
  for (const e of knots) {
    const r = place(e)
    if (!r.w && !r.h) continue
    const knot = KNOTS[e.dataset.knot](r, e, place, width), next = knot.brush ?? brush
    const points = knot.points
    if (line.length) {
      const end = line.at(-1), before = line.at(-4) ?? line[0], start = points[0], after = points[Math.min(2, points.length - 1)]
      const gap = far(end, start), swing = Math.min(620, Math.max(Math.min(70, gap * .6), gap * .42)), a = far(before, end) || 1, b = far(start, after) || 1
      const keep = p => [Math.min(width - 9, Math.max(9, p[0])), p[1]]
      const way = curve(end, keep([end[0] + (end[0] - before[0]) / a * Math.min(swing, out), end[1] + (end[1] - before[1]) / a * Math.min(swing, out)]),
        keep([start[0] - (after[0] - start[0]) / b * swing, start[1] - (after[1] - start[1]) / b * swing]), start, 160)
      line.push(...way.slice(1, -1).map((p, i) => [...p, brush + (was - brush) * Math.max(0, 1 - i / 14) ** 2 + (next - brush) * Math.min(1, Math.max(0, (i / 160 - .55) / .42)) ** 2]))
    }
    if (knot.other) others.push({ points: knot.other.map(p => [...p, knot.gap && p[1] > knot.gap[0] && p[1] < knot.gap[1] ? 0 : knot.thick ?? next]), at: line.length, late: knot.late, size: points.length, all: knot.all })
    knot.at = line.length
    // It goes on behind the large letters.
    const wide = p => (knot.gap && p[1] > knot.gap[0] && p[1] < knot.gap[1] ? 0 : p[2] ?? next)
    line.push(...points.map(p => [p[0], p[1], wide(p)]))
    was = next
    out = knot.out ?? 620
    brush = next > 3.6 ? 3 : next
  }
  // Where on the even line each of the others begins.
  const lengths = [0]
  for (let i = 1; i < line.length; i++) lengths.push(lengths[i - 1] + far(line[i - 1], line[i]))
  const round = points => { let xy = even(points); const w = xy.map(p => p[2]); for (let i = 0; i < 6; i++) xy = smooth(xy); return xy.map((p, i) => [...p, w[i] > 9 ? w[i] : w[i] * fine, 0]) }
  return [{ points: round(line) }, ...others.map(o => ({ points: round(o.points), from: lengths[o.at + (o.all ? o.size - 1 : o.late ? Math.round(o.size * .8) : 0)] }))]
}
