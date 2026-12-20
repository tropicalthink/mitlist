// Paper grain (plan 072, law 5), baked once into a small tile image that
// repeats; dry ink is painted through it, so the grain shows only where ink
// lies. Never runs per frame. Tiles seamlessly: the lattice wraps at uCells.
#version 460 core

#include <flutter/runtime_effect.glsl>

precision mediump float;

// The tile's size in pixels.
uniform vec2 uSize;
// Lattice cells across the tile (the coarse octave; the fine one doubles it).
uniform float uCells;

out vec4 fragColor;

float hash(vec2 p) {
  vec3 p3 = fract(vec3(p.xyx) * 0.1031);
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.x + p3.y) * p3.z);
}

float wrapped(vec2 p, float cells) {
  vec2 i = floor(p);
  vec2 f = fract(p);
  vec2 u = f * f * (3.0 - 2.0 * f);
  float a = hash(mod(i, cells));
  float b = hash(mod(i + vec2(1.0, 0.0), cells));
  float c = hash(mod(i + vec2(0.0, 1.0), cells));
  float d = hash(mod(i + vec2(1.0, 1.0), cells));
  return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

void main() {
  vec2 q = FlutterFragCoord().xy / uSize;
  float fibre = wrapped(q * uCells, uCells) * 0.6 +
                wrapped(q * uCells * 2.0, uCells * 2.0) * 0.4;
  // Dry pigment settles in the grain: between 70% and full strength.
  float a = 0.70 + 0.30 * smoothstep(0.2, 0.8, fibre);
  fragColor = vec4(a, a, a, a);
}
