// Draws the table on the graphics card: at twice the size and scaled down, so small words stay clean while they move.
import { cloth, ink, PX, shade, sheet, timing, twigs } from './paper.js'

const VERTEX = `#version 300 es
in vec2 c; uniform mat3 m; uniform vec4 rect; out vec2 v; out vec2 uv;
void main() { v = mix(rect.xy, rect.zw, c); uv = c; vec3 p = m * vec3(v, 1.); gl_Position = vec4(p.xy, 0., 1.); }`
const HEAD = `#version 300 es
precision highp float; in vec2 v; in vec2 uv; out vec4 o;
float box(vec2 p, vec4 b, float r) { vec2 q = abs(p - (b.xy + b.zw) * .5) - (b.zw - b.xy) * .5 + r; return min(max(q.x, q.y), 0.) + length(max(q, 0.)) - r; }
float in_(float d) { return clamp(.5 - d / max(fwidth(d), 1e-6), 0., 1.); }
`
const PROGRAMS = {
  // A picture, inside a rounded box if there is one, and with a hole if there is one.
  image: `uniform sampler2D tex; uniform vec4 clip; uniform float radius; uniform vec4 hole; uniform float part; uniform float alpha;
    void main() { o = texture(tex, uv); if (radius >= 0.) o *= in_(box(v, clip, radius)); if (hole.z > hole.x) o *= 1. - in_(box(v, hole, 0.)); if (uv.x > part) o = vec4(0.); o *= alpha; }`,
  cloth: `uniform sampler2D tex; void main() { o = vec4(texture(tex, (v + 3000.) / 460.).rgb, 1.); }`,
  // A flat colour in a rounded box, without what is inside the inner one.
  box: `uniform vec4 clip; uniform float radius; uniform vec4 inner; uniform float inside; uniform vec4 hole; uniform vec4 colour;
    void main() { float a = in_(box(v, clip, radius)); if (inner.z > inner.x) a *= 1. - in_(box(v, inner, inside)); if (hole.z > hole.x) a *= 1. - in_(box(v, hole, 0.)); o = vec4(colour.rgb, 1.) * colour.a * a; }`,
  // The soft shadow of a rounded box (Evan Wallace, public domain).
  shadow: `uniform vec4 clip; uniform float radius; uniform float sigma; uniform vec4 hole; uniform vec4 colour;
    vec2 erf(vec2 x) { vec2 s = sign(x), a = abs(x); x = 1. + (.278393 + (.230389 + .078108 * (a * a)) * a) * a; x *= x; return s - s / (x * x); }
    float across(float x, float y, vec2 h) { float d = min(h.y - radius - abs(y), 0.), c = h.x - radius + sqrt(max(0., radius * radius - d * d)); vec2 i = .5 + .5 * erf((x + vec2(-c, c)) * (sqrt(.5) / sigma)); return i.y - i.x; }
    void main() { vec2 h = (clip.zw - clip.xy) * .5, p = v - (clip.xy + clip.zw) * .5; float lo = p.y - h.y, hi = p.y + h.y, a = clamp(-3. * sigma, lo, hi), b = clamp(3. * sigma, lo, hi), n = (b - a) / 12., y = a + n * .5, s = 0.;
      for (int i = 0; i < 12; i++) { s += across(p.x, p.y - y, h) * exp(-y * y / (2. * sigma * sigma)) / (2.5066283 * sigma) * n; y += n; }
      o = vec4(colour.rgb, 1.) * colour.a * s; if (hole.z > hole.x) o *= 1. - in_(box(v, hole, 0.)); }`,
  // Light: the window on the table, the cloud that passes, the edges of the picture.
  light: `uniform int kind; vec4 pre(vec4 c) { return vec4(c.rgb * c.a, c.a); }
    void main() {
      if (kind == 0) { float d = length((v - vec2(290., 375.)) / vec2(2300., 2100.)); vec4 a = pre(vec4(1., .953, .863, .251)), z = pre(vec4(.227, .078, 0., .18)); o = d < .45 ? mix(a, vec4(0.), d / .45) : mix(vec4(0.), z, min(1., (d - .45) / .55)); }
      else if (kind == 1) { float d = min(uv.x, 1. - uv.x) / .4; o = vec4(vec3(.165, .051, 0.), 1.) * .58 * smoothstep(0., 1., min(d, 1.)); }
      else { float d = length((uv - vec2(.5, .46)) * vec2(1920., 1080.) / vec2(1500., 1000.)); o = vec4(vec3(.165, .051, 0.), 1.) * .22 * clamp((d - .58) / .42, 0., 1.); }
    }`,
}
const colour = (hex, a = 1) => [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16) / 255).concat(hex.length > 7 ? parseInt(hex.slice(7), 16) / 255 * a : a)
const canvas = (w, h) => { const c = document.createElement('canvas'); c.width = w; c.height = h; return c }

