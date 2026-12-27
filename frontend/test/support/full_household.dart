import 'package:mitlist/utils/cleaning_plan.dart' show cleaningDate;

import 'fake_network.dart';
import 'offline_app.dart';

/// The cleaning plan of a [FullHousehold] (plans/076).
enum Cleaning { unknown, offered, running }

/// A household in use: two people, several items, money both ways, chores
/// due and done, meals, notes and news, so a screen shows its rows and
/// controls rather than its empty state.
class FullHousehold extends HouseholdServer {
  FullHousehold() {
    for (final (i, (name, checked, quantity, unit)) in const [
      ('Vollkornbrot', false, 2, ''),
      ('Tomaten', false, 500, 'g'),
      ('Spülmaschinentabs', true, 1, ''),
    ].indexed) {
      final id = '33333333-3333-3333-3333-33333333333$i';
      items[id] = {
        ...items[Household.itemId]!,
        'id': id,
        'name': name,
        'checked': checked,
        'quantity': quantity,
        'unit': unit,
        'price_cents': i == 0 ? 349 : null,
        'position': i + 1,
      };
    }
  }

  static const settlementId = '88888888-8888-8888-8888-888888888888';
  static final _created = DateTime.utc(2026, 1, 1);
  static String _iso(DateTime t) => t.toUtc().toIso8601String();
  static DateTime get _now => DateTime.now();

  List<Map<String, dynamic>> get members => [
        for (final (id, name) in const [
          (Household.me, 'Mira Kaya'),
          (Household.sam, 'Sam Berg'),
        ])
          {
            'user_id': id,
            'display_name': name,
            'role': 'member',
            'first_joined_at': _iso(_created),
            'last_seen_at': _iso(_now),
            'can_remove': id == Household.sam,
          },
      ];

  Map<String, dynamic> get samsExpense => {
        ...expense,
        'id': '44444444-4444-4444-4444-444444444445',
        'payer_id': Household.sam,
        'description': 'Stromrechnung',
        'category': 'utilities',
        'amount': 8600,
        'splits': [
          for (final id in const [Household.me, Household.sam])
            {
              'id': 'split-$id',
              'expense_id': '44444444-4444-4444-4444-444444444445',
              'user_id': id,
              'amount': 4300,
              'created_at': _iso(_created),
            },
        ],
      };

  /// Whether its server keeps cleaning plans, and whether it has one.
  Cleaning cleaning = Cleaning.unknown;

  static String areaId(int i) => '55555555-5555-5555-5555-55555555560$i';

  /// The plan's areas as GET /chores/current tells them, two for each of the
  /// two who live there.
  List<Map<String, dynamic>> get areas {
    const names = ['Küche', 'Badezimmer oben', 'Böden', 'Wohnzimmer'];
    const who = [Household.me, Household.sam];
    final today = DateTime(_now.year, _now.month, _now.day);
    String day(int ahead) {
      final on = DateTime(today.year, today.month, today.day + ahead);
      return on.toIso8601String().substring(0, 10);
    }

    return [
      for (final (i, name) in names.indexed)
        {
          'chore': {
            ...chore,
            'id': areaId(i),
            'name': name,
            'cleaning_plan_id': planId,
          },
          'pending_assignment': {
            'id': 'cccccccc-cccc-cccc-cccc-cccccccccc0$i',
            'chore_id': areaId(i),
            'user_id': who[i % 2],
            'status': 'pending',
            'week_on': day(-2),
            'due_date': _iso(today.add(const Duration(days: 4))),
            'assigned_at': _iso(_created),
          },
          'due_status': 'later',
          'assigned_to_me': i.isEven,
          'subtasks': [
            for (final (j, title) in const ['Waschbecken', 'Boden'].indexed)
              {'id': '${areaId(i)}-$j', 'title': title, 'position': j},
          ],
          if (i == 0)
            'cleaning_plan': {
              'id': planId,
              'group_id': Household.groupId,
              'every_weeks': 1,
              'share': false,
              'everyone': true,
              'people': who,
              'next_no': 1,
              'week_on': day(-2),
              'swaps_on': day(5),
              'areas': [
                for (var a = 0; a < names.length; a++)
                  {
                    'id': areaId(a),
                    if (a == 1) ...{
                      'undone': true,
                      'left': ['${areaId(a)}-0'],
                    },
                  },
              ],
            },
        },
    ];
  }

