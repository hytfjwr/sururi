// The cloth: one smooth sheet for each phrase, from the keys to the kana to the sentence, with the same grainy
// light in it as on the ground. It lies under the letters, which are text of the page.
import { program, rgb, texture } from './light.js?v=dev'
import { GAP, heightOf, piecesOf } from './weave.js?v=dev'

const COMMON = `#version 300 es
precision highp float;
uniform vec4 view; uniform float time, now, scale, dark, rows[6], round_;
vec4 onto(vec2 p) { return vec4((p - view.xy) / view.zw * vec2(2, -2) + vec2(-1, 1), 0, 1); }
float S(float t) { return t * t * t * (t * (t * 6. - 15.) + 10.); }
// How far a corner of the radius r comes in at the distance d from the end.
float corner(float d, float r) { float x = clamp(r - d, 0., r); return r - sqrt(max(0., r * r - x * x)); }`

// The steps of a sheet in each of the five parts of its way. The first and the last are round.
const STEPS = [14, 28, 1, 28, 14], COUNT = STEPS.reduce((a, b) => a + b) + 1
const WAY = `
const int steps[5] = int[5](${STEPS});
void way(int k, out int part, out float t) { for (part = 0; part < 4 && k > steps[part]; part++) k -= steps[part]; t = float(k) / float(steps[part]); if (part == 0) t *= t; if (part == 4) t *= 2. - t; }
float across(vec3 x, int part, float t) { return part == 0 ? x.x : part == 1 ? mix(x.x, x.y, S(t)) : part == 2 ? x.y : part == 3 ? mix(x.y, x.z, S(t)) : x.z; }
// How far an edge that leans comes in, so that the gap is as wide there as where it is upright.
float lean(vec3 x, int part, float t) {
  float go = part == 1 ? x.y - x.x : part == 3 ? x.z - x.y : 0., a = go * 30. * t * t * (1. - t) * (1. - t) / (rows[part + 1] - rows[part]);
  return sqrt(1. + a * a);
}`

const SHEET_V = `${COMMON}${WAY}
layout(location=0) in vec4 a_left; layout(location=1) in vec4 a_right; // the edges in the three rows; tone and kind
out float v_left, v_right, v_air, v_way; out vec2 v_at; flat out vec2 v_kind;
void main() {
  int part; float t; way(gl_VertexID / 2, part, t);
  float y = mix(rows[part], rows[part + 1], t), end = rows[5];
  float a = lean(a_left.xyz, part, t), b = lean(a_right.xyz, part, t);
  float l = across(a_left.xyz, part, t) + a * ${GAP}., r = across(a_right.xyz, part, t) - b * ${GAP}., m = (l + r) * .5;
  l = min(l, m - 1.); r = max(r, m + 1.);
  float in_ = corner(y - rows[0], min(round_ * .6, (a_right.x - a_left.x) * .5 - ${GAP}.)) + corner(end - y, min(round_, (a_right.z - a_left.z) * .5 - ${GAP}.));
  l += in_; r -= in_;
  float x = (gl_VertexID & 1) == 0 ? l - 1.5 * a : r + 1.5 * b;
  gl_Position = onto(vec2(x, y));
  v_left = x - l; v_right = r - x; v_at = vec2(x, y); v_kind = vec2(a_left.w, a_right.w);
  v_air = part == 1 || part == 3 ? sin(t * 3.14159) : 0.;
  v_way = (y - rows[0]) / (end - rows[0]);
}`
const SHEET_F = `${COMMON}
in float v_left, v_right, v_air, v_way; in vec2 v_at; flat in vec2 v_kind; out vec4 color;
uniform vec3 light[5], pink[3], grey;
float chance(vec2 p) { vec3 q = fract(vec3(p.xyx) * .1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
vec3 pick(float t) { float x = clamp(t, 0., 1.) * 4.; int i = min(int(x), 3); return mix(light[i], light[i + 1], smoothstep(0., 1., x - float(i))); }
void main() {
  vec2 cell = floor(v_at);
  float g = chance(cell) + chance(cell + 71.) - 1., tone = v_kind.x, kind = v_kind.y;
  // Pixels to the nearest edge. The grain ends before it, so that the outline is clean.
  float e = min(v_left / length(vec2(dFdx(v_left), dFdy(v_left))), v_right / length(vec2(dFdx(v_right), dFdy(v_right))));
  float a = clamp(e + .5, 0., 1.);
  if (kind > 2.5) { color = vec4(0, 0, 0, a); return; }
  g *= smoothstep(4., 20., e / scale);
  // Wide and slow, as light on something soft.
  float fold = .5 + .32 * sin(v_at.x * .0062 + v_way * 2.6 - time * .32 + tone * 1.4) + .18 * sin(v_at.x * .0027 - v_way * 3.7 + time * .21);
  float air = smoothstep(0., 1., v_air), lit = clamp(air * (.34 + .66 * fold) + g * .13 * air, 0., 1.);
  vec3 c = mix(mix(vec3(.722, .149, .235), vec3(.824, .188, .278), tone), pick(lit), smoothstep(0., .8, air));
  if (kind > .5) c = mix(pink[0], mix(pink[1], pink[2], clamp(fold + g * .16, 0., 1.)), air * .9);
  if (kind > 1.5) { c = grey; a *= 1. - .25 * air; }
  color = vec4(c * a, a);
}`

