// The app's notification strings (self.notificationCatalog), generated from
// frontend/lib/l10n by backend/cmd/notifcopy-gen: a push reads here as the
// app's inbox writes it (frontend/lib/utils/notification_copy.dart).
importScripts('notification_copy.js');

// formatMessage fills an ARB message as the app's generated localizations do:
// {name} is the argument as given, and {name, plural, =0{…} =1{…} other{…}}
// takes the branch for the argument's number. Null when an argument is
// missing or the message cannot be read, so the server's own text stays.
function formatMessage(message, args) {
  let out = '';
  for (let i = 0; i < message.length;) {
    if (message[i] !== '{') {
      out += message[i];
      i++;
      continue;
    }
    const end = closingBrace(message, i);
    if (end < 0) return null;
    const inner = message.slice(i + 1, end);
    const comma = inner.indexOf(',');
    const name = (comma < 0 ? inner : inner.slice(0, comma)).trim();
    if (!(name in args)) return null;
    if (comma < 0) {
      out += args[name];
    } else {
      const branch = pluralBranch(inner.slice(comma + 1), args[name]);
      if (branch === null) return null;
      const filled = formatMessage(branch, args);
      if (filled === null) return null;
      out += filled;
    }
    i = end + 1;
  }
  return out;
}

function pluralBranch(spec, value) {
  let cases = spec.trim();
  if (!cases.startsWith('plural,')) return null;
  cases = cases.slice('plural,'.length).trim();
  const n = Number(value);
  if (!Number.isInteger(n)) return null;
  let other = null;
  while (cases) {
    const open = cases.indexOf('{');
    if (open < 0) return null;
    const end = closingBrace(cases, open);
    if (end < 0) return null;
    const selector = cases.slice(0, open).trim();
    const body = cases.slice(open + 1, end);
    cases = cases.slice(end + 1).trim();
    if (selector === 'other') other = body;
    else if (selector.startsWith('=') && Number(selector.slice(1)) === n) return body;
  }
  return other;
}

function closingBrace(s, open) {
  let depth = 0;
  for (let i = open; i < s.length; i++) {
    if (s[i] === '{') depth++;
    else if (s[i] === '}' && --depth === 0) return i;
  }
  return -1;
}

// money is the amount in the reader's language: minor units and the
// currency, or an older server's "20.00 EUR", else what was sent.
function money(params, language) {
  let cents = /^-?\d+$/.test(params.amount_minor || '') ? Number(params.amount_minor) : null;
  let currency = (params.currency || '').trim().toUpperCase();
  if (cents === null) {
    const legacy = /^(-?\d+(?:\.\d{1,2})?) ([A-Z]{3})$/.exec(params.amount || '');
    if (!legacy) return (params.amount || '').trim();
    cents = Math.round(Number(legacy[1]) * 100);
    currency = legacy[2];
  }
  if (!currency) return '';
  try {
    return new Intl.NumberFormat(language, { style: 'currency', currency }).format(cents / 100);
  } catch (_) {
    return `${(cents / 100).toFixed(2)} ${currency}`;
  }
}

// shareOf picks the words for what an expense means to the reader and their
// arguments, as the server's notifcopy does; null when the copy does not say.
function shareOf(params, language, shareBody, youPaidBody) {
  const amount = key => (params[key] && params[key] !== '0' && params.currency
    ? money({ amount_minor: params[key], currency: params.currency }, language) : '');
  const total = amount('amount_minor');
  const owed = amount('owed_minor');
  const share = amount('share_minor');
  const payer = String(params.payer_name || '').trim();
  if (total && owed) return [youPaidBody, { amount: total, owed }];
  if (total && payer && share) return [shareBody, { payerName: payer, amount: total, share }];
  return null;
}

// mealsBody names the dinners of a changed meal plan, each with its weekday
// where the server said the day.
function mealsBody(params, language) {
  let meals = [];
  try { meals = JSON.parse(params.meals || '[]'); } catch (_) { return ''; }
  if (!Array.isArray(meals)) return '';
  const days = WEEKDAYS[language] || WEEKDAYS.en;
  return meals.filter(meal => meal && meal.name).map(meal => {
    const day = /^(\d{4})-(\d{2})-(\d{2})$/.exec(meal.date || '');
    return day ? `${meal.name} (${days[new Date(Date.UTC(+day[1], +day[2] - 1, +day[3])).getUTCDay()]})` : meal.name;
  }).join(', ');
}

