const notificationCopy = {
  en: {
    chore_due_soon: ['Chore due soon', '{chore_name} is due soon'],
    chore_due_today: ['Chore due today', '{chore_name} is due today'],
    chores_today: ['Your chores today', '{chore_names}'],
    expense_created: ['Expense added', '{actor_name} added {expense_name} in {group_name}.'],
    recurring_expense_created: ['Recurring expense added', '{expense_name} was added.'],
    settlement_requested_paid_you: ['Settlement to confirm', '{actor_name} says they paid you {amount} in {group_name}. Confirm to update balances.'],
    settlement_requested_you_paid: ['Settlement to confirm', '{actor_name} says you paid them {amount} in {group_name}. Confirm to update balances.'],
    settlement_confirmed: ['Settlement confirmed', '{actor_name} confirmed your settlement of {amount} in {group_name}.'],
    settlement_declined: ['Settlement declined', '{actor_name} declined your settlement of {amount} in {group_name}.'],
    meal_plan_changed: ['Meal plan updated', '{actor_name} updated the meal plan in {group_name}.'],
    pinwall_reminder: ['Reminder', '{content}'],
  },
  de: {
    chore_due_soon: ['Aufgabe bald fällig', '{chore_name} ist bald fällig'],
    chore_due_today: ['Aufgabe heute fällig', '{chore_name} ist heute fällig'],
    chores_today: ['Deine Aufgaben heute', '{chore_names}'],
    expense_created: ['Ausgabe hinzugefügt', '{actor_name} hat {expense_name} in {group_name} hinzugefügt.'],
    recurring_expense_created: ['Wiederkehrende Ausgabe hinzugefügt', '{expense_name} wurde hinzugefügt.'],
    settlement_requested_paid_you: ['Ausgleich bestätigen', '{actor_name} sagt, dir {amount} in {group_name} gezahlt zu haben. Bestätige, um die Salden zu aktualisieren.'],
    settlement_requested_you_paid: ['Ausgleich bestätigen', '{actor_name} sagt, du hättest {amount} in {group_name} gezahlt. Bestätige, um die Salden zu aktualisieren.'],
    settlement_confirmed: ['Ausgleich bestätigt', '{actor_name} hat deinen Ausgleich über {amount} in {group_name} bestätigt.'],
    settlement_declined: ['Ausgleich abgelehnt', '{actor_name} hat deinen Ausgleich über {amount} in {group_name} abgelehnt.'],
    meal_plan_changed: ['Essensplan aktualisiert', '{actor_name} hat den Essensplan in {group_name} aktualisiert.'],
    pinwall_reminder: ['Erinnerung', '{content}'],
  },
  es: {
    chore_due_soon: ['Tarea próxima', '{chore_name} vence pronto'],
    chore_due_today: ['Tarea para hoy', '{chore_name} vence hoy'],
    chores_today: ['Tus tareas de hoy', '{chore_names}'],
    expense_created: ['Gasto añadido', '{actor_name} añadió {expense_name} en {group_name}.'],
    recurring_expense_created: ['Gasto recurrente añadido', 'Se añadió {expense_name}.'],
    settlement_requested_paid_you: ['Pago por confirmar', '{actor_name} dice que te pagó {amount} en {group_name}. Confirma para actualizar los saldos.'],
    settlement_requested_you_paid: ['Pago por confirmar', '{actor_name} dice que le pagaste {amount} en {group_name}. Confirma para actualizar los saldos.'],
    settlement_confirmed: ['Pago confirmado', '{actor_name} confirmó tu pago de {amount} en {group_name}.'],
    settlement_declined: ['Pago rechazado', '{actor_name} rechazó tu pago de {amount} en {group_name}.'],
    meal_plan_changed: ['Plan de comidas actualizado', '{actor_name} actualizó el plan de comidas en {group_name}.'],
    pinwall_reminder: ['Recordatorio', '{content}'],
  },
  fr: {
    chore_due_soon: ['Tâche bientôt due', '{chore_name} arrive bientôt à échéance'],
    chore_due_today: ['Tâche due aujourd’hui', '{chore_name} est à faire aujourd’hui'],
    chores_today: ['Tes tâches du jour', '{chore_names}'],
    expense_created: ['Dépense ajoutée', '{actor_name} a ajouté {expense_name} dans {group_name}.'],
    recurring_expense_created: ['Dépense récurrente ajoutée', '{expense_name} a été ajoutée.'],
    settlement_requested_paid_you: ['Règlement à confirmer', '{actor_name} indique vous avoir payé {amount} dans {group_name}. Confirmez pour actualiser les soldes.'],
    settlement_requested_you_paid: ['Règlement à confirmer', '{actor_name} indique que vous lui avez payé {amount} dans {group_name}. Confirmez pour actualiser les soldes.'],
    settlement_confirmed: ['Règlement confirmé', '{actor_name} a confirmé votre règlement de {amount} dans {group_name}.'],
    settlement_declined: ['Règlement refusé', '{actor_name} a refusé votre règlement de {amount} dans {group_name}.'],
    meal_plan_changed: ['Menu mis à jour', '{actor_name} a mis à jour le menu dans {group_name}.'],
    pinwall_reminder: ['Rappel', '{content}'],
  },
  nl: {
    chore_due_soon: ['Taak binnenkort verwacht', '{chore_name} moet binnenkort gebeuren'],
    chore_due_today: ['Taak voor vandaag', '{chore_name} moet vandaag gebeuren'],
    chores_today: ['Je klusjes voor vandaag', '{chore_names}'],
    expense_created: ['Uitgave toegevoegd', '{actor_name} voegde {expense_name} toe in {group_name}.'],
    recurring_expense_created: ['Terugkerende uitgave toegevoegd', '{expense_name} is toegevoegd.'],
    settlement_requested_paid_you: ['Betaling bevestigen', '{actor_name} zegt je {amount} te hebben betaald in {group_name}. Bevestig om de saldi bij te werken.'],
    settlement_requested_you_paid: ['Betaling bevestigen', '{actor_name} zegt dat jij {amount} betaalde in {group_name}. Bevestig om de saldi bij te werken.'],
    settlement_confirmed: ['Betaling bevestigd', '{actor_name} bevestigde je betaling van {amount} in {group_name}.'],
    settlement_declined: ['Betaling afgewezen', '{actor_name} wees je betaling van {amount} in {group_name} af.'],
    meal_plan_changed: ['Maaltijdplan bijgewerkt', '{actor_name} werkte het maaltijdplan bij in {group_name}.'],
    pinwall_reminder: ['Herinnering', '{content}'],
  },
};

