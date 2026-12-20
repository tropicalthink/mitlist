// Two inks meeting (plan 072, law 5): the two people's colours flow toward
// each other as one fluid (metaballs) and settle into a bar. Kept for the
// rare moments: a balance reaching zero, a merge. Plays once, then stops.
#version 460 core

#include <flutter/runtime_effect.glsl>

precision mediump float;

// The bar's size in pixels.
uniform vec2 uSize;
uniform vec4 uInkA;
uniform vec4 uInkB;
// 0 apart (each at its end), 1 met and settled into one bar.
uniform float uMeet;

out vec4 fragColor;

float blob(vec2 p, vec2 c, float r) {
  vec2 d = p - c;
  return (r * r) / max(dot(d, d), 1e-4);
}

void main() {
  vec2 p = FlutterFragCoord().xy / uSize.y;
  float w = uSize.x / uSize.y;
  float m = clamp(uMeet, 0.0, 1.0);
  float r = 0.32 + 0.18 * m;
  vec2 a = vec2(mix(0.5, w * 0.5 - 0.2, m), 0.5);
  vec2 b = vec2(mix(w - 0.5, w * 0.5 + 0.2, m), 0.5);
  float fa = blob(p, a, r);
  float fb = blob(p, b, r);
  // Settled, the field becomes the bar itself.
  float bar = smoothstep(0.55, 0.45, abs(p.y - 0.5)) * smoothstep(0.7, 1.0, m);
  float field = fa + fb + bar;
  float alpha = smoothstep(0.92, 1.08, field);
  float t = fb / max(fa + fb, 1e-4);
  vec3 c = mix(uInkA.rgb, uInkB.rgb, smoothstep(0.3, 0.7, t));
  fragColor = vec4(c * alpha, alpha);
}