// messagesFor picks the messages for a copy and their arguments, as the
// server's notifcopy and the app's resolveNotificationText do: [title, body,
// args], or null when the copy lacks what its words need.
function messagesFor(m, copy, language) {
  const value = key => String(copy.params[key] == null ? '' : copy.params[key]).trim();
  const count = key => (/^-?\d+$/.test(value(key)) ? Number(value(key)) : null);
  const actor = value('actor_name');
  const group = value('group_name');
  switch (copy.template) {
    case 'chore_due_soon':
    case 'chore_due_today':
    case 'chore_overdue': {
      const chore = value('chore_name');
      if (!chore) return null;
      const which = { chore_due_soon: 'DueSoon', chore_due_today: 'DueToday', chore_overdue: 'Overdue' }[copy.template];
      return [m[`notificationChore${which}Title`], m[`notificationChore${which}Body`], { choreName: chore }];
    }
    case 'chores_today': {
      const chores = value('chore_names');
      if (!chores) return null;
      return [m.notificationChoresTodayTitle, m.notificationChoresTodayBody, { chores }];
    }
    case 'area_today': {
      const area = value('area_names');
      if (!area) return null;
      return [m.notificationAreaTodayTitle, m.notificationAreaTodayBody, { area }];
    }
    case 'chores_today_area': {
      const chores = value('chore_names');
      const area = value('area_names');
      if (!chores || !area) return null;
      return [m.notificationChoresTodayTitle, m.notificationChoresAndAreaTodayBody, { chores, area }];
    }
    case 'list_items_added': {
      const list = value('list_name');
      const item = value('last_item_name');
      const n = count('item_count');
      const itemNames = value('item_names') || (n === 1 ? item : '');
      if (!actor || !list || !item || !group || n === null || n <= 0) return null;
      // A big household's hourly digest can carry several people's additions.
      const others = count('other_actors') || 0;
      const args = { actorName: actor, itemName: item, listName: list, groupName: group, count: String(n), itemNames, others: String(others) };
      if (itemNames) {
        return [others > 0 ? m.notificationListAddedSeveralTitle : m.notificationListAddedTitle, '{itemNames}', args];
      }
      return [m.notificationListUpdatedTitle,
        others > 0 ? m.notificationListUpdatedSeveralBody : m.notificationListUpdatedManyBody, args];
    }
    case 'expense_created': {
      const expense = value('expense_name');
      if (!actor || !expense || !group) return null;
      const share = shareOf(copy.params, language, m.notificationExpenseShareBody, m.notificationExpenseYouPaidBody);
      if (share) {
        return [share[1].share ? m.notificationExpensePaidTitle : m.notificationExpenseNewTitle,
          share[0], { ...share[1], actorName: actor, expenseName: expense }];
      }
      return [m.notificationExpenseCreatedTitle, m.notificationExpenseCreatedBody,
        { actorName: actor, expenseName: expense, groupName: group }];
    }
    case 'recurring_expense_created': {
      const expense = value('expense_name');
      if (!expense) return null;
      const share = shareOf(copy.params, language, m.notificationBillShareBody, m.notificationBillYouPayBody);
      if (share) return [m.notificationBillTitle, share[0], { ...share[1], expenseName: expense }];
      return [m.notificationRecurringExpenseTitle, m.notificationRecurringExpenseBody, { expenseName: expense }];
    }
    case 'recurring_expense_paused': {
      const expense = value('expense_name');
      if (!expense) return null;
      const body = value('reason') === 'currency'
        ? m.notificationRecurringExpensePausedCurrency : m.notificationRecurringExpensePausedMemberLeft;
      return [m.notificationRecurringExpensePausedTitle, body, { expense }];
    }
    case 'settlement_requested_paid_you':
    case 'settlement_requested_you_paid':
    case 'settlement_confirmed':
    case 'settlement_declined': {
      const amount = money(copy.params, language);
      if (!actor || !amount || !group) return null;
      const args = { actorName: actor, amount, groupName: group };
      return {
        settlement_requested_paid_you: [m.notificationSettlementPaidYouTitle, m.notificationSettlementAskBody, args],
        settlement_requested_you_paid: [m.notificationSettlementYouPaidTitle, m.notificationSettlementAskBody, args],
        settlement_confirmed: [m.notificationSettlementConfirmedTitle, m.notificationSettlementConfirmedBody, args],
        settlement_declined: [m.notificationSettlementDeclinedTitle, m.notificationSettlementDeclinedBody, args],
      }[copy.template];
    }
    case 'settlement_counterparty_left': {
      const amount = money(copy.params, language);
      const other = value('other_name');
      if (!actor || !other || !amount || !group) return null;
      return [m.notificationSettlementRequestTitle, m.notificationSettlementMemberLeftBody,
        { actorName: actor, otherName: other, amount, groupName: group }];
    }
    case 'stay_ending_you':
      if (!group) return null;
      return [m.notificationStayEndingYouTitle, m.notificationStayEndingYouBody,
        { groupName: group }];
    case 'stay_ending_housemate':
      if (!actor || !group) return null;
      return [m.notificationStayEndingHousemateTitle, m.notificationStayEndingHousemateBody,
        { actorName: actor, groupName: group }];
    case 'moved_out_asked': {
      const day = /^(\d{4})-(\d{2})-(\d{2})$/.exec(value('leaves_on') || '');
      if (!actor || !group || !day) return null;
      const date = new Intl.DateTimeFormat(language, { day: 'numeric', month: 'short', timeZone: 'UTC' })
        .format(new Date(Date.UTC(Number(day[1]), Number(day[2]) - 1, Number(day[3]))));
      return [m.notificationMovedOutTitle, m.notificationMovedOutBody,
        { actorName: actor, groupName: group, date }];
    }
    case 'member_claim_asked': {
      const guest = value('guest_name');
      if (!actor || !guest || !group) return null;
      return [m.notificationMemberClaimTitle, m.notificationMemberClaimBody,
        { actorName: actor, guestName: guest, groupName: group }];
    }
    case 'member_claim_you':
      if (!actor || !group) return null;
      return [m.notificationMemberClaimYouTitle, m.notificationMemberClaimYouBody,
        { actorName: actor, groupName: group }];
    case 'member_joined':
      if (!actor || !group) return null;
      return [m.notificationMemberJoinedTitle, m.notificationMemberJoinedBody,
        { actorName: actor, groupName: group }];
    case 'meal_plan_changed': {
      if (!actor || !group) return null;
      const meals = mealsBody(copy.params, language);
      if (meals) return [m.notificationMealsTitle, '{meals}', { actorName: actor, meals }];
      return [m.notificationMealPlanTitle, m.notificationMealPlanBody, { actorName: actor, groupName: group }];
    }
    case 'meal_plan_changed_digest': {
      const meals = mealsBody(copy.params, language);
      if (actor && meals) return [m.notificationMealsTitle, '{meals}', { actorName: actor, meals }];
      const n = count('change_count');
      if (!actor || !group || n === null || n <= 1) return null;
      const itemNames = value('item_names');
      return [m.notificationMealPlanTitle,
        itemNames ? m.notificationMealPlanDigestNamesBody : m.notificationMealPlanDigestBody,
        { actorName: actor, count: String(n), groupName: group, itemNames }];
    }
    case 'expenses_created_digest': {
      const n = count('expense_count');
      if (!actor || !group || n === null || n <= 1) return null;
      const expenseNames = value('expense_names');
      const args = { actorName: actor, count: String(n), groupName: group, expenseNames };
      if (!expenseNames) return [m.notificationExpensesDigestTitle, m.notificationExpensesDigestBody, args];
      const minor = value('share_minor');
      if (minor && minor !== '0') {
        args.share = money({ amount_minor: minor, currency: copy.params.currency }, language);
        return [m.notificationExpensesNewTitle, m.notificationExpensesShareBody, args];
      }
      return [m.notificationExpensesNewTitle, '{expenseNames}', args];
    }
    case 'weekly_digest': {
      const n = count('activity_count');
      if (n === null || n < 0) return null;
      // Copy from a server that named no household.
      const body = group ? m.notificationWeeklyDigestGroupBody : m.notificationWeeklyDigestBody;
      return [m.notificationWeeklyDigestTitle, body, { count: String(n), groupName: group }];
    }
    case 'weekly_week': {
      const body = weekStoryBody(m, copy.params, language);
      if (!body) return null;
      // The body is already in words; it is shown as written.
      return [group ? m.weekStoryGroupTitle : m.weekStoryTitle, '{body}', { body, groupName: group }];
    }
    case 'pinwall_reminder': {
      // A note can be just a photo: no text, still a reminder. The note's
      // own text is shown as written, never read as a message.
      const content = value('content');
      if (content) return [m.notificationPinwallReminderTitle, '{content}', { content }];
      return [m.notificationPinwallReminderTitle, m.pinwallPhotoNote, {}];
    }
    case 'list_reminder': {
      const list = value('list_name');
      if (!list) return null;
      return [m.notificationListReminderTitle, m.notificationListReminderBody,
        { listName: list, count: String(count('item_count') || 0) }];
    }
  }
  return null;
}