// The light of a key on its way down through the sheet.
const SPARK_V = `${COMMON}${WAY}
layout(location=0) in vec4 a_x; out vec2 v_q; out float v_force, v_y;
void main() {
  float age = (now - a_x.w) * 1.5, y = mix(rows[0], rows[5], age); int part = 0;
  for (; part < 4 && y > rows[part + 1]; part++);
  float x = across(a_x.xyz, part, clamp((y - rows[part]) / (rows[part + 1] - rows[part]), 0., 1.));
  v_q = vec2(gl_VertexID & 1, gl_VertexID >> 1) * 2. - 1.; v_force = age > 0. && age < 1. ? sin(age * 3.14159) : 0.;
  v_y = y + v_q.y * 80.;
  gl_Position = onto(vec2(x, y) + v_q * vec2(90, 80) * step(.001, v_force));
}`
const SPARK_F = `${COMMON}
in vec2 v_q; in float v_force, v_y; out vec4 color;
float bend(int i) { return smoothstep(rows[i], rows[i] + 14., v_y) * smoothstep(rows[i + 1], rows[i + 1] - 14., v_y); }
// It is seen between the rows only, so that the letters stay easy to read.
void main() { float a = smoothstep(1., 0., length(v_q)); a *= a * v_force * .6 * max(bend(1), bend(3)); color = vec4(vec3(1., .86, .76) * a, a); }`

// The thread along a path. Its end is of one piece and grows thin.
const CORD_V = `#version 300 es
precision highp float;
uniform vec4 view; uniform float scale;
uniform sampler2D path; uniform vec4 range; // from, to, head, total
out float v_across, v_half, v_d, v_brush, v_tip;
vec4 spot(float d) { float x = clamp(d / 2., 0., range.w / 2. - 1.); int i = int(x); vec4 a = texelFetch(path, ivec2(i & 1023, i >> 10), 0); i++; vec4 b = texelFetch(path, ivec2(i & 1023, i >> 10), 0); return mix(a, b, fract(x)); }
void main() {
  float d = mix(range.x, range.y, float(gl_VertexID / 2) / 1023.), side = float(gl_VertexID & 1) * 2. - 1.;
  float e = clamp(d, 0., range.w); vec4 s = spot(e), b = spot(min(e + 3., range.w)), a = spot(max(e - 3., 0.));
  vec2 along = normalize(b.xy - a.xy + vec2(0, 1e-4)), n = vec2(-along.y, along.x);
  float tip = clamp((range.z - d) / 300., 0., 1.), h = s.z * (1. - (1. - tip) * (1. - tip)), reach = h + .75 / scale;
  vec2 p = s.xy + n * side * reach + along * (d - e);
  gl_Position = vec4((p - view.xy) / view.zw * vec2(2, -2) + vec2(-1, 1), 0, 1);
  v_across = side * reach; v_half = h; v_d = d; v_brush = s.z; v_tip = tip;
}`
const CORD_F = `#version 300 es
precision highp float;
uniform float scale; in float v_across, v_half, v_d, v_brush, v_tip; uniform vec4 range; uniform vec3 flat_[2]; out vec4 color;
void main() {
  float past = max(0., max(v_d - range.w, -v_d));
  float a = v_brush < .3 ? 0. : clamp((v_half - length(vec2(past, v_across))) * scale + .5, 0., 1.) * smoothstep(0., .12, v_tip);
  color = vec4(mix(flat_[0], flat_[1], .5 + .5 * sin(v_d * .004)) * a, a);
}`

