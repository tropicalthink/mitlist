import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/chore_provider.dart';
import 'package:mitlist/providers/grocery_provider.dart';
import 'package:mitlist/providers/initial_sync_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/providers/outbox_provider.dart'
    show outboxCoordinatorProvider;
import 'package:mitlist/screens/calendar/calendar_screen.dart';
import 'package:mitlist/screens/chores/chores_screen.dart';
import 'package:mitlist/screens/home/household_hub_screen.dart';
import 'package:mitlist/screens/lists/list_detail_screen.dart';
import 'package:mitlist/screens/meal_plans/meal_plan_screen.dart';
import 'package:mitlist/screens/money/expenses_screen.dart';
import 'package:mitlist/screens/money/receipt_scan.dart';
import 'package:mitlist/services/api_client.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/services/prompt_budget.dart';
import 'package:mitlist/services/scan/bundled_grocery_suggestion_service.dart';
import 'package:mitlist/services/scan/grocery_suggestion_service.dart';
import 'package:mitlist/services/scan/receipt_parser.dart';
import 'package:mitlist/services/scan/scan_models.dart';
import 'package:mitlist/services/scan/static_embedding_service.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/sheets/expense_creation_sheet.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/storage/grocery_reference_database.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/moments/pieces/ink_check.dart';
import 'package:mitlist/widgets/intl_locale_scope.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_network.dart';
import '../support/fakes.dart';

/// Real app screens drawn over a seeded household, as PNGs for the website
/// (D-47): the screens, repositories and API client are the app's own; only
/// the server is the fake below. Runs only with SITE_SHOTS=1 and writes
/// `build/site_shots/<lang>/<name>-<light|dark>.png` at 390x844, pixel ratio 2.
/// The seed is dated around Wednesday 2026-12-16, so pin the clock, as on ada:
/// `SITE_SHOTS=1 LD_PRELOAD=.../libfaketime.so.1 FAKETIME='@2026-12-16 10:30:00'
/// FAKETIME_DONT_FAKE_MONOTONIC=1 flutter test test/zz_site_shots`.
final _on = Platform.environment['SITE_SHOTS'] == '1';
const _out = 'build/site_shots';

const _gid = '11111111-1111-1111-1111-111111111111';
const _lid = '22222222-2222-2222-2222-222222222222';
const _mia = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
const _jonas = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb';
const _sam = 'cccccccc-cccc-cccc-cccc-cccccccccccc';
const _people = [
  (_mia, 'Mia', 'Becker'),
  (_jonas, 'Jonas', 'Weber'),
  (_sam, 'Sam', 'Okafor'),
];

/// One language's household: what its people would have typed.
class _Words {
  const _Words({
    required this.household,
    required this.list,
    required this.items,
    required this.typed,
    required this.expenses,
    required this.receipt,
    required this.chores,
    required this.recipes,
    required this.note,
  });

  final String household;
  final String list;

  /// (name, amount, unit, checked)
  final List<(String, double, String, bool)> items;

  /// What is being typed in the list's add line.
  final String typed;

  /// Store (from the receipt), internet, pizza night, electricity, cleaning.
  final List<String> expenses;

  /// The receipt's lines, kept in the store expense's notes.
  final String receipt;

  /// Bins, bathroom, vacuum, plants.
  final List<String> chores;

  /// Monday to Saturday dinners.
  final List<String> recipes;
  final String note;
}