// The weekday names the app's DateFormat.EEEE writes, Sunday first.
const WEEKDAYS = {
  en: ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'],
  de: ['Sonntag', 'Montag', 'Dienstag', 'Mittwoch', 'Donnerstag', 'Freitag', 'Samstag'],
  fr: ['dimanche', 'lundi', 'mardi', 'mercredi', 'jeudi', 'vendredi', 'samedi'],
  es: ['domingo', 'lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado'],
  nl: ['zondag', 'maandag', 'dinsdag', 'woensdag', 'donderdag', 'vrijdag', 'zaterdag'],
};

// weekStoryBody says the Monday summary's week as the server's notifcopy
// does: "Last week: 6 chores done. This week: Rent due Friday." Empty when
// there is nothing to say.
function weekStoryBody(m, params, language) {
  const n = key => (/^\d+$/.test(String(params[key] || '').trim()) ? Number(String(params[key]).trim()) : 0);
  const counted = (message, c) => formatMessage(message || '', { count: String(c) });
  const done = [[m.weekStoryChoresDone, n('chores_done')], [m.weekStoryItemsBought, n('items_bought')],
    [m.weekStoryMealsHad, n('meals_had')]].filter(([, c]) => c > 0).map(([msg, c]) => counted(msg, c));
  let bills = [];
  try { bills = JSON.parse(params.bills || '[]'); } catch (_) { bills = []; }
  if (!Array.isArray(bills)) bills = [];
  const days = WEEKDAYS[language] || WEEKDAYS.en;
  const ahead = [];
  for (const bill of bills) {
    const due = /^(\d{4})-(\d{2})-(\d{2})$/.exec((bill && bill.due) || '');
    if (!due || !bill.name) continue;
    const day = days[new Date(Date.UTC(+due[1], +due[2] - 1, +due[3])).getUTCDay()];
    ahead.push(formatMessage(m.weekStoryBillOn || '', { name: bill.name, day }));
  }
  if (n('chores_ahead') > 0) ahead.push(counted(m.weekStoryChoresAhead, n('chores_ahead')));
  if (n('meals_ahead') > 0) ahead.push(counted(m.weekStoryMealsAhead, n('meals_ahead')));
  if (done.includes(null) || ahead.includes(null)) return '';
  const out = [];
  if (done.length) out.push(formatMessage(m.weekStoryLastWeek || '', { parts: done.join(', ') }));
  if (ahead.length) out.push(formatMessage(m.weekStoryThisWeek || '', { parts: ahead.join(', ') }));
  return out.includes(null) ? '' : out.join(' ');
}