// The digests and list reminders, worded as the app words them
// (lib/l10n, notification_copy.dart): [title, body, body with names].
const digestCopy = {
  meal_plan_changed_digest: {
    en: ['Meal plan updated', '{actor_name} made {change_count} changes to the meal plan in {group_name}.', '{actor_name} made {change_count} changes to the meal plan in {group_name}: {item_names}'],
    de: ['Essensplan aktualisiert', '{actor_name} hat {change_count} Änderungen am Essensplan in {group_name} vorgenommen.', '{actor_name} hat {change_count} Änderungen am Essensplan in {group_name} vorgenommen: {item_names}'],
    es: ['Plan de comidas actualizado', '{actor_name} hizo {change_count} cambios en el plan de comidas en {group_name}.', '{actor_name} hizo {change_count} cambios en el plan de comidas en {group_name}: {item_names}'],
    fr: ['Menu mis à jour', '{actor_name} a apporté {change_count} modifications au menu dans {group_name}.', '{actor_name} a apporté {change_count} modifications au menu dans {group_name} : {item_names}'],
    nl: ['Maaltijdplan bijgewerkt', '{actor_name} maakte {change_count} wijzigingen in het maaltijdplan in {group_name}.', '{actor_name} maakte {change_count} wijzigingen in het maaltijdplan in {group_name}: {item_names}'],
  },
  expenses_created_digest: {
    en: ['Expenses added', '{actor_name} added {expense_count} expenses in {group_name}.', '{actor_name} added {expense_count} expenses in {group_name}: {expense_names}'],
    de: ['Ausgaben hinzugefügt', '{actor_name} hat {expense_count} Ausgaben in {group_name} hinzugefügt.', '{actor_name} hat {expense_count} Ausgaben in {group_name} hinzugefügt: {expense_names}'],
    es: ['Gastos añadidos', '{actor_name} añadió {expense_count} gastos en {group_name}.', '{actor_name} añadió {expense_count} gastos en {group_name}: {expense_names}'],
    fr: ['Dépenses ajoutées', '{actor_name} a ajouté {expense_count} dépenses dans {group_name}.', '{actor_name} a ajouté {expense_count} dépenses dans {group_name} : {expense_names}'],
    nl: ['Uitgaven toegevoegd', '{actor_name} voegde {expense_count} uitgaven toe in {group_name}.', '{actor_name} voegde {expense_count} uitgaven toe in {group_name}: {expense_names}'],
  },
};

