// Runs in a page: how far two pictures of one thing, drawn by two engines, are
// apart. Edges are smoothed a little differently by every one, so a pixel counts
// only where nothing next to it in the other picture comes near its colour: a
// wrong line, colour or place shows, a softer edge does not.

const apart = (P, i, Q, j) => Math.max(Math.abs(P[i] - Q[j]), Math.abs(P[i + 1] - Q[j + 1]), Math.abs(P[i + 2] - Q[j + 2]));

/// [a] and [b] are ImageData of the same size. Answers the share of such pixels
/// in thousandths, the mean distance, and a picture with them in red.
export const compare = (a, b) => {
  const { width: W, height: H } = a, A = a.data, B = b.data, shown = new ImageData(W, H);
  let far = 0, sum = 0;
  for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
    const i = 4 * (y * W + x), own = apart(A, i, B, i);
    sum += own;
    let least = own;
    if (own > 40) {
      let there = 255, back = 255;
      for (let dy = -1; dy <= 1; dy++) for (let dx = -1; dx <= 1; dx++) {
        const j = 4 * (Math.min(H - 1, Math.max(0, y + dy)) * W + Math.min(W - 1, Math.max(0, x + dx)));
        there = Math.min(there, apart(A, i, B, j)); back = Math.min(back, apart(B, i, A, j));
      }
      least = Math.max(there, back);
      if (least > 40) far++;
    }
    const grey = 255 - Math.min(255, own * 3);
    shown.data.set([least > 40 ? 255 : grey, least > 40 ? 0 : grey, least > 40 ? 0 : grey, 255], i);
  }
  return { far: far / (W * H) * 1000, mean: sum / (W * H), shown };
};