const _words = <String, _Words>{
  'en': _Words(
    household: 'Linden Street 12',
    list: 'Groceries',
    items: [
      ('Bananas', 6, '', false),
      ('Spinach', 1, '', false),
      ('Cherry tomatoes', 2, '', false),
      ('Spaghetti', 500, 'g', false),
      ('Eggs', 10, '', false),
      ('Greek yogurt', 1, '', false),
      ('Coffee beans', 1, '', false),
      ('Dish soap', 1, '', false),
      ('Bread', 1, '', true),
      ('Apples', 1, 'kg', true),
    ],
    typed: 'oat milk',
    expenses: [
      'Lidl',
      'Internet',
      'Pizza night',
      'Electricity',
      'Cleaning supplies'
    ],
    receipt: 'Bananas 1.29\nSpinach 1.99\nOat milk 2.38\nCoffee beans 8.99',
    chores: [
      'Take out the bins',
      'Clean the bathroom',
      'Vacuum the living room',
      'Water the plants'
    ],
    recipes: [
      'Lentil soup',
      'Spaghetti al pomodoro',
      'Chickpea curry',
      'Shakshuka',
      'Mushroom risotto',
      'Homemade pizza'
    ],
    note: 'Plumber comes Thursday at 9',
  ),
  'de': _Words(
    household: 'Lindenstraße 12',
    list: 'Einkauf',
    items: [
      ('Bananen', 6, '', false),
      ('Spinat', 1, '', false),
      ('Cherrytomaten', 2, '', false),
      ('Spaghetti', 500, 'g', false),
      ('Eier', 10, '', false),
      ('Joghurt', 1, '', false),
      ('Kaffeebohnen', 1, '', false),
      ('Spülmittel', 1, '', false),
      ('Brot', 1, '', true),
      ('Äpfel', 1, 'kg', true),
    ],
    typed: 'Hafermilch',
    expenses: ['Lidl', 'Internet', 'Pizzaabend', 'Strom', 'Putzmittel'],
    receipt: 'Bananen 1,29\nSpinat 1,99\nHafermilch 2,38\nKaffeebohnen 8,99',
    chores: [
      'Müll rausbringen',
      'Bad putzen',
      'Wohnzimmer saugen',
      'Pflanzen gießen'
    ],
    recipes: [
      'Linsensuppe',
      'Spaghetti al pomodoro',
      'Kichererbsen-Curry',
      'Shakshuka',
      'Pilzrisotto',
      'Pizza selbst gemacht'
    ],
    note: 'Klempner kommt Donnerstag um 9',
  ),
  'es': _Words(
    household: 'Calle del Tilo 12',
    list: 'Compra',
    items: [
      ('Plátanos', 6, '', false),
      ('Espinacas', 1, '', false),
      ('Tomates cherry', 2, '', false),
      ('Espaguetis', 500, 'g', false),
      ('Huevos', 10, '', false),
      ('Yogur griego', 1, '', false),
      ('Café en grano', 1, '', false),
      ('Lavavajillas', 1, '', false),
      ('Pan', 1, '', true),
      ('Manzanas', 1, 'kg', true),
    ],
    typed: 'leche de avena',
    expenses: [
      'Mercadona',
      'Internet',
      'Noche de pizza',
      'Luz',
      'Productos de limpieza'
    ],
    receipt:
        'Plátanos 1,29\nEspinacas 1,99\nLeche de avena 2,38\nCafé en grano 8,99',
    chores: [
      'Sacar la basura',
      'Limpiar el baño',
      'Aspirar el salón',
      'Regar las plantas'
    ],
    recipes: [
      'Sopa de lentejas',
      'Espaguetis al pomodoro',
      'Curry de garbanzos',
      'Shakshuka',
      'Risotto de setas',
      'Pizza casera'
    ],
    note: 'El fontanero viene el jueves a las 9',
  ),
  'fr': _Words(
    household: 'Rue des Tilleuls 12',
    list: 'Courses',
    items: [
      ('Bananes', 6, '', false),
      ('Épinards', 1, '', false),
      ('Tomates cerises', 2, '', false),
      ('Spaghetti', 500, 'g', false),
      ('Œufs', 10, '', false),
      ('Yaourt grec', 1, '', false),
      ('Café en grains', 1, '', false),
      ('Liquide vaisselle', 1, '', false),
      ('Pain', 1, '', true),
      ('Pommes', 1, 'kg', true),
    ],
    typed: "lait d'avoine",
    expenses: [
      'Carrefour',
      'Internet',
      'Soirée pizza',
      'Électricité',
      'Produits ménagers'
    ],
    receipt:
        "Bananes 1,29\nÉpinards 1,99\nLait d'avoine 2,38\nCafé en grains 8,99",
    chores: [
      'Sortir les poubelles',
      'Nettoyer la salle de bain',
      "Passer l'aspirateur",
      'Arroser les plantes'
    ],
    recipes: [
      'Soupe de lentilles',
      'Spaghetti al pomodoro',
      'Curry de pois chiches',
      'Chakchouka',
      'Risotto aux champignons',
      'Pizza maison'
    ],
    note: 'Le plombier passe jeudi à 9 h',
  ),
  'nl': _Words(
    household: 'Lindestraat 12',
    list: 'Boodschappen',
    items: [
      ('Bananen', 6, '', false),
      ('Spinazie', 1, '', false),
      ('Cherrytomaten', 2, '', false),
      ('Spaghetti', 500, 'g', false),
      ('Eieren', 10, '', false),
      ('Griekse yoghurt', 1, '', false),
      ('Koffiebonen', 1, '', false),
      ('Afwasmiddel', 1, '', false),
      ('Brood', 1, '', true),
      ('Appels', 1, 'kg', true),
    ],
    typed: 'havermelk',
    expenses: [
      'Albert Heijn',
      'Internet',
      'Pizza-avond',
      'Stroom',
      'Schoonmaakmiddelen'
    ],
    receipt: 'Bananen 1,29\nSpinazie 1,99\nHavermelk 2,38\nKoffiebonen 8,99',
    chores: [
      'Vuilnis buitenzetten',
      'Badkamer schoonmaken',
      'Woonkamer stofzuigen',
      'Planten water geven'
    ],
    recipes: [
      'Linzensoep',
      'Spaghetti al pomodoro',
      'Kikkererwtencurry',
      'Shakshuka',
      'Paddenstoelenrisotto',
      'Zelfgemaakte pizza'
    ],
    note: 'Loodgieter komt donderdag om 9 uur',
  ),
};