// The line from the cloth to the thread: x, y, half of the width with its direction, and a colour at each point.
const LINE_V = `#version 300 es
precision highp float;
uniform vec4 view; uniform float scale;
layout(location=0) in vec4 a_at; layout(location=1) in vec4 a_color; out float v_across, v_half; out vec3 v_color;
void main() {
  float reach = length(a_at.zw), more = (reach + 1.) / max(reach, .001), side = float(gl_VertexID & 1) * 2. - 1.;
  vec2 p = a_at.xy + a_at.zw * side * more;
  gl_Position = vec4((p - view.xy) / view.zw * vec2(2, -2) + vec2(-1, 1), 0, 1);
  v_across = side * (reach + 1.); v_half = reach; v_color = a_color.rgb;
}`
const LINE_F = `#version 300 es
precision highp float;
in float v_across, v_half; in vec3 v_color; out vec4 color;
void main() { float a = clamp((v_half - abs(v_across)) / fwidth(v_across) + .5, 0., 1.); color = vec4(v_color * a, a); }`

const WHOLE = `#version 300 es
out vec2 at; void main() { at = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2); gl_Position = vec4(at * 2. - 1., 0, 1); }`
const BLUR = `#version 300 es
precision mediump float; in vec2 at; uniform sampler2D from; uniform vec2 go; out vec4 color;
void main() {
  color = texture(from, at) * .19648 + (texture(from, at + go * 1.41176) + texture(from, at - go * 1.41176)) * .29691
    + (texture(from, at + go * 3.29412) + texture(from, at - go * 3.29412)) * .09447 + (texture(from, at + go * 5.17647) + texture(from, at - go * 5.17647)) * .01038;
}`
const HALO = `#version 300 es
precision mediump float; in vec2 at; uniform sampler2D from; uniform vec4 how; out vec4 color;
void main() {
  if (how.x > .5) { color = vec4(texture(from, at).rgb * how.y, 0); return; }
  float a = texture(from, at + how.zw).a * how.y;
  color = vec4(vec3(.62, .10, .18) * a, a);
}`

const LOOKS = {
  light: { flat: [0xd23047, 0xe24a54], letters: 0xf58f8b, waits: 0xd9b4ae, light: [0xc62c46, 0xe2404f, 0xf4625c, 0xff8f76, 0xffbd9f], pink: [0xffc3bb, 0xffa9a0, 0xffdccb], grey: 0xf0cfc8 },
  dark: { flat: [0xff7f86, 0xffa8a4], letters: 0xffe0d6, waits: 0x74565d, light: [0xb8283f, 0xdf3d4c, 0xf6655c, 0xff977d, 0xffc9ab], pink: [0xffd9d3, 0xffb3a8, 0xfff0e4], grey: 0x5e434b },
}
const KINDS = { letters: 1, waiting: 2 }, TONES = { tone0: .95, tone1: .5, tone2: .08 }

