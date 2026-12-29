// The light on the ground: grainy bands of colour that cross the page and swell under the keys. At most one
// pixel for each point. The slow noise that bends it is drawn small first, since it costs the most.

const NOISE = `
float chance(vec2 p) { vec3 q = fract(vec3(p.xyx) * .1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
vec2 way(vec2 p) { float a = chance(p) * 6.2831853; return vec2(cos(a), sin(a)); }
float noise(vec2 p) {
  vec2 i = floor(p), f = fract(p), u = f * f * f * (f * (f * 6. - 15.) + 10.);
  float a = dot(way(i), f), b = dot(way(i + vec2(1, 0)), f - vec2(1, 0));
  float c = dot(way(i + vec2(0, 1)), f - vec2(0, 1)), d = dot(way(i + vec2(1, 1)), f - vec2(1, 1));
  return mix(mix(a, b, u.x), mix(c, d, u.x), u.y) * 1.41;
}
float layers(vec2 p, int count) {
  float v = 0., a = .5;
  for (int i = 0; i < count; i++) { v += a * noise(p); p = mat2(.8, .6, -.6, .8) * p * 2.03 + 7.1; a *= .5; }
  return v;
}`
const WHOLE = `#version 300 es
void main() { gl_Position = vec4(vec2((gl_VertexID << 1) & 2, gl_VertexID & 2) * 2. - 1., 0, 1); }`

const BEND = `#version 300 es
precision highp float;
uniform vec4 view; uniform vec2 size; uniform float time, dark; out vec4 color;
${NOISE}
void main() {
  vec2 p = (view.xy + vec2(gl_FragCoord.x, size.y - gl_FragCoord.y) / size * view.zw) / 520.;
  if (dark < .5) { color = vec4(noise(p * 1.25 + vec2(time * .05, -time * .035)) * .5 + .5, noise(p * 2.7 - time * .03) * .5 + .5, 0, 1); return; }
  vec2 s = p * vec2(1.05, 1.3) + vec2(-time * .018, time * .045);
  vec2 q = vec2(layers(s + vec2(0, time * .022), 2), layers(s + vec2(5.2, 1.3 - time * .016), 2));
  vec2 r = vec2(layers(s * 1.3 + 1.7 * q + vec2(1.7, 9.2) + time * .022, 3), layers(s * 1.3 + 1.7 * q + vec2(8.3, 2.8) - time * .018, 3));
  color = vec4(r.x * .82 + q.y * .42, r.y * .52 + q.x * .2, 0, 1) * .5 + .5;
}`