String _iso(DateTime t) => t.toUtc().toIso8601String();
String _id(String prefix, int n) =>
    '$prefix-0000-0000-0000-${n.toString().padLeft(12, '0')}';

/// The household's server: answers what the screens read and keeps list
/// items and chore turns as state, so an action shows what the server would
/// send back.
class _Site {
  _Site(this.w) {
    for (final (i, (name, quantity, unit, checked)) in w.items.indexed) {
      final id = _id('33333333', i + 1);
      items[id] = {
        'id': id,
        'list_id': _lid,
        'name': name,
        'quantity': quantity,
        'unit': unit,
        'checked': checked,
        'position': i,
        'added_by': _people[i % 3].$1,
        'created_at': _iso(day(-3)),
        'updated_at': _iso(day(-3)),
      };
    }
    // (chore, frequency, interval, turns from the current one, due in days)
    const plan = [
      (0, 'weekly', 1, [_mia, _jonas, _sam], 0),
      (1, 'weekly', 1, [_jonas, _sam, _mia], 2),
      (2, 'weekly', 1, [_sam, _mia, _jonas], 1),
      (3, 'daily', 3, [_mia, _sam, _jonas], 3),
    ];
    for (final (i, frequency, interval, order, due) in plan) {
      chores.add(_Chore(_id('55555555', i + 1), w.chores[i], frequency,
          interval, order, day(due)));
    }
  }

  final _Words w;
  final Map<String, Map<String, dynamic>> items = {};
  final List<_Chore> chores = [];
  int _seq = 0;

