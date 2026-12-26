// The mitlist squirrel: every contour written by hand, in drawing units (256 x 256).
// kit.mjs makes every picture from this file; build.mjs writes ../mark, motion.mjs ../motion.
export const C = {
  back: '#D84410', fur: '#F97316', light: '#FF993B', belly: '#FFE6BF', nut: '#FFBE52', cap: '#753015',
  ink: '#221B17', ground: '#1A1714', paper: '#FFFCF7', sheet: '#F4ECDC',
};

// ---- the pieces that do not move against each other
export const tail = {
  hollow: 'M126 234C78 234 20 202 20 130C20 64 70 18 136 18C167 18 192 24 201 37L198 50C177 47 159 39 139 40C103 42 82 75 82 112C82 142 96 160 100 180C104 200 114 223 126 234Z',
  rim: 'M105 233C60 224 14 196 8 140C2 70 60 8 136 8C188 8 224 22 246 43C252 49 249 56 242 55C227 52 212 51 198 50C179 39 160 33 138 33C84 33 40 74 40 132C40 181 62 215 105 233Z',
  light: 'M18 146C11 88 54 20 132 16C80 30 33 76 18 146Z',
};
export const body = 'M120 148C108 158 102 168 97 180C88 196 80 210 82 218C84 230 96 234 115 234C144 234 160 229 186 233C208 236 218 231 216 218C215 202 213 190 212 176C211 163 206 152 191 149L150 146Z';
export const belly = 'M150 146C138 164 133 186 135 206C137 227 154 235 173 235C196 235 207 214 205 196C203 175 199 160 187 149L170 146Z';
export const thighShade = 'M119 199C145 198 158 209 158 226L143 224C141 211 135 205 119 199Z';
export const thigh = 'M106 236C79 234 76 213 93 202C102 196 111 195 121 198C136 202 146 212 146 225Q128 236 106 236Z';
export const footNear = 'M113 239C98 239 91 234 91 227C105 219 128 220 146 222C160 223 168 228 168 233C168 239 159 240 147 240Q130 240 113 239Z';
export const footFar = 'M192 240C179 240 175 235 180 229C186 222 202 220 213 222C224 224 231 229 230 234C229 239 219 240 192 240Z';
export const toes = 'M152 226C157 228 159.6 231.6 159.4 236C157 231.6 155 229 152 226ZM143 224.6C148 226.6 150.6 230.6 150.4 235.4C148 230.6 146 227.6 143 224.6ZM214 225.2C219 227.2 221.4 230.8 221.2 235C219 230.8 217 228.2 214 225.2ZM205 224.2C210 226.2 212.4 230.2 212.2 235C210 230.2 208 227.2 205 224.2Z';
export const acorn = {
  nut: 'M193 164H235Q235 187 214 196Q193 187 193 164Z',
  cap: 'M191 164Q190 149 212 147L215 141Q217 138 220 140Q223 142 221 145L220 148Q238 151 237 164Q237 166 234 166H194Q191 166 191 164Z',
};

// ---- the head: a solid. Its parts have a place on it (degrees round and up) and a height over it.
export const skull = 'M150 79C176 79 191 91 198 107C202 116 207 123 207 133C207 151 184 161 152 161C119 161 94 152 94 133C94 123 100 116 104 107C110 90 124 79 150 79Z';
export const ear = {
  leaf: 'M-12 17C-20 4 -20 -17 -9 -30C-4 -35 -4 -39 -1 -41C1 -43 4 -42 4.5 -39C6 -34 9 -31 11 -27C19 -15 20 4 12 17Z',
  tuft: 'M-9 -30C-4 -35 -4 -39 -1 -41C1 -43 4 -42 4.5 -39C6 -34 9 -31 11 -27C5 -31 -3 -33 -9 -30Z',
  inner: 'M-8 14C-11 -1 -7 -12 1 -21C9 -12 12 0 9 14Z',
};
export const muzzle = 'M0 -12C13 -12 21 -6 21 3C21 12 13 17 0 17C-13 17 -21 12 -21 3C-21 -6 -13 -12 0 -12Z';
export const nose = 'M0 -4.6C5.6 -4.6 7.8 -3.6 7.8 -.6C7.8 3 3 6 0 6C-3 6 -7.8 3 -7.8 -.6C-7.8 -3.6 -5.6 -4.6 0 -4.6Z';
export const whistle = 'M1 -1C5 -1 7 1.6 7 4.6C7 8 4.6 10.4 1.6 10.4C-1.6 10.4 -4 8 -4 4.8C-4 1.6 -2 -1 1 -1Z';
export const smile = 'M-9.4 .6C-5 4.6 5 4.4 11.6 -3C13 -1.6 11.4 9 0 9C-6.6 9 -10.6 3.4 -9.4 .6Z';
export const lash = 'M-10.5 2.5C-5 8 5 8 10.5 2.5C6 11.4 -6 11.4 -10.5 2.5Z';
export const lidShape = 'M-16 -34H16V0C8 2.4 -8 2.4 -16 0Z';
export const head = { x: 150, y: 124, r: 54, flat: .86 };
// Where a point of the head is drawn: az and el say where it sits on it, k how far it stands out.
// yaw turns the head to its left and right, pitch nods it. Answers x, y and how much it faces us.
export function place(head, yaw, pitch, az, el, k) {
  const d = Math.PI / 180, a = az * d, e = el * d, w = yaw * d, n = pitch * d;
  const x = Math.cos(e) * Math.sin(a), y = Math.sin(e), z = Math.cos(e) * Math.cos(a);
  const up = y * Math.cos(n) + z * Math.sin(n), out = z * Math.cos(n) - y * Math.sin(n);
  return [head.x + head.r * k * (x * Math.cos(w) + out * Math.sin(w)), head.y - head.r * k * head.flat * up, out * Math.cos(w) - x * Math.sin(w)];
}

