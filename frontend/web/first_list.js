// The first list, in plain HTML: what a first visit without an invite opens on
// (screens/auth/cold_start_screen.dart), drawn within a second or two while
// the app itself takes many on a slow line. A person can write their list
// here; the app loads behind it, draws the same screen, and takes over in a
// pause (lib/services/first_list_page.dart). Nothing moves as it does, so
// every size, colour and word here is the app's: test/web/first_list_test.dart
// compares them, and tool/first_visit_journey.mjs the pixels.
//
// Only where the app is certain to open there: nobody was ever signed in on
// this browser, the server says it has no session of this browser's, and it
// starts guests. Nothing is made on the server from here.
(function () {
  'use strict';
  var page = window.mitlistPage;
  if (!page) return;
  var el = page.el, saved = page.saved;

  // The app's own words (lib/l10n/app_*.arb).
  var WORDS = {
    en: {
      list: "Groceries", household: "Home", hint: "What do you need?",
      invite: "Invite code", signIn: "Sign in", back: "Back",
      options: "List options", checkAll: "Check all", clear: "Clear list",
      staples: ["Milk", "Bread", "Eggs", "Butter", "Bananas", "Coffee"],
      addStaple: "Add {name}", tick: "Mark {name} as checked",
      untick: "Mark {name} as unchecked",
      already: "{name} is already on the list", count: "{done} of {total}",
      progress: "{done} of {total} done", here: "On the list",
      ticked: "Checked off",
    },
    de: {
      list: "Einkäufe", household: "Zuhause", hint: "Was brauchst du?",
      invite: "Einladung", signIn: "Anmelden", back: "Zurück",
      options: "Listenoptionen", checkAll: "Alle abhaken", clear: "Liste leeren",
      staples: ["Milch", "Brot", "Eier", "Butter", "Bananen", "Kaffee"],
      addStaple: "{name} hinzufügen", tick: "{name} als erledigt markieren",
      untick: "{name} als unerledigt markieren",
      already: "{name} steht schon auf der Liste", count: "{done} von {total}",
      progress: "{done} von {total} erledigt", here: "Auf der Liste",
      ticked: "Abgehakt",
    },
    fr: {
      list: "Courses", household: "Maison", hint: "De quoi as-tu besoin ?",
      invite: "Invitation", signIn: "Connexion", back: "Retour",
      options: "Options de la liste", checkAll: "Tout cocher",
      clear: "Vider la liste",
      staples: ["Lait", "Pain", "Œufs", "Beurre", "Bananes", "Café"],
      addStaple: "Ajouter {name}", tick: "Marquer {name} comme coché",
      untick: "Marquer {name} comme non coché",
      already: "{name} est déjà dans la liste", count: "{done} sur {total}",
      progress: "{done} sur {total} faits", here: "Dans la liste",
      ticked: "Coché",
    },
    es: {
      list: "Compra", household: "Casa", hint: "¿Qué necesitas?",
      invite: "Invitación", signIn: "Entrar", back: "Atrás",
      options: "Opciones de lista", checkAll: "Marcar todo",
      clear: "Vaciar lista",
      staples: ["Leche", "Pan", "Huevos", "Mantequilla", "Plátanos", "Café"],
      addStaple: "Añadir {name}", tick: "Marcar {name}",
      untick: "Desmarcar {name}",
      already: "{name} ya está en la lista", count: "{done} de {total}",
      progress: "{done} de {total} hechos", here: "En la lista",
      ticked: "Marcado",
    },
    nl: {
      list: "Boodschappen", household: "Thuis", hint: "Wat heb je nodig?",
      invite: "Uitnodiging", signIn: "Inloggen", back: "Terug",
      options: "Lijstopties", checkAll: "Alles aanvinken", clear: "Lijst wissen",
      staples: ["Melk", "Brood", "Eieren", "Boter", "Bananen", "Koffie"],
      addStaple: "{name} toevoegen", tick: "{name} als afgevinkt markeren",
      untick: "{name} als niet-afgevinkt markeren",
      already: "{name} staat al op de lijst", count: "{done} van {total}",
      progress: "{done} van {total} klaar", here: "Op de lijst",
      ticked: "Afgevinkt",
    },
  };
  var words = WORDS[page.language];
  // The staples' pictures (utils/item_glyph.dart), in the order above.
  var STAPLES = ["🥛", "🍞", "🥚", "🧈", "🍌", "☕"];
  // The app's faces and the page's word reader; tool/finish_web_build.dart
  // puts the build's own addresses here.
  var FACES = {text: 'assets/assets/fonts/InterVariable.ttf',
    title: 'assets/assets/fonts/SpaceGrotesk.ttf',
    picture: 'assets/assets/fonts/NotoEmoji-ItemIcons.ttf'};
  var READER = 'first_list_words.dart.js';

  var query = new URLSearchParams(location.search);
  if (!/^\/(home|welcome)?$/.test(location.pathname) || location.hash.length > 1 ||
      query.has('invite') || query.has('server')) return;
  // Someone was signed in here: the app knows what to show them. And one of
  // the app's own settings would change how the screen looks.
  if (saved('local_data_owner') !== null || !page.early) return;
  var changed = ['accent', 'text_size', 'bold_text'].some(function (key) {
    return saved(key) !== null;
  });
  if (changed || matchMedia('(forced-colors: active)').matches) return;
  page.firstList = true;

  // ---- What is on the list -------------------------------------------------

  var KEPT = 'flutter.cold_start_pending_lines', TYPED = 'mitlist_first_list_typed';
  var state = {lines: [], ticked: [], text: '', back: false, edit: null, act: null};
  try {
    var kept = saved('cold_start_pending_lines');
    if (Array.isArray(kept)) state.lines = kept.map(String);
    // Half a word, when the page was loaded again (Retry, or a new version).
    state.text = sessionStorage.getItem(TYPED) || '';
    sessionStorage.removeItem(TYPED);
  } catch (_) {}

  // Kept with every change: whoever closes the tab now finds them next time.
  function keep() {
    var open = state.lines.filter(function (_, i) { return state.ticked.indexOf(i) < 0; });
    try {
      if (open.length) localStorage.setItem(KEPT, JSON.stringify(open));
      else localStorage.removeItem(KEPT);
    } catch (_) {}
  }

  // The app's own reader of lines, once it is here: what is typed before
  // stands as written until then.
  var reading = false;
  function fetchReader() {
    if (reading) return;
    reading = true;
    var script = el('script');
    script.src = READER;
    script.onload = function () { if (list) draw(); };
    document.head.appendChild(script);
  }
  function read(more) {
    if (!window.mitlistWords) return null;
    var asked = {lang: page.language, lines: state.lines, ticked: state.ticked, text: state.text};
    for (var key in more) asked[key] = more[key];
    try {
      return JSON.parse(window.mitlistWords(JSON.stringify(asked)));
    } catch (_) {
      return null;
    }
  }

  // ---- The screen ----------------------------------------------------------

  var list = null, input, rows, offers, chips, count, plus, back, doors, menu,
    more, bar, note, at = -1, offered = [];

  function say(text, values) {
    return text.replace(/\{(\w+)\}/g, function (_, key) { return values[key]; });
  }
  // The icons of the app's icon font (widgets/icons.dart).
  var ICONS = {
    back: 'M20 11H7.83l5.59-5.59L12 4l-8 8 8 8 1.41-1.41L7.83 13H20v-2z',
    plus: 'M19 13h-6v6h-2v-6H5v-2h6V5h2v6h6v2z',
    more: 'M12 8c1.1 0 2-.9 2-2s-.9-2-2-2-2 .9-2 2 .9 2 2 2zm0 2c-1.1 0-2 .9-2 2s.9 2 2 2 2-.9 2-2-.9-2-2-2zm0 6c-1.1 0-2 .9-2 2s.9 2 2 2 2-.9 2-2-.9-2-2-2z',
    check: 'M9 16.17L4.83 12l-1.42 1.41L9 19 21 7l-1.41-1.41z',
    again: 'M1.79 12l5.58 5.59L5.96 19 .37 13.41 1.79 12zm.45-7.78L12.9 14.89l-1.28 1.28L7.44 12l-1.41 1.41L11.62 19l2.69-2.69 4.89 4.89 1.41-1.41L3.65 2.81 2.24 4.22zm14.9 9.27L23.62 7 22.2 5.59l-6.48 6.48 1.42 1.42zM17.96 7l-1.41-1.41-3.65 3.66 1.41 1.41L17.96 7z',
  };
  function svg(path, size, box) {
    var s = el('span', 'svg');
    s.innerHTML = '<svg aria-hidden="true" width="' + size + '" height="' + size +
      '" viewBox="0 0 ' + (box || 24) + ' ' + (box || 24) +
      '"><path fill="currentColor" d="' + path + '"/></svg>';
    return s.firstChild;
  }
  function button(className, label) {
    var b = el('button', className);
    b.type = 'button';
    if (label) { b.setAttribute('aria-label', label); b.title = label; }
    return b;
  }
  function picture(of, className) {
    var p = el('span', 'pic ' + (className || ''));
    p.setAttribute('aria-hidden', 'true');
    // Null: nothing fits, which draws a dot. Undefined: not read yet.
    if (of === null) p.appendChild(el('i'));
    else if (of) p.appendChild(el('b', '', of));
    return p;
  }

  // A pen's line through [width] by [height] (moments/pen.dart, a hand
  // nobody owns), and its tick.
  var TICK = 'M4.0 15.0L5.1 16.6L6.1 18.1L7.3 19.6L8.5 21.1L9.7 22.6L11.1 23.7L13.0 23.7L14.4 22.4L15.4 20.8L16.4 19.2L17.4 17.6L18.4 16.1L19.5 14.5L20.6 13.0L21.6 11.4L22.6 9.8L23.5 8.1L24.4 6.5L25.4 4.8L26.4 3.3L25.8 3.7L24.6 5.2L23.3 6.6L22.0 8.0L20.7 9.4L19.5 10.8L18.3 12.3L17.2 13.8L16.1 15.3L14.9 16.7L13.6 18.2L12.4 19.7L12.0 20.7L11.4 19.6L10.1 18.2L8.9 16.8L7.6 15.4L6.2 14.1L5.8 14.8z';
  function strike(width, height) {
    var w = Math.round(width / 4) * 4, n = Math.max(8, Math.min(48, Math.round(w / 6)));
    var bow = Math.min(1.6, w * 0.006 + 0.4), base = Math.max(1.4, height * 0.11);
    var top = [], under = [];
    function smooth(a, b, x) { x = Math.max(0, Math.min(1, (x - a) / (b - a))); return x * x * (3 - 2 * x); }
    for (var i = 0; i <= n; i++) {
      var t = i / n, x = -1.5 + (w + 3) * t, y = height / 2 + Math.sin(Math.PI * t) * bow;
      var half = base * (0.55 + 0.45 * smooth(0, 0.06, t)) * (1 - 0.75 * smooth(0.86, 1, t)) / 2;
      top.push(x.toFixed(1) + ' ' + (y - half).toFixed(2));
      under.unshift(x.toFixed(1) + ' ' + (y + half).toFixed(2));
    }
    return 'M' + top.concat(under).join('L') + 'z';
  }

  function build() {
    var style = el('style');
    style.textContent = CSS;
    document.head.appendChild(style);
    document.documentElement.lang = page.language;
    measure();

    list = el('div');
    list.id = 'first-list';
    if (page.mobile) list.className = 'mobile';
    var main = el('main'), head = el('header');
    back = button('icon back', words.back);
    back.appendChild(svg(ICONS.back, 20));
    back.appendChild(el('span', 'spin'));
    back.onclick = function () { state.back = !state.back; changedNow(); };
    var title = el('div', 'title');
    title.append(el('h1', '', words.list), el('p', '', words.household));
    count = el('span', 'count');
    doors = [
      door(words.invite, 'invite'),
      door(words.signIn, 'signin'),
    ];
    menu = button('icon menu', words.options);
    menu.setAttribute('aria-haspopup', 'menu');
    menu.appendChild(svg(ICONS.more, 20));
    menu.onclick = openMenu;
    head.append(back, title, count, doors[0], doors[1], menu);

    bar = el('div', 'add');
    plus = el('span', 'plus');
    var field = el('div', 'field');
    note = el('span', 'hint', words.hint);
    note.setAttribute('aria-hidden', 'true');
    input = el('textarea');
    input.rows = 1;
    input.setAttribute('aria-label', words.hint);
    input.setAttribute('autocapitalize', 'sentences');
    input.enterKeyHint = 'done';
    input.addEventListener('input', typed);
    input.addEventListener('focus', function () { state.edit = null; });
    field.append(note, input);
    bar.append(plus, field);
    chips = el('div', 'chips');

    var under = el('div', 'under');
    rows = el('ul', 'rows');
    offers = el('div', 'offers');
    // A finger on an offer does not close the keyboard.
    offers.addEventListener('mousedown', function (event) { event.preventDefault(); });
    chips.addEventListener('mousedown', function (event) { event.preventDefault(); });
    under.append(rows, offers);
    main.append(head, bar, chips, el('hr'), under);
    list.appendChild(main);
    var said = el('div', 'toast');
    said.setAttribute('role', 'status');
    list.appendChild(said);

    draw();
    var loading = document.getElementById('loading');
    if (loading) loading.remove();
    document.body.appendChild(list);
    resized();
    strikes();
    page.cover(list, keys);
    addEventListener('resize', resized);
    if (window.visualViewport) visualViewport.addEventListener('resize', resized);
    input.focus({preventScroll: true});
    if (state.lines.length) fetchReader();
    page.sayStuck = stuck;
    if (page.stuck) stuck(page.stuck);
  }

  function door(text, act) {
    var b = button('door');
    b.append(el('span', '', text), el('span', 'spin'));
    b.onclick = function () { wants(act); };
    return b;
  }
  // The app's to do: asked for, and done the moment it is there.
  function wants(act) {
    state.act = state.act === act ? null : act;
    changedNow();
  }

  // The text size the browser asks for, as the app reads it, and where the
  // app's letters stand: Flutter makes every line a whole number of pixels
  // high and puts the letters on a whole pixel, and browsers round in ways of
  // their own. So this one is asked where it puts them, and moves them there.
  var INTER = [0.96875, 0.2412, 'text'], GROTESK = [0.984, 0.292, 'title'];
  function measure() {
    var size = parseFloat(getComputedStyle(document.documentElement).fontSize) / 16 || 1;
    var set = document.documentElement.style;
    set.setProperty('--s', size);
    // InkStrikeText.linesFor.
    set.setProperty('--lines', size > 1.3 ? 4 : 2);
    // The bar's text stops growing.
    var bar = Math.min(size, 1.34);
    // Size, line height and face (lib/theme/typography.dart). The hint stands
    // on the line of what is typed.
    var texts = {title: [22 * bar, 28 / 22, GROTESK], under: [12 * bar, 4 / 3, INTER],
      door: [14 * size, 10 / 7, INTER], name: [16 * size, 1.3, INTER],
      hint: [14 * size, 1.3 * 16 / 14, INTER], small: [12 * size, 4 / 3, INTER],
      facts: [12 * size, 1.3, INTER]};
    var probe = el('div'), marks = {}, stands = {}, of;
    probe.style.cssText = 'position:absolute;visibility:hidden;white-space:nowrap;text-rendering:geometricPrecision';
    for (of in texts) {
      var t = texts[of], high = Math.round(t[0] * t[1]);
      stands[of] = Math.floor(t[0] * (t[1] + t[2][0] - t[2][1]) / 2 + 0.5);
      var line = el('div', '', 'x'), mark = marks[of] = el('span');
      line.style.font = t[0] + 'px/' + high + "px 'mitlist " + t[2][2] + "',system-ui,sans-serif";
      mark.style.display = 'inline-block';
      line.appendChild(mark);
      probe.appendChild(line);
      set.setProperty('--' + of + (of === 'hint' ? '-line' : ''), high + 'px');
    }
    stands.hint = stands.name;
    document.body.appendChild(probe);
    for (of in marks) {
      set.setProperty('--' + of + '-down', stands[of] + marks[of].parentNode.getBoundingClientRect().top -
        marks[of].getBoundingClientRect().bottom + 'px');
    }
    probe.remove();
  }
  function resized() {
    if (!list) return;
    // What the keyboard leaves of the window.
    var seen = window.visualViewport;
    if (seen) {
      list.style.height = seen.height + 'px';
      list.style.top = seen.offsetTop + 'px';
    }
    measure();
    fit();
    grow();
  }

  // Whether the two doors fit beside the name (ListGuestDoors.fit), and the
  // count beside it (ListTitleLine).
  function fit() {
    if (!list) return;
    var title = list.querySelector('h1');
    doors.forEach(function (d) { d.hidden = false; });
    count.hidden = true;
    var width = Math.min(innerWidth, 840);
    var natural = textWidth(title);
    var taken = 44 + doors[0].offsetWidth + doors[1].offsetWidth + 48 + 4;
    var fits = width - taken >= Math.min(natural, 120) + 1;
    doors.forEach(function (d) { d.hidden = !fits; });
    var total = state.lines.length;
    if (!total) return;
    count.textContent = say(words.count, {done: state.ticked.length, total: total});
    count.setAttribute('aria-label',
      say(words.progress, {done: state.ticked.length, total: total}));
    count.hidden = false;
    var room = title.parentNode.parentNode.clientWidth - 44 - 4 - menu.offsetWidth -
      (fits ? doors[0].offsetWidth + doors[1].offsetWidth : 0);
    count.hidden = room - natural - 1 < 8 + textWidth(count);
  }
  function textWidth(of) {
    var range = document.createRange();
    range.selectNodeContents(of);
    var clipped = of.style.overflow, whole = of.style.maxWidth;
    of.style.maxWidth = 'none';
    var width = range.getBoundingClientRect().width;
    of.style.overflow = clipped;
    of.style.maxWidth = whole;
    return width;
  }

  // Up to four lines of what is typed, as the app's field.
  function grow() {
    input.style.height = 'auto';
    var line = 20.8 * parseFloat(getComputedStyle(document.documentElement).getPropertyValue('--s'));
    input.style.height = Math.min(input.scrollHeight, Math.ceil(4 * line + 24)) + 'px';
  }

  function typing() {
    return !!state.text.trim() && state.text.indexOf('\n') < 0;
  }

  function typed() {
    fetchReader();
    state.text = input.value;
    at = -1;
    draw();
    tell();
  }

  function draw() {
    var known = read();
    if (input.value !== state.text) input.value = state.text;
    note.hidden = !!state.text;
    grow();
    back.classList.toggle('busy', state.back);
    doors[0].classList.toggle('busy', state.act === 'invite');
    doors[1].classList.toggle('busy', state.act === 'signin');

    plus.textContent = '';
    if (known && known.picture) plus.appendChild(picture(known.picture));
    else plus.appendChild(svg(ICONS.plus, 22));

    var open = state.lines.length - state.ticked.length;
    var there = state.lines.map(function (l) { return l.toLowerCase(); });
    chips.textContent = '';
    if (open < 3 && !typing()) {
      words.staples.map(function (name, i) { return [name, STAPLES[i]]; })
        .filter(function (s) { return there.indexOf(s[0].toLowerCase()) < 0; })
        .slice(0, 3)
        .forEach(function (s) {
          var b = button('chip');
          b.setAttribute('aria-label', say(words.addStaple, {name: s[0]}));
          b.append(picture(s[1], 'small'), el('span', '', s[0]));
          b.onclick = function () { add(s[0]); };
          chips.appendChild(b);
        });
    }
    chips.hidden = !chips.firstChild;

    rows.textContent = '';
    state.lines.forEach(function (line, i) {
      rows.appendChild(row(line, i, known && known.rows[i]));
    });
    offered = known && typing() ? known.offers : [];
    offers.textContent = '';
    offered.forEach(function (offer, i) {
      var b = button('offer' + (i === at ? ' on' : ''));
      b.tabIndex = -1;
      b.appendChild(svg(!offer.here ? ICONS.plus : offer.ticked ? ICONS.again : ICONS.check, 20));
      b.appendChild(picture(offer.picture));
      b.appendChild(el('span', 'name', offer.name));
      if (offer.here) b.appendChild(el('span', 'facts', offer.ticked ? words.ticked : words.here));
      b.onclick = function () { pick(offer); };
      offers.appendChild(b);
    });
    offers.hidden = !offered.length;
    strikes();
    if (list.isConnected) fit();
  }

  function row(line, i, known) {
    var done = state.ticked.indexOf(i) >= 0;
    var name = known ? known.name : line;
    var r = el('li', done ? 'done' : '');
    var box = button('box');
    box.setAttribute('role', 'checkbox');
    box.setAttribute('aria-checked', done);
    box.setAttribute('aria-label', say(done ? words.untick : words.tick, {name: name}));
    box.appendChild(el('span', 'square'));
    if (done) {
      var mark = svg(TICK, 28.6, 28.6);
      mark.classList.add('mark');
      if (i === penned) mark.classList.add('drawn');
      box.appendChild(mark);
    }
    box.onclick = function (event) {
      event.stopPropagation();
      penned = done ? -1 : i;
      if (done) state.ticked.splice(state.ticked.indexOf(i), 1);
      else state.ticked.push(i);
      keep();
      changedNow();
      rows.children[i].firstChild.focus({preventScroll: true});
    };
    // Not a button: the words are the line's name for a screen reader, and
    // editing them is the real list's, which opens with this one.
    var body = el('div', 'words');
    var first = el('div', 'first');
    var named = el('span', 'name');
    named.appendChild(el('span', '', name));
    first.appendChild(named);
    if (known) {
      var amount = page.language === 'en' ? known.amount : known.amount.replace('.', ',');
      if (known.unit) first.appendChild(el('span', 'facts', amount + ' ' + known.unit));
      else if (+known.amount > 1) first.appendChild(el('span', 'facts', amount + '×'));
    }
    body.appendChild(first);
    if (known && known.note) body.appendChild(el('p', 'facts', known.note));
    r.append(box, picture(known ? known.picture : undefined), body);
    r.onclick = function () { input.blur(); state.edit = i; tell(); };
    return r;
  }
  var penned = -1;

  // The pen's line over each line of a ticked name.
  function strikes() {
    if (!list.isConnected) return;
    rows.querySelectorAll('.done .name').forEach(function (name) {
      var range = document.createRange();
      range.selectNodeContents(name.firstChild);
      var base = name.getBoundingClientRect(), lines = [];
      Array.prototype.forEach.call(range.getClientRects(), function (r) {
        var last = lines[lines.length - 1];
        if (last && Math.abs(last.top - r.top) < 4) last.right = Math.max(last.right, r.right);
        else lines.push({top: r.top, right: r.right});
      });
      var height = base.height / lines.length;
      lines.forEach(function (l, i) {
        var s = svg(strike(l.right - base.left, height), 1, 1);
        s.setAttribute('class', lines.length > 1 ? 'strike cut' : 'strike');
        s.style.top = i * height + 'px';
        name.appendChild(s);
      });
    });
  }

  function changedNow() { draw(); tell(); }

  function add(text) {
    if (!text.trim()) return;
    fetchReader();
    var answer = read({add: text}), before = state.lines.length;
    if (answer) {
      state.lines = answer.lines;
      state.ticked = answer.ticked;
      if (answer.already) toast(say(words.already, {name: answer.already}));
    } else {
      text.split('\n').forEach(function (line) {
        if (line.trim()) state.lines.push(line.trim());
      });
    }
    state.edit = null;
    keep();
    changedNow();
    var under = rows.parentNode;
    if (state.lines.length > before) under.scrollTop = Math.max(0, under.scrollHeight - under.clientHeight - 48);
  }
  function submit() {
    if (at >= 0 && offered[at]) return pick(offered[at]);
    var text = state.text;
    state.text = '';
    if (text.trim()) add(text); else changedNow();
  }
  function pick(offer) {
    var answer = read({pick: offer.name, here: offer.here});
    state.text = '';
    at = -1;
    add(answer ? answer.text : offer.name);
    input.focus({preventScroll: true});
  }

  var spoken;
  function toast(text) {
    var t = list.querySelector('.toast');
    t.textContent = text;
    clearTimeout(spoken);
    spoken = setTimeout(function () { t.textContent = ''; }, 3000);
  }

  function openMenu() {
    if (more) return closeMenu();
    more = el('div', 'more');
    more.setAttribute('role', 'menu');
    var items = [];
    if (doors[0].hidden) {
      items.push([words.invite, function () { wants('invite'); }],
        [words.signIn, function () { wants('signin'); }], null);
    }
    items.push([words.checkAll, function () {
      penned = -1;
      state.ticked = state.lines.map(function (_, i) { return i; });
      keep(); changedNow();
    }], null, [words.clear, function () {
      state.lines = []; state.ticked = []; state.edit = null;
      keep(); changedNow();
    }, 'danger']);
    items.forEach(function (item) {
      if (!item) return more.appendChild(el('hr'));
      var b = button(item[2] || '');
      b.textContent = item[0];
      b.setAttribute('role', 'menuitem');
      b.onclick = function () { closeMenu(); item[1](); };
      more.appendChild(b);
    });
    var veil = el('div', 'veil');
    veil.onclick = closeMenu;
    more.veil = veil;
    list.append(veil, more);
    menu.setAttribute('aria-expanded', 'true');
    more.querySelector('button').focus();
  }
  function closeMenu() {
    if (!more) return;
    more.veil.remove();
    more.remove();
    more = null;
    menu.setAttribute('aria-expanded', 'false');
    menu.focus();
    settle();
  }

  // Page-wide: the app listens on the window and would take them.
  function keys(event) {
    touched = Date.now();
    if (event.type !== 'keydown') return;
    var key = event.key;
    if (more) {
      var all = Array.prototype.slice.call(more.querySelectorAll('button'));
      var now = all.indexOf(document.activeElement);
      if (key === 'Escape' || key === 'Tab') { event.preventDefault(); closeMenu(); }
      if (key === 'ArrowDown') { event.preventDefault(); all[(now + 1) % all.length].focus(); }
      if (key === 'ArrowUp') { event.preventDefault(); all[(now - 1 + all.length) % all.length].focus(); }
      return;
    }
    if (event.target !== input || event.isComposing || event.keyCode === 229) return;
    if (key === 'Enter' && !event.shiftKey) { event.preventDefault(); submit(); return; }
    if (event.shiftKey || event.ctrlKey || event.altKey || event.metaKey) return;
    if (key === 'Escape' && at >= 0) { event.preventDefault(); at = -1; draw(); }
    if (offered.length && (key === 'ArrowDown' || key === 'ArrowUp')) {
      event.preventDefault();
      at += key === 'ArrowDown' ? 1 : -1;
      if (at < -1) at = offered.length - 1;
      if (at >= offered.length) at = -1;
      draw();
    }
  }

  // ---- The app -------------------------------------------------------------

  var app = null, ready = false, taken = false, handed = '', touched = 0, waiting;
  function snapshot(last) {
    return JSON.stringify({lines: state.lines, ticked: state.ticked, text: state.text,
      from: input.selectionStart, to: input.selectionEnd,
      focused: document.activeElement === input,
      back: state.back, edit: state.edit, act: state.act, last: !!last});
  }
  // The app draws the same behind this page as it changes.
  function tell() {
    touched = Date.now();
    if (app && !taken) app(snapshot());
    settle();
  }
  // It takes over in a pause: nobody is in the middle of a word, a tap or a
  // menu. What it was asked to do cannot wait for one.
  function settle() {
    clearTimeout(waiting);
    if (!ready || taken || !list || more) return;
    var quiet = Date.now() - touched;
    if (!state.act && (composing || held || quiet < 400)) {
      waiting = setTimeout(settle, composing || held ? 200 : 410 - quiet);
      return;
    }
    taken = true;
    handed = input.value;
    page.keepBehind(false);
    // The app hears that its view has the focus while this field still has
    // it: hearing it as its own field takes over, it would go on to the first
    // button instead.
    var view = document.querySelector('flutter-view');
    if (view && document.activeElement === input) {
      view.dispatchEvent(new FocusEvent('focusin'));
    }
    app(snapshot(true));
  }
  addEventListener('pagehide', function () {
    try { if (list && input.value) sessionStorage.setItem(TYPED, input.value); } catch (_) {}
  });
  var composing = false, held = false;
  addEventListener('compositionstart', function () { composing = true; }, true);
  addEventListener('compositionend', function () { composing = false; touched = Date.now(); }, true);
  addEventListener('pointerdown', function () { held = true; }, true);
  ['pointerup', 'pointercancel'].forEach(function (type) {
    addEventListener(type, function () { held = false; touched = Date.now(); settle(); }, true);
  });

  // Once the app's own field has the focus: taking this one away first would
  // close a phone's keyboard, and lose the letters typed meanwhile.
  function leave(gone) {
    done = true;
    if (!list) return gone();
    clearTimeout(waiting);
    var last = taken, tries = 0;
    (function go() {
      if (document.activeElement === input && last && tries++ < 30) {
        return setTimeout(go, 16);
      }
      if (last && input.value !== handed) app(snapshot(true));
      var over = list;
      list = null;
      removeEventListener('resize', resized);
      page.uncover();
      page.sayStuck = null;
      over.remove();
      gone();
    })();
  }

  // The app never came: the list stays, kept, with the way to try again.
  function stuck(why) {
    if (!list || list.querySelector('.stuck')) return;
    var p = el('div', 'stuck'), again = button('');
    p.setAttribute('role', 'alert');
    again.textContent = page.retry;
    again.onclick = function () { location.reload(); };
    p.append(el('p', '', why), again);
    list.firstChild.appendChild(p);
  }

  var done = false;
  window.mitlistFirstList = {
    get open() { return !!list; },
    get state() { return list ? snapshot() : ''; },
    // [callback] hears every change; with `last` in it, the app goes on
    // from there and calls leave.
    listen: function (callback) {
      app = callback;
      // It came after all.
      var said = list && list.querySelector('.stuck');
      if (said) said.remove();
    },
    ready: function () { ready = true; settle(); },
    leave: leave,
  };

  // ---- Whether to draw it --------------------------------------------------

  // The page asks for the app's fonts ahead (tool/finish_web_build.dart).
  // Asked again while they are on their way, WebKit fetches them a second
  // time, so this waits for them and then has them from the browser.
  function bytesOf(name) {
    var url = FACES[name];
    return page.filesAsked.then(function () {
      var ahead = document.querySelector('link[rel=preload][href="' + url + '"]');
      if (!ahead || !ahead.relList.supports('preload') ||
          performance.getEntriesByName(ahead.href).length) return;
      return new Promise(function (go) {
        ahead.addEventListener('load', go);
        ahead.addEventListener('error', go);
      });
    }).then(function () { return fetch(url); })
      .then(function (r) { return r.arrayBuffer(); });
  }
  Promise.all(['text', 'title'].map(function (name) {
    return bytesOf(name)
      .then(function (bytes) { return new FontFace('mitlist ' + name, bytes, {weight: '100 900'}).load(); })
      .then(function (face) { document.fonts.add(face); });
  })).then(function () {
    if (list) { measure(); fit(); strikes(); }
    return bytesOf('picture');
  }).then(function (bytes) {
    return new FontFace('mitlist picture', bytes).load();
  }).then(function (face) { document.fonts.add(face); }).catch(function () {});

  Promise.all([page.early.providers, page.early.signedOut]).then(function (told) {
    if (!told[0] || !told[1] || done || page.frame) return;
    if (JSON.parse(told[0]).guest_start === true) build();
    else page.fetchRest();
  });

  var CSS = [
    '#first-list{position:fixed;inset:0;z-index:10;overflow:hidden;background:var(--surface);color:var(--ink);',
    "font:400 calc(16px*var(--s))/1.5 'mitlist text',system-ui,sans-serif;text-align:start;",
    '-webkit-text-size-adjust:100%;text-rendering:geometricPrecision;touch-action:manipulation;-webkit-tap-highlight-color:transparent}',
    '#first-list *{box-sizing:border-box;margin:0;padding:0}',
    '#first-list [hidden]{display:none!important}',
    '#first-list main{height:100%;max-width:840px;margin:0 auto;display:flex;flex-direction:column}',
    '#first-list button{font:inherit;color:inherit;background:none;border:0;border-radius:0;cursor:pointer}',
    '#first-list button:focus-visible{outline:3px solid var(--accentText);outline-offset:-3px}',
    '#first-list svg{display:block}',
    '#first-list hr{border:0;height:1px;flex:none;background:var(--line)}',
    '#first-list header{flex:none;height:56px;box-shadow:inset 0 -1px var(--line);display:flex;align-items:center;padding-inline-end:4px}',
    '#first-list .icon{flex:none;height:48px;width:44px;display:flex;align-items:center;justify-content:center}',
    '#first-list .menu{width:40px}',
    '#first-list.mobile .menu{width:48px}',
    '#first-list .title{flex:1;min-width:0}',
    "#first-list h1{font:700 calc(22px*min(var(--s),1.34))/var(--title) 'mitlist title',system-ui,sans-serif;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;position:relative;top:var(--title-down)}",
    '#first-list .title p{font-size:calc(12px*min(var(--s),1.34));line-height:var(--under);color:var(--muted);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;position:relative;top:var(--under-down)}',
    '#first-list .count{flex:none;margin-inline-start:8px;font-size:calc(12px*min(var(--s),1.34));font-weight:500;line-height:var(--under);color:var(--muted);white-space:nowrap;position:relative;top:var(--under-down)}',
    '#first-list .door{flex:none;height:48px;min-width:48px;padding:0 8px;position:relative;font-weight:600;font-size:calc(14px*var(--s));line-height:var(--door);color:var(--muted);white-space:nowrap}',
    '#first-list .door span:first-child{position:relative;top:var(--door-down)}',
    '#first-list .spin{display:none;width:18px;height:18px;border:2px solid var(--accent);border-right-color:transparent;border-radius:50%;animation:first-turn 1s linear infinite}',
    '#first-list .busy .spin{display:block}',
    '#first-list .back.busy svg{display:none}',
    '#first-list .door.busy span:first-child{visibility:hidden}',
    '#first-list .door .spin{position:absolute;inset:0;margin:auto;width:16px;height:16px;border-color:currentColor;border-right-color:transparent}',
    '@keyframes first-turn{to{transform:rotate(1turn)}}',
    '#first-list .add{flex:none;display:flex;align-items:center;min-height:48px;padding:0 8px;color:var(--muted)}',
    '#first-list .plus{flex:none;width:44px;height:44px;display:flex;align-items:center;justify-content:center}',
    '#first-list .field{flex:1;min-width:0;position:relative;display:flex}',
    '#first-list textarea{flex:1;min-width:0;display:block;resize:none;overflow:auto;border:0;outline:0;border-radius:0;appearance:none;background:none;',
    "font:400 calc(16px*var(--s))/var(--name) 'mitlist text',system-ui,sans-serif;color:var(--ink);caret-color:var(--accent);padding:calc(12px + var(--name-down)) 0 calc(12px - var(--name-down));scrollbar-width:none}",
    '#first-list .hint{position:absolute;left:0;right:0;top:12px;font-size:calc(14px*var(--s));line-height:var(--hint-line);color:var(--hint);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;margin-top:var(--hint-down);pointer-events:none}',
    '#first-list .chips{flex:none;display:flex;flex-wrap:wrap;gap:8px;padding:4px 16px 8px}',
    '#first-list .chip{height:44px;max-width:100%;display:flex;align-items:center;gap:4px;padding:0 13px;box-shadow:inset 0 0 0 1px var(--control);border-radius:22px;color:var(--muted);font-weight:500;font-size:calc(12px*var(--s));line-height:var(--small);white-space:nowrap;overflow:hidden}',
    '#first-list .chip span:last-child{position:relative;top:var(--small-down)}',
    '@media(max-height:205px){#first-list .chips{display:none}}',
    '#first-list .pic{flex:none;--p:calc(20px*min(var(--s),1.4));width:calc(var(--p)*1.7);height:calc(var(--p)*1.2);display:flex;align-items:center;justify-content:center;color:var(--muted)}',
    "#first-list .pic b{font:400 var(--p)/1.2 'mitlist picture';white-space:nowrap;position:relative;top:.015em}",
    '#first-list .pic i{width:6px;height:6px;border-radius:50%;background:var(--line)}',
    '#first-list .pic.small{--p:calc(16px*min(var(--s),1.4));width:16px;height:16px}',
    '#first-list .under{flex:1;min-height:0;position:relative}',
    '#first-list .rows{position:absolute;inset:0;overflow-y:auto;list-style:none;padding-bottom:48px}',
    '#first-list .rows li{display:flex;align-items:center;min-height:44px;padding:0 16px 0 8px;cursor:pointer}',
    '#first-list .box{flex:none;width:44px;height:44px;position:relative}',
    '#first-list .square{position:absolute;inset:11px;box-shadow:inset 0 0 0 1.5px var(--control)}',
    '#first-list .done .square{box-shadow:inset 0 0 0 1.5px var(--line)}',
    '#first-list .mark{position:absolute;left:10.78px;top:5.06px;color:var(--control);overflow:visible}',
    '#first-list .drawn{animation:first-pen 180ms ease-out}',
    '@keyframes first-pen{from{clip-path:inset(-9px 100% -9px -9px)}to{clip-path:inset(-9px)}}',
    '#first-list .words{flex:1;min-width:0;padding:8px 0}',
    '#first-list .first{display:flex;align-items:center}',
    '#first-list .name{flex:1;min-width:0;position:relative;font-size:calc(16px*var(--s));line-height:var(--name)}',
    '#first-list .name span{display:-webkit-box;-webkit-box-orient:vertical;-webkit-line-clamp:var(--lines);overflow:hidden;overflow-wrap:anywhere;position:relative;top:var(--name-down)}',
    '#first-list .done .name{color:var(--muted)}',
    '#first-list .strike{position:absolute;left:0;overflow:visible;color:var(--control);opacity:.55}',
    '#first-list .cut{clip-path:inset(-9px -999px -99px 0)}',
    '#first-list .facts{flex:none;max-width:40vw;margin-inline-start:8px;font-size:calc(12px*var(--s));line-height:var(--facts);color:var(--muted);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;position:relative;top:var(--facts-down)}',
    '#first-list p.facts{max-width:none;margin:2px 0 0;white-space:normal;overflow-wrap:anywhere}',
    '#first-list .done .pic b{opacity:.45}',
    '#first-list .offers{position:absolute;top:0;left:0;right:0;max-height:100%;overflow-y:auto;background:var(--surface);box-shadow:inset 0 -1px var(--line)}',
    '#first-list .offer{display:flex;align-items:center;width:100%;min-height:44px;padding:0 8px;text-align:start}',
    '#first-list .offer.on{background:var(--off)}',
    '#first-list .offer svg{flex:none;width:44px;padding:0 12px;box-sizing:border-box;color:var(--accentText)}',
    '#first-list .offer .name{color:var(--muted);white-space:nowrap;overflow:hidden;text-overflow:ellipsis}',
    '#first-list .offer.on .name{color:var(--ink)}',
    '#first-list .offer .facts{max-width:160px;margin-inline-end:8px;line-height:var(--small);top:var(--small-down)}',
    '#first-list .veil{position:fixed;inset:0}',
    '#first-list .more{position:absolute;top:8px;inset-inline-end:max(8px,calc(50% - 412px));min-width:160px;padding:8px 0;background:var(--raised);border:1px solid var(--line)}',
    '#first-list .more button{display:block;width:100%;min-height:48px;padding:0 16px;font-size:calc(14px*var(--s));text-align:start}',
    '#first-list .more .danger{color:var(--error)}',
    '#first-list .toast{position:absolute;left:16px;right:16px;bottom:16px;max-width:560px;margin:0 auto;padding:12px 16px;background:var(--raised);border:1px solid var(--line);font-size:calc(14px*var(--s));line-height:1.42857}',
    '#first-list .toast:empty{display:none}',
    '#first-list .stuck{flex:none;padding:16px;text-align:center;border-top:1px solid var(--line);background:var(--surface)}',
    '#first-list .stuck p{font-size:calc(14px*var(--s));line-height:1.42857;color:var(--muted);margin-bottom:12px}',
    '#first-list .stuck button{font-weight:600;font-size:calc(14px*var(--s));min-height:48px;padding:12px 24px;background:var(--accent);color:#1A1714;border:2px solid var(--ink)}',
    '@media(prefers-reduced-motion:reduce){#first-list .drawn{animation:none}#first-list .spin{animation-duration:3s}}',
  ].join('');
})();