  static DateTime get today {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  static DateTime day(int offset, [int hour = 0]) =>
      DateTime(today.year, today.month, today.day + offset, hour);

  /// Monday of this week, plus [offset] days.
  static DateTime weekday(int offset, [int hour = 0]) =>
      day(offset - (today.weekday - 1), hour);

  static final created = DateTime.utc(2026, 9, 1);

  Map<String, dynamic> get group => {
        'id': _gid,
        'name': w.household,
        'member_count': 3,
        'currency': 'EUR',
        'created_at': _iso(created),
        'updated_at': _iso(created),
      };

  List<Map<String, dynamic>> get members => [
        for (final (i, (id, first, last)) in _people.indexed)
          {
            'user_id': id,
            'display_name': '$first $last',
            'role': i == 0 ? 'admin' : 'member',
          }
      ];

  Map<String, dynamic> get list => {
        'id': _lid,
        'group_id': _gid,
        'name': w.list,
        'type': 'shopping',
        'item_count': items.length,
        'item_preview': [for (final i in items.values) i['name']],
        'created_at': _iso(created),
        'updated_at': _iso(day(-1)),
      };

  // ---- Money -------------------------------------------------------------

  /// (description index, payer, cents, who shares it, day, category)
  static const _spend = [
    (0, _jonas, 5460, [_mia, _jonas, _sam], -1, 'groceries'),
    (2, _sam, 3240, [_mia, _sam], -2, 'dining'),
    (1, _mia, 3999, [_mia, _jonas, _sam], -3, 'utilities'),
    (4, _jonas, 1230, [_mia, _jonas, _sam], -4, 'household'),
    (3, _mia, 8400, [_mia, _jonas, _sam], -6, 'utilities'),
  ];

  List<Map<String, dynamic>> get expenses => [
        for (final (n, (desc, payer, cents, shared, d, category))
            in _spend.indexed)
          _expense(n, desc, payer, cents, shared, day(d, 18), category),
      ];

  Map<String, dynamic> _expense(int n, int desc, String payer, int cents,
      List<String> shared, DateTime date, String category) {
    final id = _id('44444444', n + 1);
    final share = cents ~/ shared.length;
    return {
      'id': id,
      'group_id': _gid,
      'payer_id': payer,
      'amount': cents,
      'description': w.expenses[desc],
      'category': category,
      'currency': 'EUR',
      'notes': desc == 0 ? w.receipt : '',
      'date': _iso(date),
      'created_at': _iso(date),
      'updated_at': _iso(date),
      'splits': [
        for (final (k, user) in shared.indexed)
          {
            'id': '$id-$k',
            'expense_id': id,
            'user_id': user,
            'amount': k == 0 ? cents - share * (shared.length - 1) : share,
            'is_settled': false,
            'created_at': _iso(date),
          }
      ],
    };
  }

  static String fullName(String id) {
    final p = _people.firstWhere((p) => p.$1 == id);
    return '${p.$2} ${p.$3}';
  }

  Map<String, dynamic> get summary {
    final paid = {for (final p in _people) p.$1: 0};
    final owed = {for (final p in _people) p.$1: 0};
    for (final e in expenses) {
      final payer = e['payer_id'] as String;
      paid[payer] = paid[payer]! + (e['amount'] as int);
      for (final s in (e['splits'] as List).cast<Map<String, dynamic>>()) {
        final user = s['user_id'] as String;
        owed[user] = owed[user]! + (s['amount'] as int);
      }
    }
    final net = {for (final p in _people) p.$1: paid[p.$1]! - owed[p.$1]!};
    final credit = {
      for (final e in net.entries)
        if (e.value > 0) e.key: e.value
    };
    final reimbursements = <Map<String, dynamic>>[];
    for (final debtor in net.entries.where((e) => e.value < 0)) {
      var left = -debtor.value;
      for (final creditor in credit.keys) {
        final pay = left < credit[creditor]! ? left : credit[creditor]!;
        if (pay <= 0) continue;
        credit[creditor] = credit[creditor]! - pay;
        left -= pay;
        reimbursements.add({
          'from_user_id': debtor.key,
          'from_display_name': fullName(debtor.key),
          'to_user_id': creditor,
          'to_display_name': fullName(creditor),
          'amount': pay,
        });
      }
    }
    return {
      'balances': [
        for (final p in _people)
          {
            'user_id': p.$1,
            'display_name': fullName(p.$1),
            'paid': paid[p.$1],
            'owed': owed[p.$1],
            'total': net[p.$1],
          }
      ],
      'reimbursements': reimbursements,
    };
  }

  // ---- Kitchen -----------------------------------------------------------

  static const _minutes = [40, 25, 35, 30, 45, 60];

  List<Map<String, dynamic>> get recipes => [
        for (final (i, title) in w.recipes.indexed)
          {
            'id': _id('66666666', i + 1),
            'title': title,
            'group_id': _gid,
            'user_id': _people[i % 3].$1,
            'visibility': 'household',
            'servings': 3,
            'total_time': _minutes[i],
            'created_at': _iso(created),
            'updated_at': _iso(created),
          }
      ];

  /// Dinners Monday to Saturday; who cooks rotates.
  List<Map<String, dynamic>> get mealPlans => [
        for (var i = 0; i < 6; i++)
          {
            'id': _id('88888888', i + 1),
            'group_id': _gid,
            'date': _iso(weekday(i, 12)),
            'slot': 'dinner',
            'recipe_id': _id('66666666', i + 1),
            'servings': 3,
            'cook_user_id': _people[i % 3].$1,
            'created_at': _iso(created),
            'updated_at': _iso(created),
          }
      ];

  // ---- Calendar ----------------------------------------------------------

  List<Map<String, dynamic>> get calendar => [
        for (final (i, plan) in mealPlans.indexed)
          {
            'id': 'meal_plan-${plan['id']}',
            'type': 'meal_plan',
            'title': w.recipes[i],
            'date': plan['date'],
            'group_id': _gid,
            'meal_plan': {
              'meal_plan_id': plan['id'],
              'slot': 'dinner',
              'recipe_id': plan['recipe_id'],
              'servings': 3,
              'cook_user_id': plan['cook_user_id'],
            },
          },
        for (final c in chores)
          {
            'id': 'chore-${c.assignmentId}',
            'type': 'chore',
            'title': c.name,
            'date': _iso(c.due),
            'group_id': _gid,
            'chore': {
              'chore_id': c.id,
              'assignment_id': c.assignmentId,
              'user_id': c.turn,
              'status': 'pending',
            },
          },
        for (final e in expenses.take(3))
          {
            'id': 'expense-${e['id']}',
            'type': 'expense',
            'title': e['description'],
            'date': e['date'],
            'group_id': _gid,
            'expense': {
              'expense_id': e['id'],
              'payer_id': e['payer_id'],
              'amount': e['amount'],
              'currency': 'EUR',
              'category': e['category'],
            },
          },
      ];

  // ---- Home --------------------------------------------------------------

  List<Map<String, dynamic>> get activities {
    Map<String, dynamic> a(
            int n, String who, String action, String title, DateTime at,
            {String? context}) =>
        {
          'id': _id('99999999', n),
          'group_id': _gid,
          'user_id': who,
          'user_name': fullName(who),
          'action': action,
          'entity_type': action.split('_').first,
          'entity_id': _id('99999999', n),
          'title': title,
          if (context != null) 'context': context,
          'created_at': _iso(at),
        };
    return [
      a(1, _jonas, 'list_item_added', w.items[6].$1, day(0, 8),
          context: w.list),
      a(2, _jonas, 'expense_created', w.expenses[0], day(-1, 18)),
      a(3, _sam, 'chore_completed', w.chores[2], day(-1, 11)),
      a(4, _sam, 'meal_plan_created', w.recipes[3], day(-2, 20)),
      a(5, _mia, 'recipe_added', w.recipes[4], day(-3, 19)),
    ];
  }

  Map<String, dynamic> get post => {
        'id': '77777777-7777-7777-7777-777777777777',
        'group_id': _gid,
        'user_id': _jonas,
        'content': w.note,
        'created_at': _iso(day(-1, 9)),
      };

  Map<String, dynamic> get home => {
        'group': group,
        'activities': activities,
        'pinwall_posts': [post],
        'today_meals': [
          for (final plan in mealPlans)
            if (DateTime.parse(plan['date'] as String).toLocal().day ==
                today.day)
              {
                'plan': plan,
                'recipe':
                    recipes.firstWhere((r) => r['id'] == plan['recipe_id']),
              }
        ],
      };

  // ---- Routes ------------------------------------------------------------

  late final Map<String, FakeRoute> routes = {
    'GET /auth/me': (_) => FakeReply.ok(_me.toJson()),
    'GET /groups': (_) => FakeReply.ok([group]),
    'GET /groups/$_gid': (_) => FakeReply.ok(group),
    'GET /groups/$_gid/members': (_) => FakeReply.ok(members),
    'GET /groups/$_gid/home': (_) => FakeReply.ok(home),
    'GET /activity': (_) => FakeReply.ok({'events': activities}),
    'GET /lists': (_) => FakeReply.ok([list]),
    'GET /lists/$_lid': (_) => FakeReply.ok(list),
    'GET /lists/$_lid/items': (_) => FakeReply.ok(items.values.toList()),
    'GET /lists/$_lid/item-photos': (_) => const FakeReply.ok([]),
    'POST /lists/ops': _ops,
    'GET /expenses': (_) => FakeReply.ok(expenses),
    'GET /finance/summary': (_) => FakeReply.ok(summary),
    'GET /finance/settlements': (_) => const FakeReply.ok([]),
    'GET /recurring-expenses': (_) => const FakeReply.ok([]),
    'GET /chores': (_) => FakeReply.ok([for (final c in chores) c.json]),
    'GET /chores/current': (_) =>
        FakeReply.ok([for (final c in chores) c.current]),
    for (final c in chores) ...{
      'POST /chores/${c.id}/complete': (_) {
        c.complete();
        return const FakeReply.ok({});
      },
      'GET /chores/${c.id}/details': (_) => FakeReply.ok({
            ...c.current,
            'stats': {'tracked_count': 12},
          }),
    },
    'GET /recipes': (_) => FakeReply.ok(recipes),
    for (final r in recipes) 'GET /recipes/${r['id']}': (_) => FakeReply.ok(r),
    'GET /recipes/tags': (_) => const FakeReply.ok([]),
    'GET /collections': (_) => const FakeReply.ok([]),
    'GET /meal-plans': (_) => FakeReply.ok(mealPlans),
    'GET /calendar': (_) => FakeReply.ok({'events': calendar}),
    'GET /pinwall/posts': (_) => FakeReply.ok([post]),
    'GET /pinwall/posts/${post['id']}/attachments': (_) =>
        const FakeReply.ok([]),
    'GET /notifications/unread-count': (_) => const FakeReply.ok({'count': 0}),
    'GET /calendar/external/connections': (_) => const FakeReply.ok([]),
    'GET /billing/status': (_) => const FakeReply(404),
  };

  /// POST /lists/ops: creates and updates items as the server does.
  FakeReply _ops(RequestOptions request) {
    final results = <Map<String, dynamic>>[];
    for (final raw in ((request.data as Map)['ops'] as List).cast<Map>()) {
      final op = raw.cast<String, dynamic>();
      final path = op['path'] as String;
      final args = (op['body'] as Map?)?.cast<String, dynamic>() ?? const {};
      final stamp = _iso(DateTime.now());
      if (op['method'] == 'POST' && path.endsWith('/items')) {
        final id = _id('3333aaaa', ++_seq);
        items[id] = {
          'id': id,
          'list_id': _lid,
          'quantity': 1,
          'unit': '',
          'checked': false,
          'position': items.length,
          ...args,
          'created_at': stamp,
          'updated_at': stamp,
        }..remove('expected_updated_at');
        results.add({'status': 201, 'body': items[id]});
        continue;
      }
      final id = path.split('/').last;
      if (op['method'] == 'PATCH' && items.containsKey(id)) {
        items[id] = {...items[id]!, ...args, 'updated_at': stamp}
          ..remove('expected_updated_at');
        results.add({'status': 200, 'body': items[id]});
        continue;
      }
      results.add({
        'status': 404,
        'body': {'error': 'not found'}
      });
    }
    return FakeReply.ok({'results': results});
  }
}

/// A rotating chore: whose turn it is, and the turn before.
class _Chore {
  _Chore(
      this.id, this.name, this.frequency, this.interval, this.order, this.due);

