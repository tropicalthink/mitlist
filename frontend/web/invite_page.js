// The invite page, in plain HTML: who invited you, to which household, and
// your name. index.html shows it within about a second of opening the link;
// the app itself takes several on a phone. The app loads behind it, and what
// the person pressed waits for it (lib/services/invite_door.dart), so nobody
// sees one page replaced by another.
//
// Only for a first visit to a server that lets a guest in with a name. Anyone
// else gets the app's own page (screens/auth/welcome_screen.dart), and so
// does everybody when the app is up before the server has answered.
(function () {
  'use strict';

  // The app's own words (lib/l10n/app_*.arb); test/web/invite_page_test.dart
  // compares them.
  var WORDS = {
    en: {
      tagline: "The trick to living together.",
      invited: "You're invited",
      from: "{name} invited you",
      toOne: "to {household} · {count} person",
      toMany: "to {household} · {count} people",
      joinToShare: "Join {household} to share lists, chores and money.",
      name: "Your name",
      hint: "What the house calls you",
      join: "Join {household}",
      joining: "Joining…",
      note: "No email or password needed. You can add them later.",
      google: "Continue with Google",
      apple: "Continue with Apple",
      signIn: "Sign in to join",
      openApp: "Open in mitlist",
      offline: "Check your connection and try again.",
      storage: "mitlist needs cookies to work. Allow them in your browser's settings, then try again.",
      retry: "Retry",
    },
    de: {
      tagline: "List zum Mitleben.",
      invited: "Du bist eingeladen",
      from: "{name} hat dich eingeladen",
      toOne: "in {household} · {count} Person",
      toMany: "in {household} · {count} Personen",
      joinToShare: "Tritt {household} bei, um Listen, Aufgaben und Geld zu teilen.",
      name: "Dein Name",
      hint: "So nennt dich der Haushalt",
      join: "{household} beitreten",
      joining: "Beitritt läuft…",
      note: "Keine E-Mail und kein Passwort nötig. Du kannst sie später hinzufügen.",
      google: "Mit Google fortfahren",
      apple: "Mit Apple fortfahren",
      signIn: "Anmelden und beitreten",
      openApp: "In mitlist öffnen",
      offline: "Überprüfe deine Verbindung und versuche es erneut.",
      storage: "mitlist braucht Cookies. Erlaube sie in den Einstellungen deines Browsers und versuche es erneut.",
      retry: "Erneut versuchen",
    },
    fr: {
      tagline: "Vivre ensemble, avec astuce.",
      invited: "On t’invite",
      from: "{name} t'invite",
      toOne: "à {household} · {count} personne",
      toMany: "à {household} · {count} personnes",
      joinToShare: "Rejoins {household} pour partager listes, tâches et argent.",
      name: "Ton nom",
      hint: "Comme on t’appelle à la maison",
      join: "Rejoindre {household}",
      joining: "Ajout au foyer…",
      note: "Ni e-mail ni mot de passe. Tu pourras les ajouter plus tard.",
      google: "Continuer avec Google",
      apple: "Continuer avec Apple",
      signIn: "Connecte-toi pour rejoindre",
      openApp: "Ouvrir dans mitlist",
      offline: "Vérifie ta connexion et réessaie.",
      storage: "mitlist a besoin des cookies. Autorise-les dans les réglages de ton navigateur, puis réessaie.",
      retry: "Réessayer",
    },
    es: {
      tagline: "Lista para convivir.",
      invited: "Te han invitado",
      from: "{name} te ha invitado",
      toOne: "a {household} · {count} persona",
      toMany: "a {household} · {count} personas",
      joinToShare: "Únete a {household} para compartir listas, tareas y dinero.",
      name: "Tu nombre",
      hint: "Como te llaman en casa",
      join: "Unirse a {household}",
      joining: "Uniéndote…",
      note: "Sin correo ni contraseña. Puedes añadirlos más tarde.",
      google: "Continuar con Google",
      apple: "Continuar con Apple",
      signIn: "Inicia sesión para unirte",
      openApp: "Abrir en mitlist",
      offline: "Comprueba tu conexión e inténtalo de nuevo.",
      storage: "mitlist necesita las cookies. Permítelas en los ajustes de tu navegador e inténtalo de nuevo.",
      retry: "Reintentar",
    },
    nl: {
      tagline: "De lijst met een list.",
      invited: "Je bent uitgenodigd",
      from: "{name} heeft je uitgenodigd",
      toOne: "bij {household} · {count} persoon",
      toMany: "bij {household} · {count} mensen",
      joinToShare: "Word lid van {household} om lijsten, klusjes en kosten te delen.",
      name: "Je naam",
      hint: "Hoe het huis je noemt",
      join: "Word lid van {household}",
      joining: "Lid worden…",
      note: "Geen e-mail of wachtwoord nodig. Je kunt ze later toevoegen.",
      google: "Doorgaan met Google",
      apple: "Doorgaan met Apple",
      signIn: "Log in om mee te doen",
      openApp: "Openen in mitlist",
      offline: "Controleer je verbinding en probeer het opnieuw.",
      storage: "mitlist heeft cookies nodig. Sta ze toe in de instellingen van je browser en probeer het opnieuw.",
      retry: "Opnieuw",
    },
  };

  // The app keeps its settings here (shared_preferences, JSON text).
  function saved(key) {
    try {
      return JSON.parse(localStorage.getItem('flutter.' + key));
    } catch (_) {
      return null;
    }
  }

  var root = document.documentElement;
  var theme = saved('theme_mode');
  if (theme === 'light' || theme === 'dark') root.setAttribute('data-theme', theme);

  var frame = false;
  var languages = [saved('app_locale')].concat(navigator.languages || []);
  var language = 'en';
  for (var i = 0; i < languages.length; i++) {
    var l = String(languages[i] || '').slice(0, 2).toLowerCase();
    if (WORDS[l]) { language = l; break; }
  }
  var words = WORDS[language];
  var door = null, form, name, join, failure, buttons = [];

  // The files of the app's parts, by language and area; filled in by
  // tool/finish_web_build.dart. Asked for here, they come with the app instead
  // of one after another once it runs.
  var PARTS = {};
  function fetchParts(of) {
    (PARTS[of] || []).splice(0).forEach(function (file) {
      var link = el('link');
      link.rel = 'preload';
      link.as = /\.js$/.test(file) ? 'script' : 'fetch';
      if (link.as === 'fetch') link.crossOrigin = 'anonymous';
      link.href = (file[0] === '/' ? '' : '/js/') + file;
      document.head.appendChild(link);
    });
  }
  // The page's own questions go first (tool/finish_web_build.dart).
  var filesAsked = window.mitlistFiles ? mitlistFiles.asked : Promise.resolve();
  filesAsked.then(function () {
    fetchParts(language);
    // The first list is drawn without them and gets them once it stands
    // (lib/first/rest.dart); any other screen waits for them.
    if (!shared.firstList) fetchRest();
  });
  function fetchRest() {
    if (window.mitlistFonts) fetchParts('fonts');
    fetchParts('rest');
    fetchParts('words_' + language);
  }

  // The app could not be fetched, or not all of it: say so instead of showing
  // the name for ever. Loading the page again gets what is missing; the rest
  // is in the browser's cache by now. main.dart calls this too.
  var stuck = false;
  // Nor does it start where the browser refuses to keep anything (cookies
  // turned off in Safari or Firefox); the connection is not to blame then.
  function why() {
    try {
      localStorage.getItem('');
      return words.offline;
    } catch (_) {
      return words.storage;
    }
  }
  window.mitlistStuck = function () {
    if (!frame && !stuck) openSaved(sayStuck);
  };
  function sayStuck() {
    if (frame || stuck) return;
    stuck = true;
    if (shared.sayStuck) return shared.sayStuck(why());
    if (door) {
      failure.textContent = why();
      busy(null);
      return;
    }
    var loading = document.getElementById('loading');
    if (!loading) return;
    loading.removeAttribute('aria-hidden');
    // Nothing is loading any more.
    var spin = loading.querySelector('.spin');
    if (spin) spin.remove();
    var note = el('div');
    note.setAttribute('role', 'alert');
    var again = el('button', '', words.retry);
    again.onclick = function () { location.reload(); };
    note.append(el('p', '', why()), again);
    loading.appendChild(note);
  }

  // The newest version does not come through, but this browser saved the one
  // before (offline_worker.js): the worker is asked for that one, once. If it
  // has none, or does not start either, [otherwise].
  var OPENED_SAVED = 'mitlist_opened_saved';
  function openSaved(otherwise) {
    var worker = null, asked = true;
    try {
      asked = !!sessionStorage.getItem(OPENED_SAVED);
      worker = navigator.serviceWorker && navigator.serviceWorker.controller;
    } catch (_) {}
    if (!worker || asked || covering) return otherwise();
    var answer = function (saved) {
      answer = function () {};
      if (!saved) return otherwise();
      if (frame || covering) return;
      sessionStorage.setItem(OPENED_SAVED, '1');
      location.reload();
    };
    var channel = new MessageChannel();
    channel.port1.onmessage = function (event) { answer(event.data); };
    setTimeout(function () { answer(false); }, 1000);
    worker.postMessage({mitlistOpenSaved: true}, [channel.port2]);
  }
  // Nor does anyone look at the name for a minute while an update trickles in:
  // the worker goes on fetching it, for the next visit.
  setTimeout(function () {
    if (!frame && !arrived) openSaved(function () {});
  }, 15000);
  var arrived = false;
  addEventListener('load', function (event) {
    if (event.target && isApp(event.target.src)) arrived = true;
  }, true);
  function isApp(file) { return /\/main\.[^/]*$/.test(file); }
  // The app's script, and the renderer the loader asks for beside it.
  addEventListener('error', function (event) {
    // Not its parts: those are asked for again (lib/pages/app_part.dart). It
    // did not come, or a page came in its place (a server not updated yet).
    var file = event.target && event.target.src || event.filename;
    if (isApp(file)) mitlistStuck();
  }, true);
  addEventListener('unhandledrejection', function () { mitlistStuck(); });
  addEventListener('online', function () {
    if (stuck && !frame) location.reload();
  });

  // A page of ours over the app: the app loads and draws behind it. It takes
  // the focus as it starts, which would close the keyboard on someone typing,
  // so its view cannot have it from the moment it is there; and it listens for
  // keys on the whole window and would take Tab, the arrows and Space away.
  var covering = null, pageKeys = null;
  function cover(page, keys) {
    covering = page;
    pageKeys = keys || null;
    keepAppBehind(true);
    new MutationObserver(function (_, watch) {
      if (covering && !document.querySelector('flutter-view')) return;
      watch.disconnect();
      if (covering) keepAppBehind(true);
    }).observe(document.body, {childList: true, subtree: true});
  }
  function uncover() {
    covering = null;
    keepAppBehind(false);
    removeEventListener('keydown', ownKeys, true);
    removeEventListener('keyup', ownKeys, true);
  }
  function keepAppBehind(behind) {
    var view = document.querySelector('flutter-view');
    if (view) view.inert = behind;
  }
  function ownKeys(event) {
    if (!covering || !covering.contains(event.target)) return;
    event.stopImmediatePropagation();
    if (pageKeys) pageKeys(event);
  }
  addEventListener('keydown', ownKeys, true);
  addEventListener('keyup', ownKeys, true);

  var meta = document.querySelector('meta[name="mitlist-api"]');
  var server = saved('custom_server_url') || (meta && meta.content) ||
    location.origin;
  var api = server.replace(/\/+$/, '') + '/api/v1';

  function ask(path) {
    return fetch(api + path, {headers: {Accept: 'application/json'}})
      .then(function (answer) {
        if (!answer.ok) throw answer.status;
        return answer.json();
      });
  }

  // Where nobody is signed in, as far as this browser remembers, the app
  // starts with two questions: does the browser still have a session, and
  // what does this server offer. Asked here they are answered by the time it
  // runs (lib/services/early_answers.dart).
  var early = null;
  if (saved('user_data') === null && !saved('sign_out_pending')) {
    early = window.mitlistEarly = {
      api: api,
      providers: ask('/oauth/providers').then(JSON.stringify, function () { return null; }),
      signedOut: fetch(api + '/auth/token/refresh', {
        method: 'POST', credentials: 'include', body: '{"refresh_token":null}',
        headers: {'Content-Type': 'application/json', Accept: 'application/json', 'X-Mitlist-Client': 'web'},
      }).then(function (answer) { return answer.status === 401; }, function () { return false; })
    };
  }
  Promise.all(early ? [early.providers, early.signedOut] : [])
    .then(function () { if (window.mitlistFiles) mitlistFiles(); });

  // As Flutter tells phones from computers, whose buttons are smaller.
  var platform = navigator.platform || '';
  var mobile = /^Mac/.test(platform) ? navigator.maxTouchPoints > 2
    : /iphone|ipad|ipod/i.test(platform) || /Android/.test(navigator.userAgent) ||
      !/^(Linux|Win)/.test(platform);

  // What first_list.js, the other page drawn before the app, shares with this
  // one. It sets sayStuck while it is up.
  var shared = window.mitlistPage = {
    el: el, saved: saved, language: language, early: early,
    fetchRest: fetchRest, filesAsked: filesAsked, cover: cover, uncover: uncover,
    keepBehind: keepAppBehind, retry: words.retry, mobile: mobile,
    sayStuck: null,
    // It did not start; null while it may.
    get stuck() { return stuck ? why() : null; },
    get frame() { return frame; }
  };

  // The app can start before it knows what to show
  // (lib/widgets/nothing_to_show_yet.dart): the name stays until there is more.
  var waits = false;
  function endWaiting() {
    var loading = document.getElementById('loading');
    if (loading && frame && !waits) loading.remove();
  }
  window.mitlistWaits = function (on) { waits = on; endWaiting(); };

  addEventListener('flutter-first-frame', function () {
    frame = true;
    try { sessionStorage.removeItem(OPENED_SAVED); } catch (_) {}
    endWaiting();
    if (covering) keepAppBehind(true);
    // It came after all.
    if (door && stuck) failure.textContent = '';
  });

  var linked = /^\/join\/([A-Za-z0-9-]{4,})\/?$/.exec(location.pathname);
  var query = new URLSearchParams(location.search);
  var code = linked ? linked[1]
    : location.pathname === '/welcome' ? query.get('invite') : null;
  if (!code || !/^[A-Za-z0-9-]{4,}$/.test(code)) return;
  // Their own code from another device (utils/handover_code.dart), no invite.
  if (/^[A-HJKMNP-Z2-9]{4}-?[A-HJKMNP-Z2-9]{4}$/i.test(code)) return;
  // Signed in here, now or before: the app knows what to show them.
  if (saved('local_data_owner')) return;
  code = code.toUpperCase();

  function say(text, values) {
    return text.replace(/\{(\w+)\}/g, function (_, key) { return values[key]; });
  }

  var listener = null, waiting = null, done = false;

  function el(tag, className, text) {
    var e = document.createElement(tag);
    if (className) e.className = className;
    if (text) e.textContent = text;
    return e;
  }

  function button(kind, text) {
    var b = el('button', 'b ' + kind);
    b.type = 'button';
    // The app's spinner in the label's one ink; its shapes and keyframes
    // are in index.html.
    var spin = el('span', 'spin');
    spin.innerHTML = '<svg viewBox="0 0 64 64" aria-hidden="true"><g class="sq">' +
      '<g class="sq-t"><use href="#mitlist-tail-ink"/></g>' +
      '<g class="sq-a"><use href="#mitlist-acorn-ink"/></g></g></svg>';
    b.appendChild(spin);
    b.appendChild(el('span', '', text));
    buttons.push(b);
    return b;
  }

  function refresh() {
    join.disabled = !name.value.trim();
  }

  // One thing at a time: the pressed button turns, the rest wait.
  function busy(pressed) {
    door.setAttribute('aria-busy', pressed ? 'true' : 'false');
    name.readOnly = !!pressed;
    buttons.forEach(function (b) {
      b.classList.toggle('busy', b === pressed);
      b.disabled = !!pressed;
    });
    if (!pressed) refresh();
  }

  function press(b, action) {
    if (door.getAttribute('aria-busy') === 'true') return;
    if (stuck && !frame) {
      try { sessionStorage.setItem('invite_name', name.value); } catch (_) {}
      location.reload();
      return;
    }
    failure.textContent = '';
    busy(b);
    waiting = action;
    deliver();
  }

  function deliver() {
    if (!listener || !waiting) return;
    var action = waiting;
    waiting = null;
    listener(action, name.value.trim());
  }

  function leave() {
    // The app took over before the answers came: nothing to draw any more.
    done = true;
    if (!door) return;
    var gone = door;
    door = null;
    uncover();
    gone.classList.add('gone');
    setTimeout(function () { gone.remove(); }, 200);
  }

  function draw(preview, features) {
    var household = preview.household_name;
    var style = el('style');
    style.textContent = CSS;
    document.head.appendChild(style);
    root.lang = language;

    door = el('div');
    door.id = 'invite';
    var page = el('main');
    // The squirrel with the name, drawn once in index.html.
    var logo = el('p', 'logo');
    logo.innerHTML = '<svg viewBox="0 0 902 256" role="img" aria-label="mitlist">' +
      '<use href="#mitlist-mark"/></svg>';
    page.appendChild(logo);
    page.appendChild(el('p', 'tagline', words.tagline));

    var card = el('section', 'card');
    card.appendChild(el('h1', '', preview.inviter_name
      ? say(words.from, {name: preview.inviter_name}) : words.invited));
    card.appendChild(el('p', '', preview.inviter_name
      ? say(preview.member_count === 1 ? words.toOne : words.toMany,
        {household: household, count: preview.member_count})
      : say(words.joinToShare, {household: household})));
    page.appendChild(card);

    form = el('form');
    form.noValidate = true;
    var label = el('label', '', words.name);
    label.htmlFor = 'invite-name';
    name = el('input');
    name.id = 'invite-name';
    name.name = 'name';
    name.autocomplete = 'name';
    name.maxLength = 80;
    name.placeholder = words.hint;
    name.enterKeyHint = 'go';
    try { name.value = sessionStorage.getItem('invite_name') || ''; } catch (_) {}
    name.addEventListener('input', refresh);
    failure = el('p', 'failure');
    failure.setAttribute('role', 'alert');
    join = button('solid', say(words.join, {household: household}));
    join.type = 'submit';
    form.append(label, name, failure, join, el('p', 'note', words.note));
    form.addEventListener('submit', function (event) {
      event.preventDefault();
      if (name.value.trim()) press(join, 'join');
    });
    page.appendChild(form);

    ['google', 'apple'].forEach(function (provider) {
      if (!features[provider]) return;
      var b = button('outline', words[provider]);
      b.insertBefore(mark(provider), b.lastChild);
      b.addEventListener('click', function () { press(b, provider); });
      page.appendChild(b);
    });

    var foot = el('footer');
    // An older server without the key has passwords.
    if (features.password !== false || features.google || features.apple) {
      var signIn = button('ghost', words.signIn);
      signIn.addEventListener('click', function () { press(signIn, 'signin'); });
      foot.appendChild(signIn);
    }
    // The same two addresses as lib/utils/open_in_app.dart.
    var android = /android/i.test(navigator.userAgent);
    if (android || /iphone|ipad|ipod/i.test(navigator.userAgent)) {
      var open = el('a', 'b ghost', words.openApp);
      // Someone's own server: the app would look on the hosted service.
      var path = '/join/' + code + (meta && meta.content ? '' :
        '?server=' + encodeURIComponent(location.origin));
      open.href = android
        ? 'intent://' + path + '#Intent;scheme=mitlist;package=me.mitlist' +
          ';S.browser_fallback_url=' + encodeURIComponent(location.href) + ';end'
        : 'mitlist://' + path;
      foot.appendChild(open);
    }
    page.appendChild(foot);
    door.appendChild(page);
    refresh();
    // The app failed to load before this page was up.
    if (stuck) failure.textContent = why();

    var loading = document.getElementById('loading');
    if (loading) loading.remove();
    document.body.appendChild(door);
    // Where Join leads.
    fetchParts('lists');
    cover(door);
  }

  function mark(provider) {
    var svg = el('span', 'mark');
    svg.innerHTML = provider === 'google'
      ? '<svg viewBox="0 0 48 48" aria-hidden="true"><path fill="#EA4335" d="M24 9.5c3.54 0 6.71 1.22 9.21 3.6l6.85-6.85C35.9 2.38 30.47 0 24 0 14.62 0 6.51 5.38 2.56 13.22l7.98 6.19C12.43 13.72 17.74 9.5 24 9.5z"/><path fill="#4285F4" d="M46.98 24.55c0-1.57-.15-3.09-.38-4.55H24v9.02h12.94c-.58 2.96-2.26 5.48-4.78 7.18l7.73 6c4.51-4.18 7.09-10.36 7.09-17.65z"/><path fill="#FBBC05" d="M10.53 28.59c-.48-1.45-.76-2.99-.76-4.59s.27-3.14.76-4.59l-7.98-6.19C.92 16.46 0 20.12 0 24c0 3.88.92 7.54 2.56 10.78l7.97-6.19z"/><path fill="#34A853" d="M24 48c6.48 0 11.93-2.13 15.89-5.81l-7.73-6c-2.15 1.45-4.92 2.3-8.16 2.3-6.26 0-11.57-4.22-13.47-9.91l-7.98 6.19C6.51 42.62 14.62 48 24 48z"/></svg>'
      : '<svg viewBox="0 0 24 24" aria-hidden="true"><path fill="currentColor" d="M18.71 19.5c-.83 1.24-1.71 2.45-3.05 2.47-1.34.03-1.77-.79-3.29-.79-1.53 0-2 .77-3.27.82-1.31.05-2.3-1.32-3.14-2.53C4.25 17 2.94 12.45 4.7 9.39c.87-1.52 2.43-2.48 4.12-2.51 1.28-.02 2.5.87 3.29.87.78 0 2.26-1.07 3.81-.91.65.03 2.47.26 3.64 1.98-.09.06-2.17 1.28-2.15 3.81.03 3.02 2.65 4.03 2.68 4.04-.03.07-.42 1.44-1.38 2.83M13 3.5c.73-.83 1.94-1.46 2.94-1.5.13 1.17-.34 2.35-1.04 3.19-.69.85-1.83 1.51-2.95 1.42-.15-1.15.41-2.35 1.05-3.11z"/></svg>';
    return svg;
  }

  var CSS = [
    '#invite{position:fixed;inset:0;z-index:10;overflow:auto;',
    'background:var(--surface);color:var(--ink);',
    'font:400 16px/24px system-ui,sans-serif;text-align:start;',
    'user-select:text;-webkit-user-select:text;touch-action:manipulation;',
    'animation:invite-in 200ms ease-out}',
    '#invite.gone{opacity:0;transition:opacity 150ms ease-in;pointer-events:none}',
    // Not from 0: a browser does not count what is fully clear as painted.
    '@keyframes invite-in{from{opacity:.01}}',
    '#invite *{box-sizing:border-box;margin:0}',
    '#invite main{max-width:440px;min-height:100%;margin:0 auto;',
    'padding:calc(48px + env(safe-area-inset-top)) 16px',
    ' calc(16px + env(safe-area-inset-bottom));',
    'display:flex;flex-direction:column;align-items:stretch}',
    // As the app's own welcome page shows them to someone invited: 64 high.
    '#invite .logo svg{display:block;height:64px;width:225.5px}',
    '#invite .tagline{color:var(--muted);margin-top:8px}',
    '#invite .card{border:2px solid var(--ink);padding:24px;margin:32px 0 24px}',
    '#invite h1{font-weight:700;font-size:24px;line-height:32px;overflow-wrap:anywhere}',
    '#invite .card p{color:var(--muted);margin-top:8px;overflow-wrap:anywhere}',
    '#invite form{display:flex;flex-direction:column;margin-bottom:16px}',
    '#invite label{font-weight:500;font-size:14px;line-height:20px;margin-bottom:4px}',
    // 16 px, or iOS zooms the page when the field is tapped.
    '#invite input{font:inherit;color:inherit;background:var(--raised);height:48px;',
    'width:100%;padding:0 16px;border:1px solid var(--control);border-radius:0;',
    'appearance:none;outline:none}',
    '#invite input::placeholder{color:var(--muted);opacity:1}',
    '#invite input:focus{border-color:var(--accent);box-shadow:inset 0 0 0 1px var(--accent)}',
    '#invite .failure{color:var(--error);font-weight:600;font-size:14px;line-height:20px;margin-top:8px}',
    '#invite .failure:empty{display:none}',
    '#invite .note{color:var(--muted);font-size:12px;line-height:16px;text-align:center;margin-top:8px}',
    '#invite .b{display:flex;align-items:center;justify-content:center;gap:8px;',
    'font:600 14px/20px system-ui,sans-serif;color:var(--ink);text-align:center;',
    'text-decoration:none;min-height:48px;width:100%;padding:12px 24px;cursor:pointer;',
    'border-radius:0;background:none;border:1px solid transparent;overflow-wrap:anywhere;',
    '-webkit-tap-highlight-color:transparent}',
    '#invite .b:focus-visible{outline:3px solid var(--accentText);outline-offset:-1px}',
    '#invite .b:active{background-image:linear-gradient(rgb(0 0 0/.08),rgb(0 0 0/.08))}',
    '#invite .b:disabled{cursor:default}',
    '#invite .b:disabled:not(.busy){opacity:.5}',
    '#invite .solid{background:var(--accent);color:#1A1714;border:2px solid var(--ink);margin-top:12px}',
    '#invite .solid:disabled:not(.busy){opacity:1;background:var(--off);border-color:var(--off);color:var(--muted)}',
    '#invite .outline{border-color:var(--control);margin-bottom:8px}',
    '#invite .mark,#invite .mark svg{display:block;width:20px;height:20px}',
    '#invite .busy .mark{display:none}',
    '#invite .spin{display:none}#invite .spin,#invite .spin svg{width:16px;height:16px}',
    '#invite .busy .spin,#invite .spin svg{display:block}',
    '#invite footer{margin-top:auto;padding-top:16px}',
    '@media (prefers-reduced-motion:reduce){#invite{animation:none}',
    '#invite.gone{transition:none}}'
  ].join('');

  // What lib/services/invite_door_web.dart talks to.
  window.mitlistInvite = {
    code: code,
    get open() { return !!door; },
    listen: function (callback) { listener = callback; deliver(); },
    failed: function (message) {
      if (!door) return;
      failure.textContent = message || '';
      busy(null);
    },
    leave: leave
  };

  // Back from Google or Apple: the page is as it was left, buttons included.
  addEventListener('pageshow', function (event) {
    if (event.persisted && door) busy(null);
  });

  Promise.all([
    ask('/invites/' + encodeURIComponent(code) + '/preview'),
    early ? early.providers.then(JSON.parse) : ask('/oauth/providers')
  ]).then(function (answers) {
    var preview = answers[0], features = answers[1];
    if (done || frame || preview.status !== 'valid' || !preview.household_name) return;
    if (!features.guest || features.signup === 'closed') return;
    draw(preview, features);
  }).catch(function () {
    // Offline, an expired code, an older server: the app says it.
  });
})();