const GROUND = `#version 300 es
precision highp float;
uniform vec4 view, place; uniform vec2 size; uniform float time, dark, ratio, split;
uniform vec4 band[4], shape[4]; uniform vec3 kick[6]; uniform int bands; uniform vec4 calm[6];
uniform vec3 ramp[27], under; uniform sampler2D bend, word; out vec4 color;
${NOISE}
vec3 pick(int from, float t) {
  float x = clamp(t, 0., 1.) * 8.; int i = min(int(x), 7); float f = x - float(i);
  return mix(ramp[from + i], ramp[from + i + 1], f * f * (3. - 2. * f));
}
void main() {
  vec2 at = vec2(gl_FragCoord.x, size.y - gl_FragCoord.y) / ratio, p = view.xy + at;
  vec2 cell = floor(p * min(ratio, 1.));
  float g = chance(cell) + chance(cell + 71.) - 1.;
  vec2 n = texture(bend, vec2(at.x / view.z, 1. - at.y / view.w)).xy * 2. - 1.;
  vec3 c = under;
  float push = 0.;
  for (int i = 0; i < 6; i++) { vec2 d = (p - kick[i].xy) / vec2(210, 420); push += kick[i].z * exp(-dot(d, d)); }
  push = min(push, 1.4);
  for (int i = 0; i < bands; i++) {
    vec4 b = band[i], s = shape[i];
    float x = (p.x - b.z) / b.w, hill = exp(-x * x), top = b.x - b.y * hill - push * s.z;
    // It is deepest where it rises, and passes by as a narrow band elsewhere.
    float v = (p.y - top) / (s.x * mix(s.y > .5 ? .85 : .4, 1., hill));
    if (dark > .5) v += n.x * s.w + n.y * s.w * smoothstep(.02, .45, v); else v += (n.x * .2 + n.y * .035) * s.w;
    // Where two colours meet they are scattered into each other, most of all at the edges.
    float loose = dark > .5 ? .06 : .13;
    v += g * loose * (.55 + .45 * (1. - smoothstep(.1, .8, v))) * (dark > .5 ? smoothstep(0., .06, v) : smoothstep(-.35, .05, v));
    if (v > 0.) c = pick(int(s.y) * 9, v);
  }
  // Around words it comes apart, so that they stand on the ground.
  for (int i = 0; i < 6; i++) {
    if (calm[i].z <= 0.) continue;
    vec2 o = max(abs(p - calm[i].xy) - calm[i].zw, 0.);
    float far = length(o) / 130. + n.x * .35;
    c = mix(under, c, smoothstep(.12, 1., far + g * .35 * smoothstep(0., .4, far)));
  }
  if (place.z > 0.) {
    vec2 q = (p - place.xy) / place.zw;
    if (q.x > 0. && q.x < 1. && q.y > 0. && q.y < 1.) {
      float m = texture(word, q).r;
      float fade = smoothstep(.55, 1.02, q.y + n.x * .1) * (1. - step(split, q.x));
      m = smoothstep(.42, .58, m + g * (.10 + .55 * fade) * min(1., place.z / 1100.) - fade * .42 * min(1., place.z / 1100.));
      float v = dark > .5 ? .29 + .36 * (1. - q.y) + n.x * .28 + n.y * .1 + push * .1 : .34 + .36 * q.y + n.x * .2 + q.x * .06 - push * .1;
      // The small letter behind the word has to be as clear as it.
      v = mix(v, .44 + n.x * .12, step(split, q.x));
      c = mix(c, pick(0, clamp(v + g * .09, dark > .5 ? .3 : .2, dark > .5 ? .66 : .7)), m);
    }
  }
  color = vec4(clamp(c + g * .02, 0., 1.), 1);
}`

export const rgb = hex => [hex >> 16, hex >> 8 & 255, hex & 255].map(v => v / 255)
const DAY = 0xfff5ee, NIGHT = 0x140a0d
/// From ground to ground, from day to night and from night to day.
const RAMPS = {
  light: [
    [DAY, 0xffd9d3, 0xf7828c, 0xd93450, 0xee4a50, 0xff8465, 0xffbe97, 0xffe6d2, DAY],
    [DAY, 0xffe2d2, 0xffbe97, 0xff8465, 0xee4a50, 0xb7234a, 0x6a1438, 0x2c0d1c, NIGHT],
    [NIGHT, 0x2c0d1c, 0x6a1438, 0xc42848, 0xee4a50, 0xff8465, 0xffbe97, 0xffe6d2, DAY],
  ],
  dark: [
    [NIGHT, 0x3a0f2a, 0x8e1840, 0xe23a4e, 0xff8a6e, 0xffb795, 0xec4a50, 0x7a1430, NIGHT],
    [NIGHT, 0x3a0f2a, 0x8e1840, 0xe23a4e, 0xff8a6e, 0xf4584e, 0x8e1840, 0x3a0f2a, NIGHT],
    [NIGHT, 0x3a0f2a, 0x8e1840, 0xe23a4e, 0xff8a6e, 0xf4584e, 0x8e1840, 0x3a0f2a, NIGHT],
  ],
}

