// Made by scripts/brand-site.mjs from brand/tools; change the drawing there, not this file.
// @ts-nocheck
/** The sheets of the paper squirrel; they go into the element with id "stage" before act(). */
export const sheets = "<svg class=\"ly\" data-n=\"shadow\" data-z=\"0\" viewBox=\"0 0 1000 1000\" style=\"left:0;top:0;width:100%;height:100%\" aria-hidden=\"true\"><ellipse cx=\"560\" cy=\"910\" rx=\"330\" ry=\"17\" fill=\"#3A1A05\" opacity=\".17\" style=\"filter:blur(10px)\"/></svg><svg class=\"ly\" data-n=\"hollow\" data-z=\"-0.62\" viewBox=\"75 66.6 842.4 885.6\" style=\"left:7.5%;top:6.66%;width:84.24%;height:88.56%;transform-origin:47.01% 93.5%\" aria-hidden=\"true\"><g filter=\"url(#h1)\"><g transform=\"translate(39 45) scale(3.6)\"><path fill=\"#D84410\" d=\"M126 234C78 234 20 202 20 130C20 64 70 18 136 18C167 18 192 24 201 37L198 50C177 47 159 39 139 40C103 42 82 75 82 112C82 142 96 160 100 180C104 200 114 223 126 234Z\"/></g></g></svg>\n      <svg class=\"ly\" data-n=\"rim\" data-z=\"-0.4\" viewBox=\"17.4 30.6 964.8 943.2\" style=\"left:1.74%;top:3.06%;width:96.48%;height:94.32%;transform-origin:47.01% 91.6%\" aria-hidden=\"true\"><g filter=\"url(#h3)\"><g transform=\"translate(39 45) scale(3.6)\"><path fill=\"#F97316\" d=\"M105 233C60 224 14 196 8 140C2 70 60 8 136 8C188 8 224 22 246 43C252 49 249 56 242 55C227 52 212 51 198 50C179 39 160 33 138 33C84 33 40 74 40 132C40 181 62 215 105 233Z\"/></g></g></svg>\n      <svg class=\"ly\" data-n=\"light\" data-z=\"-0.34\" viewBox=\"53.4 66.6 511.2 547.2\" style=\"left:5.34%;top:6.66%;width:51.12%;height:54.72%;transform-origin:81.69% 151.32%\" aria-hidden=\"true\"><g filter=\"url(#h0)\"><g transform=\"translate(39 45) scale(3.6)\"><path fill=\"#FF993B\" d=\"M18 146C11 88 54 20 132 16C80 30 33 76 18 146Z\"/></g></g></svg>\n      <svg class=\"ly\" data-n=\"nutB\" data-z=\"-0.2\" viewBox=\"442.2 333 273.6 316.8\" style=\"left:44.22%;top:33.3%;width:27.36%;height:31.68%;transform-origin:50% 50%\" aria-hidden=\"true\"><g filter=\"url(#h1)\"><g transform=\"translate(39 45) scale(3.6)\"><g transform=\"translate(150 124) scale(1.1) translate(-214 -167)\"><path fill=\"#FFBE52\" d=\"M193 164H235Q235 187 214 196Q193 187 193 164Z\"/></g></g></g><g filter=\"url(#h1)\"><g transform=\"translate(39 45) scale(3.6)\"><g transform=\"translate(150 124) scale(1.1) translate(-214 -167)\"><path fill=\"#753015\" d=\"M191 164Q190 149 212 147L215 141Q217 138 220 140Q223 142 221 145L220 148Q238 151 237 164Q237 166 234 166H194Q191 166 191 164Z\"/></g></g></g></svg>\n      <svg class=\"ly\" data-n=\"body\" data-z=\"0\" viewBox=\"283.8 520.2 597.6 439.2\" style=\"left:28.38%;top:52.02%;width:59.76%;height:43.92%;transform-origin:49.4% 87.7%\" aria-hidden=\"true\"><g filter=\"url(#h3)\"><g transform=\"translate(39 45) scale(3.6)\"><path fill=\"#F97316\" d=\"M120 148C108 158 102 168 97 180C88 196 80 210 82 218C84 230 96 234 115 234C144 234 160 229 186 233C208 236 218 231 216 218C215 202 213 190 212 176C211 163 206 152 191 149L150 146Z\"/></g></g></svg>\n      <svg class=\"ly\" data-n=\"belly\" data-z=\"0.12\" viewBox=\"485.4 541.8 338.4 388.8\" style=\"left:48.54%;top:54.18%;width:33.84%;height:38.88%;transform-origin:27.66% 93.52%\" aria-hidden=\"true\"><g filter=\"url(#h0)\"><g transform=\"translate(39 45) scale(3.6)\"><path fill=\"#FFE6BF\" d=\"M150 146C138 164 133 186 135 206C137 227 154 235 173 235C196 235 207 214 205 196C203 175 199 160 187 149L170 146Z\"/></g></g></svg>\n      <svg class=\"ly\" data-n=\"thigh\" data-z=\"0.22\" viewBox=\"305.4 707.4 345.6 237.6\" style=\"left:30.54%;top:70.74%;width:34.56%;height:23.76%;transform-origin:79.17% 83.33%\" aria-hidden=\"true\"><g filter=\"url(#h1)\"><g transform=\"translate(39 45) scale(3.6)\"><path fill=\"#D84410\" d=\"M119 199C145 198 158 209 158 226L143 224C141 211 135 205 119 199Z\"/></g></g><g filter=\"url(#h0)\"><g transform=\"translate(39 45) scale(3.6)\"><path fill=\"#F97316\" d=\"M106 236C79 234 76 213 93 202C102 196 111 195 121 198C136 202 146 212 146 225Q128 236 106 236Z\"/></g></g></svg>\n      <svg class=\"ly\" data-n=\"feet\" data-z=\"0.42\" viewBox=\"312.6 801 590.4 158.4\" style=\"left:31.26%;top:80.1%;width:59.04%;height:15.84%;transform-origin:45.12% 65.91%\" aria-hidden=\"true\"><g filter=\"url(#h1)\"><g transform=\"translate(39 45) scale(3.6)\"><path fill=\"#F97316\" d=\"M113 239C98 239 91 234 91 227C105 219 128 220 146 222C160 223 168 228 168 233C168 239 159 240 147 240Q130 240 113 239Z\"/><path fill=\"#F97316\" d=\"M192 240C179 240 175 235 180 229C186 222 202 220 213 222C224 224 231 229 230 234C229 239 219 240 192 240Z\"/><path fill=\"#D84410\" d=\"M152 226C157 228 159.6 231.6 159.4 236C157 231.6 155 229 152 226ZM143 224.6C148 226.6 150.6 230.6 150.4 235.4C148 230.6 146 227.6 143 224.6ZM214 225.2C219 227.2 221.4 230.8 221.2 235C219 230.8 217 228.2 214 225.2ZM205 224.2C210 226.2 212.4 230.2 212.2 235C210 230.2 208 227.2 205 224.2Z\"/></g></g></svg>\n      <svg class=\"ly\" data-n=\"earF\" data-z=\"0.1\" viewBox=\"481.8 282.6 194.4 316.8\" style=\"left:48.18%;top:28.26%;width:19.44%;height:31.68%;transform-origin:50% 65.91%\" aria-hidden=\"true\"><g filter=\"url(#h1)\"><g transform=\"translate(39 45) scale(3.6)\"><g transform=\"translate(150 124)\"><path fill=\"#F97316\" d=\"M-12 17C-20 4 -20 -17 -9 -30C-4 -35 -4 -39 -1 -41C1 -43 4 -42 4.5 -39C6 -34 9 -31 11 -27C19 -15 20 4 12 17Z\"/></g></g></g><g filter=\"url(#h0)\"><g transform=\"translate(39 45) scale(3.6)\"><g transform=\"translate(150 124)\"><path fill=\"#D84410\" d=\"M-9 -30C-4 -35 -4 -39 -1 -41C1 -43 4 -42 4.5 -39C6 -34 9 -31 11 -27C5 -31 -3 -33 -9 -30Z\"/><path fill=\"#D84410\" d=\"M-8 14C-11 -1 -7 -12 1 -21C9 -12 12 0 9 14Z\"/></g></g></g></svg>\n      <svg class=\"ly\" data-n=\"earN\" data-z=\"0.1\" viewBox=\"481.8 282.6 194.4 316.8\" style=\"left:48.18%;top:28.26%;width:19.44%;height:31.68%;transform-origin:50% 65.91%\" aria-hidden=\"true\"><g filter=\"url(#h1)\"><g transform=\"translate(39 45) scale(3.6)\"><g transform=\"translate(150 124)\"><path fill=\"#F97316\" d=\"M-12 17C-20 4 -20 -17 -9 -30C-4 -35 -4 -39 -1 -41C1 -43 4 -42 4.5 -39C6 -34 9 -31 11 -27C19 -15 20 4 12 17Z\"/></g></g></g><g filter=\"url(#h0)\"><g transform=\"translate(39 45) scale(3.6)\"><g transform=\"translate(150 124)\"><path fill=\"#D84410\" d=\"M-9 -30C-4 -35 -4 -39 -1 -41C1 -43 4 -42 4.5 -39C6 -34 9 -31 11 -27C5 -31 -3 -33 -9 -30Z\"/><path fill=\"#D84410\" d=\"M-8 14C-11 -1 -7 -12 1 -21C9 -12 12 0 9 14Z\"/></g></g></g></svg>\n      <svg class=\"ly\" data-n=\"skull\" data-z=\"0.34\" viewBox=\"334.2 297 511.2 403.2\" style=\"left:33.42%;top:29.7%;width:51.12%;height:40.32%;transform-origin:47.89% 48.21%\" aria-hidden=\"true\"><g filter=\"url(#h3)\"><g transform=\"translate(39 45) scale(3.6)\"><path fill=\"#F97316\" d=\"M150 79C176 79 191 91 198 107C202 116 207 123 207 133C207 151 184 161 152 161C119 161 94 152 94 133C94 123 100 116 104 107C110 90 124 79 150 79Z\"/></g></g></svg>\n      <svg class=\"ly\" data-n=\"eyeF\" data-z=\"0.4\" viewBox=\"514.2 423 129.6 136.8\" style=\"left:51.42%;top:42.3%;width:12.96%;height:13.68%;transform-origin:50% 50%\" aria-hidden=\"true\"><g filter=\"url(#h0)\"><g transform=\"translate(39 45) scale(3.6)\"><g transform=\"translate(150 124)\"><circle r=\"12.6\" fill=\"#FFE6BF\"/></g></g></g></svg>\n      <svg class=\"ly\" data-n=\"eyeFP\" data-z=\"0.4\" viewBox=\"532.2 444.6 93.6 93.6\" style=\"left:53.22%;top:44.46%;width:9.36%;height:9.36%;transform-origin:50% 50%\" aria-hidden=\"true\"><g transform=\"translate(39 45) scale(3.6)\"><g transform=\"translate(150 124)\"><circle r=\"8.8\" fill=\"#221B17\"/><circle cx=\"2.6\" cy=\"-3\" r=\"2.7\" fill=\"#FFFCF7\"/></g></g></svg>\n      <svg class=\"ly\" data-n=\"eyeFL\" data-z=\"0.4\" viewBox=\"517.8 430.2 122.4 122.4\" style=\"left:51.78%;top:43.02%;width:12.24%;height:12.24%;transform-origin:50% 50%\" aria-hidden=\"true\"><clipPath id=\"ceyeF\" clipPathUnits=\"userSpaceOnUse\"><circle cx=\"579\" cy=\"491.4\" r=\"46.44\"/></clipPath><g clip-path=\"url(#ceyeF)\"><g filter=\"url(#h0)\"><g transform=\"translate(39 45) scale(3.6)\"><g transform=\"translate(150 124)\"><g class=\"lid\"><path fill=\"#F97316\" d=\"M-16 -34H16V0C8 2.4 -8 2.4 -16 0Z\"/></g></g></g></g></g><g transform=\"translate(39 45) scale(3.6)\"><g transform=\"translate(150 124)\"><g class=\"lash\" opacity=\"0\"><path fill=\"#D84410\" d=\"M-10.5 2.5C-5 8 5 8 10.5 2.5C6 11.4 -6 11.4 -10.5 2.5Z\"/></g></g></g></svg>\n      <svg class=\"ly\" data-n=\"eyeN\" data-z=\"0.4\" viewBox=\"514.2 423 129.6 136.8\" style=\"left:51.42%;top:42.3%;width:12.96%;height:13.68%;transform-origin:50% 50%\" aria-hidden=\"true\"><g filter=\"url(#h0)\"><g transform=\"translate(39 45) scale(3.6)\"><g transform=\"translate(150 124)\"><circle r=\"12.6\" fill=\"#FFE6BF\"/></g></g></g></svg>\n      <svg class=\"ly\" data-n=\"eyeNP\" data-z=\"0.4\" viewBox=\"532.2 444.6 93.6 93.6\" style=\"left:53.22%;top:44.46%;width:9.36%;height:9.36%;transform-origin:50% 50%\" aria-hidden=\"true\"><g transform=\"translate(39 45) scale(3.6)\"><g transform=\"translate(150 124)\"><circle r=\"8.8\" fill=\"#221B17\"/><circle cx=\"2.6\" cy=\"-3\" r=\"2.7\" fill=\"#FFFCF7\"/></g></g></svg>\n      <svg class=\"ly\" data-n=\"eyeNL\" data-z=\"0.4\" viewBox=\"517.8 430.2 122.4 122.4\" style=\"left:51.78%;top:43.02%;width:12.24%;height:12.24%;transform-origin:50% 50%\" aria-hidden=\"true\"><clipPath id=\"ceyeN\" clipPathUnits=\"userSpaceOnUse\"><circle cx=\"579\" cy=\"491.4\" r=\"46.44\"/></clipPath><g clip-path=\"url(#ceyeN)\"><g filter=\"url(#h0)\"><g transform=\"translate(39 45) scale(3.6)\"><g transform=\"translate(150 124)\"><g class=\"lid\"><path fill=\"#F97316\" d=\"M-16 -34H16V0C8 2.4 -8 2.4 -16 0Z\"/></g></g></g></g></g><g transform=\"translate(39 45) scale(3.6)\"><g transform=\"translate(150 124)\"><g class=\"lash\" opacity=\"0\"><path fill=\"#D84410\" d=\"M-10.5 2.5C-5 8 5 8 10.5 2.5C6 11.4 -6 11.4 -10.5 2.5Z\"/></g></g></g></svg>\n      <svg class=\"ly\" data-n=\"muzzle\" data-z=\"0.5\" viewBox=\"478.2 419.4 201.6 165.6\" style=\"left:47.82%;top:41.94%;width:20.16%;height:16.56%;transform-origin:50% 43.48%\" aria-hidden=\"true\"><g filter=\"url(#h1)\"><g transform=\"translate(39 45) scale(3.6)\"><g transform=\"translate(150 124)\"><path fill=\"#FFE6BF\" d=\"M0 -12C13 -12 21 -6 21 3C21 12 13 17 0 17C-13 17 -21 12 -21 3C-21 -6 -13 -12 0 -12Z\"/></g></g></g></svg>\n      <svg class=\"ly\" data-n=\"mouth\" data-z=\"0.52\" viewBox=\"525 462.6 108 86.4\" style=\"left:52.5%;top:46.26%;width:10.8%;height:8.64%;transform-origin:50% 33.33%\" aria-hidden=\"true\"><g transform=\"translate(39 45) scale(3.6)\"><g transform=\"translate(150 124)\"><g id=\"smile\"><path fill=\"#D84410\" d=\"M-9.4 .6C-5 4.6 5 4.4 11.6 -3C13 -1.6 11.4 9 0 9C-6.6 9 -10.6 3.4 -9.4 .6Z\"/></g><g id=\"whistle\"><path fill=\"#753015\" d=\"M1 -1C5 -1 7 1.6 7 4.6C7 8 4.6 10.4 1.6 10.4C-1.6 10.4 -4 8 -4 4.8C-4 1.6 -2 -1 1 -1Z\"/></g></g></g></svg>\n      <svg class=\"ly\" data-n=\"nose\" data-z=\"0.6\" viewBox=\"532.2 455.4 93.6 79.2\" style=\"left:53.22%;top:45.54%;width:9.36%;height:7.92%;transform-origin:50% 45.45%\" aria-hidden=\"true\"><g filter=\"url(#h0)\"><g transform=\"translate(39 45) scale(3.6)\"><g transform=\"translate(150 124)\"><path fill=\"#221B17\" d=\"M0 -4.6C5.6 -4.6 7.8 -3.6 7.8 -.6C7.8 3 3 6 0 6C-3 6 -7.8 3 -7.8 -.6C-7.8 -3.6 -5.6 -4.6 0 -4.6Z\"/></g></g></g></svg>\n      <svg class=\"ly\" data-n=\"nutF\" data-z=\"0.62\" viewBox=\"442.2 333 273.6 316.8\" style=\"left:44.22%;top:33.3%;width:27.36%;height:31.68%;transform-origin:50% 50%\" aria-hidden=\"true\"><g filter=\"url(#h1)\"><g transform=\"translate(39 45) scale(3.6)\"><g transform=\"translate(150 124) scale(1.1) translate(-214 -167)\"><path fill=\"#FFBE52\" d=\"M193 164H235Q235 187 214 196Q193 187 193 164Z\"/></g></g></g><g filter=\"url(#h1)\"><g transform=\"translate(39 45) scale(3.6)\"><g transform=\"translate(150 124) scale(1.1) translate(-214 -167)\"><path fill=\"#753015\" d=\"M191 164Q190 149 212 147L215 141Q217 138 220 140Q223 142 221 145L220 148Q238 151 237 164Q237 166 234 166H194Q191 166 191 164Z\"/></g></g></g></svg>\n      <svg class=\"ly\" data-n=\"armF\" data-z=\"0.5\" viewBox=\"643.8 570.6 324 302.4\" style=\"left:64.38%;top:57.06%;width:32.4%;height:30.24%;transform-origin:35.56% 26.19%\" aria-hidden=\"true\"><g filter=\"url(#h1)\"><g transform=\"translate(39 45) scale(3.6)\"><path id=\"far\" fill=\"#F97316\" d=\"M196 160C206 156 214 166 214 176C214 186 211 192 205 197C200 201 194 203 188 203C181 203 177 199 177 193C177 186 182 182 188 182C192 182 195 183 197 181C200 178 193 172 191 168C190 164 192 161 196 160Z\"/><path id=\"foldF\" fill=\"#D84410\" d=\"M177.5 191Q182 187 188 190Q182 190 177 194ZM177.5 196Q183 192 189 195Q183 195 179 198.5Z\"/></g></g></svg>\n      <svg class=\"ly\" data-n=\"armN\" data-z=\"0.7\" viewBox=\"161.4 563.4 525.6 360\" style=\"left:16.14%;top:56.34%;width:52.56%;height:36%;transform-origin:56.16% 26%\" aria-hidden=\"true\"><g filter=\"url(#h1)\"><g transform=\"translate(39 45) scale(3.6)\"><path id=\"near\" fill=\"#F97316\" d=\"M104 172C103 156 124 153 130 166C134 177 140 185 148 186C160 180 168 187 167 196C166 204 160 208 149 207C134 206 120 202 112 194C107 188 104 181 104 172Z\"/><path id=\"foldN\" fill=\"#D84410\" d=\"M166.7 193Q162 190 155 194Q162 192 166.7 195.4ZM166 199Q161 196 155 200Q161 198 164.5 201.3Z\"/></g></g></svg>";
/** Come from the right and the acorn is gone; come from the left and you catch it. */
export function act() {
  const HEAD = {"x":150,"y":124,"r":54,"flat":0.86}, NEAR = ["M104 172C103 156 124 153 130 166C134 177 140 185 148 186C160 180 168 187 167 196C166 204 160 208 149 207C134 206 120 202 112 194C107 188 104 181 104 172Z","M103 170C104 156 126 155 131 168C134 180 135 189 139 197C149 197 157 207 151 216C144 225 131 222 127 213C119 208 112 202 107 194C103 187 102 178 103 170Z","M102 168C106 156 128 158 130 172C131 186 122 198 112 207C113 218 107 230 96 229C84 228 81 216 88 207C94 202 98 196 99 189C99 181 100 175 102 168Z","M105 165C114 156 131 163 130 176C124 195 100 204 80 207C73 217 56 221 49 211C42 200 52 187 66 191C78 192 91 189 97 181C100 175 102 169 105 165Z","M110 163C122 157 134 167 129 179C121 200 98 204 80 197C69 199 55 197 54 183C54 169 70 168 80 177C88 182 95 178 101 171C104 167 107 165 110 163Z"], FAR = ["M196 160C206 156 214 166 214 176C214 186 211 192 205 197C200 201 194 203 188 203C181 203 177 199 177 193C177 186 182 182 188 182C192 182 195 183 197 181C200 178 193 172 191 168C190 164 192 161 196 160Z","M195 160C205 156 212 165 214 176C215 183 215 190 214 196C215 201 214 206 211 209C210 214 206 217 201 216C196 217 190 214 191 208C190 202 195 196 196 190C194 184 191 177 190 170C189 165 191 161 195 160Z","M194 160C204 156 211 165 214 175C216 182 217 188 219 194C224 194 227 198 226 203C230 207 229 212 225 214C222 219 215 219 211 215C204 210 201 203 197 195C193 187 191 180 190 172C189 166 190 162 194 160Z","M194 160C204 157 210 165 214 174C216 180 218 185 222 187C225 184 230 185 232 189C238 188 243 191 242 196C246 200 243 206 237 206C227 210 214 207 205 199C197 191 193 183 191 173C190 167 190 162 194 160Z","M194 160C204 157 210 166 213 175C215 181 219 181 222 179C223 174 229 173 232 176C238 173 245 176 245 180C251 182 251 189 245 191C237 198 221 203 209 197C199 192 194 184 191 173C190 167 190 162 194 160Z"], NUTS = [[173,192,5],[156,203,14],[103,208,2],[60,186,-26],[84,158,-15]];
  function place(head, yaw, pitch, az, el, k) {
  const d = Math.PI / 180, a = az * d, e = el * d, w = yaw * d, n = pitch * d;
  const x = Math.cos(e) * Math.sin(a), y = Math.sin(e), z = Math.cos(e) * Math.cos(a);
  const up = y * Math.cos(n) + z * Math.sin(n), out = z * Math.cos(n) - y * Math.sin(n);
  return [head.x + head.r * k * (x * Math.cos(w) + out * Math.sin(w)), head.y - head.r * k * head.flat * up, out * Math.cos(w) - x * Math.sin(w)];
}
  function sample(keys, u) {
  const clamp = x => Math.min(1, Math.max(0, x)), k = clamp(u) * 4, i = Math.min(3, Math.floor(k)), f = k - i, e = f * f * (3 - 2 * f);
  return keys[i].map((a, j) => {
    const b = keys[i + 1][j], left = keys[Math.max(0, i - 1)][j], right = keys[Math.min(4, i + 2)][j];
    return a + (b - a) * e + .5 * f * (1 - f) * ((1 - f) * (b - left) - f * (right - a));
  });
}
  function numbers(d) { return d.match(/-?[\d.]+/g).map(Number); }
  const stage = document.querySelector('#stage');
  const L = {}; for (const el of document.querySelectorAll('[data-z]')) L[el.dataset.n] = { el, z: +el.dataset.z };
  const [nearArm, farArm, smile, whistle] = ['#near', '#far', '#smile', '#whistle'].map(s => stage.querySelector(s));
  const folds = ['#foldN', '#foldF'].map(s => stage.querySelector(s));
  const [lids, lashes] = ['.lid', '.lash'].map(s => [...stage.querySelectorAll(s)]);
  const options = new URLSearchParams(location.hash.slice(1));
  const has = k => options.has(k), num = k => +options.get(k);
  const media = matchMedia('(prefers-reduced-motion: reduce)');
  const fixed = has('p') || has('u');
  const clamp = (x, a = 0, b = 1) => Math.min(b, Math.max(a, x));
  const ease = x => clamp(x) ** 2 * (3 - 2 * clamp(x));
  const mix = (a, b, k) => a + (b - a) * k;
  const keysN = NEAR.map(numbers), keysF = FAR.map(numbers);
  let t = 0, last = performance.now(), seen = -9, side = '', watch = '', changed = -9;
  let u = 0, start = 0, goal = 0, duration = .42, delay = 0, prev = -1;
  let tx = 0, ty = 0, x = 0, y = 0, tap = -9, blink = 3.7;
  // Left alone it plays a round of its own every 11 seconds. Where it may rest (data-rests, a phone) it draws
  // nothing for a while between two rounds: the acorn is back in its paws, and a touch wakes it at once.
  const ROUND = 11, QUIET = 4, REST = 6000, rests = 'rests' in stage.dataset;
  let skip = 0, nap = 0;
  // The head turns like a ball on a spring; the eyes get there first.
  const turn = { yaw: [12, 0], pitch: [-7, 0], roll: [0, 0] };
  let gx = .2, gy = .7, lidv = 0, lips = 0, spot = [14, 9, .6, -.8], spotAt = 0, seed = 7;
  const rnd = () => (seed = seed * 16807 % 2147483647) / 2147483647;
  // Places in the sky it finds interesting while it has nothing behind its back: yaw, nod, eyes.
  const skies = [[18, 9, .55, -.85], [2, 13, .1, -1], [25, 5, .95, -.4], [10, 12, -.45, -.9]];
  if (has('p')) [x, y] = options.get('p').split(',').map(Number);
  function point(e) {
    if (e.type === 'pointerdown' && stage.contains(e.target)) return;
    const r = stage.getBoundingClientRect();
    const nx = (e.clientX - r.left) / r.width, ny = (e.clientY - r.top) / r.height;
    tx = 2 * clamp(nx) - 1; ty = 2 * clamp(ny) - 1;
    side = nx > (side === 'front' ? .42 : .52) ? 'front' : 'back'; seen = t; skip = 0; if (nap) wake();
  }
  addEventListener('pointermove', point, { passive: true });
  addEventListener('pointerdown', point, { passive: true });
  function catchIt() {
    tap = seen = t; side = u > .5 ? 'back' : 'front'; tx = u > .5 ? -.8 : .8; ty = -.1; skip = 0; if (nap) wake();
  }
  stage.addEventListener('click', catchIt);
  stage.addEventListener('keydown', e => {
    if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); if (!e.repeat) catchIt(); }
  });
  const put = (el, key, val) => { if (el.getAttribute(key) !== String(val)) el.setAttribute(key, val); };
  let raf, shown = true;
  function wake() {
    clearTimeout(nap); nap = 0; cancelAnimationFrame(raf); last = performance.now();
    if (shown) raf = requestAnimationFrame(frame);
  }
  function frame(now) {
    cancelAnimationFrame(raf);
    // Half the frames where it may rest: enough for cut paper, and half the work for a phone.
    if (rests && now - last < 25 && prev >= 0) { raf = requestAnimationFrame(frame); return; }
    const dt = clamp((now - last) / 1000, 0, .09); last = now; t += dt;
    const still = media.matches || fixed;
    // Alone from the start, or again once whoever came has kept still for a while.
    const alone = seen < 0 ? t : t - seen - QUIET, round = alone < 0 ? -1 : (alone + skip) % ROUND;
    const w = options.get('w') || (has('u') && num('u') === 0 ? 'none' : '') || (t - seen < 3.2 ? side : seen < 0 && still || round > 1.65 && round < 6.9 ? 'front' : 'none');
    if (w !== watch) {
      watch = w; changed = t; start = u; goal = +(w === 'front');
      // It notices the watcher first, and brings the acorn back slowly once the coast is clear.
      delay = goal ? .135 : w === 'none' ? .32 : .08;
      duration = (goal ? .43 : .62) * (.55 + .45 * Math.abs(goal - start));
      blink = t + (goal ? 2.8 : 1.9);
      spot = skies[0]; spotAt = t + 1.9;
    }
    const age = t - changed, caught = watch === 'front';
    u = has('u') ? clamp(num('u')) : still ? goal : mix(start, goal, ease((age - delay) / duration));
    const surprise = still || !caught ? 0 : Math.sin(Math.PI * clamp(age / .3));
    // It checks on you just before it thinks the coast is clear, and now and then while you keep moving.
    const idle = t - seen;
    const peek = !still && caught && age > .9 && (round >= 0 ? round > 6.1 && round < 6.75 : (idle > 2.45 && idle < 3.1) || age % 3.9 > 3.3);
    if (still) spot = skies[0]; else if (caught && !peek && t > spotAt) { spot = skies[Math.floor(rnd() * skies.length)]; spotAt = t + 1.2 + 1.5 * rnd(); }
    const dx = seen < 0 ? .7 : tx - .1, dy = seen < 0 ? -.05 : ty + .1, far = Math.hypot(dx, dy) || 1;
    const you = [clamp(30 * dx, -25, 25), clamp(-16 * dy, -10, 12), clamp(1.4 * dx, -1, 1), clamp(1.3 * dy, -.9, .9)];
    const nut = [12, -7, .2, .72];
    let to, roll, lidTo, speed = 1;
    if (caught || (still && u > .5)) {
      const innocent = still || age > .41 && !peek;
      to = innocent ? spot : peek ? [mix(spot[0], you[0], .45), 3, you[2], you[3] * .5] : you;
      roll = innocent ? 4 : peek ? 1 : 0;
      lidTo = innocent ? 0 : peek ? .46 : 0; speed = peek ? .6 : 1;
    } else if (watch === 'back') { to = you; roll = -4; lidTo = age > .7 ? .2 : 0; }
    else { const look = !still && age < .29; to = look ? you : nut; roll = 0; lidTo = 0; }
    if (has('yaw')) to = [num('yaw'), has('pitch') ? num('pitch') : to[1], to[2], to[3]];
    if (has('lid')) lidTo = num('lid');
    const spring = (s, target) => {
      if (still) { s[0] = target; s[1] = 0; return s[0]; }
      for (let i = 0; i < 4; i++) { const h = dt / 4; s[1] += ((target - s[0]) * 210 * speed - s[1] * 23) * h; s[0] += s[1] * h; }
      return s[0];
    };
    const yaw = spring(turn.yaw, to[0]), pitch = spring(turn.pitch, to[1]), tilt = spring(turn.roll, roll);
    const k = still ? 1 : 1 - Math.exp(-dt * 28);
    gx = mix(gx, to[2], k); gy = mix(gy, to[3], k);
    const close = (a, len) => ease(a / (len * .38)) * (1 - ease((a - len * .38) / (len * .62)));
    if (t > blink + .18) blink = t + 3.1 + .7 * Math.sin(t);
    const shut = still ? 0 : Math.max(close(t - blink, .16), caught ? close(age - .41, .145) : 0, watch === 'back' ? close(age - .05, .15) : 0);
    lidv = mix(lidv, lidTo, still ? 1 : 1 - Math.exp(-dt * (lidTo < lidv ? 30 : 13)));
    const lid = Math.max(lidv, shut);
    for (const el of lids) put(el, 'transform', 'translate(0 ' + (-14.5 + 28 * lid).toFixed(2) + ')');
    for (const el of lashes) put(el, 'opacity', ease((lid - .7) / .2).toFixed(2));
    // It whistles while it looks at the sky, and stops when it looks at you.
    const whistling = has('m') ? num('m') : +(u > .5 && (still || caught && age > .5 && !peek));
    lips = mix(lips, whistling, still ? 1 : 1 - Math.exp(-dt * 24));
    const toot = still ? 1 : 1 + .13 * Math.sin(t * 8.5) * (Math.sin(t * 1.7) > -.35 ? 1 : 0);
    put(whistle, 'transform', 'scale(' + (lips * toot).toFixed(3) + ')');
    put(smile, 'transform', 'scale(' + (1 - .75 * lips).toFixed(3) + ')'); put(smile, 'opacity', (1 - clamp(lips * 1.6)).toFixed(2));
    if (prev !== u) {
      const draw = (el, keys, first, v) => { const p = sample(keys, v); let i = 0; put(el, 'd', first.replace(/-?[\d.]+/g, () => p[i++].toFixed(2))); };
      // Let the fingertips travel with the grip, then uncurl as the wrist turns.
      for (const [i, v] of [u, clamp((u - .2) / .8)].entries()) {
        const keys = i ? keysF : keysN, j = i ? 30 : 18;
        const pt = sample(keys, v);
        put(folds[i], 'transform', 'translate(' + (pt[j] - keys[0][j]) + ' ' + (pt[j+1] - keys[0][j+1]) + ')');
        put(folds[i], 'opacity', 1 - ease(v / .10));
      }
      draw(nearArm, keysN, NEAR[0], u); draw(farArm, keysF, FAR[0], clamp((u - .2) / .8)); prev = u;
    }
    const [ax, ay, angle] = sample(NUTS, u);
    const f = 1 - Math.exp(-dt * 7);
    if (!fixed) { x = still ? 0 : mix(x, tx, f); y = still ? 0 : mix(y, ty, f); }
    const bounce = a => a < 0 || a > .9 ? 0 : Math.sin(17 * a) * Math.exp(-6 * a);
    const hop = still ? 0 : -12 * bounce(t - tap) - 5 * surprise;
    const flick = still ? 0 : 5 * bounce(t - tap) + 3 * bounce(age - .09);
    const land = age - delay - duration;
    const fan = still || !caught ? 0 : 1.6 * (1 - Math.exp(-age * 40)) * Math.exp(-age * 3.2);
    const wob = still ? 0 : (goal ? 7 : -6) * bounce(land);
    const breath = still ? 0 : Math.sin(t * 1.95);
    // Caught, it goes tall for a moment, then sits down wide and easy.
    const tall = still ? 0 : .035 * surprise - .03 * bounce(land) * (goal ? 1 : .5) + .006 * breath;
    const nib = still || w !== 'none' || u > 0 ? 0 : Math.sin(32 * t) * ease((age - 1) / .18) * (1 - ease((age - 1.6) / .2));
    const px = stage.clientWidth * .0036;
    const set = (n, X, Y, R = 0, sx = 1, sy = 1) => {
      const l = L[n]; X += x * l.z * 5; Y += y * l.z * 3.4;
      l.el.style.transform = 'translate3d(' + (X * px).toFixed(2) + 'px,' + (Y * px).toFixed(2) + 'px,0) rotate(' + R.toFixed(2) + 'deg) scale(' + sx.toFixed(4) + ',' + sy.toFixed(4) + ')';
    };
    const sway = still ? 0 : Math.sin(t * 1.35);
    set('hollow', 0, hop * .3, (sway * .5 + flick) * .55 - fan);
    set('rim', 0, hop * .3, (sway * .75 + flick) * .8 + fan * .6);
    set('light', 0, hop * .3, (sway * .8 + flick) * .84 + fan * .9);
    const wide = 1 - tall * .7, high = 1 + tall;
    set('body', 0, hop, 0, wide, high); set('belly', x * 1.6, hop, 0, wide, high); set('thigh', -x * .8, hop, 0, wide, high); set('feet', 0, hop * .4);
    // The head: every part has its place on a ball, so turning it moves the nose most and tucks an eye round the side.
    const lift = hop - 90 * tall + breath * .5 + nib * .5, rad = tilt * Math.PI / 180;
    const face = (n, az, el, out, rot = 0, squeeze = 0, s = 1, more = [0, 0]) => {
      let [X, Y, Z] = place(HEAD, yaw, pitch, az, el, out);
      const w = squeeze ? 1 - squeeze + squeeze * clamp(Z, .2, 1) : 1;
      X += more[0] * w; Y += more[1];
      const ox = X - 150, oy = Y - 160;
      X = 150 + ox * Math.cos(rad) - oy * Math.sin(rad); Y = 160 + ox * Math.sin(rad) + oy * Math.cos(rad);
      set(n, X - HEAD.x, Y - HEAD.y + lift, tilt + rot, s * w, s);
    };
    face('earF', 76, 46, 1.02, 9 + .15 * yaw + 3 * surprise, .1, .8); face('earN', -76, 46, 1.02, -9 + .15 * yaw - 3 * surprise, .1, .86);
    { const oy = HEAD.y - 160; set('skull', yaw * .2 - oy * Math.sin(rad), oy * Math.cos(rad) - oy - pitch * .12 + lift, tilt, 1 + .012 * lips, 1); }
    for (const [n, az] of [['eyeF', 35], ['eyeN', -35]]) {
      const big = 1 + .1 * surprise;
      face(n, az, 4, 1, 0, .62, big); face(n + 'P', az, 4, 1, 0, .62, big, [gx * 3.6, gy * 3.6]); face(n + 'L', az, 4, 1, 0, .62, big);
    }
    face('muzzle', 0, -21, 1.08, 0, .4); face('mouth', 0, -25, 1.14, 0, .4); face('nose', 0, -8, 1.2, 0, .4);
    // The acorn passes behind: once it is clear of the hip it goes under the body.
    const behind = u > .74;
    L.nutF.el.style.visibility = behind ? 'hidden' : 'visible'; L.nutB.el.style.visibility = behind ? 'visible' : 'hidden';
    set(behind ? 'nutB' : 'nutF', ax - HEAD.x, ay - HEAD.y + hop + nib, angle + wob);
    set('armF', 0, hop + nib); set('armN', behind ? -x * 3 * (u - .74) : 0, hop + nib);
    if (L.word) L.word.el.style.transform = 'translate3d(' + (x * 3 * px).toFixed(2) + 'px,' + (y * 2 * px).toFixed(2) + 'px,0)';
    if (still || !shown) return;
    if (rests && round > 9) { skip += ROUND - round + .05; nap = setTimeout(wake, REST); return; }
    raf = requestAnimationFrame(frame);
  }
  // Out of sight it rests: nothing is worked out or drawn until it is back on the screen.
  if ('IntersectionObserver' in window) new IntersectionObserver(([e]) => {
    const was = shown; shown = e.isIntersecting;
    if (shown && !was) wake();
  }).observe(stage);
  const updateStill = () => { if (media.matches && !fixed) frame(performance.now()); };
  media.addEventListener('change', () => frame(performance.now()));
  addEventListener('resize', () => { if (media.matches || fixed) frame(performance.now()); });
  for (const name of ['pointermove', 'pointerdown', 'click', 'keydown']) addEventListener(name, updateStill);
  // The tab plays the trick too: on its own tab the acorn is hidden, on any other it is out.
  const fav = document.querySelector('link[rel="icon"]');
  if (fav && fav.dataset.alone) {
    const tabIcon = () => { fav.href = document.hidden ? fav.dataset.alone : fav.dataset.watched; };
    document.addEventListener('visibilitychange', tabIcon); tabIcon();
  }
  frame(last);
}
