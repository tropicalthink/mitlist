// Wet ink (plan 072, law 5): the rim of a fresh mark, drawn as a thin
// stroke along the mark's outline. While uWet is above zero the ink creeps
// a hair into the paper's open fibres and pools darker at its edge; at zero
// it is gone, and the dry mark (a cached grain image, no shader) is all
// that is left. Runs for 600 ms at most, one mark at a time.
#version 460 core

#include <flutter/runtime_effect.glsl>

precision mediump float;

// The ink, straight (not premultiplied) RGB, alpha 1.
uniform vec4 uInk;
// 1 just written, 0 dry.
uniform float uWet;
// The writer's hand, so two people's ink creeps differently.
uniform float uSeed;

out vec4 fragColor;

float hash(vec2 p) {
  vec3 p3 = fract(vec3(p.xyx) * 0.1031);
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.x + p3.y) * p3.z);
}

float noise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = fract(p);
  vec2 u = f * f * (3.0 - 2.0 * f);
  vec2 s = vec2(uSeed, uSeed * 0.37);
  return mix(mix(hash(i + s), hash(i + s + vec2(1.0, 0.0)), u.x),
             mix(hash(i + s + vec2(0.0, 1.0)), hash(i + s + vec2(1.0, 1.0)), u.x),
             u.y);
}

void main() {
  vec2 p = FlutterFragCoord().xy;
  float fibre = noise(p * 0.55) * 0.65 + noise(p * 1.9) * 0.35;
  // Ink only creeps where the grain is open.
  float creep = smoothstep(0.38, 0.78, fibre);
  float a = clamp(uWet, 0.0, 1.0) * (0.22 + 0.5 * creep);
  // Wet ink is a shade deeper than dry.
  vec3 c = uInk.rgb * (1.0 - 0.18 * uWet);
  fragColor = vec4(c * a, a);
}