  static const planId = '55555555-5555-5555-5555-555555555599';

  Map<String, dynamic> get samsChore => {
        'chore': {
          ...chore,
          'id': '55555555-5555-5555-5555-555555555556',
          'name': 'Bad putzen',
          'zone': 'Bad',
        },
        'pending_assignment': {
          'id': 'cccccccc-cccc-cccc-cccc-cccccccccccd',
          'chore_id': '55555555-5555-5555-5555-555555555556',
          'user_id': Household.sam,
          'status': 'pending',
          'due_date': _iso(_now.add(const Duration(days: 2))),
          'assigned_at': _iso(_created),
        },
        'due_status': 'upcoming',
        'assigned_to_me': false,
        'subtasks': const <dynamic>[],
        // Mira did Sam's turn and was thanked; the one before was Sam's.
        'marks': [
          {
            'id': 'dddddddd-dddd-dddd-dddd-dddddddddd01',
            'by': Household.sam,
            'on': cleaningDate(_now.subtract(const Duration(days: 9))),
          },
          {
            'id': 'dddddddd-dddd-dddd-dddd-dddddddddd02',
            'by': Household.me,
            'for': Household.sam,
            'on': cleaningDate(_now.subtract(const Duration(days: 2))),
            'thanks': [Household.sam],
          },
        ],
      };

  @override
  Map<String, dynamic> get recipe => {
        ...super.recipe,
        'user_id': Household.me,
        'description': 'Schnell gemacht.',
        'prep_time': 10,
        'cook_time': 30,
        'servings': 4,
        'tags': ['Suppe'],
      };

  List<Map<String, dynamic>> get ingredients => [
        for (final (i, (name, q, unit)) in const [
          ('Rote Linsen', 250, 'g'),
          ('Karotten', 3, ''),
        ].indexed)
          {
            'id': 'ing-$i',
            'recipe_id': Household.recipeId,
            'name': name,
            'quantity': q,
            'unit': unit,
            'raw_text': '$q $unit $name',
            'position': i,
          },
      ];

  List<Map<String, dynamic>> get steps => [
        for (final (i, text) in const [
          'Zwiebeln 5 Minuten anbraten.',
          'Linsen zugeben und 20 Minuten köcheln.',
        ].indexed)
          {
            'id': 'step-$i',
            'recipe_id': Household.recipeId,
            'description': text,
            'position': i,
          },
      ];

  List<Map<String, dynamic>> get meals => [
        for (final (i, day) in [0, 1].indexed)
          {
            'id': 'meal-$i',
            'group_id': Household.groupId,
            'date':
                _now.add(Duration(days: day)).toIso8601String().split('T')[0],
            'slot': 'dinner',
            'recipe_id': Household.recipeId,
            'servings': 2,
            'cook_user_id': i == 0 ? Household.me : null,
            'created_at': _iso(_created),
            'updated_at': _iso(_created),
          },
      ];

  List<Map<String, dynamic>> get notices => [
        for (final (i, (type, title, body)) in const [
          (
            'expense_created',
            'Neue Ausgabe',
            'Sam hat Stromrechnung hinzugefügt'
          ),
          ('chore_due', 'Heute fällig', 'Bad putzen'),
        ].indexed)
          {
            'id': 'notice-$i',
            'user_id': Household.me,
            'group_id': Household.groupId,
            'type': type,
            'title': title,
            'body': body,
            'is_read': i == 1,
            'created_at': _iso(_now.subtract(Duration(hours: i + 1))),
          },
      ];