// ---- the arms, five matching contours each: acorn in front (first) to acorn behind its back (last)
// near: shoulder, shoulder front, wrist, paw, wrist, elbow
export const near = [
  'M104 172C103 156 124 153 130 166C134 177 140 185 148 186C160 180 168 187 167 196C166 204 160 208 149 207C134 206 120 202 112 194C107 188 104 181 104 172Z',
  'M103 170C104 156 126 155 131 168C134 180 135 189 139 197C149 197 157 207 151 216C144 225 131 222 127 213C119 208 112 202 107 194C103 187 102 178 103 170Z',
  'M102 168C106 156 128 158 130 172C131 186 122 198 112 207C113 218 107 230 96 229C84 228 81 216 88 207C94 202 98 196 99 189C99 181 100 175 102 168Z',
  'M105 165C114 156 131 163 130 176C124 195 100 204 80 207C73 217 56 221 49 211C42 200 52 187 66 191C78 192 91 189 97 181C100 175 102 169 105 165Z',
  'M110 163C122 157 134 167 129 179C121 200 98 204 80 197C69 199 55 197 54 183C54 169 70 168 80 177C88 182 95 178 101 171C104 167 107 165 110 163Z',
];
// Tapered folds mirror the toes. Only the closed pose uses them.
export const foldN = 'M166.7 193Q162 190 155 194Q162 192 166.7 195.4ZM166 199Q161 196 155 200Q161 198 164.5 201.3Z';
export const foldF = 'M177.5 191Q182 187 188 190Q182 190 177 194ZM177.5 196Q183 192 189 195Q183 195 179 198.5Z';
export const elbow = 'M112 194C120 202 134 206 149 207Q155 208 160 205C150 214 122 209 112 194Z';
export const nearShade = 'M57 190C69 212 120 213 130 177C120 197 100 201 82 195C74 192 64 195 57 190Z';
// far: shoulder, elbow crook, then the paw's three fingers, heel of the paw, elbow
export const far = [
  'M196 160C206 156 214 166 214 176C214 186 211 192 205 197C200 201 194 203 188 203C181 203 177 199 177 193C177 186 182 182 188 182C192 182 195 183 197 181C200 178 193 172 191 168C190 164 192 161 196 160Z',
  'M195 160C205 156 212 165 214 176C215 183 215 190 214 196C215 201 214 206 211 209C210 214 206 217 201 216C196 217 190 214 191 208C190 202 195 196 196 190C194 184 191 177 190 170C189 165 191 161 195 160Z',
  'M194 160C204 156 211 165 214 175C216 182 217 188 219 194C224 194 227 198 226 203C230 207 229 212 225 214C222 219 215 219 211 215C204 210 201 203 197 195C193 187 191 180 190 172C189 166 190 162 194 160Z',
  'M194 160C204 157 210 165 214 174C216 180 218 185 222 187C225 184 230 185 232 189C238 188 243 191 242 196C246 200 243 206 237 206C227 210 214 207 205 199C197 191 193 183 191 173C190 167 190 162 194 160Z',
  'M194 160C204 157 210 166 213 175C215 181 219 181 222 179C223 174 229 173 232 176C238 173 245 176 245 180C251 182 251 189 245 191C237 198 221 203 209 197C199 192 194 184 191 173C190 167 190 162 194 160Z',
];
// the acorn's place and turn at the same five moments
export const nuts = [[173, 192, 5], [156, 203, 14], [103, 208, 2], [60, 186, -26], [84, 158, -15]];
export const nutSize = 1.1;
export function sample(keys, u) {
  const clamp = x => Math.min(1, Math.max(0, x)), k = clamp(u) * 4, i = Math.min(3, Math.floor(k)), f = k - i, e = f * f * (3 - 2 * f);
  return keys[i].map((a, j) => {
    const b = keys[i + 1][j], left = keys[Math.max(0, i - 1)][j], right = keys[Math.min(4, i + 2)][j];
    return a + (b - a) * e + .5 * f * (1 - f) * ((1 - f) * (b - left) - f * (right - a));
  });
}
export function numbers(d) { return d.match(/-?[\d.]+/g).map(Number); }
export const contour = (keys, u) => { const p = sample(keys.map(numbers), u); let i = 0; return keys[0].replace(/-?[\d.]+/g, () => +p[i++].toFixed(2)); };