export function program(gl, vertex, fragment) {
  const p = gl.createProgram()
  for (const [type, source] of [[gl.VERTEX_SHADER, vertex], [gl.FRAGMENT_SHADER, fragment]]) {
    const s = gl.createShader(type)
    gl.shaderSource(s, source)
    gl.compileShader(s)
    if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(s))
    gl.attachShader(p, s)
  }
  gl.linkProgram(p)
  if (!gl.getProgramParameter(p, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(p))
  const at = {}
  for (let i = 0; i < gl.getProgramParameter(p, gl.ACTIVE_UNIFORMS); i++) {
    const { name } = gl.getActiveUniform(p, i)
    at[name.replace('[0]', '')] = gl.getUniformLocation(p, name)
  }
  return { p, at }
}
export function texture(gl, filter = gl.LINEAR) {
  const t = gl.createTexture()
  gl.bindTexture(gl.TEXTURE_2D, t)
  for (const [k, v] of [[gl.TEXTURE_MIN_FILTER, filter], [gl.TEXTURE_MAG_FILTER, filter], [gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE]]) gl.texParameteri(gl.TEXTURE_2D, k, v)
  return t
}

const SMALL = 5

export class Light {
  constructor(canvas) {
    const gl = this.gl = canvas.getContext('webgl2', { alpha: false, antialias: false, depth: false, powerPreference: 'low-power', failIfMajorPerformanceCaveat: true })
    if (!gl) throw new Error('no WebGL2')
    this.canvas = canvas
    this.bend = program(gl, WHOLE, BEND)
    this.ground = program(gl, WHOLE, GROUND)
    this.small = texture(gl)
    this.frame = gl.createFramebuffer()
    this.word = texture(gl)
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.R8, 1, 1, 0, gl.RED, gl.UNSIGNED_BYTE, new Uint8Array(1))
    /// Each { base, rise, x, wide, thick, kind, gives, bends }: a hill with its foot at `base`.
    this.bands = []
    this.place = [0, 0, 0, 0]
    this.kicks = []
    /// Up to six places with words, each [x, y, half of the width, half of the height].
    this.calm = []
  }

  /// Words whose letters are full of light, each with its style and its place on the page.
  write(words) {
    const { gl } = this, pad = 24, k = Math.max(1, this.ratio), c = document.createElement('canvas'), d = c.getContext('2d')
    const x = Math.min(...words.map(w => w.x)) - pad, y = Math.min(...words.map(w => w.y)) - pad
    const w = Math.max(...words.map(w => w.x + w.w)) + pad - x, h = Math.max(...words.map(w => w.y + w.h)) + pad - y
    c.width = Math.ceil(w * k); c.height = Math.ceil(h * k)
    // On black, since what is not covered would count in full.
    d.fillRect(0, 0, c.width, c.height)
    d.scale(k, k)
    d.fillStyle = '#fff'
    d.filter = 'blur(1px)'
    for (const { text, style, ...at } of words) {
      d.font = `${style.fontWeight} ${style.fontSize} ${style.fontFamily}`
      d.letterSpacing = style.letterSpacing
      const m = d.measureText(text), line = (at.h - m.fontBoundingBoxAscent - m.fontBoundingBoxDescent) / 2 + m.fontBoundingBoxAscent
      d.fillText(text, at.x - x, at.y - y + line)
    }
    gl.bindTexture(gl.TEXTURE_2D, this.word)
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.R8, gl.RED, gl.UNSIGNED_BYTE, c)
    this.place = [x, y, c.width / k, c.height / k]
    this.split = words[1] ? (words[1].x - x) / this.place[2] : 2
  }

  resize(width, height) {
    const { gl, canvas } = this
    // Fewer pixels are enough on large screens, and small letters need more.
    this.ratio = width * height > 2.4e6 ? .75 : width < 641 ? Math.min(2, devicePixelRatio) : 1
    canvas.width = Math.round(width * this.ratio)
    canvas.height = Math.round(height * this.ratio)
    this.w = Math.ceil(width / SMALL); this.h = Math.ceil(height / SMALL)
    gl.bindTexture(gl.TEXTURE_2D, this.small)
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, this.w, this.h, 0, gl.RGBA, gl.UNSIGNED_BYTE, null)
    gl.bindFramebuffer(gl.FRAMEBUFFER, this.frame)
    gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, this.small, 0)
  }

  kick(x, y, force = 1) {
    this.kicks.push({ x, y, force, age: 0 })
    if (this.kicks.length > 6) this.kicks.shift()
  }
  advance(seconds) {
    for (const k of this.kicks) k.age += seconds
    this.kicks = this.kicks.filter(k => k.age < 3)
  }

  /// `view` is [left, top, width, height] on the page.
  draw(view, time, isDark) {
    const { gl, bend, ground } = this, [, top, , high] = view
    gl.bindFramebuffer(gl.FRAMEBUFFER, this.frame)
    gl.viewport(0, 0, this.w, this.h)
    gl.useProgram(bend.p)
    gl.uniform4fv(bend.at.view, view)
    gl.uniform2f(bend.at.size, this.w, this.h)
    gl.uniform1f(bend.at.time, time)
    gl.uniform1f(bend.at.dark, +isDark)
    gl.drawArrays(gl.TRIANGLES, 0, 3)

    gl.bindFramebuffer(gl.FRAMEBUFFER, null)
    gl.viewport(0, 0, this.canvas.width, this.canvas.height)
    gl.useProgram(ground.p)
    const u = ground.at, seen = [], ramps = RAMPS[isDark ? 'dark' : 'light']
    let under = isDark ? NIGHT : DAY
    for (const b of this.bands) {
      const from = b.base - Math.max(0, b.rise) - b.thick * .9 - 100, to = b.base + Math.max(0, -b.rise) + b.thick * 2
      if (to < top) under = ramps[b.kind][8]
      else if (from < top + high && seen.length < 4) seen.push(b)
    }
    gl.uniform4fv(u.view, view)
    gl.uniform2f(u.size, this.canvas.width, this.canvas.height)
    gl.uniform1f(u.ratio, this.ratio)
    gl.uniform1f(u.time, time)
    gl.uniform1f(u.dark, +isDark)
    gl.uniform3fv(u.under, rgb(under))
    gl.uniform3fv(u.ramp, ramps.flat().flatMap(rgb))
    gl.uniform1i(u.bands, seen.length)
    if (seen.length) {
      gl.uniform4fv(u.band, seen.flatMap(b => [b.base, b.rise + (isDark && b.gives ? 70 : 0), b.x, b.wide]))
      gl.uniform4fv(u.shape, seen.flatMap(b => [b.thick * (isDark && !b.kind ? 1.25 : 1), b.kind, b.gives ?? 0, (b.bends ?? 1) * (isDark ? .62 : 1)]))
    }
    const calm = new Float32Array(24)
    this.calm.filter(c => c[1] + c[3] > top - 200 && c[1] - c[3] < top + high + 200).slice(0, 6).forEach((c, i) => calm.set(c, i * 4))
    gl.uniform4fv(u.calm, calm)
    const kicks = new Float32Array(18)
    this.kicks.forEach((k, i) => kicks.set([k.x, k.y, k.force * (1 - Math.exp(-k.age * 9)) * Math.exp(-k.age * 1.6)], i * 3))
    gl.uniform3fv(u.kick, kicks)
    const isNear = this.place[1] < top + high && this.place[1] + this.place[3] > top
    gl.uniform4fv(u.place, isNear ? this.place : [0, 0, 0, 0])
    gl.uniform1f(u.split, this.split ?? 2)
    gl.uniform1i(u.bend, 0)
    gl.uniform1i(u.word, 1)
    gl.activeTexture(gl.TEXTURE1); gl.bindTexture(gl.TEXTURE_2D, this.word)
    gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, this.small)
    gl.drawArrays(gl.TRIANGLES, 0, 3)
  }
}