// [title, no items left, one, more], as the app words it.
const listReminderCopy = {
  en: ['List reminder', '{list_name}', '{list_name} · 1 item left', '{list_name} · {item_count} items left'],
  de: ['Listen-Erinnerung', '{list_name}', '{list_name} · 1 Eintrag offen', '{list_name} · {item_count} Einträge offen'],
  es: ['Recordatorio de lista', '{list_name}', '{list_name} · 1 artículo pendiente', '{list_name} · {item_count} artículos pendientes'],
  fr: ['Rappel de liste', '{list_name}', '{list_name} · 1 article restant', '{list_name} · {item_count} articles restants'],
  nl: ['Lijstherinnering', '{list_name}', '{list_name} · 1 item open', '{list_name} · {item_count} items open'],
};

function localizedNotification(data, payload) {
  let copy = payload.copy;
  if (typeof copy === 'string') {
    try { copy = JSON.parse(copy); } catch (_) { copy = null; }
  }
  if (!copy || copy.version !== 1 || !copy.template || !copy.params) return data;
  const locale = (self.navigator.language || 'en').split('-')[0];
  const catalog = notificationCopy[locale] || notificationCopy.en;
  let template = catalog[copy.template];
  const count = Number(copy.params.item_count || copy.params.activity_count || 0);
  if (copy.template === 'list_items_added') {
    const listCopy = {
      en: ['{list_name} updated', '{actor_name} added {last_item_name} to {list_name} in {group_name}.', '{actor_name} added {item_count} items to {list_name} in {group_name}.'],
      de: ['{list_name} aktualisiert', '{actor_name} hat {last_item_name} zu {list_name} in {group_name} hinzugefügt.', '{actor_name} hat {item_count} Einträge zu {list_name} in {group_name} hinzugefügt.'],
      es: ['{list_name} actualizada', '{actor_name} añadió {last_item_name} a {list_name} en {group_name}.', '{actor_name} añadió {item_count} artículos a {list_name} en {group_name}.'],
      fr: ['{list_name} mise à jour', '{actor_name} a ajouté {last_item_name} à {list_name} dans {group_name}.', '{actor_name} a ajouté {item_count} éléments à {list_name} dans {group_name}.'],
      nl: ['{list_name} bijgewerkt', '{actor_name} voegde {last_item_name} toe aan {list_name} in {group_name}.', '{actor_name} voegde {item_count} items toe aan {list_name} in {group_name}.'],
    }[locale] || null;
    const selected = listCopy || ['{list_name} updated', '{actor_name} added {last_item_name} to {list_name} in {group_name}.', '{actor_name} added {item_count} items to {list_name} in {group_name}.'];
    template = [selected[0], selected[count === 1 ? 1 : 2]];
    // A big household's hourly digest (plans/067): several people's additions.
    const others = parseInt(copy.params.other_actors || '0', 10) || 0;
    if (others > 0) {
      const several = {
        en: ['{actor_name} and 1 other added {item_count} items to {list_name} in {group_name}.', '{actor_name} and {others} others added {item_count} items to {list_name} in {group_name}.'],
        de: ['{actor_name} und eine weitere Person haben {item_count} Einträge zu {list_name} in {group_name} hinzugefügt.', '{actor_name} und {others} weitere haben {item_count} Einträge zu {list_name} in {group_name} hinzugefügt.'],
        es: ['{actor_name} y otra persona añadieron {item_count} artículos a {list_name} en {group_name}.', '{actor_name} y {others} personas más añadieron {item_count} artículos a {list_name} en {group_name}.'],
        fr: ['{actor_name} et une autre personne ont ajouté {item_count} éléments à {list_name} dans {group_name}.', '{actor_name} et {others} autres personnes ont ajouté {item_count} éléments à {list_name} dans {group_name}.'],
        nl: ['{actor_name} en nog iemand voegden {item_count} items toe aan {list_name} in {group_name}.', '{actor_name} en {others} anderen voegden {item_count} items toe aan {list_name} in {group_name}.'],
      }[locale] || null;
      if (several) template = [selected[0], several[others === 1 ? 0 : 1].replace('{others}', String(others))];
    }
  } else if (copy.template === 'weekly_week') {
    // The Monday push in words (plans/067), as the app says it
    // (lib/utils/week_story_text.dart).
    const week = {
      en: { title: 'Your week at home', last: 'Last week: {parts}.', next: 'This week: {parts}.', chores: ['1 chore done', '{n} chores done'], bought: ['1 thing bought', '{n} things bought'], meals: ['1 meal on the plan', '{n} meals on the plan'], today: '{name} due today', tomorrow: '{name} due tomorrow', on: '{name} due {day}', choresAhead: ['1 chore due', '{n} chores due'], mealsAhead: ['1 meal planned', '{n} meals planned'] },
      de: { title: 'Deine Woche zu Hause', last: 'Letzte Woche: {parts}.', next: 'Diese Woche: {parts}.', chores: ['1 Aufgabe erledigt', '{n} Aufgaben erledigt'], bought: ['1 Sache gekauft', '{n} Sachen gekauft'], meals: ['1 Essen auf dem Plan', '{n} Essen auf dem Plan'], today: '{name} heute fällig', tomorrow: '{name} morgen fällig', on: '{name} fällig am {day}', choresAhead: ['1 Aufgabe fällig', '{n} Aufgaben fällig'], mealsAhead: ['1 Essen geplant', '{n} Essen geplant'] },
      es: { title: 'Tu semana en casa', last: 'La semana pasada: {parts}.', next: 'Esta semana: {parts}.', chores: ['1 tarea hecha', '{n} tareas hechas'], bought: ['1 cosa comprada', '{n} cosas compradas'], meals: ['1 comida en el plan', '{n} comidas en el plan'], today: '{name} vence hoy', tomorrow: '{name} vence mañana', on: '{name} vence el {day}', choresAhead: ['1 tarea pendiente', '{n} tareas pendientes'], mealsAhead: ['1 comida planificada', '{n} comidas planificadas'] },
      fr: { title: 'Ta semaine à la maison', last: 'La semaine dernière : {parts}.', next: 'Cette semaine : {parts}.', chores: ['1 tâche faite', '{n} tâches faites'], bought: ['1 article acheté', '{n} articles achetés'], meals: ['1 repas au menu', '{n} repas au menu'], today: '{name} à payer aujourd’hui', tomorrow: '{name} à payer demain', on: '{name} à payer {day}', choresAhead: ['1 tâche prévue', '{n} tâches prévues'], mealsAhead: ['1 repas prévu', '{n} repas prévus'] },
      nl: { title: 'Je week thuis', last: 'Vorige week: {parts}.', next: 'Deze week: {parts}.', chores: ['1 klusje gedaan', '{n} klusjes gedaan'], bought: ['1 ding gekocht', '{n} dingen gekocht'], meals: ['1 maaltijd op het plan', '{n} maaltijden op het plan'], today: '{name} vandaag te betalen', tomorrow: '{name} morgen te betalen', on: '{name} te betalen op {day}', choresAhead: ['1 klusje te doen', '{n} klusjes te doen'], mealsAhead: ['1 maaltijd gepland', '{n} maaltijden gepland'] },
    }[locale] || null;
    if (week) {
      const n = key => parseInt(copy.params[key] || '0', 10) || 0;
      const count = (pair, value) => value === 1 ? pair[0] : pair[1].replace('{n}', String(value));
      const done = [];
      if (n('chores_done') > 0) done.push(count(week.chores, n('chores_done')));
      if (n('items_bought') > 0) done.push(count(week.bought, n('items_bought')));
      if (n('meals_had') > 0) done.push(count(week.meals, n('meals_had')));
      const ahead = [];
      let bills = [];
      try { bills = JSON.parse(copy.params.bills || '[]'); } catch (_) { bills = []; }
      const now = new Date();
      const today = Date.UTC(now.getFullYear(), now.getMonth(), now.getDate());
      for (const bill of Array.isArray(bills) ? bills : []) {
        if (!bill || !bill.name || !/^\d{4}-\d{2}-\d{2}$/.test(bill.due || '')) continue;
        const [y, m, d] = bill.due.split('-').map(Number);
        const days = Math.round((Date.UTC(y, m - 1, d) - today) / 86400000);
        const day = new Date(y, m - 1, d).toLocaleDateString(locale, { weekday: 'long' });
        const line = days === 0 ? week.today : days === 1 ? week.tomorrow : week.on;
        ahead.push(line.replace('{name}', bill.name).replace('{day}', day));
      }
      if (n('chores_ahead') > 0) ahead.push(count(week.choresAhead, n('chores_ahead')));
      if (n('meals_ahead') > 0) ahead.push(count(week.mealsAhead, n('meals_ahead')));
      const parts = [];
      if (done.length) parts.push(week.last.replace('{parts}', done.join(', ')));
      if (ahead.length) parts.push(week.next.replace('{parts}', ahead.join(', ')));
      if (parts.length) return { ...data, title: week.title, body: parts.join(' ') };
    }
  } else if (copy.template === 'weekly_digest') {
    const weeklyCopy = {
      en: ['Weekly summary', 'No household activity this week', 'Your household had 1 activity this week', 'Your household had {activity_count} activities this week'],
      de: ['Wochenübersicht', 'Diese Woche gab es keine Haushaltsaktivität', 'Dein Haushalt hatte diese Woche 1 Aktivität', 'Dein Haushalt hatte diese Woche {activity_count} Aktivitäten'],
      es: ['Resumen semanal', 'No hubo actividad en el hogar esta semana', 'Tu hogar tuvo 1 actividad esta semana', 'Tu hogar tuvo {activity_count} actividades esta semana'],
      fr: ['Résumé de la semaine', 'Aucune activité du foyer cette semaine', 'Votre foyer a eu 1 activité cette semaine', 'Votre foyer a eu {activity_count} activités cette semaine'],
      nl: ['Weekoverzicht', 'Deze week was er geen huishoudactiviteit', 'Je huishouden had deze week 1 activiteit', 'Je huishouden had deze week {activity_count} activiteiten'],
    }[locale] || ['Weekly summary', 'No household activity this week', 'Your household had 1 activity this week', 'Your household had {activity_count} activities this week'];
    template = [weeklyCopy[0], weeklyCopy[count === 0 ? 1 : count === 1 ? 2 : 3]];
  } else if (digestCopy[copy.template]) {
    const byLocale = digestCopy[copy.template];
    const selected = byLocale[locale] || byLocale.en;
    const names = copy.params.item_names || copy.params.expense_names;
    template = [selected[0], selected[names ? 2 : 1]];
  } else if (copy.template === 'recurring_expense_paused') {
    const pausedCopy = {
      en: ["Recurring expense paused", "{expense_name} was paused: it is not in the household's currency. An admin can fix it and resume it.", "{expense_name} was paused: someone it names has left the household. An admin can fix it and resume it."],
      de: ["Wiederkehrende Ausgabe pausiert", "{expense_name} wurde pausiert: Sie ist nicht in der Währung des Haushalts. Ein Admin kann sie anpassen und fortsetzen.", "{expense_name} wurde pausiert: Jemand, der darin vorkommt, hat den Haushalt verlassen. Ein Admin kann sie anpassen und fortsetzen."],
      es: ["Gasto recurrente en pausa", "{expense_name} se ha pausado: no está en la moneda del hogar. Un admin puede corregirlo y reanudarlo.", "{expense_name} se ha pausado: alguien incluido en él ha dejado el hogar. Un admin puede corregirlo y reanudarlo."],
      fr: ["Dépense récurrente en pause", "{expense_name} a été mise en pause : elle n'est pas dans la devise du foyer. Un admin peut la corriger et la reprendre.", "{expense_name} a été mise en pause : une personne qu'elle concerne a quitté le foyer. Un admin peut la corriger et la reprendre."],
      nl: ["Terugkerende uitgave gepauzeerd", "{expense_name} is gepauzeerd: het staat niet in de valuta van het huishouden. Een beheerder kan het aanpassen en hervatten.", "{expense_name} is gepauzeerd: iemand die erin staat heeft het huishouden verlaten. Een beheerder kan het aanpassen en hervatten."],
    };
    const selected = pausedCopy[locale] || pausedCopy.en;
    template = [selected[0], selected[copy.params.reason === 'currency' ? 1 : 2]];
  } else if (copy.template === 'list_reminder') {
    const selected = listReminderCopy[locale] || listReminderCopy.en;
    const left = Number(copy.params.item_count || 0);
    template = [selected[0], selected[left === 0 ? 1 : left === 1 ? 2 : 3]];
  }
  if (!template) return data;
  const fill = value => value.replace(/\{([a-z_]+)\}/g, (_, key) => copy.params[key] || '');
  return { ...data, title: fill(template[0]), body: fill(template[1]) };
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
    badge: '/icons/Icon-192.png',
    data: payload,
    tag: entityTag,
    renotify: false,
  };
  event.waitUntil(self.registration.showNotification(data.title || 'mitlist', options));
});

function urlForPayload(d) {
  if (!d) return '/';
  if (d.url) return d.url;
  const id = d.id || '';
  switch (d.screen) {
    case 'listDetail':        return id ? `/lists/${id}` : '/lists';
    case 'choreDetail':       return '/chores';
    case 'expenseDetail':     return '/money';
    case 'recipeDetail':      return id ? `/recipes/${id}` : '/recipes';
    case 'mealPlan':          return '/recipes/meal-plan';
    case 'recurringExpenses': return '/money/recurring';
    case 'householdHub':      return '/home';
    case 'settlements':       return '/money';
    case 'weeklySummary':     return d.group_id ? `/weekly-summary/${d.group_id}` : '/home';
    default:                  return '/';
  }
}

self.addEventListener('notificationclick', function(event) {
  event.notification.close();
  const url = urlForPayload(event.notification.data);
  event.waitUntil(
    clients.matchAll({ type: 'window', includeUncontrolled: true }).then(function(openClients) {
      for (const client of openClients) {
        if ('navigate' in client) {
          return client.navigate(url).then(function(navigated) { return navigated.focus(); });
        }
      }
      return clients.openWindow(url);
    })
  );
});