// ---- one colour: the same pose, with fewer pieces and every cut wide enough to survive a stamp
const dot = (x, y, r) => 'M' + (x - r) + ' ' + y + 'A' + r + ' ' + r + ' 0 1 1 ' + (x + r) + ' ' + y + 'A' + r + ' ' + r + ' 0 1 1 ' + (x - r) + ' ' + y + 'Z';
export const one = {
  tail: 'M150 239C66 236 14 196 8 140C2 70 60 8 136 8C188 8 224 22 246 43C252 49 249 56 242 55C214 48 186 43 154 44C110 45 82 72 82 112C82 142 96 160 100 180C104 200 114 223 126 234Z',
  nut: 'M47 158L97 144C100 164 95 182 84 192C66 190 51 178 47 158Z',
  cap: 'M43 152C37 131 46 118.5 59 115.6L56.6 106.8C55 99.8 67 96.8 69 103.8L71.4 112.6C88 109 101 117 104 135Z',
  body: 'M138 146C134 170 114 184 98 194C86 202 80 212 82 224C83 234 90 239 102 239H200C212 239 218 231 216 218C213 198 206 178 190 160Z', belly: 'M157 140C149 162 145 184 146 204C147 214 149 226 151 239V244H190V239C197 228 199 212 197 196C195 176 192 160 186 140Z',
  footNear, footFar,
  far: far[4],
  near: 'M112 165C124 159 135 169 130 180C121 200 98 203.4 78 201.4C63 200 50 199 49 186C49 173 65 172 76 180C86 185 95 180 101 173C104 169 107 167 112 165Z',
  head: 'M106 114C100 96 98 78 109 62C113 56 113 51 115 47C117 43 121 45 121.6 49C122.4 55 125 60 128 65C132 71 135 77 137 83C146 80 158 80 168 83C171 77 176 72 181 67C185 63 188 59 190 55C192 51 196 52 196 56C196 61 197 66 199 72C203 86 201 100 197 109C203 118 208 126 207 137C206 154 184 163 152 162C119 161 93 151 94 133C94.4 125 101 119 106 114Z',
  eyeN: dot(133, 114, 14.6), eyeF: dot(180.5, 111, 11.5), pupilN: dot(134.4, 112.4, 7.5), pupilF: dot(181.4, 110.1, 5.4),
  muzzle: 'M164.5 127C178 127 187 133 187 141.5C187 150 178 155 164.5 155C151 155 141 150 141 141.5C141 133 151 127 164.5 127Z',
  nose: 'M154 125H176C176.5 131.5 170 137 165 137C160 137 153.5 131.5 154 125Z', mouth: dot(165, 146, 4),
};
// ---- 32 pixels and smaller: a bigger acorn in its paws, a face of dots
export const small = {
  acorn: [172, 196, 0, 1.34],
  paws: 'M108 171Q127 160 133 181Q135 189 148 191Q156 212 130 207Q108 201 108 171ZM205 171Q222 175 217 196Q213 208 198 207Q190 194 203 188Z',
  belly: 'M150 146C138 164 133 186 135 206C137 227 154 235 173 235C196 235 207 214 205 196C203 176 200 162 193 146Z',
  feet: 'M100 239C90 239 85 231 88 225C95 218 130 218 146 220C160 221 169 227 169 234C169 238 166 239 160 239ZM186 239C179 239 176 234 179 229C185 221 202 218 213 220C224 222 231 228 230 235C229 239 225 239 220 239Z',
  head: 'M104 114C98 94 97 78 109 65C112 61 113 55 117 54C121 53 123 57 125 61C129 69 135 71 138 82C147 79 157 79 166 82C169 75 175 69 180 68C184 64 186 58 189 57C193 56 195 59 196 63C197 67 199 70 201 74C205 86 203 100 199 109C205 118 210 126 209 137C208 155 184 164 152 163C118 162 91 152 92 133C92.4 125 99 119 104 114Z',
  rings: dot(136, 115, 14.5) + dot(190, 117, 11.5), eyes: dot(138, 112.6, 10) + dot(191, 114.6, 8.4),
  muzzle: 'M168 126C182 126 190 133 190 143C190 153 181 158 168 158C154 158 144 153 144 143C144 133 154 126 168 126Z',
  nose: 'M169 125C176 125 180 127 180 131.5C180 137 173 141 169 141C165 141 158 137 158 131.5C158 127 162 125 169 125Z',
};