function localizedNotification(data, payload) {
  let copy = payload.copy;
  if (typeof copy === 'string') {
    try { copy = JSON.parse(copy); } catch (_) { copy = null; }
  }
  if (!copy || copy.version !== 1 || !copy.template) return data;
  // The server leaves params out when a copy has none (a photo-only note).
  copy = { ...copy, params: copy.params || {} };
  const catalog = self.notificationCatalog || {};
  // The language chosen in the app, which the server sends; an older one
  // does not, and the browser's stands in.
  const language = [payload.language, self.navigator.language || 'en']
    .map(l => String(l || '').split('-')[0].toLowerCase())
    .find((l, i, all) => l in catalog || i === all.length - 1);
  const m = catalog[language] || catalog.en;
  if (!m) return data;
  const picked = messagesFor(m, copy, language);
  if (!picked) return data;
  const [titleMessage, bodyMessage, args] = picked;
  const title = formatMessage(titleMessage || '', args);
  const body = formatMessage(bodyMessage || '', args);
  if (title === null || body === null) return data;
  // Which household, for someone who lives in several.
  const where = String(copy.params.where || '').trim();
  return { ...data, title, body: where ? `${body.replace(/\.$/, '')} · ${where}` : body };
}

self.addEventListener('push', function(event) {
  let data = {};
  try { data = event.data ? event.data.json() : {}; } catch (_) { data = {}; }
  const payload = data.data || {};
  data = localizedNotification(data, payload);
  const entityTag = payload.entity_type && payload.id
    ? `${payload.entity_type}:${payload.id}`
    : payload.notification_id || undefined;
  const options = {
    body: data.body || '',
    icon: '/icons/Icon-192.png',
    // What a phone's status bar shows: the squirrel in one ink.
    badge: '/icons/badge-96.png',
    data: payload,
    tag: entityTag,
    renotify: false,
  };
  event.waitUntil(isOnScreen(payload).then(function(seen) {
    if (seen) return undefined;
    return self.registration.showNotification(data.title || 'mitlist', options);
  }));
});