const curve = ([ax, ay], [bx, by], [cx, cy], [dx, dy], n) => Array.from({ length: n + 1 }, (_, i) => {
  const t = i / n, m = 1 - t, [a, b, c, d] = [m * m * m, 3 * m * m * t, 3 * m * t * t, t * t * t]
  return [a * ax + b * bx + c * cx + d * dx, a * ay + b * by + c * cy + d * dy]
})
/// The thread comes out of the side of the last phrase, and goes down to where `to` is.
export function leave(frame, s, l, at, to, isSmall) {
  const p = piecesOf(frame).at(-1), y = at.y + heightOf(s) - 16 - s.rowText / 2, brush = isSmall ? 1.8 : 2.6
  if (!p) return []
  const from = at.x + l.low[p.b] - GAP - 1, r = to.x - from, colour = { letters: 'letters', waiting: 'waits' }[p.look] ?? 'row'
  return [...curve([from, y], [from + r * .65, y], [to.x, y + Math.min(r, 90) * .3], [to.x, to.y], 60), [to.x, to.y + 3]].map((q, i) => [...q, brush + (isSmall ? 3 : 7) * Math.max(0, 1 - i / 34) ** 2, [colour, 'red', Math.min(1, i / 30)]])
}

/// The sheets of a frame. `at` is where its left upper corner is on the page.
export function sheets(frame, s, l, at, births = []) {
  const pieces = piecesOf(frame), all = [], sparks = [], rowsOf = j => [l.top, l.mid, l.low].map(row => at.x + row[j])
  for (const { a, b, look } of pieces) all.push(...rowsOf(a), TONES[look] ?? .6, ...rowsOf(b), KINDS[look] ?? 0)
  births.forEach((t, j) => sparks.push(...rowsOf(j).map((x, i) => (x + rowsOf(j + 1)[i]) / 2), t))
  let y = at.y
  const rows = [y, y += s.rowKey, y += s.gap1, y += s.rowKana, y += s.gap2, y += s.rowText]
  // All of them together, with what is between them.
  const whole = pieces.length ? [...rowsOf(0), 0, ...rowsOf(pieces.at(-1).b), 3] : []
  return { sheets: all, whole, sparks, rows, round: s.round, last: Math.max(-9, ...births) }
}

export class Cloth {
  constructor(canvas) {
    const gl = this.gl = canvas.getContext('webgl2', { antialias: false, depth: false, premultipliedAlpha: true, powerPreference: 'low-power', failIfMajorPerformanceCaveat: true })
    if (!gl) throw new Error('no WebGL2')
    this.canvas = canvas
    this.kinds = {
      sheets: { ...program(gl, SHEET_V, SHEET_F), parts: [4, 4], steps: COUNT * 2 },
      sparks: { ...program(gl, SPARK_V, SPARK_F), parts: [4], steps: 4 },
    }
    this.blur = program(gl, WHOLE, BLUR)
    this.halo = program(gl, WHOLE, HALO)
    this.empty = gl.createVertexArray()
    this.cord = program(gl, CORD_V, CORD_F)
    this.line = { ...program(gl, LINE_V, LINE_F), array: gl.createVertexArray(), buffer: gl.createBuffer() }
    gl.bindVertexArray(this.line.array)
    gl.bindBuffer(gl.ARRAY_BUFFER, this.line.buffer)
    for (const i of [0, 1]) {
      gl.enableVertexAttribArray(i)
      gl.vertexAttribPointer(i, 4, gl.FLOAT, false, 32, i * 16)
      gl.vertexAttribDivisor(i, 0)
    }
    this.way = []
    this.cords = []
    this.small = [0, 1].map(() => ({ t: texture(gl), f: gl.createFramebuffer() }))
    this.kinds.whole = this.kinds.sheets
    this.cloth = null
  }

  put(cloth) {
    const { gl } = this, made = this.cloth?.made ?? {}
    for (const [kind, { parts }] of Object.entries(this.kinds)) {
      const size = parts.reduce((a, b) => a + b)
      if (!made[kind]) {
        const m = made[kind] = { array: gl.createVertexArray(), buffer: gl.createBuffer() }
        gl.bindVertexArray(m.array)
        gl.bindBuffer(gl.ARRAY_BUFFER, m.buffer)
        parts.forEach((n, i) => {
          gl.enableVertexAttribArray(i)
          gl.vertexAttribPointer(i, n, gl.FLOAT, false, size * 4, i * 16)
          gl.vertexAttribDivisor(i, 1)
        })
      } else gl.bindBuffer(gl.ARRAY_BUFFER, made[kind].buffer)
      gl.bufferData(gl.ARRAY_BUFFER, new Float32Array(cloth[kind]), gl.DYNAMIC_DRAW)
      made[kind].count = cloth[kind].length / size
    }
    this.cloth = { ...cloth, made }
  }

