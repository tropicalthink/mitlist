// The app's own shaders (wet ink, two inks meeting, the paper's grain). Flutter
// ships them as SkSL, which is near enough to WebGL's language that a few names
// make up the difference; a small WebGL canvas draws the piece of the screen
// they cover, and that is painted from like any picture.

import { inverse, times } from './matrix.js';
import { Native } from './native.js';
import { newCanvas } from './surface.js';

const NAMES = `#version 300 es
precision highp float;
#define half float
#define half2 vec2
#define half3 vec3
#define half4 vec4
#define float2 vec2
#define float3 vec3
#define float4 vec4
#define float2x2 mat2
#define float3x3 mat3
#define float4x4 mat4
#define main skMain
`;
const FRAME = `
#undef main
uniform vec4 at_axes;
uniform vec2 at_origin;
uniform float at_height;
out vec4 at_colour;
void main() {
  vec2 p = vec2(gl_FragCoord.x, at_height - gl_FragCoord.y);
  at_colour = skMain(mat2(at_axes) * p + at_origin);
}`;
const CORNERS = '#version 300 es\nin vec2 p;void main(){gl_Position=vec4(p,0.,1.);}';

let gl;
/// The one WebGL context, or null where there is none (or it was taken away).
const webgl = () => {
  if (gl?.isContextLost()) gl = undefined;
  if (gl === undefined) {
    gl = newCanvas(1, 1).getContext('webgl2', { antialias: false, depth: false, stencil: false });
    if (gl) {
      gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer());
      gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
      gl.enableVertexAttribArray(0);
      gl.vertexAttribPointer(0, 2, gl.FLOAT, false, 0, 0);
    }
  }
  return gl;
};

const SIZES = { float: 1, half: 1, vec2: 2, float2: 2, half2: 2, vec3: 3, float3: 3, half3: 3, vec4: 4, float4: 4, half4: 4 };

export class RuntimeEffect extends Native {
  constructor(source, uniforms) { super(); this.source = source; this.uniforms = uniforms; }

  /// Null for a shader that reads pictures or takes anything but numbers, and
  /// where there is no WebGL: the app then draws the plain mark.
  static Make(source) {
    const uniforms = [];
    let at = 0;
    for (const [, type, name, list] of source.matchAll(/^\s*uniform\s+(\w+)\s+(\w+)(\[)?/gm)) {
      const size = SIZES[type];
      if (!size || list) return null;
      uniforms.push({ name, size, at });
      at += size;
    }
    return webgl() ? new RuntimeEffect(source, uniforms) : null;
  }
  makeShader(numbers) { return new RuntimeShader(this, Float32Array.from(numbers.toTypedArray?.() ?? numbers)); }
  makeShaderWithChildren() { return null; }

  program() {
    const gl = webgl();
    if (!gl) return null;
    if (this.on === gl) return this.ready;
    const program = gl.createProgram();
    const part = (type, text) => {
      const shader = gl.createShader(type);
      gl.shaderSource(shader, text);
      gl.compileShader(shader);
      gl.attachShader(program, shader);
      return shader;
    };
    part(gl.VERTEX_SHADER, CORNERS);
    const fragment = part(gl.FRAGMENT_SHADER, NAMES + this.source + FRAME);
    gl.bindAttribLocation(program, 0, 'p');
    gl.linkProgram(program);
    if (!gl.getProgramParameter(program, gl.LINK_STATUS)) {
      console.warn('A shader does not run here:', gl.getShaderInfoLog(fragment));
      program.failed = true;
    }
    const where = (name) => gl.getUniformLocation(program, name);
    this.on = gl;
    return this.ready = program.failed ? null : {
      program, uniforms: this.uniforms.map((u) => ({ ...u, where: where(u.name) })),
      axes: where('at_axes'), origin: where('at_origin'), height: where('at_height'),
    };
  }
}

class RuntimeShader extends Native {
  constructor(effect, numbers) { super(); this.effect = effect; this.numbers = numbers; }

  /// Draws what the shader shows in the box [l, t, r, b] of a canvas whose
  /// transform is [m], and returns the canvas it is on.
  draw(m, [l, t, r, b]) {
    const ready = this.effect.program(), back = inverse(m);
    if (!ready || !back) return null;
    const gl = this.effect.on, { canvas } = gl, w = r - l, h = b - t;
    if (canvas.width < w || canvas.height < h) {
      canvas.width = Math.max(canvas.width, w); canvas.height = Math.max(canvas.height, h);
    }
    // The top left corner is where a picture is read from.
    gl.viewport(0, canvas.height - h, w, h);
    gl.clearColor(0, 0, 0, 0);
    gl.clear(gl.COLOR_BUFFER_BIT);
    gl.useProgram(ready.program);
    const [a, c, d, e, x, y] = times(back, [1, 0, 0, 1, l, t]);
    gl.uniform4f(ready.axes, a, c, d, e);
    gl.uniform2f(ready.origin, x, y);
    gl.uniform1f(ready.height, canvas.height);
    for (const { where, size, at } of ready.uniforms) {
      if (where) gl['uniform' + size + 'fv'](where, this.numbers.subarray(at, at + size));
    }
    gl.drawArrays(gl.TRIANGLES, 0, 3);
    return canvas;
  }
}
export { RuntimeShader };
