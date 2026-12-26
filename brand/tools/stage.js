(() => {
  const HEAD = /*HEAD*/0, NEAR = /*NEAR*/0, FAR = /*FAR*/0, NUTS = /*NUTS*/0;
  /*FUNCS*/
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
})();