  final String id;
  final String name;
  final String frequency;
  final int interval;
  final List<String> order;
  DateTime due;
  int round = 0;
  Map<String, dynamic>? last;

  String get turn => order[round % order.length];
  String get next => order[(round + 1) % order.length];
  String get assignmentId => '$id-${round.toString().padLeft(2, '0')}';

  Map<String, dynamic> get json => {
        'id': id,
        'group_id': _gid,
        'name': name,
        'rotation_type': 'schedule',
        'frequency': frequency,
        'period_interval': interval,
        'assignment_type': 'round-robin',
        'assignment_config': order,
        'is_active': true,
        'created_at': _iso(_Site.created),
        'updated_at': _iso(_Site.created),
      };

  Map<String, dynamic> get _pending => {
        'id': assignmentId,
        'chore_id': id,
        'user_id': turn,
        'status': 'pending',
        'due_date': _iso(due),
        'assigned_at': _iso(due.subtract(const Duration(days: 7))),
      };

  Map<String, dynamic> get current {
    final days = due.difference(_Site.today).inDays;
    return {
      'chore': json,
      'pending_assignment': _pending,
      if (last != null) 'last_assignment': last,
      'due_status': days < 0
          ? 'overdue'
          : days == 0
              ? 'due_today'
              : days <= 2
                  ? 'due_soon'
                  : 'upcoming',
      'assigned_to_me': turn == _mia,
      'next_assignee_user_id': next,
    };
  }

