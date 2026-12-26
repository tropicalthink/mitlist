import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/l10n/app_localizations_de.dart';
import 'package:mitlist/l10n/app_localizations_en.dart';
import 'package:mitlist/l10n/app_localizations_es.dart';
import 'package:mitlist/l10n/app_localizations_fr.dart';
import 'package:mitlist/l10n/app_localizations_nl.dart';
import 'package:mitlist/utils/notification_copy.dart';

void main() {
  setUpAll(() => initializeDateFormatting());

  test('the Monday push says the week in things, in the app language', () {
    final de = AppLocalizationsDe();
    final result = withClock(
      Clock.fixed(DateTime(2027, 3, 1, 9)),
      () => resolveNotificationText(
        l10n: de,
        fallbackTitle: 'Your week at home',
        fallbackBody: 'server body',
        data: {
          'copy': {
            'version': 1,
            'template': 'weekly_week',
            'params': {
              'chores_done': '6',
              'items_bought': '14',
              'meals_had': '0',
              'chores_ahead': '0',
              'meals_ahead': '4',
              'bills': '[{"name":"Miete","due":"2027-03-05"}]',
            },
          },
        },
      ),
    );
    expect(result.title, 'Deine Woche zu Hause');
    expect(
      result.body,
      'Letzte Woche: 6 Aufgaben erledigt, 14 Sachen gekauft. '
      'Diese Woche: Miete fällig am Freitag, 4 Essen geplant.',
    );
  });

  test("the morning's chores push reads in the app language", () {
    final de = AppLocalizationsDe();
    final result = resolveNotificationText(
      l10n: de,
      fallbackTitle: 'Your chores today',
      fallbackBody: 'Bins, Dishes',
      data: {
        'copy': {
          'version': 1,
          'template': 'chores_today',
          'params': {'chore_names': 'Bins, Dishes', 'chore_count': '2'},
        },
      },
    );
    expect(result.title, 'Deine Aufgaben heute');
    expect(result.body, 'Bins, Dishes');
  });

  // Someone in two households got two identical "Your household had ..."
  // digests in every language but English: the copy did not name it.
  test('the weekly digest names its household in every supported locale', () {
    Map<String, dynamic> digest(Map<String, String> params) => {
          'copy': {
            'version': 1,
            'template': 'weekly_digest',
            'params': params,
          },
        };
    for (final l10n in <AppLocalizations>[
      AppLocalizationsEn(),
      AppLocalizationsDe(),
      AppLocalizationsEs(),
      AppLocalizationsFr(),
      AppLocalizationsNl(),
    ]) {
      final body = resolveNotificationText(
        l10n: l10n,
        fallbackTitle: 'server title',
        fallbackBody: 'server body',
        data: digest({'activity_count': '5', 'group_name': 'Flat 1'}),
      ).body;
      expect(body, contains('Flat 1'), reason: l10n.localeName);
      expect(body, contains('5'), reason: l10n.localeName);
    }
    expect(
        resolveNotificationText(
          l10n: AppLocalizationsDe(),
          fallbackTitle: '',
          fallbackBody: '',
          data: digest({'activity_count': '1', 'group_name': 'Flat 1'}),
        ).body,
        'Flat 1 hatte diese Woche 1 Aktivität');
    // An older server named no household: the digest still reads.
    expect(
        resolveNotificationText(
          l10n: AppLocalizationsDe(),
          fallbackTitle: '',
          fallbackBody: '',
          data: digest({'activity_count': '5'}),
        ).body,
        'Dein Haushalt hatte diese Woche 5 Aktivitäten');
  });

  test('a paused recurring expense says why, in the app language', () {
    final de = AppLocalizationsDe();
    final result = resolveNotificationText(
      l10n: de,
      fallbackTitle: 'server title',
      fallbackBody: 'server body',
      data: {
        'copy': {
          'version': 1,
          'template': 'recurring_expense_paused',
          'params': {'expense_name': 'Miete', 'reason': 'currency'},
        },
      },
    );
    expect(result.title, de.notificationRecurringExpensePausedTitle);
    expect(result.body, de.notificationRecurringExpensePausedCurrency('Miete'));
  });

  test('an overdue chore says overdue, in every supported locale', () {
    final locales = <AppLocalizations, String>{
      AppLocalizationsEn(): 'Chore overdue',
      AppLocalizationsDe(): 'Aufgabe überfällig',
      AppLocalizationsEs(): 'Tarea atrasada',
      AppLocalizationsFr(): 'Tâche en retard',
      AppLocalizationsNl(): 'Klusje te laat',
    };
    for (final entry in locales.entries) {
      final result = resolveNotificationText(
        l10n: entry.key,
        fallbackTitle: 'server title',
        fallbackBody: 'server body',
        data: {
          'copy': {
            'version': 1,
            'template': 'chore_overdue',
            'params': {'chore_name': 'Bins'},
          },
        },
      );
      expect(result.title, entry.value);
      expect(result.body, contains('Bins'));
    }
    // A verb, not an adjective agreeing with "tarea": the subject is the
    // chore's own name ("El baño").
    expect(
        resolveNotificationText(
          l10n: AppLocalizationsEs(),
          fallbackTitle: '',
          fallbackBody: '',
          data: {
            'copy': {
              'version': 1,
              'template': 'chore_overdue',
              'params': {'chore_name': 'El baño'},
            },
          },
        ).body,
        'El baño va con retraso');
  });

  test('renders structured expense copy in every supported locale', () {
    final locales = <AppLocalizations, String>{
      AppLocalizationsEn(): 'Expense added',
      AppLocalizationsDe(): 'Ausgabe hinzugefügt',
      AppLocalizationsEs(): 'Gasto añadido',
      AppLocalizationsFr(): 'Dépense ajoutée',
      AppLocalizationsNl(): 'Uitgave toegevoegd',
    };
    final data = {
      'copy': {
        'version': 1,
        'template': 'expense_created',
        'params': {
          'actor_name': 'Mina',
          'expense_name': 'Coffee',
          'group_name': 'Flatmates',
        },
      },
    };

    for (final entry in locales.entries) {
      final result = resolveNotificationText(
        l10n: entry.key,
        fallbackTitle: 'server title',
        fallbackBody: 'server body',
        data: data,
      );
      expect(result.title, entry.value);
      expect(result.body, contains('Mina'));
      expect(result.body, isNot('server body'));
    }
  });

  test('renders list reminder copy with open item count in every locale', () {
    Map<String, dynamic> data(int count) => {
          'copy': {
            'version': 1,
            'template': 'list_reminder',
            'params': {'list_name': 'Groceries', 'item_count': '$count'},
          },
        };

    final en = AppLocalizationsEn();
    expect(
      resolveNotificationText(
        l10n: en,
        fallbackTitle: 'server title',
        fallbackBody: 'server body',
        data: data(3),
      ).body,
      'Groceries · 3 items left',
    );
    expect(
      resolveNotificationText(
        l10n: en,
        fallbackTitle: 'server title',
        fallbackBody: 'server body',
        data: data(1),
      ).body,
      'Groceries · 1 item left',
    );
    expect(
      resolveNotificationText(
        l10n: en,
        fallbackTitle: 'server title',
        fallbackBody: 'server body',
        data: data(0),
      ).body,
      'Groceries',
    );

    for (final l10n in <AppLocalizations>[
      AppLocalizationsEn(),
      AppLocalizationsDe(),
      AppLocalizationsEs(),
      AppLocalizationsFr(),
      AppLocalizationsNl(),
    ]) {
      final result = resolveNotificationText(
        l10n: l10n,
        fallbackTitle: 'server title',
        fallbackBody: 'server body',
        data: data(2),
      );
      expect(result.title, isNot('server title'));
      expect(result.body, contains('Groceries'));
      expect(result.body, contains('2'));
    }
  });

  test('renders singular and plural list batches', () {
    final l10n = AppLocalizationsEn();
    Map<String, dynamic> data(int count) => {
          'copy': {
            'version': 1,
            'template': 'list_items_added',
            'params': {
              'actor_name': 'Mina',
              'item_count': '$count',
              'last_item_name': 'Milk',
              'list_name': 'Groceries',
              'group_name': 'Flatmates',
            },
          },
        };

    expect(
      resolveNotificationText(
        l10n: l10n,
        fallbackTitle: '',
        fallbackBody: '',
        data: data(1),
      ),
      isA<NotificationText>()
          .having((t) => t.title, 'title', 'Mina added to Groceries')
          .having((t) => t.body, 'body', 'Milk'),
    );
    expect(
      resolveNotificationText(
        l10n: l10n,
        fallbackTitle: '',
        fallbackBody: '',
        data: data(4),
      ).body,
      'Mina added 4 items to Groceries in Flatmates.',
    );
  });

  test('lists the digest item names when the server provides them', () {
    final l10n = AppLocalizationsEn();
    final data = {
      'copy': {
        'version': 1,
        'template': 'list_items_added',
        'params': {
          'actor_name': 'Mina',
          'item_count': '4',
          'last_item_name': 'Bread',
          'item_names': 'Milk, Eggs, Bread, …',
          'list_name': 'Groceries',
          'group_name': 'Flatmates',
        },
      },
    };

    expect(
      resolveNotificationText(
        l10n: l10n,
        fallbackTitle: '',
        fallbackBody: '',
        data: data,
      ).body,
      'Milk, Eggs, Bread, …',
    );
  });

  // A big household's hourly digest (plans/067): several people's additions
  // in one notification.
  test('a list digest from several people names the first and counts the rest',
      () {
    Map<String, dynamic> data(String others, {String? names}) => {
          'copy': {
            'version': 1,
            'template': 'list_items_added',
            'params': {
              'actor_name': 'Mina',
              'other_actors': others,
              'item_count': '9',
              'last_item_name': 'Rice',
              if (names != null) 'item_names': names,
              'list_name': 'Groceries',
              'group_name': 'Hall',
            },
          },
        };
    String body(AppLocalizations l10n, Map<String, dynamic> data) =>
        resolveNotificationText(
                l10n: l10n, fallbackTitle: '', fallbackBody: '', data: data)
            .body;

    expect(body(AppLocalizationsEn(), data('2')),
        'Mina and 2 others added 9 items to Groceries in Hall.');
    expect(body(AppLocalizationsEn(), data('1', names: 'Milk, Rice, …')),
        'Milk, Rice, …');
    expect(body(AppLocalizationsDe(), data('2')),
        'Mina und 2 weitere haben 9 Einträge zu Groceries in Hall hinzugefügt.');
  });

  test('renders meal plan and expense digests in every supported locale', () {
    final locales = <AppLocalizations>[
      AppLocalizationsEn(),
      AppLocalizationsDe(),
      AppLocalizationsEs(),
      AppLocalizationsFr(),
      AppLocalizationsNl(),
    ];
    final mealPlan = {
      'copy': {
        'version': 1,
        'template': 'meal_plan_changed_digest',
        'params': {
          'actor_name': 'Mina',
          'group_name': 'Flatmates',
          'change_count': '5',
          'item_names': 'Pasta, Curry, Tacos, …',
        },
      },
    };
    final expenses = {
      'copy': {
        'version': 1,
        'template': 'expenses_created_digest',
        'params': {
          'actor_name': 'Mina',
          'group_name': 'Flatmates',
          'expense_count': '3',
        },
      },
    };

    for (final l10n in locales) {
      final meals = resolveNotificationText(
        l10n: l10n,
        fallbackTitle: 'server title',
        fallbackBody: 'server body',
        data: mealPlan,
      );
      expect(meals.title, l10n.notificationMealPlanTitle);
      expect(meals.body, contains('5'));
      expect(meals.body, contains('Pasta, Curry, Tacos, …'));

      final money = resolveNotificationText(
        l10n: l10n,
        fallbackTitle: 'server title',
        fallbackBody: 'server body',
        data: expenses,
      );
      expect(money.title, l10n.notificationExpensesDigestTitle);
      expect(money.body, contains('Mina'));
      expect(money.body, contains('3'));
      expect(money.body, isNot(contains(':')));
    }
  });

  test('digest copy with a single change falls back to the server text', () {
    final result = resolveNotificationText(
      l10n: AppLocalizationsEn(),
      fallbackTitle: 'Meal plan updated',
      fallbackBody: 'Mina updated the meal plan in Flatmates.',
      data: {
        'copy': {
          'version': 1,
          'template': 'meal_plan_changed_digest',
          'params': {
            'actor_name': 'Mina',
            'group_name': 'Flatmates',
            'change_count': '1',
          },
        },
      },
    );
    expect(result.body, 'Mina updated the meal plan in Flatmates.');
  });

  test('supports string-encoded push copy and legacy fallback', () {
    final l10n = AppLocalizationsEn();
    final structured = resolveNotificationText(
      l10n: l10n,
      fallbackTitle: 'Reminder',
      fallbackBody: 'fallback',
      data: {
        'copy':
            '{"version":1,"template":"pinwall_reminder","params":{"content":"Take out recycling"}}',
      },
    );
    expect(structured.body, 'Take out recycling');

    final legacy = resolveNotificationText(
      l10n: l10n,
      fallbackTitle: 'Legacy title',
      fallbackBody: 'Legacy body',
      data: {'screen': 'householdHub'},
    );
    expect(legacy.title, 'Legacy title');
    expect(legacy.body, 'Legacy body');
  });

  // A note can be just a photo: its reminder still says something.
  test('a reminder on a photo-only note has a body', () {
    final result = resolveNotificationText(
      l10n: AppLocalizationsEn(),
      fallbackTitle: 'Reminder',
      fallbackBody: '',
      data: {
        'copy':
            '{"version":1,"template":"pinwall_reminder","params":{"content":""}}',
      },
    );
    expect(result.body.trim(), isNotEmpty);
  });

  // A payment to someone who has left goes to the admins to confirm.
  test('a settlement to a former member asks an admin, in the reader language',
      () {
    final result = resolveNotificationText(
      l10n: AppLocalizationsEn(),
      fallbackTitle: 'Settlement to confirm',
      fallbackBody: 'fallback',
      data: {
        'copy': {
          'version': 1,
          'template': 'settlement_counterparty_left',
          'params': {
            'actor_name': 'Mina',
            'other_name': 'Sam',
            'amount_minor': '3000',
            'currency': 'EUR',
            'amount': '€30.00',
            'group_name': 'Flat',
          },
        },
      },
    );
    expect(result.body, isNot('fallback'));
    expect(result.body, contains('Sam'));
    expect(result.body, contains('Mina'));
  });

  test('malformed or incomplete structured copy fails safely', () {
    final result = resolveNotificationText(
      l10n: AppLocalizationsEn(),
      fallbackTitle: 'Safe title',
      fallbackBody: 'Safe body',
      data: {
        'copy': {
          'version': 1,
          'template': 'expense_created',
          'params': {'actor_name': 'Mina'},
        },
      },
    );
    expect(result.title, 'Safe title');
    expect(result.body, 'Safe body');
  });

  test('settlement amounts are written as money in the reader\'s language', () {
    Map<String, dynamic> data(Map<String, String> amount) => {
          'copy': {
            'version': 1,
            'template': 'settlement_requested_paid_you',
            'params': {'actor_name': 'Jonas', 'group_name': 'Flat', ...amount},
          },
        };
    String title(AppLocalizations l10n, Map<String, String> amount) =>
        resolveNotificationText(
          l10n: l10n,
          fallbackTitle: 't',
          fallbackBody: 'b',
          data: data(amount),
        ).title.replaceAll('\u{a0}', ' ');

    // What servers sent before: the amount pre-formatted with its code.
    expect(
      title(AppLocalizationsEn(), {'amount': '20.00 EUR'}),
      contains('€20.00'),
    );
    expect(
      title(AppLocalizationsDe(), {'amount': '20.00 EUR'}),
      contains('20,00 €'),
    );
    // What servers send now: minor units and the code.
    expect(
      title(AppLocalizationsEn(), {
        'amount': '€20.00',
        'amount_minor': '2000',
        'currency': 'EUR',
      }),
      contains('€20.00'),
    );
    expect(
      title(AppLocalizationsDe(), {
        'amount': '€20.00',
        'amount_minor': '2000',
        'currency': 'EUR',
      }),
      contains('20,00 €'),
    );
    expect(
      title(AppLocalizationsEn(), {'amount': '20.00 EUR'}),
      isNot(contains('EUR')),
    );
  });
}
