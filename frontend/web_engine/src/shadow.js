// Material's shadows under something raised, as Skia works them out: a faint one
// all round and one cast by a light above the top of the page.

import { pack, unpack } from './paint.js';

export const shadowPasses = (height, light, lightRadius, ambient, spot) => {
  const reach = Math.min(height / 128, 64);
  const soft = Math.min(reach * 64, 150);
  const lift = Math.min(height / (light[2] || 1), 64 * height);
  return [
    { color: pack(ambient), sigma: soft / 2 / (1 + reach), x: 0, y: 0 },
    { color: pack(spot), sigma: lightRadius * height / 2, x: -light[0] * lift, y: -light[1] * lift },
  ].filter((pass) => pass.color >>> 24 && pass.sigma > 0);
};

/// The two colours of a shadow from the one asked for: the first always black,
/// the second a darker tone of it.
export const computeTonalColors = ({ ambient, spot }) => {
  const [r, g, b, a] = unpack(pack(spot));
  const bright = (Math.max(r, g, b) + Math.min(r, g, b)) / 2;
  const strength = Math.max(0, Math.min(1, (2.6 + (-2.66667 + 1.06667 * a) * a) * a));
  const colour = strength * Math.max(0, Math.min(1, (3.544762 + (-4.891428 + 2.3466 * bright) * bright) * bright));
  const grey = Math.max(0, Math.min(1, a * (1 - 0.4 * bright)));
  const k = colour * (1 - grey), out = k + grey;
  return {
    ambient: Float32Array.of(0, 0, 0, ambient[3]),
    spot: out ? Float32Array.of(r * k / out, g * k / out, b * k / out, out) : new Float32Array(4),
  };
};