  void complete() {
    last = {
      ..._pending,
      'status': 'completed',
      'completed_at': _iso(DateTime.now())
    };
    round++;
    due = due.add(Duration(days: frequency == 'weekly' ? 7 : interval));
  }
}

final _me = User(
  id: _mia,
  email: 'mia@example.com',
  firstName: 'Mia',
  lastName: 'Becker',
  isActive: true,
  isVerified: true,
  isGuest: false,
  createdAt: DateTime.utc(2026, 9, 1),
  updatedAt: DateTime.utc(2026, 9, 1),
);

class _Auth implements AuthService {
  @override
  User? get cachedMe => _me;

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<Never>.error(
      StateError('not in the shots: ${invocation.memberName}'));
}

class _NoSse extends SseService {
  final _c = StreamController<SseEvent>.broadcast();
  @override
  Future<void> connect(String groupId) async {}
  @override
  Stream<SseEvent> get events => _c.stream;
  @override
  void dispose() => _c.close();
}

/// A phone build ships no seed for typed names; the reference database
/// answers suggestions there.
class _NoBundled extends BundledGrocerySuggestionService {
  @override
  Future<List<GrocerySuggestion>> suggest(String query,
          {int limit = 8}) async =>
      const [];
}

// ---- The grocery brain: shipped reference database and embedder ----------

late final String _refPath;
late final StaticEmbeddingService _embedder;

void _installGroceryBrain() {
  final dir = Directory.systemTemp.createTempSync('site-shots-ref');
  _refPath = '${dir.path}/grocery_ref.sqlite';
  File(_refPath).writeAsBytesSync(gzip
      .decode(File('assets/grocery/grocery_ref.sqlite.gz').readAsBytesSync()));
  final vocab =
      jsonDecode(File('assets/grocery/embedder_vocab.json').readAsStringSync())
          as Map<String, dynamic>;
  final catalog =
      jsonDecode(File('assets/grocery/catalog_vectors.json').readAsStringSync())
          as Map<String, dynamic>;
  List<Float32List> dequantise(List rows, int dim, double scale) => [
        for (final row in rows)
          Float32List.fromList([
            for (var i = 0; i < dim; i++) ((row as List)[i] as num) * scale,
          ]),
      ];
  _embedder = StaticEmbeddingService()
    ..seedForTest(
      vocab: (vocab['vocab'] as List).cast<String>(),
      vocabVectors: dequantise(vocab['vectors_int8'] as List,
          vocab['dim'] as int, (vocab['scale'] as num).toDouble()),
      itemIds: (catalog['item_ids'] as List).cast<String>(),
      catalogVectors: dequantise(catalog['vectors_int8'] as List,
          catalog['dim'] as int, (catalog['scale'] as num).toDouble()),
    );
}

Future<void> _loadFonts() async {
  for (final (family, asset) in [
    ('Space Grotesk', 'assets/fonts/SpaceGrotesk.ttf'),
    ('Inter', 'assets/fonts/InterVariable.ttf'),
    ('JetBrains Mono', 'assets/fonts/JetBrainsMono.ttf'),
    ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ('Noto Emoji Items', 'assets/fonts/NotoEmoji-ItemIcons.ttf'),
  ]) {
    try {
      final loader = FontLoader(family)..addFont(rootBundle.load(asset));
      await loader.load();
    } catch (_) {}
  }
  // Emoji in people's own words are drawn by the phone's emoji font (item
  // pictures bring their own, above). A test has no system fonts, so load
  // Android's (run-shots.sh installs it).
  final emoji = File(_emojiFontPath);
  if (emoji.existsSync()) {
    final loader = FontLoader(_emojiFamily)
      ..addFont(emoji.readAsBytes().then(ByteData.sublistView));
    await loader.load();
  }
}

const _emojiFamily = 'Noto Color Emoji';
const _emojiFontPath = '/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf';

/// [theme] with the emoji font behind every text style, as a phone falls back
/// to its emoji font.
ThemeData _withEmoji(ThemeData theme) => theme.copyWith(
      textTheme: theme.textTheme.apply(fontFamilyFallback: [_emojiFamily]),
      primaryTextTheme:
          theme.primaryTextTheme.apply(fontFamilyFallback: [_emojiFamily]),
    );

// ---- One launch of the app ------------------------------------------------

final _shotKey = GlobalKey();

class _App {
  _App(this.lang, this.dark) : site = _Site(_words[lang]!) {
    net = FakeNetwork(routes: site.routes);
    reference = GroceryReferenceDatabase.open(_refPath);
    db.attachReference(reference);
  }