/** The table with the sheet on it, in [out], a canvas of [w] x [h]. */
export async function table(out, w, h) {
  const { size: [pw, ph], lines } = await (await fetch('strokes.json')).json()
  out.width = w; out.height = h
  const gl = out.getContext('webgl2', { alpha: false, antialias: false, preserveDrawingBuffer: true }), aniso = gl.getExtension('EXT_texture_filter_anisotropic')
  const programs = Object.fromEntries(Object.entries(PROGRAMS).map(([name, body]) => {
    const p = gl.createProgram()
    for (const [kind, text] of [[gl.VERTEX_SHADER, VERTEX], [gl.FRAGMENT_SHADER, HEAD + body]]) { const s = gl.createShader(kind); gl.shaderSource(s, text); gl.compileShader(s); if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) throw new Error(name + ': ' + gl.getShaderInfoLog(s)); gl.attachShader(p, s) }
    gl.bindAttribLocation(p, 0, 'c'); gl.linkProgram(p)
    const at = {}; for (let i = 0; i < gl.getProgramParameter(p, gl.ACTIVE_UNIFORMS); i++) { const u = gl.getActiveUniform(p, i); at[u.name] = [gl.getUniformLocation(p, u.name), u.type] }
    return [name, { p, at }]
  }))
  gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer()); gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([0, 0, 1, 0, 0, 1, 1, 1]), gl.STATIC_DRAW); gl.enableVertexAttribArray(0); gl.vertexAttribPointer(0, 2, gl.FLOAT, false, 0, 0)
  gl.enable(gl.BLEND); gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, true)

  // Twice the size with four samples a pixel, then one picture of that, then half.
  const W = w * 2, H = h * 2, many = gl.createFramebuffer(), one = gl.createFramebuffer(), rb = gl.createRenderbuffer(), whole = gl.createTexture()
  gl.bindRenderbuffer(gl.RENDERBUFFER, rb); gl.renderbufferStorageMultisample(gl.RENDERBUFFER, 4, gl.RGBA8, W, H)
  gl.bindFramebuffer(gl.FRAMEBUFFER, many); gl.framebufferRenderbuffer(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.RENDERBUFFER, rb)
  gl.bindTexture(gl.TEXTURE_2D, whole); gl.texStorage2D(gl.TEXTURE_2D, 1, gl.RGBA8, W, H); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR)
  gl.bindFramebuffer(gl.FRAMEBUFFER, one); gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, whole, 0)

  const texture = (repeat) => {
    const t = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D, t)
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR); if (aniso) gl.texParameterf(gl.TEXTURE_2D, aniso.TEXTURE_MAX_ANISOTROPY_EXT, 8)
    for (const k of [gl.TEXTURE_WRAP_S, gl.TEXTURE_WRAP_T]) gl.texParameteri(gl.TEXTURE_2D, k, repeat ? gl.REPEAT : gl.CLAMP_TO_EDGE)
    return t
  }
  const fill = (t, source) => { gl.bindTexture(gl.TEXTURE_2D, t); gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, gl.RGBA, gl.UNSIGNED_BYTE, source); gl.generateMipmap(gl.TEXTURE_2D); return t }
  let view = new DOMMatrix
  /** Draws [rect] with [program]; [object] is where its own coordinates lie on the table, false for the picture itself. */
  const draw = (program, rect, uniforms = {}, object, multiply) => {
    const { p, at } = programs[program], q = new DOMMatrix([2 / w, 0, 0, -2 / h, -1, 1]), k = object === false ? q : q.multiply(view).multiply(object ?? new DOMMatrix)
    gl.useProgram(p); gl.blendFunc(multiply ? gl.DST_COLOR : gl.ONE, gl.ONE_MINUS_SRC_ALPHA)
    gl.uniformMatrix3fv(at.m[0], false, [k.a, k.b, 0, k.c, k.d, 0, k.e, k.f, 1])
    const all = { rect, radius: -1, hole: [0, 0, 0, 0], inner: [0, 0, 0, 0], clip: rect, part: 2, alpha: 1, ...uniforms }
    for (const [name, [where, type]] of Object.entries(at)) {
      if (name === 'm') continue
      const v = all[name]
      if (type === gl.SAMPLER_2D) gl.bindTexture(gl.TEXTURE_2D, v); else if (type === gl.INT) gl.uniform1i(where, v); else if (type === gl.FLOAT) gl.uniform1f(where, v); else gl.uniform4fv(where, v)
    }
    gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4)
  }
  /** A CSS box-shadow: [x, y, blur, colour]. */
  const shadow = ([a, b, c, d], radius, [x, y, blur, tint], object, hole = [0, 0, 0, 0]) => { const s = blur / 2, e = 3 * s, clip = [a + x, b + y, c + x, d + y]; draw('shadow', [clip[0] - e, clip[1] - e, clip[2] + e, clip[3] + e], { clip, radius: Math.max(radius, .01), sigma: s, hole, colour: tint }, object) }

  const weave = fill(texture(true), cloth()), paper = fill(texture(), sheet(pw, ph)), written = texture(), shaded = texture()
  const ic = canvas(pw * PX, ph * PX), x = ic.getContext('2d'), when = timing(lines), last = when.length - 1
  // The branch's shadow is soft, so a quarter of the size is plenty.
  const AREA = [-700, -1100, 2700, 2500], sc = canvas((AREA[2] - AREA[0]) / 4, (AREA[3] - AREA[1]) / 4), sx = sc.getContext('2d'), wood = twigs()
  let drawn = null
  return {
    gl, canvas, colour, draw, fill, shadow, texture,
    /** Begins a picture. Sheet point x, y is in the middle; every line but the last is written, the last one up to second [write], and the wind is at second [wind]. [lying] draws what else lies on the cloth, under the same light. */
    begin({ zoom, x: vx, y: vy, turn = 0, write, wind, lying }) {
      const key = Math.min(write, when[last].seconds + .01)
      if (key !== drawn) {
        x.setTransform(PX, 0, 0, PX, 0, 0); x.clearRect(0, 0, pw, ph)
        for (const l of when.slice(0, last)) for (const [s] of l.marks) ink(x, s, 1)
        for (const [s, a, b] of when[last].marks) ink(x, s, (key - a) / (b - a))
        fill(written, ic); drawn = key
      }
      sx.setTransform(1, 0, 0, 1, 0, 0); sx.clearRect(0, 0, sc.width, sc.height); sx.filter = 'blur(3.75px)'
      const flat = canvas(sc.width, sc.height), fx = flat.getContext('2d'); fx.setTransform(.25, 0, 0, .25, -AREA[0] / 4, -AREA[1] / 4); shade(fx, wind, wood); sx.drawImage(flat, 0, 0); fill(shaded, sc)

      gl.bindFramebuffer(gl.FRAMEBUFFER, many); gl.viewport(0, 0, W, H)
      view = new DOMMatrix().translate(w / 2, h / 2).scale(zoom).rotate(turn).translate(-vx, -vy)
      const table = [-3000, -3000, 7500, 4500], page = [0, 0, pw, ph], under = [6, 14, pw - 6, ph - 2]
      draw('cloth', table, { tex: weave })
      for (const s of [[26, 60, 110, colour('#40140055')], [10, 22, 34, colour('#40140066')], [0, 2, 5, colour('#2a0d0066')]]) shadow(under, 0, s)
      draw('image', page, { tex: paper }); draw('image', page, { tex: written }, undefined, true)
      lying?.()
      draw('image', AREA, { tex: shaded, alpha: .17 }, undefined, true)
      draw('light', table, { kind: 0 })
    },
    cloud(object) { draw('light', [0, 0, 2300, 5200], { kind: 1 }, object, true) },
    /** Ends it: the edges a little darker if [grade], and the picture is in the canvas. */
    end(grade) {
      if (grade) draw('light', [0, 0, w, h], { kind: 2 }, false)
      gl.bindFramebuffer(gl.READ_FRAMEBUFFER, many); gl.bindFramebuffer(gl.DRAW_FRAMEBUFFER, one); gl.blitFramebuffer(0, 0, W, H, 0, 0, W, H, gl.COLOR_BUFFER_BIT, gl.NEAREST)
      gl.bindFramebuffer(gl.FRAMEBUFFER, null); gl.viewport(0, 0, w, h); gl.disable(gl.BLEND)
      const { p, at } = programs.image; gl.useProgram(p); gl.bindTexture(gl.TEXTURE_2D, whole)
      gl.uniformMatrix3fv(at.m[0], false, [2, 0, 0, 0, 2, 0, -1, -1, 1]); gl.uniform4fv(at.rect[0], [0, 0, 1, 1]); gl.uniform1f(at.radius[0], -1); gl.uniform4fv(at.hole[0], [0, 0, 0, 0]); gl.uniform1f(at.part[0], 2); gl.uniform1f(at.alpha[0], 1)
      gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4); gl.enable(gl.BLEND)
    },
  }
}