// Whether the page someone is looking at already shows what a push tells, as
// it happens (notificationIsOnScreen in lib/utils/notification_navigation.dart).
// Safari ends a push subscription that shows nothing, so there it always shows.
async function isOnScreen(d) {
  const browser = self.navigator.userAgent;
  if (/Safari\//.test(browser) && !/Chrom(e|ium)\//.test(browser)) return false;
  if (JSON.stringify(d.copy || '').includes('list_reminder')) return false;
  try {
    const open = await clients.matchAll({ type: 'window', includeUncontrolled: true });
    return open.some(function(client) {
      if (!client.focused) return false;
      const path = new URL(client.url).pathname;
      switch (d.screen) {
        case 'listDetail':   return path === `/lists/${d.id}`;
        case 'mealPlan':     return path === '/recipes/meal-plan';
        case 'householdHub': return d.entity_type === 'member' && path.startsWith('/lists/');
        default:             return false;
      }
    });
  } catch (_) {
    return false;
  }
}

// The page a tap on a push opens: the one the app opens for the same
// notification (lib/utils/notification_navigation.dart), with group= so the
// app first switches to the household the push is about (AppLinkIntent).
function urlForPayload(d) {
  if (!d) return '/';
  if (d.url) return d.url;
  const id = d.id || '';
  let path;
  let query = {};
  switch (d.screen) {
    case 'listDetail':        path = id ? `/lists/${id}` : '/lists'; break;
    // One chore opens its turn over the tab; several, the tab.
    case 'choreDetail':       path = '/chores'; if (!JSON.stringify(d.copy || '').includes('chores_today')) query = { item: id }; break;
    case 'expenseDetail':     path = '/money'; query = { tab: 'timeline', item: id }; break;
    case 'recipeDetail':      path = id ? `/recipes/${id}` : '/recipes'; break;
    case 'mealPlan':          path = '/recipes/meal-plan'; break;
    case 'recurringExpenses': path = '/money/recurring'; break;
    case 'householdHub':
      // A note's reminder opens the board on that note.
      if (d.entity_type === 'pinwall_post' && id) {
        path = '/home/pinwall';
        query = { note: id };
      } else {
        path = '/home';
      }
      break;
    case 'settlements':       path = '/money'; query = { tab: 'settlements', item: id }; break;
    case 'weeklySummary':     path = d.group_id ? `/weekly-summary/${d.group_id}` : '/home'; break;
    default:                  return '/';
  }
  const params = new URLSearchParams();
  for (const [key, value] of Object.entries({ ...query, group: d.group_id })) {
    if (value) params.set(key, value);
  }
  const search = params.toString();
  return search ? `${path}?${search}` : path;
}

self.addEventListener('notificationclick', function(event) {
  event.notification.close();
  const url = urlForPayload(event.notification.data);
  event.waitUntil(
    clients.matchAll({ type: 'window', includeUncontrolled: true }).then(function(openClients) {
      for (const client of openClients) {
        if ('navigate' in client) {
          // A page this worker does not control yet (open since before
          // notifications were turned on) refuses: open a new one.
          return client.navigate(url)
            .then(function(navigated) { return navigated.focus(); })
            .catch(function() { return clients.openWindow(url); });
        }
      }
      return clients.openWindow(url);
    })
  );
});