  final String lang;
  final bool dark;
  final _Site site;
  late final FakeNetwork net;
  late final GroceryReferenceDatabase reference;
  final db = AppDatabase(DatabaseConnection(NativeDatabase.memory(),
      closeStreamsSynchronously: true));
  final tokens = FakeTokenStore()
    ..save(accessToken: 'access', refreshToken: 'refresh');
  bool _closed = false;

  List<Override> get overrides => [
        appDatabaseProvider.overrideWithValue(db),
        connectivityServiceProvider
            .overrideWithValue(FakeConnectivityService()),
        dioProvider.overrideWith((ref) {
          final dio = createApiClient(ref, tokens)..httpClientAdapter = net;
          dio.interceptors.insert(
              0,
              InterceptorsWrapper(
                  onRequest: (options, handler) => _closed
                      ? handler.reject(DioException.requestCancelled(
                          requestOptions: options, reason: 'closed'))
                      : handler.next(options)));
          return dio;
        }),
        authStateProvider.overrideWith((ref) => true),
        authServiceProviderAsync.overrideWith((ref) async => _Auth()),
        sseServiceProvider.overrideWithValue(_NoSse()),
        grocerySeedProvider.overrideWith((ref) async {}),
        staticEmbeddingServiceProvider.overrideWithValue(_embedder),
        bundledGrocerySuggestionServiceProvider.overrideWithValue(_NoBundled()),
        // A returning person's visit: no promo, tour or permission ask on top.
        promptBudgetProvider.overrideWithValue(PromptBudget()..markFirstRun()),
      ];

  Future<void> open(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(390 * 2, 844 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    // A phone set to this language: the money fields read and write its
    // decimal mark.
    tester.platformDispatcher.localeTestValue = Locale(lang);
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    final router = GoRouter(
      initialLocation: '/',
      routes: [GoRoute(path: '/', builder: (_, __) => screen)],
    );
    await tester.pumpWidget(ProviderScope(
      overrides: overrides,
      child: RepaintBoundary(
        key: _shotKey,
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          locale: Locale(lang),
          theme: _withEmoji(MitlistTheme.light),
          darkTheme: _withEmoji(MitlistTheme.dark),
          themeMode: dark ? ThemeMode.dark : ThemeMode.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
          // As in the app (app.dart): dates and amounts in the app's language.
          builder: (_, child) => IntlLocaleScope(child: child!),
        ),
      ),
    ));
    // The launch's catch-up pull, as on a cold start of the app.
    unawaited(ProviderScope.containerOf(_shotKey.currentContext!)
        .read(initialSyncProvider.notifier)
        .start());
    await _settle(tester, 30);
  }