  List<Map<String, dynamic>> get posts => [
        post,
        {
          ...post,
          'id': '77777777-7777-7777-7777-777777777778',
          'user_id': Household.sam,
          'content': 'Paket liegt beim Nachbarn',
          'pos_x': 320.0,
          'pos_y': 240.0,
        },
      ];

  @override
  Map<String, FakeRoute> routes() => {
        ...super.routes(),
        'GET /groups/${Household.groupId}/members': (_) =>
            FakeReply.ok(members),
        'GET /groups/${Household.groupId}/home': (_) => FakeReply.ok({
              'group': group,
              'activities': activity,
              'pinwall_posts': posts,
              'today_meals': const [],
            }),
        'GET /groups/${Household.groupId}/claims': (_) =>
            const FakeReply.ok({'claims': [], 'claimable': []}),
        'GET /activity': (_) => FakeReply.ok({'events': activity}),
        'GET /expenses': (_) => FakeReply.ok([expense, samsExpense]),
        'GET /finance/summary': (_) => const FakeReply.ok({
              'balances': [
                {
                  'user_id': Household.me,
                  'display_name': 'Mira Kaya',
                  'paid': 4200,
                  'owed': 6400,
                  'total': -2200,
                },
                {
                  'user_id': Household.sam,
                  'display_name': 'Sam Berg',
                  'paid': 8600,
                  'owed': 6400,
                  'total': 2200,
                },
              ],
              'reimbursements': [
                {
                  'from_user_id': Household.me,
                  'from_display_name': 'Mira Kaya',
                  'to_user_id': Household.sam,
                  'to_display_name': 'Sam Berg',
                  'amount': 2200,
                },
              ],
            }),
        'GET /finance/settlements': (_) => FakeReply.ok([
              for (final (id, status) in const [
                (settlementId, 'pending'),
                ('88888888-8888-8888-8888-888888888889', 'confirmed'),
              ])
                {
                  'id': id,
                  'group_id': Household.groupId,
                  'from_user_id': Household.sam,
                  'to_user_id': Household.me,
                  'amount': 1500,
                  'status': status,
                  'created_by': Household.sam,
                  'created_at': _iso(_now),
                },
            ]),
        'GET /chores/current': (_) => FakeReply.ok([
              currentChore,
              samsChore,
              if (cleaning == Cleaning.running) ...areas,
            ]),
        if (cleaning != Cleaning.unknown)
          'GET /oauth/providers': (_) => const FakeReply.ok({
                'chore_plan': true,
                'chore_note': true,
                'cleaning_plan': true,
              }),
        'GET /chores': (_) => FakeReply.ok([chore, samsChore['chore']]),
        'GET /recipes/${Household.recipeId}': (_) => FakeReply.ok(recipe),
        'GET /recipes/${Household.recipeId}/ingredients': (_) =>
            FakeReply.ok(ingredients),
        'GET /recipes/${Household.recipeId}/steps': (_) => FakeReply.ok(steps),
        'GET /meal-plans': (_) => FakeReply.ok(meals),
        'GET /pinwall/posts': (_) => FakeReply.ok(posts),
        'GET /notifications': (_) => FakeReply.ok(notices),
        'GET /notifications/preferences': (_) => const FakeReply.ok([
              {
                'id': 'prefs',
                'user_id': Household.me,
                'group_id': Household.groupId,
              },
            ]),
        'GET /recurring-expenses': (_) => const FakeReply.ok([]),
      };

  List<Map<String, dynamic>> get activity => [
        for (final (i, (type, title)) in const [
          ('list_item_added', 'Tomaten'),
          ('chore_completed', 'Bad putzen'),
        ].indexed)
          {
            'id': 'activity-$i',
            'type': type,
            'title': title,
            'group_id': Household.groupId,
            'user_id': Household.sam,
            'user_name': 'Sam Berg',
            'context': i == 0 ? Household.listName : null,
            'occurred_at': _iso(_now.subtract(Duration(hours: i + 1))),
            'created_at': _iso(_now.subtract(Duration(hours: i + 1))),
          },
      ];
}