  /// A path of points [x, y, half of the brush] at a distance of 2 from each other.
  lay(paths) {
    const { gl } = this
    for (const c of this.cords) gl.deleteTexture(c.path)
    this.cords = paths.map(({ points, ...rest }) => {
      const path = texture(gl, gl.NEAREST), rows = Math.ceil(points.length / 1024), data = new Float32Array(rows * 4096)
      points.forEach((p, i) => data.set(p, i * 4))
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA32F, 1024, rows, 0, gl.RGBA, gl.FLOAT, data)
      return { path, points, total: (points.length - 1) * 2, head: 0, settled: false, ...rest }
    })
  }

  /// A line of points [x, y, half of the width, colour].
  ink(line) {
    this.way = line
    this.isNew = true
  }

  strip(isDark) {
    const look = LOOKS[isDark ? 'dark' : 'light'], points = this.way
    const colours = { red: rgb(look.flat[isDark ? 0 : 1]), row: [.79, .175, .265], letters: rgb(look.letters), waits: rgb(look.waits) }
    return new Float32Array(points.flatMap(([x, y, h, [from, to, part]], i) => {
      const a = points[Math.max(0, i - 1)], b = points[Math.min(points.length - 1, i + 1)], p = b[0] - a[0], q = b[1] - a[1], d = Math.hypot(p, q) || 1
      const one = [x, y, -q / d * h, p / d * h, ...colours[from].map((v, j) => v + (colours[to][j] - v) * part), 1]
      return [...one, ...one]
    }))
  }

  resize(width, height, ratio) {
    const { gl, canvas } = this
    this.scale = ratio
    canvas.width = Math.round(width * ratio)
    canvas.height = Math.round(height * ratio)
    this.w = Math.ceil(width / 4); this.h = Math.ceil(height / 4)
    for (const { t, f } of this.small) {
      gl.bindTexture(gl.TEXTURE_2D, t)
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, this.w, this.h, 0, gl.RGBA, gl.UNSIGNED_BYTE, null)
      gl.bindFramebuffer(gl.FRAMEBUFFER, f)
      gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, t, 0)
    }
  }

  draw(view, time, now, isDark) {
    const { gl } = this, look = LOOKS[isDark ? 'dark' : 'light'], [, top, , high] = view
    const seen = [this.cloth].filter(c => c?.sheets.length && c.rows[0] < top + high && c.rows[5] > top)
    const lay = (kind, c, scale) => {
      const { p, at, steps } = this.kinds[kind]
      gl.useProgram(p)
      gl.uniform4fv(at.view, view)
      gl.uniform1fv(at.rows, c.rows)
      gl.uniform1f(at.round_, c.round)
      if (at.scale) gl.uniform1f(at.scale, scale)
      if (at.time) gl.uniform1f(at.time, time)
      if (at.now) gl.uniform1f(at.now, now)
      if (at.light) {
        gl.uniform3fv(at.light, look.light.flatMap(rgb))
        gl.uniform3fv(at.pink, look.pink.flatMap(rgb))
        gl.uniform3fv(at.grey, rgb(look.grey))
      }
      gl.bindVertexArray(c.made[kind].array)
      gl.drawArraysInstanced(gl.TRIANGLE_STRIP, 0, steps, c.made[kind].count)
    }
    const cords = this.cords.filter(c => c.head > 0 && c.points.some((p, i) => i % 40 === 0 && p[1] > top - 60 && p[1] < top + high + 60))
    if (this.isNew || this.wasDark !== isDark) {
      const data = this.strip(isDark)
      gl.bindBuffer(gl.ARRAY_BUFFER, this.line.buffer)
      gl.bufferData(gl.ARRAY_BUFFER, data, gl.DYNAMIC_DRAW)
      Object.assign(this, { isNew: false, wasDark: isDark, count: data.length / 8 })
    }
    const all = scale => {
      gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA)
      const use = ({ p, at }) => { gl.useProgram(p); gl.uniform4fv(at.view, view); if (at.scale) gl.uniform1f(at.scale, scale) }
      if (cords.length) {
        gl.bindVertexArray(this.empty)
        use(this.cord)
        gl.uniform3fv(this.cord.at.flat_, look.flat.flatMap(rgb))
        gl.uniform1i(this.cord.at.path, 0)
      }
      for (const c of cords) {
        gl.bindTexture(gl.TEXTURE_2D, c.path)
        let from = 0, to = c.points.length - 1
        while (from < to && (c.points[from][1] < top - 60 || c.points[from][1] > top + high + 60)) from++
        while (to > from && (c.points[to][1] < top - 60 || c.points[to][1] > top + high + 60)) to--
        const reach = 30, head = Math.min(c.head, c.total + 440)
        gl.uniform4f(this.cord.at.range, from ? from * 2 - 4 : -reach, Math.min(head, to < c.points.length - 1 ? to * 2 + 4 : c.total + reach), head, c.total)
        gl.drawArrays(gl.TRIANGLE_STRIP, 0, 2048)
      }
      if (this.count) {
        gl.bindVertexArray(this.line.array)
        use(this.line)
        gl.drawArrays(gl.TRIANGLE_STRIP, 0, this.count)
      }
      for (const c of seen) {
        gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA)
        lay('sheets', c, scale)
        if (now - c.last > .7) continue
        gl.blendFunc(gl.DST_ALPHA, gl.ONE_MINUS_SRC_ALPHA)
        lay('sparks', c, scale)
      }
    }
    gl.disable(gl.BLEND)
    gl.clearColor(0, 0, 0, 0)
    gl.bindFramebuffer(gl.FRAMEBUFFER, null)
    gl.viewport(0, 0, this.canvas.width, this.canvas.height)
    gl.clear(gl.COLOR_BUFFER_BIT)
    if (!seen.length && !cords.length && !this.count) return
    gl.activeTexture(gl.TEXTURE0)
    gl.viewport(0, 0, this.w, this.h)
    gl.bindFramebuffer(gl.FRAMEBUFFER, this.small[0].f)
    gl.clear(gl.COLOR_BUFFER_BIT)
    gl.enable(gl.BLEND)
    all(.25)
    gl.disable(gl.BLEND)
    gl.bindVertexArray(this.empty)
    gl.useProgram(this.blur.p)
    for (const [to, x, y] of [[1, 1, 0], [0, 0, 1], [1, 1.8, 0], [0, 0, 1.8]]) {
      gl.bindFramebuffer(gl.FRAMEBUFFER, this.small[to].f)
      gl.bindTexture(gl.TEXTURE_2D, this.small[1 - to].t)
      gl.uniform2f(this.blur.at.go, x / this.w, y / this.h)
      gl.drawArrays(gl.TRIANGLES, 0, 3)
    }
    gl.bindFramebuffer(gl.FRAMEBUFFER, null)
    gl.viewport(0, 0, this.canvas.width, this.canvas.height)
    gl.enable(gl.BLEND)
    gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA)
    gl.useProgram(this.halo.p)
    gl.bindTexture(gl.TEXTURE_2D, this.small[0].t)
    gl.uniform4f(this.halo.at.how, +isDark, isDark ? .42 : .3, 0, 13 / view[3])
    gl.drawArrays(gl.TRIANGLES, 0, 3)
    // Between the sheets is the ground, and not their shadow.
    gl.blendFunc(gl.ZERO, gl.ONE_MINUS_SRC_ALPHA)
    for (const c of seen) lay('whole', c, this.scale)
    all(this.scale)
  }
}