  Future<void> shoot(WidgetTester tester, String name) async {
    await _settle(tester, 5);
    final boundary =
        _shotKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      final dir = Directory('$_out/$lang')..createSync(recursive: true);
      File('${dir.path}/$name-${dark ? 'dark' : 'light'}.png')
          .writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  Future<void> close(WidgetTester tester) async {
    final unserved = {
      for (final r in net.requests)
        if (!site.routes.containsKey(r.path)) r.path
    };
    if (unserved.isNotEmpty) {
      debugPrint('site-shots: no route for ${unserved.join(', ')}');
    }
    _closed = true;
    await tester.pumpWidget(const SizedBox.shrink());
    for (var i = 0; i < 70; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    reference.close();
    await db.close();
  }
}

Future<void> _settle(WidgetTester tester, int frames) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// What the on-device OCR read from `samples/receipts/lidl_aurich_2019.jpg`.
List<OcrLine> _receiptLines() {
  final json = jsonDecode(
      File('test/fixtures/receipts/lidl_aurich_2019.ocr.json')
          .readAsStringSync()) as Map<String, dynamic>;
  return [
    for (final line in (json['lines'] as List).cast<Map<String, dynamic>>())
      OcrLine(
        text: line['text'] as String,
        confidence: (line['confidence'] as num?)?.toDouble(),
        bbox: () {
          final b = (line['bbox'] as List).cast<num>();
          return OcrBBox(b[0].toDouble(), b[1].toDouble(), b[2].toDouble(),
              b[3].toDouble());
        }(),
      ),
  ];
}

Finder _keyStartingWith(String prefix) => find.byWidgetPredicate((w) {
      final key = w.key;
      return key is ValueKey && '${key.value}'.startsWith(prefix);
    });

void main() {
  setUpAll(() async {
    if (!_on) return;
    _installGroceryBrain();
    await _loadFonts();
  });

  setUp(() {
    final shown = DateTime.now().millisecondsSinceEpoch;
    SharedPreferences.setMockInitialValues({
      'current_group_id': _gid,
      'chores_filter_me': false,
      'widget_promo_last_shown_at': shown,
      'calendar_tour_last_shown_at.$_mia': shown,
      'calendar_share_hint_dismissed': true,
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockStreamHandler(
      const EventChannel('dev.fluttercommunity.plus/connectivity_status'),
      MockStreamHandler.inline(onListen: (arguments, events) {}),
    );
  });

  for (final lang in _words.keys) {
    for (final dark in [false, true]) {
      final w = _words[lang]!;
      final tag = '$lang ${dark ? 'dark' : 'light'}';

      testWidgets('list $tag', skip: !_on, (tester) async {
        final app = _App(lang, dark);
        await app.open(tester, const ListDetailScreen(listId: _lid));
        await tester.enterText(
            find.byKey(const ValueKey('list-add-line')), w.typed);
        await _settle(tester, 15);
        expect(_keyStartingWith('suggestion-'), findsWidgets,
            reason: 'no suggestion for ${w.typed}');
        await app.shoot(tester, 'list-before');
        await tester.tap(_keyStartingWith('suggestion-').first);
        await _settle(tester, 15);
        await app.shoot(tester, 'list-after');
        await app.close(tester);
      });

      testWidgets('money $tag', skip: !_on, (tester) async {
        final app = _App(lang, dark);
        await app.open(tester, const ExpensesScreen());
        await app.shoot(tester, 'money');
        await app.close(tester);
      });

      testWidgets('money receipt $tag', skip: !_on, (tester) async {
        final app = _App(lang, dark);
        await app.open(tester, const ExpensesScreen());
        // What the receipt flow opens once the camera has read the photo: the
        // on-device OCR's recorded reading of a real Lidl receipt, parsed by
        // the app's own parser (scanReceiptToExpense without the camera).
        final reading =
            const ReceiptParser().parse(_receiptLines(), now: DateTime.now());
        final photo = XFile('../samples/receipts/lidl_aurich_2019.jpg');
        unawaited(ExpenseCreationSheet.show(
          tester.element(find.byType(ExpensesScreen)),
          initialDescription: reading.store,
          initialAmount: (reading.amountCents! / 100).toStringAsFixed(2),
          initialDate: receiptExpenseDate(reading.date, now: DateTime.now()),
          initialNotes: receiptNotes(reading),
          receiptImage: photo,
        ));
        for (var i = 0; i < 6; i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 300)));
          await _settle(tester, 5);
        }
        await app.shoot(tester, 'money-receipt');
        await app.close(tester);
      });

      testWidgets('chores $tag', skip: !_on, (tester) async {
        final app = _App(lang, dark);
        await app.open(tester, const ChoresScreen());
        await app.shoot(tester, 'chores-before');
        final row = find.ancestor(
            of: find.text(w.chores[0]), matching: find.byType(Row));
        await tester.tap(find
            .descendant(of: row.first, matching: find.byType(InkCheck))
            .first);
        // The row settles into "Done recently" and the toast names whose
        // turn it is now. Then the completion goes out (what backgrounding
        // the app does) and the screen's background refresh brings back the
        // turn the server passed on, so the chore is listed with its next
        // person while the toast is still up.
        await _settle(tester, 12);
        final container = ProviderScope.containerOf(_shotKey.currentContext!);
        unawaited(container
            .read(outboxCoordinatorProvider.future)
            .then((outbox) => outbox.flushSession(reason: 'site shots')));
        await _settle(tester, 5);
        unawaited(container
            .read(choreRepositoryProvider.future)
            .then((repo) => repo.refreshCurrentChores(_gid)));
        await _settle(tester, 8);
        await app.shoot(tester, 'chores-after');
        await app.close(tester);
      });

      testWidgets('calendar $tag', skip: !_on, (tester) async {
        final app = _App(lang, dark);
        await app.open(tester, const CalendarScreen());
        await app.shoot(tester, 'calendar');
        await app.close(tester);
      });

      testWidgets('meals $tag', skip: !_on, (tester) async {
        final app = _App(lang, dark);
        await app.open(tester, const MealPlanScreen(groupId: _gid));
        await app.shoot(tester, 'meals');
        await app.close(tester);
      });

      testWidgets('home $tag', skip: !_on, (tester) async {
        final app = _App(lang, dark);
        await app.open(tester, const HouseholdHubScreen());
        await app.shoot(tester, 'home');
        await app.close(tester);
      });
    }
  }
}