// ---- 16 by 16, placed by hand. F fur, L light of the tail (24 only), D inside of the tail, C cap, N nut, B belly, K ink
export const pixels = {
  watched: [
    '....FFFFFFF.....',
    '..FFFFFFFFFFFF..',
    '.FFFDDDDDDDFFFF.',
    '.FFDD.F.....F...',
    'FFDD..FF...FF...',
    'FFDD..FFFFFFF...',
    'FFD..FFFFFFFFF..',
    'FFDC.FBKFFFBKF..',
    'FFDC.FBBFFFBBF..',
    'FDCCCFFFBKBFFF..',
    'FDCCCFFFBBBFF...',
    'FDNNNFFFFFFFF.F.',
    'FFNNFFFBBBBFFFF.',
    'FFFFFFFBBBBFF...',
    '.FFDFFFBBBBFF...',
    '..FFFFFFFBFFFF..',
  ],
  alone: [
    '....FFFFFFF.....',
    '..FFFFFFFFFFFF..',
    '.FFFDDDDDDDFFFF.',
    '.FFDD.F.....F...',
    'FFDD..FF...FF...',
    'FFDD..FFFFFFF...',
    'FFD..FFFFFFFFF..',
    'FFD..FBBFFFBBF..',
    'FFD..FBKFFFKBF..',
    'FFDD.FFFBKBFFF..',
    'FFDD..FFBBBFF...',
    'FFDDDFFFCCCFF...',
    '.FFDDFFFCCCFF...',
    '.FFDFFFFNNNFF...',
    '..FFFFFFNNNFF...',
    '...FFFFFFNFFFF..',
  ],
};
export const pixelInk = { F: C.fur, L: C.light, D: C.back, C: C.cap, N: C.nut, B: C.belly, K: C.ink };

// A 24 px browser mark, for screens with one pixel per point (a sharper screen takes the small drawing). Keep two rows of cap and three of nut between the paws.
export const palm24 = [
  '........................',
  '........FFFFFFFFF.......',
  '......FFFFFFFFFFFFFF....',
  '....FFFLLLLDDDDFFFFFFF..',
  '...FFFLLDDD.......FFFFF.',
  '..FFFLDDD..D......D.....',
  '..FFLDDD...FF....FF.....',
  '.FFFDDD...FFF....FFF....',
  '.FFLDDD...FFFFFFFFFF....',
  '.FFDDDD...FFFFFFFFFF....',
  '.FFDDD...FFBBBFFFBBBF...',
  '.FFDDD...FFBKKFFFBKKF...',
  '.FFDDD...FFBKKFFFBKKF...',
  '.FFDDDD..FFFFFBBKKBBF...',
  '.FFFDDD...FFFFBBBBBF....',
  '.FFFDDDD...FFFBBDDBFF...',
  '..FFDDDD..FFFFBBBBCFF...',
  '..FFFDDDD.FFFFCCCCCF....',
  '...FFDDDDFFFFCCCCCCCF...',
  '...FFFDDDFFFFFFNNNFFF...',
  '....FFFDDFFFFDFNNNFFF...',
  '......FFFFFFFFBBNBBFF...',
  '........FFFFFFFBBFFFFF..',
  '........................',
];
