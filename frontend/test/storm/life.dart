import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart' show RequestOptions;
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/models/meal_plan_models.dart';
import 'package:mitlist/models/pinwall_models.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/chore_provider.dart';
import 'package:mitlist/providers/finance_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/household_live_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/providers/meal_plan_provider.dart';
import 'package:mitlist/providers/outbox_provider.dart';
import 'package:mitlist/providers/pinwall_provider.dart';
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/repositories/chore_repository.dart';
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/repositories/group_repository.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/repositories/meal_plan_repository.dart';
import 'package:mitlist/repositories/pinwall_repository.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/router.dart' show currentGroupIdProvider;
import 'package:mitlist/services/api_client.dart' show dioProvider;
import 'package:mitlist/storage/app_database.dart' show Conflict, OutboxOp;
import 'package:mitlist/utils/coalesced_refresh.dart';
import 'package:mitlist/utils/live_events.dart';
import 'package:uuid/uuid.dart';

import 'phone.dart';
import 'world.dart';

/// What a life is mostly made of.
enum Mix {
  /// A good network: only people, doing things at the same time.
  calm,

  /// No network for a while, requests and answers lost, the app killed.
  bad,

  /// The live stream cut, replayed, and too old to replay.
  live,
}

const _kinds = {
  'x': 'expense',
  'p': 'payment',
  'b': 'bill',
  'c': 'chore',
  'r': 'recipe',
  'm': 'meal',
  'k': 'cook',
  'n': 'note',
  'l': 'line',
  'h': 'household',
};

final _text = RegExp(r'^([a-z])(\d+) v(\d+)$');
final _texts = RegExp(r'\b([a-z])(\d+) v\d+\b');
final _uuid =
    RegExp(r'[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}');

/// Something a person made, as the life remembers it: what must be true of
/// it on the server once everything has been sent.
class Thing {
  Thing(this.tag, {this.v = 1}) : open = [v];
  final String tag;
  String get kind => _kinds[tag[0]]!;
  int get n => int.parse(tag.substring(1));

  /// The newest version anyone wrote.
  int v;

  /// The versions written since the server and the life last agreed.
  final List<int> open;

  /// The phones that changed it since.
  final Set<Phone> writers = {};
  bool gone = false;

  /// What became of it depends on an order nobody chose: two people
  /// answered it at once, the app died while it was written, its writer
  /// was removed. It may be there or not, in any version written.
  bool unsure = false;

  /// Who made it.
  String by = '';

  /// What it is of: a meal's recipe, a note's chore.
  final Map<String, String> links = {};

  String get text => '$tag v$v';
  int get cents => 1000 + 37 * n + 100 * v;
}

/// One row of a screen, or of a server's answer.
class Shown {
  Shown(this.kind, this.tag, this.v, this.id, this.sig,
      {this.links = const {}, this.torn = false});
  final String kind, tag, id, sig;
  final int v;
  final Map<String, String?> links;

  /// Its parts are of different versions.
  final bool torn;
}

class Person {
  Person(this.n, this.phone);
  final int n;
  final Phone phone;
  String get name => const ['Ada', 'Ben', 'Cleo', 'Dov', 'Efe', 'Fay'][n % 6];
  String id = '';

  /// Lives in the household, as the server has it.
  bool member = false;

  /// The app is open on their phone, signed in, in the household.
  Seat? seat;
}

class Refusal {
  Refusal(this.run, this.what, this.sent, this.status, this.said);
  final AppRun run;
  final String what, sent, said;
  final int status;
}

/// A person with the app open.
class Seat {
  Seat(this.life, this.person, this.run);
  final Life life;
  final Person person;
  final AppRun run;
  late final FinanceRepository money;
  late final ChoreRepository chores;
  late final RecipeRepository recipes;
  late final MealPlanRepository meals;
  late final PinwallRepository board;
  late final GroupRepository homes;
  late final ListRepository lists;

  String get g => life.g;
  String get me => person.id;

  /// What the app does when it is opened on the household: every tab is
  /// read once, and from then on only what the live stream says is read
  /// again, by what reads it in the app.
  Future<bool> open() async =>
      await run.does('opening the household', () async {
        final app = run.app;
        await app.read(currentGroupIdProvider.notifier).set(g);
        money = await app.read(financeRepositoryProvider.future);
        chores = await app.read(choreRepositoryProvider.future);
        recipes = await app.read(recipeRepositoryProvider.future);
        meals = await app.read(mealPlanRepositoryProvider.future);
        board = await app.read(pinwallRepositoryProvider.future);
        homes = await app.read(groupRepositoryProvider.future);
        lists = await app.read(listRepositoryProvider.future);
        final sse = app.read(sseServiceProvider);
        // The tab bar: chores and money, whichever tab is open.
        app.listen(householdLiveProvider(g), (_, __) {});
        app.listen(householdCooksProvider(g), (_, __) {});
        // Home's notes.
        board.attachSse(sse, g);
        // Home and the lists tab: the household's lists and their lines.
        lists.attachSse(sse, g);
        // Kitchen, the meal plan, the repeating expenses and the
        // household's name are read again by their screens, on the events
        // each names (utils/live_events.dart).
        final again = CoalescedRefresh<String>(_read);
        sse.events.listen((event) {
          if (event.groupId != g) return;
          if (Life._wireAll) {
            life.note('    ${run.label} hears ${event.type}');
          }
          if (event.changesRecipes) again.schedule('recipes');
          if (event.changesMeals) again.schedule('meals');
          if (event.changesRepeating) again.schedule('bills');
          if (event.type == 'group:updated' || event.isResync) {
            again.schedule('household');
          }
        });
        for (final tab in const [
          'money', 'bills', 'chores', 'recipes', 'meals', 'notes', //
          'household', 'list',
        ]) {
          unawaited(_read(tab));
        }
        return true;
      }) ??
      false;

  Future<void> _read(String what) async {
    try {
      switch (what) {
        case 'money':
          await money.refreshGroup(g);
          await money.loadSettlements(g);
        case 'bills':
          await money.loadRecurringExpenses(g);
        case 'chores':
          await chores.refreshCurrentChores(g);
        case 'recipes':
          await recipes.loadRecipesPage(groupId: g);
        case 'meals':
          await meals.load(g, from: life.day(0), to: life.day(Life.days - 1));
        case 'notes':
          await board.refreshPosts(g);
        case 'household':
          await homes.refreshGroups();
        case 'list':
          await lists.refreshLists(g);
          await lists.refreshItems(life.listId);
      }
    } catch (_) {
      // No network: what is saved stays.
    }
  }

  Future<List<Expense>> get expenses async =>
      await run.does(
          'reading expenses', () => money.getExpensesByGroupOnce(g)) ??
      const [];
  Future<List<Settlement>> get payments async =>
      await run.does('reading payments', () => money.getSettlementsOnce(g)) ??
      const [];
  Future<List<RecurringExpense>> get bills async =>
      await run.does('reading repeating expenses',
          () => money.getRecurringExpensesOnce(g)) ??
      const [];
  Future<List<CurrentChore>> get current async =>
      await run.does('reading chores', () => chores.getCurrentChoresOnce(g)) ??
      const [];
  Future<List<Recipe>> get kitchen async =>
      (await run.does(
              'reading recipes', () => recipes.cachedRecipesPage(groupId: g)))
          ?.recipes ??
      const [];
  Future<List<MealPlan>> get planned async =>
      await run.does(
          'reading meals',
          () => meals.getCached(g,
              from: life.day(0), to: life.day(Life.days - 1))) ??
      const [];
  Future<List<RecipeCook>> get cooked async =>
      (await run.does('reading cooks',
              () => run.app.read(householdCooksProvider(g).future)))
          ?.cooks ??
      const [];
  Future<List<PinwallPost>> get notes async =>
      await run.does('reading notes', () => board.getPostsOnce(g)) ?? const [];

  /// What the screens show now.
  Future<List<ListItem>> get lines async =>
      await run.does(
          'reading the list', () => lists.getItemsByListOnce(life.listId)) ??
      const [];

  Future<List<Shown>> shown() async {
    final l = life;
    final summary =
        await run.does('reading balances', () => money.getSummaryOnce(g));
    final home =
        await run.does('reading the household', () => homes.getCachedGroup(g));
    final turns = await current, dinners = await planned;
    final held = {
      for (final c in turns) c.chore.id,
      for (final m in dinners) m.id,
    };
    return [
      for (final e in await expenses) l.ofExpense(e),
      if (summary != null) ...l.ofSummary(summary),
      for (final p in await payments) l.ofPayment(p),
      for (final b in await bills) l.ofBill(b),
      for (final c in turns) l.ofChore(c),
      for (final r in await kitchen) l.ofRecipe(r),
      for (final m in dinners) l.ofMeal(m),
      for (final c in await cooked) l.ofCook(c, held),
      for (final n in await notes) l.ofNote(n),
      for (final i in await lines) l.ofLine(i, held),
      if (home != null) l.ofHome(home),
    ].whereType<Shown>().toList();
  }
}

/// One made-up household, from its first day until the last quiet moment.
class Life implements Surroundings {
  Life(this.world, this.seed, this.mix, {this.rounds = 3, this.steps = 14})
      : plan = Random(seed),
        timing = Random(seed ^ 0x5bd1e995);

  @override
  final World world;
  final int seed;
  final Mix mix;
  final int rounds, steps;

  /// What happens.
  final Random plan;
  @override
  final Random timing;

  /// The days meals are planned on.
  static const days = 28;

  final List<String> story = [];
  final List<String> faults = [];
  final List<Person> people = [];
  final Map<String, Thing> things = {};
  final Map<String, String> _tagOfId = {};
  final List<Refusal> _refusals = [];
  int _made = 0;
  String g = '';
  final DateTime _today = () {
    final now = DateTime.now();
    return DateTime.utc(now.year, now.month, now.day);
  }();

  @override
  void note(String line) => story.add(line);
  @override
  void wrong(String what) {
    story.add('  !! $what');
    faults.add(what);
  }

  // ---------------------------------------------------------------- rows

  String day(int n) =>
      _today.add(Duration(days: n)).toIso8601String().substring(0, 10);
  String who(String? id) {
    if (id == null) return '-';
    for (final p in people) {
      if (p.id == id) return p.name;
    }
    return id;
  }

  String? _id(String? id) => id == null ? null : (_tagOfId[id] ?? id);

  Shown? _named(String kind, String text, String id, String rest,
      {Map<String, String?> links = const {}, int? cents}) {
    final m = _text.firstMatch(text);
    if (m == null || _kinds[m[1]] != kind) return null;
    final tag = '${m[1]}${m[2]}';
    final v = int.parse(m[3]!);
    return Shown(kind, tag, v, id, '$id "$text" $rest',
        links: links,
        torn: cents != null && cents != 1000 + 37 * int.parse(m[2]!) + 100 * v);
  }

  Shown? ofExpense(Expense e) {
    final splits = [
      for (final s in e.splits ?? const <Split>[])
        '${who(s.userId)} ${s.amount}'
    ]..sort();
    return _named('expense', e.description, e.id,
        '${e.amount} paid by ${who(e.payerId)}, split ${splits.join(', ')}',
        cents: e.amount);
  }

  List<Shown> ofSummary(FinanceSummary s) => [
        for (final b in s.balances)
          Shown('balance', who(b.userId), 0, b.userId,
              '${who(b.userId)} paid ${b.paid} owes ${b.owed}: ${b.total}'),
      ];

  Shown? ofPayment(Settlement p) => Shown(
      'payment',
      'p${p.amount - 5000}',
      p.status.index,
      p.id,
      '${p.id} ${p.amount} from ${who(p.fromUserId)} to '
          '${who(p.toUserId)} ${p.status.name}');

  Shown? ofBill(RecurringExpense b) => _named('bill', b.description, b.id,
      '${b.amount} paid by ${who(b.payerId)} ${b.frequency}',
      cents: b.amount);

  String _turn(ChoreAssignment? a) =>
      a == null ? '-' : '${a.id} ${who(a.userId)} ${a.status}';

  Shown? ofChore(CurrentChore c) => _named('chore', c.chore.name, c.chore.id,
      'turn ${_turn(c.pendingAssignment)}, last ${_turn(c.lastAssignment)}');

  Shown? ofRecipe(Recipe r) =>
      _named('recipe', r.title, r.id, 'serves ${r.servings}');

  int _dayOf(DateTime date) =>
      DateTime.utc(date.year, date.month, date.day).difference(_today).inDays;

  Shown? ofMeal(MealPlan m) {
    final at = _dayOf(m.date);
    final entry = m.entry;
    final recipe = switch (entry) {
      RecipeMeal(:final recipeId) => recipeId,
      Leftovers(:final recipeId) => recipeId,
      EatingOut() => null,
    };
    return Shown(
        'meal',
        'm$at',
        m.servings,
        m.id,
        '${m.id} day $at ${m.slot} ${entry.runtimeType} ${_id(recipe)} '
            'for ${m.servings}',
        links: {'recipe': recipe});
  }

  Shown? ofCook(RecipeCook c, Set<String> held) => Shown(
      'cook',
      _tagOfId[c.id] ?? '?${c.id}',
      1,
      c.id,
      '${c.id} of ${_id(c.recipeId)} planned ${_id(_there(c.mealPlanId, held))} '
          'for ${c.servings}',
      links: {'recipe': c.recipeId, 'meal': c.mealPlanId});

  Shown? ofNote(PinwallPost n) => _named(
      'note',
      n.content,
      n.id,
      'at ${n.posX?.toStringAsFixed(3)} ${n.posY?.toStringAsFixed(3)} '
          '${n.color} ${n.linkedEntityType} ${_id(n.linkedEntityId)}',
      links: {'link': n.linkedEntityId});

  /// What a line is for (or which dinner a cook was of), while that is
  /// there. When a dinner or chore is deleted the server lets the link go
  /// without a word to the open apps, which keep it: it leads nowhere and
  /// shows nowhere (what is asked is "the lines of this dinner", never "the
  /// dinner of this line"), so a link to something the same screens no
  /// longer hold counts as none. A receipt is different: the line says
  /// "Ticked by the receipt", and must stop when it is deleted.
  static String? _there(String? id, Set<String> held) =>
      held.contains(id) ? id : null;

  /// A line of the shopping list, and what it is for.
  Shown? ofLine(ListItem i, Set<String> held) => _named(
          'line',
          i.name,
          i.id,
          '${i.checked ? 'ticked' : 'open'} for the meal ${_id(_there(i.forMealPlanId, held))}, '
              'the chore ${_id(_there(i.forChoreId, held))}, by the receipt '
              '${_id(i.tickedByExpenseId)}',
          links: {
            'meal': i.forMealPlanId,
            'chore': i.forChoreId,
            'receipt': i.tickedByExpenseId,
          });

  Shown? ofHome(Group h) => _named('household', h.name, h.id, h.currency);

  // ----------------------------------------------------------- the server

  Future<Answer> ask(Person p, String method, String path,
      {Object? body}) async {
    for (var tries = 0;; tries++) {
      final answer = await world.ask(method, path,
          token: await p.phone.tokens.getAccessToken(), body: body, node: p.n);
      if (answer.status != 401 || tries > 0) return answer;
      // Its token ran out: the app gets itself a new one.
      await p.phone.run.does('refreshing the session',
          () => p.phone.run.app.read(dioProvider).get<Object?>('/auth/me'),
          mayFail: true);
    }
  }

  /// What the server tells [p], read past the app.
  Future<List<Shown>> held(Person p) async {
    Future<Answer> get(String path) async {
      final answer = await ask(p, 'GET', path);
      if (!answer.ok) throw StateError('GET $path as ${p.name}: $answer');
      return answer;
    }

    Future<List<Map<String, dynamic>>> rows(String path) async =>
        (await get(path)).rows;

    final at = 'group_id=$g';
    final turns = [
      for (final c in await rows('/chores/current?$at'))
        CurrentChore.fromJson(c)
    ];
    final dinners = [
      for (final m in await rows('/meal-plans?$at&from=${day(0)}'
          '&to=${day(days - 1)}&include=entries'))
        MealPlan.fromJson(m)
    ];
    final there = {
      for (final c in turns) c.chore.id,
      for (final m in dinners) m.id,
    };
    return [
      for (final e in await rows('/expenses?$at&limit=100'))
        ofExpense(Expense.fromJson(e)),
      ...ofSummary(
          FinanceSummary.fromJson((await get('/finance/summary?$at')).map)),
      for (final s in await rows('/finance/settlements?$at&limit=100'))
        ofPayment(Settlement.fromJson(s)),
      for (final b in await rows('/recurring-expenses?$at&limit=100'))
        ofBill(RecurringExpense.fromJson(b)),
      for (final c in turns) ofChore(c),
      for (final r in await rows('/recipes?$at&limit=100'))
        ofRecipe(Recipe.fromJson(r)),
      for (final m in dinners) ofMeal(m),
      for (final c in await rows('/recipes/cooks?$at'))
        ofCook(RecipeCook.fromJson(c), there),
      for (final n in await rows('/pinwall/posts?$at&limit=100'))
        ofNote(PinwallPost.fromJson(n)),
      for (final i in await rows('/lists/$listId/items?limit=500'))
        ofLine(ListItem.fromJson(i), there),
      ofHome(Group.fromJson((await get('/groups/$g')).map)),
    ].whereType<Shown>().toList();
  }

  @override
  void heard(AppRun run, RequestOptions options, List<Uint8List>? body,
      int status, Uint8List answer) {
    final path = options.uri.path.replaceFirst('/api/v1', '');
    final sent = body == null
        ? ''
        : utf8.decode([for (final b in body) ...b], allowMalformed: true);
    final what = '${options.method} $path';
    String said() => utf8.decode(answer, allowMalformed: true);
    if (path.contains('local-') ||
        options.uri.query.contains('local-') ||
        sent.contains('"local-')) {
      wrong('${run.label} sent the server an id only it knows: $what '
          '${options.uri.query} $sent');
    }
    // An id the server never gave out, where the request names something:
    // a recipe, meal, expense or chore made on the phone and not sent yet.
    for (final id in [
      ..._uuid.allMatches(path).map((m) => m[0]!),
      if (sent.isNotEmpty && path != '/reads') ..._idsIn(_json(sent)),
    ]) {
      if (!_given.contains(id)) {
        wrong('${run.label} named something by an id the server never gave '
            'out ($id): $what $sent');
      }
    }
    if (_wireAll) {
      final asked = path == '/reads'
          ? RegExp(r'"path":"([^"]+)"')
              .allMatches(sent)
              .map((m) => m[1])
              .join(' ')
          : '';
      if (options.method == 'GET' || path == '/reads') {
        note('    ${run.label} < $what $asked -> $status');
      }
    }
    if (_wire && options.method != 'GET' && path != '/reads') {
      note('    ${run.label} > $what $sent -> $status '
          '${said().length > 300 ? said().substring(0, 300) : said()}');
    }
    if (status >= 500 && status != 503) {
      wrong('the server answered $status to $what: ${said()}');
    } else if (status >= 400 &&
        options.method != 'GET' &&
        path != '/reads' &&
        !const {401, 408, 429, 503}.contains(status)) {
      note('  ${run.label}: $what was refused, $status ${said()}');
      _refusals.add(Refusal(run, what, sent, status, said()));
    }
    if (status < 300 && answer.isNotEmpty && answer.length < 400000) {
      final text = said();
      _given.addAll(_uuid.allMatches(text).map((m) => m[0]!));
      try {
        _learn(jsonDecode(text));
      } catch (_) {}
    }
  }

  /// APP_STORM_WIRE=1 writes every change a phone sends into the story.
  static final _wireAll = Platform.environment['APP_STORM_WIRE'] == '2';
  static final _wire =
      _wireAll || Platform.environment['APP_STORM_WIRE'] == '1';

  /// Every id a server's answer held.
  final Set<String> _given = {};

  static Object? _json(String text) {
    try {
      return jsonDecode(text);
    } catch (_) {
      return null;
    }
  }

  /// The ids [json] names other things by: the values of its `…_id` and
  /// `…_ids` fields. Its own `id` is the phone's to choose.
  static Iterable<String> _idsIn(Object? json) sync* {
    if (json is List) {
      for (final part in json) {
        yield* _idsIn(part);
      }
    } else if (json is Map) {
      for (final MapEntry(:key, :value) in json.entries) {
        final names =
            key is String && (key.endsWith('_id') || key.endsWith('_ids'));
        if (names && value is String && _uuid.hasMatch(value)) {
          yield value;
        } else if (names && value is List) {
          yield* value.whereType<String>().where(_uuid.hasMatch);
        } else {
          yield* _idsIn(value);
        }
      }
    }
  }

  /// Remembers which id is which thing, from whatever a server says.
  void _learn(Object? json) {
    if (json is List) {
      json.forEach(_learn);
    } else if (json is Map) {
      final id = json['id'];
      if (id is String) {
        for (final field in const ['description', 'name', 'title', 'content']) {
          final text = json[field];
          final m = text is String ? _text.firstMatch(text) : null;
          if (m != null) _tagOfId[id] = '${m[1]}${m[2]}';
        }
        final amount = json['amount'];
        if (json.containsKey('from_user_id') && amount is int) {
          _tagOfId[id] = 'p${amount - 5000}';
        }
        final date = json['date'];
        if (json.containsKey('slot') && date is String && date.length >= 10) {
          _tagOfId[id] = 'm${_dayOf(DateTime.parse(date.substring(0, 10)))}';
        }
      }
      json.values.forEach(_learn);
    }
  }

  // ------------------------------------------------------------ the model

  T pick<T>(List<T> of) => of[plan.nextInt(of.length)];
  List<Person> get living => [
        for (final p in people)
          if (p.member) p
      ];
  List<String> get livingIds => [for (final p in living) p.id];
  List<Seat> get seats => [
        for (final p in people)
          if (p.seat case final seat? when seat.run.alive) seat
      ];
  int count(String kind) =>
      things.values.where((t) => t.kind == kind && !t.gone).length;

  final List<Thing> _touched = [];

  Thing born(String letter, Seat by, {int? n, int v = 1}) {
    final thing = Thing('$letter${n ?? ++_made}', v: v);
    things[thing.tag] = thing..by = by.me;
    _touch(thing, by);
    return thing;
  }

  void _touch(Thing thing, Seat by) {
    thing.writers.add(by.person.phone);
    _touched.add(thing);
  }

  /// [by] wrote a new version of [thing].
  void wrote(Thing thing, Seat by, {int? v}) {
    thing.v = v ?? thing.v + 1;
    thing.open.add(thing.v);
    _touch(thing, by);
  }

  /// [by] did something to [thing] whose outcome depends on who was first.
  void turned(Thing thing, Seat by) {
    if (thing.writers.any((w) => w != by.person.phone)) thing.unsure = true;
    _touch(thing, by);
  }

  void ended(Thing thing, Seat by) {
    thing.gone = true;
    _touch(thing, by);
    // What was of it may go with it, or stay without it.
    for (final other in things.values) {
      if (other.links.containsValue(thing.tag)) other.unsure = true;
    }
  }

  Thing? named(String text) {
    final m = _text.firstMatch(text);
    final thing = m == null ? null : things['${m[1]}${m[2]}'];
    return thing == null || thing.gone ? null : thing;
  }

  Thing? known(String id) {
    final thing = things[_tagOfId[id]];
    return thing == null || thing.gone ? null : thing;
  }

  void say(Seat s, String what) =>
      note('${s.person.name} (${s.run.label}) $what');

  // ---------------------------------------------------------------- steps

  late final List<(int, Future<bool> Function(Seat))> _steps = [
    (6, _addExpense),
    (4, _editExpense),
    (2, _deleteExpense),
    (3, _pay),
    (3, _answerPayment),
    (1, _cancelPayment),
    (2, _addBill),
    (1, _editBill),
    (1, _deleteBill),
    (3, _addChore),
    (2, _renameChore),
    (3, _turnChore),
    (1, _deleteChore),
    (3, _addRecipe),
    (1, _renameRecipe),
    (1, _deleteRecipe),
    (4, _planMeal),
    (1, _changeMeal),
    (1, _dropMeal),
    (3, _cook),
    (1, _uncook),
    (3, _addNote),
    (2, _editNote),
    (1, _moveNote),
    (1, _dropNote),
    (3, _addLine),
    (2, _receiptTick),
    (1, _renameHome),
    (5, _leaveScreen),
  ];

  Future<List<Expense>> _expenses(Seat s) async => [
        for (final e in await s.expenses)
          if (named(e.description) != null) e
      ];

  Future<bool> _addExpense(Seat s) async {
    if (count('expense') >= 30) return false;
    final t = born('x', s);
    final payer = pick(livingIds);
    say(s, 'adds the expense ${t.text}, paid by ${who(payer)}');
    await s.run.does(
        'adding an expense',
        () => s.money.createExpenseOfflineFirst(CreateExpenseRequest(
            groupId: g,
            payerId: payer,
            amount: t.cents,
            baseAmount: t.cents,
            description: t.text,
            currency: 'EUR',
            date: DateTime.now().toUtc(),
            splitUserIds: livingIds)));
    return true;
  }

  Future<bool> _editExpense(Seat s) async {
    final rows = await _expenses(s);
    if (rows.isEmpty) return false;
    final e = pick(rows), t = named(e.description)!;
    wrote(t, s);
    say(s, 'changes the expense "${e.description}" to ${t.text}');
    await s.run.does(
        'changing an expense',
        () => s.money.updateExpenseOfflineFirst(
            e.id,
            UpdateExpenseRequest(
                description: t.text, amount: t.cents, baseAmount: t.cents)));
    return true;
  }

  Future<bool> _deleteExpense(Seat s) async {
    final rows = await _expenses(s);
    if (rows.isEmpty) return false;
    final e = pick(rows);
    ended(named(e.description)!, s);
    say(s, 'deletes the expense "${e.description}"');
    await s.run.does(
        'deleting an expense', () => s.money.deleteExpenseOfflineFirst(e.id));
    return true;
  }

  Future<bool> _pay(Seat s) async {
    final others = [
      for (final id in livingIds)
        if (id != s.me) id
    ];
    if (others.isEmpty || count('payment') >= 20) return false;
    final t = born('p', s, v: 0);
    final to = pick(others);
    say(s, 'records the payment ${t.tag} to ${who(to)}');
    await s.run.does(
        'recording a payment',
        () => s.money.recordSettlementOfflineFirst(
            groupId: g,
            req: CreateSettlementRequest(
                groupId: g, fromUserId: s.me, toUserId: to, amount: 5000 + t.n),
            createdBy: s.me));
    return true;
  }

  Thing? _payment(Settlement p) {
    final thing = things['p${p.amount - 5000}'];
    return thing == null || thing.gone ? null : thing;
  }

  Future<bool> _answerPayment(Seat s) async {
    final rows = [
      for (final p in await s.payments)
        if (p.status == SettlementStatus.pending &&
            p.createdBy != s.me &&
            (p.toUserId == s.me || p.fromUserId == s.me) &&
            _payment(p) != null)
          p
    ];
    if (rows.isEmpty) return false;
    final p = pick(rows), t = _payment(p)!;
    final yes = plan.nextInt(3) > 0;
    turned(t, s);
    wrote(t, s, v: yes ? 1 : 2);
    say(s, '${yes ? 'confirms' : 'declines'} the payment ${t.tag}');
    await s.run.does('answering a payment',
        () => s.money.respondToSettlementOfflineFirst(g, p.id, approve: yes));
    return true;
  }

  Future<bool> _cancelPayment(Seat s) async {
    final rows = [
      for (final p in await s.payments)
        if (p.status == SettlementStatus.pending &&
            p.createdBy == s.me &&
            _payment(p) != null)
          p
    ];
    if (rows.isEmpty) return false;
    final p = pick(rows), t = _payment(p)!;
    turned(t, s);
    ended(t, s);
    say(s, 'takes the payment ${t.tag} back');
    await s.run.does('cancelling a payment',
        () => s.money.cancelSettlementOfflineFirst(g, p.id));
    return true;
  }

  Future<List<RecurringExpense>> _bills(Seat s) async => [
        for (final b in await s.bills)
          if (named(b.description) != null) b
      ];

  Future<bool> _addBill(Seat s) async {
    if (count('bill') >= 10) return false;
    final t = born('b', s);
    say(s, 'adds the repeating expense ${t.text}');
    await s.run.does(
        'adding a repeating expense',
        () => s.money
                .createRecurringExpenseOfflineFirst(
                    CreateRecurringExpenseRequest(
                        groupId: g,
                        payerId: s.me,
                        amount: t.cents,
                        description: t.text,
                        currency: 'EUR',
                        nextDue: DateTime.now()
                            .toUtc()
                            .add(const Duration(days: 20)),
                        splitMode: 'equal',
                        splitInputs: [
                  for (final id in livingIds) RecurringSplitInput(userId: id)
                ])));
    return true;
  }

  Future<bool> _editBill(Seat s) async {
    final rows = await _bills(s);
    if (rows.isEmpty) return false;
    final b = pick(rows), t = named(b.description)!;
    wrote(t, s);
    say(s, 'changes the repeating expense "${b.description}" to ${t.text}');
    await s.run.does(
        'changing a repeating expense',
        () => s.money.updateRecurringExpenseOfflineFirst(
            g,
            b.id,
            UpdateRecurringExpenseRequest(
                description: t.text, amount: t.cents)));
    return true;
  }

  Future<bool> _deleteBill(Seat s) async {
    final rows = await _bills(s);
    if (rows.isEmpty) return false;
    final b = pick(rows);
    ended(named(b.description)!, s);
    say(s, 'deletes the repeating expense "${b.description}"');
    await s.run.does('deleting a repeating expense',
        () => s.money.deleteRecurringExpenseOfflineFirst(g, b.id));
    return true;
  }

  Future<bool> _addChore(Seat s) async {
    if (count('chore') >= 20) return false;
    final t = born('c', s);
    say(s, 'adds the chore ${t.text}');
    await s.run.does(
        'adding a chore',
        () => s.chores.createOfflineFirst(CreateChoreRequest(
            groupId: g,
            name: t.text,
            frequency: 'weekly',
            rotationType: 'round-robin',
            startDate: DateTime.now().toUtc(),
            assignmentConfig: livingIds)));
    return true;
  }

  Future<List<CurrentChore>> _chores(Seat s) async => [
        for (final c in await s.current)
          if (named(c.chore.name) != null) c
      ];

  Future<bool> _renameChore(Seat s) async {
    final rows = await _chores(s);
    if (rows.isEmpty) return false;
    final c = pick(rows), t = named(c.chore.name)!;
    wrote(t, s);
    say(s, 'renames the chore "${c.chore.name}" to ${t.text}');
    await s.run.does(
        'renaming a chore',
        () => s.chores
            .updateOfflineFirst(c.chore, UpdateChoreRequest(name: t.text)));
    return true;
  }

  Future<bool> _turnChore(Seat s) async {
    final rows = await _chores(s);
    if (rows.isEmpty) return false;
    final c = pick(rows), t = named(c.chore.name)!, id = c.chore.id;
    switch (plan.nextInt(5)) {
      case 0 when c.lastAssignment?.status == 'completed':
        say(s, 'takes back the last turn of "${c.chore.name}"');
        turned(t, s);
        await s.run.does(
            'undoing a chore', () => s.chores.undoOfflineFirst(id, groupId: g));
      case 1 when c.pendingAssignment != null:
        say(s, 'skips "${c.chore.name}"');
        turned(t, s);
        await s.run.does('skipping a chore',
            () => s.chores.skipOfflineFirst(id, groupId: g));
      case _ when c.pendingAssignment != null:
        say(s, 'does "${c.chore.name}"');
        turned(t, s);
        await s.run.does('doing a chore',
            () => s.chores.completeOfflineFirst(id, groupId: g));
      default:
        return false;
    }
    return true;
  }

  Future<bool> _deleteChore(Seat s) async {
    final rows = await _chores(s);
    if (rows.isEmpty) return false;
    final c = pick(rows);
    ended(named(c.chore.name)!, s);
    say(s, 'deletes the chore "${c.chore.name}"');
    await s.run.does('deleting a chore',
        () => s.chores.deleteOfflineFirst(c.chore.id, groupId: g));
    return true;
  }

  Future<bool> _addRecipe(Seat s) async {
    if (count('recipe') >= 20) return false;
    final t = born('r', s);
    say(s, 'writes the recipe ${t.text}');
    await s.run.does(
        'writing a recipe',
        () => s.recipes.createRecipeOfflineFirst(CreateRecipeRequest(
                title: t.text,
                groupId: g,
                visibility: RecipeVisibility.household,
                servings: 2,
                ingredients: const [
                  CreateIngredientRequest(
                      name: 'rice', quantity: '1', rawText: '1 rice'),
                ])));
    return true;
  }

  Future<List<Recipe>> _recipes(Seat s) async => [
        for (final r in await s.kitchen)
          if (named(r.title) != null) r
      ];

  /// Changing and deleting a recipe are its writer's, and the recipe's
  /// page offers them to nobody else (the server's copy says whose it is).
  Future<List<Recipe>> _ownRecipes(Seat s) async => [
        for (final r in await _recipes(s))
          if (named(r.title)!.by == s.me) r
      ];

  Future<bool> _renameRecipe(Seat s) async {
    final rows = await _ownRecipes(s);
    if (rows.isEmpty) return false;
    final r = pick(rows), t = named(r.title)!;
    wrote(t, s);
    say(s, 'renames the recipe "${r.title}" to ${t.text}');
    await s.run.does(
        'renaming a recipe',
        () => s.recipes
            .updateRecipeOfflineFirst(r, UpdateRecipeRequest(title: t.text)));
    return true;
  }

  Future<bool> _deleteRecipe(Seat s) async {
    final rows = await _ownRecipes(s);
    if (rows.isEmpty) return false;
    final r = pick(rows);
    ended(named(r.title)!, s);
    say(s, 'deletes the recipe "${r.title}"');
    await s.run.does(
        'deleting a recipe', () => s.recipes.deleteRecipeOfflineFirst(r.id));
    return true;
  }

  int _nextDay = 0;

  Future<bool> _planMeal(Seat s) async {
    if (_nextDay >= days) return false;
    final rows = await _recipes(s);
    final Recipe? r = rows.isEmpty || plan.nextInt(6) == 0 ? null : pick(rows);
    final t = born('m', s, n: _nextDay++, v: 2);
    if (r != null) t.links['recipe'] = named(r.title)!.tag;
    say(s, 'plans ${r == null ? 'eating out' : '"${r.title}"'} on day ${t.n}');
    await s.run.does(
        'planning a meal',
        () => s.meals.createOfflineFirst(CreateMealPlanRequest(
            groupId: g,
            date: day(t.n),
            entry: r == null ? const EatingOut(note: 'out') : RecipeMeal(r.id),
            servings: 2)));
    return true;
  }

  Thing? _meal(MealPlan m) {
    final thing = things['m${_dayOf(m.date)}'];
    return thing == null || thing.gone ? null : thing;
  }

  Future<List<MealPlan>> _meals(Seat s) async => [
        for (final m in await s.planned)
          if (_meal(m) != null) m
      ];

  Future<bool> _changeMeal(Seat s) async {
    final rows = await _meals(s);
    if (rows.isEmpty) return false;
    final m = pick(rows), t = _meal(m)!;
    wrote(t, s);
    say(s, 'plans day ${t.n} for ${t.v}');
    await s.run.does(
        'changing a meal',
        () => s.meals
            .updateOfflineFirst(m, UpdateMealPlanRequest(servings: t.v)));
    return true;
  }

  Future<bool> _dropMeal(Seat s) async {
    final rows = await _meals(s);
    if (rows.isEmpty) return false;
    final m = pick(rows), t = _meal(m)!;
    ended(t, s);
    say(s, 'takes the meal off day ${t.n}');
    await s.run.does('removing a meal', () => s.meals.deleteOfflineFirst(m));
    return true;
  }

  final Set<String> _cookedMeals = {};

  Future<bool> _cook(Seat s) async {
    final rows = await _recipes(s);
    if (rows.isEmpty || count('cook') >= 20) return false;
    final r = pick(rows);
    // Sometimes the dinner that was planned of it.
    final meals = [
      for (final m in await _meals(s))
        if (m.entry case RecipeMeal(:final recipeId)
            when recipeId == r.id && !_cookedMeals.contains(_meal(m)!.tag))
          m
    ];
    final MealPlan? of = meals.isEmpty || plan.nextBool() ? null : pick(meals);
    final t = born('k', s);
    // The app makes a cook's id itself, and no two lives may share one.
    final id = const Uuid().v4();
    _tagOfId[id] = t.tag;
    t.links['recipe'] = named(r.title)!.tag;
    if (of != null) {
      t.links['meal'] = _meal(of)!.tag;
      _cookedMeals.add(_meal(of)!.tag);
    }
    say(
        s,
        'cooks "${r.title}"'
        '${of == null ? '' : ', the dinner of day ${_meal(of)!.n}'} (${t.tag})');
    await s.run.does(
        'recording a cook',
        () => s.recipes.recordCookOfflineFirst(
            groupId: g,
            recipeId: r.id,
            id: id,
            servings: 2,
            mealPlanId: of?.id));
    if (s.run.alive) {
      s.run.inside(() => s.run.app.invalidate(householdCooksProvider(g)));
    }
    return true;
  }

  Future<bool> _uncook(Seat s) async {
    final rows = [
      for (final c in await s.cooked)
        if (known(c.id) != null) c
    ];
    if (rows.isEmpty) return false;
    final c = pick(rows), t = known(c.id)!;
    ended(t, s);
    _cookedMeals.remove(t.links['meal']);
    say(s, 'takes the cook ${t.tag} back');
    await s.run
        .does('taking a cook back', () => s.recipes.undoCookOfflineFirst(c));
    if (s.run.alive) {
      s.run.inside(() => s.run.app.invalidate(householdCooksProvider(g)));
    }
    return true;
  }

  Future<List<PinwallPost>> _notes(Seat s) async => [
        for (final n in await s.notes)
          if (named(n.content) != null) n
      ];

  Future<bool> _addNote(Seat s) async {
    if (count('note') >= 25) return false;
    String? type, id, of;
    if (plan.nextInt(5) < 2) {
      // A note about something: maybe about something this phone made a
      // moment ago, which the server has not heard of.
      if (plan.nextBool()) {
        final rows = await _chores(s);
        if (rows.isNotEmpty) {
          final c = pick(rows);
          (type, id, of) = ('chore', c.chore.id, named(c.chore.name)!.tag);
        }
      } else {
        final rows = await _expenses(s);
        if (rows.isNotEmpty) {
          final e = pick(rows);
          (type, id, of) = ('expense', e.id, named(e.description)!.tag);
        }
      }
    }
    final t = born('n', s);
    if (of != null) t.links['link'] = of;
    say(s,
        'pins the note ${t.text}${of == null ? '' : ' about the $type $of'}');
    await s.run.does(
        'pinning a note',
        () => s.board.createPostOfflineFirst(g,
            content: t.text,
            userId: s.me,
            linkedEntityType: type,
            linkedEntityId: id));
    return true;
  }

  Future<bool> _editNote(Seat s) async {
    final rows = await _notes(s);
    if (rows.isEmpty) return false;
    final n = pick(rows), t = named(n.content)!;
    wrote(t, s);
    say(s, 'rewrites the note "${n.content}" to ${t.text}');
    await s.run.does(
        'rewriting a note',
        () => s.board.updatePostOfflineFirst(g, n.id,
            content: t.text,
            color: n.color ?? 'yellow',
            size: n.size ?? 'medium'));
    return true;
  }

  Future<bool> _moveNote(Seat s) async {
    final rows = await _notes(s);
    if (rows.isEmpty) return false;
    final n = pick(rows);
    final x = plan.nextInt(9) / 8, y = plan.nextInt(9) / 8;
    _touch(named(n.content)!, s);
    say(s, 'moves the note "${n.content}" to $x, $y');
    await s.run.does('moving a note',
        () => s.board.updatePostPositionOfflineFirst(g, n.id, x, y));
    return true;
  }

  Future<bool> _dropNote(Seat s) async {
    final rows = await _notes(s);
    if (rows.isEmpty) return false;
    final n = pick(rows);
    ended(named(n.content)!, s);
    say(s, 'takes the note "${n.content}" down');
    await s.run
        .does('removing a note', () => s.board.deletePostOfflineFirst(g, n.id));
    return true;
  }

  /// A line on the shopping list, for a dinner or for a chore's supplies:
  /// often one this phone made a moment ago and the server has not heard of.
  Future<bool> _addLine(Seat s) async {
    if (count('line') >= 30) return false;
    String? meal, chore, of, what;
    if (plan.nextBool()) {
      final rows = await _meals(s);
      if (rows.isNotEmpty) {
        final m = pick(rows);
        (meal, of, what) = (m.id, _meal(m)!.tag, 'dinner');
      }
    } else {
      final rows = await _chores(s);
      if (rows.isNotEmpty) {
        final c = pick(rows);
        (chore, of, what) = (c.chore.id, named(c.chore.name)!.tag, 'chore');
      }
    }
    final t = born('l', s);
    if (of != null) t.links[meal != null ? 'meal' : 'chore'] = of;
    say(s,
        'puts ${t.text} on the list${of == null ? '' : ' for the $what $of'}');
    await s.run.does(
        'adding a line',
        () => s.lists.createItemOfflineFirst(
            listId,
            CreateListItemRequest(
                name: t.text, forMealPlanId: meal, forChoreId: chore),
            addedBy: s.me));
    return true;
  }

  /// A receipt is scanned: its expense is added and ticks a line.
  Future<bool> _receiptTick(Seat s) async {
    final open = [
      for (final i in await s.lines)
        if (!i.checked &&
            named(i.name) != null &&
            !_ticked.contains(named(i.name)!.tag))
          i
    ];
    if (open.isEmpty || count('expense') >= 30) return false;
    final line = pick(open), l = named(line.name)!;
    final x = born('x', s);
    _ticked.add(l.tag);
    l.links['receipt'] = x.tag;
    _touch(l, s);
    say(s, 'scans a receipt (${x.text}) that ticks ${l.tag}');
    await s.run.does('adding a receipt and ticking its line', () async {
      final expense = await s.money.createExpenseOfflineFirst(
          CreateExpenseRequest(
              groupId: g,
              payerId: s.me,
              amount: x.cents,
              baseAmount: x.cents,
              description: x.text,
              currency: 'EUR',
              date: DateTime.now().toUtc(),
              splitUserIds: livingIds));
      await s.lists.completeItemsOfflineFirst({
        listId: [line.id]
      }, tickedByExpenseId: expense.id);
    });
    return true;
  }

  /// Lines a receipt ticked: ticked once, and by nobody's hand after.
  final Set<String> _ticked = {};

  /// The household's shopping list.
  String listId = '';

  Future<bool> _renameHome(Seat s) async {
    final t = things['h0']!;
    wrote(t, s);
    say(s, 'renames the household to ${t.text}');
    await s.run.does(
        'renaming the household',
        () => s.homes
            .updateGroupOfflineFirst(g, UpdateGroupRequest(name: t.text)),
        mayFail: true);
    return true;
  }

  /// They go to another screen: what the visit changed is sent.
  Future<bool> _leaveScreen(Seat s) async {
    say(s, 'goes to another screen');
    unawaited(s.run.does('sending the changes of a visit',
        () => s.run.coordinator.flushSession(reason: 'storm: route'),
        mayFail: true));
    return true;
  }

  // -------------------------------------------------------------- weather

  Future<void> _weather() async {
    if (mix == Mix.calm) return;
    final at = seats;
    if (at.isEmpty) return;
    final s = pick(at), phone = s.person.phone;
    switch (plan.nextInt(mix == Mix.bad ? 14 : 9)) {
      case 0:
        note('${phone.name} loses its network');
        phone.radio.set(false);
      case 1:
        note('${phone.name} is on a network that leads nowhere');
        phone.reaches = false;
      case 2 || 3:
        if (phone.online) return;
        note('${phone.name} is back on a network');
        phone.reaches = true;
        phone.radio.set(true);
      case 4 || 5:
        note('${phone.name}: the live stream is cut');
        s.run.cutStreams();
      case 6:
        note('${phone.name}: the live stream is cut, too long to replay');
        phone.cursorExpires = true;
        s.run.cutStreams();
      case 7:
        note('${phone.name} goes to the background and comes back');
        await s.run.does('pausing', () async {
          s.run.app.read(sseServiceProvider).suspend();
          await s.run.coordinator.flushSession(reason: 'storm: paused');
        }, mayFail: true);
        await _pause(40);
        await s.run.does('resuming', () async {
          s.run.app.read(connectivityServiceProvider).reset();
          unawaited(s.run.coordinator.drain());
          s.run.app.read(sseServiceProvider).reconnect();
        }, mayFail: true);
      case 8:
        phone.latency = pick(const [3, 20, 80]);
      case 9:
        note('${phone.name} starts losing answers');
        phone.losesAnswers = 0.3;
      case 10:
        note('${phone.name} starts losing requests');
        phone.losesRequests = 0.2;
      case 11:
        phone.losesAnswers = 0;
        phone.losesRequests = 0;
      case 12:
        note('${phone.name} will be killed while an answer is on its way');
        phone.diesOnAnswer = 1;
      case 13:
        note('${phone.name} is killed');
        await _kill(s.person);
    }
  }

  Future<void> _kill(Person p) async {
    p.seat = null;
    await p.phone.kill();
    p.phone.killed = true;
    _unsureOf(p.phone);
  }

  /// What [phone] was writing when it died may or may not be written.
  void _unsureOf(Phone phone) {
    for (final thing in _touched) {
      if (thing.writers.contains(phone)) thing.unsure = true;
    }
  }

  Future<void> _reopen(Person p) async {
    note('${p.phone.name} is opened again');
    p.seat = null;
    if (p.phone.run.alive) await p.phone.kill();
    final run = await p.phone.open();
    if (!run.inside(() => run.app.read(authStateProvider))) {
      wrong('${p.name} is signed out after the app was opened again');
      return;
    }
    await _sit(p);
  }

  Future<void> _sit(Person p) async {
    final seat = Seat(this, p, p.phone.run);
    if (await seat.open()) p.seat = seat;
  }

  Future<void> _pause(int most) =>
      Future<void>.delayed(Duration(milliseconds: plan.nextInt(most + 1)));

  // ----------------------------------------------------------------- life

  Future<void> live() async {
    try {
      await _begin();
      for (var round = 1; round <= rounds && faults.isEmpty; round++) {
        note('—— round $round ——');
        for (var step = 0; step < steps && faults.isEmpty; step++) {
          for (final p in living) {
            if (p.phone.killed && plan.nextInt(3) == 0) await _reopen(p);
          }
          if (plan.nextInt(4) == 0) await _weather();
          final at = seats;
          if (at.isEmpty) continue;
          final s = pick(at);
          _touched.clear();
          final all = _steps.fold(0, (sum, step) => sum + step.$1);
          for (var tries = 0; tries < 6; tries++) {
            var roll = plan.nextInt(all);
            final step = _steps.firstWhere((step) => (roll -= step.$1) < 0);
            if (await step.$2(s)) break;
          }
          // Killed while it was written: written or not.
          if (!s.run.alive) {
            note('  ${s.run.label} died in the middle of that');
            s.person.seat = null;
            s.person.phone.killed = true;
            _unsureOf(s.person.phone);
          }
          await _pause(mix == Mix.calm ? 30 : 60);
        }
        await _quiet();
      }
    } catch (e, st) {
      wrong('the life itself broke: $e\n$st');
    } finally {
      for (final p in people) {
        p.phone.dispose();
      }
    }
  }

  Future<void> _begin() async {
    final count = 2 + plan.nextInt(2);
    for (var i = 0; i < count; i++) {
      people.add(Person(i, Phone(this, i + 1, node: i)));
    }
    for (final p in people) {
      final run = p.phone.run;
      await run.start();
      final id = await run.does('starting as a guest', () async {
        await run.auth.createGuest(firstName: p.name);
        run.app.read(authStateProvider.notifier).state = true;
        return (run.auth.cachedMe ?? await run.auth.getMe()).id;
      });
      if (id == null) throw StateError('${p.name} could not start');
      p.id = id;
      if (p == people.first) {
        final home = await run.does('making the household', () async {
          final service = await run.app.read(groupServiceProviderAsync.future);
          return service.createGroup(const CreateGroupRequest(
              name: 'h0 v1', currency: 'EUR', timeZone: 'UTC'));
        });
        g = home!.id;
        things['h0'] = Thing('h0');
      } else {
        final first = people.first.phone.run;
        final invite = await first.does('inviting', () async {
          final service =
              await first.app.read(groupServiceProviderAsync.future);
          return service.inviteMember(
              g, const InviteMemberRequest(role: 'member'));
        });
        await run.does('joining', () async {
          final service = await run.app.read(groupServiceProviderAsync.future);
          return service.joinGroup(JoinGroupRequest(code: invite!.code));
        });
      }
      p.member = true;
    }
    final list = await ask(people.first, 'POST', '/lists',
        body: {'group_id': g, 'name': 'Groceries', 'type': 'shopping'});
    if (!list.ok) throw StateError('no list: $list');
    listId = list.map['id'] as String;
    for (final p in people) {
      await _sit(p);
    }
    note('seed $seed, ${mix.name}: ${[
      for (final p in people) p.name
    ].join(', ')} live in $g');
  }

  // ----------------------------------------------------------------- laws

  /// The storm stops, everything queued is sent, and then every law must
  /// hold. Nobody pulls to refresh.
  Future<void> _quiet() async {
    note('—— quiet ——');
    for (final p in people) {
      final phone = p.phone;
      phone.reaches = true;
      phone.radio.set(true);
      phone.losesAnswers = phone.losesRequests = 0;
      phone.diesOnAnswer = 0;
      phone.latency = 3;
      phone.cursorExpires = false;
      if (p.member && (phone.killed || !phone.run.alive)) await _reopen(p);
    }
    // Minutes pass: an app that thought the server gone has asked again by
    // now (it does at least every two minutes).
    for (final s in seats) {
      await s.run.does(
          'asking whether the server is there',
          () => s.run.app
              .read(connectivityServiceProvider)
              .isOnline(forceProbe: true),
          mayFail: true);
    }
    await _sendEverything();
    if (faults.isNotEmpty) return;
    await _noneGivenUp();
    final truth = await _screensAgree();
    if (truth == null) return;
    _nothingLost(truth);
    _refusalsExplained();
    // The life and the server agree from here.
    for (final thing in things.values) {
      final rows =
          truth.where((r) => r.tag == thing.tag && r.kind == thing.kind);
      thing.gone = rows.isEmpty;
      if (rows.isNotEmpty) thing.v = rows.first.v;
      thing.open
        ..clear()
        ..add(thing.v);
      thing.writers.clear();
      thing.unsure = false;
    }
    _refusals.clear();
  }

  Future<void> _sendEverything() async {
    final until = DateTime.now().add(const Duration(seconds: 45));
    while (true) {
      var waiting = 0;
      for (final s in seats) {
        final run = s.run;
        // Two changes met: the person says which stays.
        final conflicts =
            await run.does('reading conflicts', () => run.db.getConflicts());
        for (final conflict in conflicts ?? const <Conflict>[]) {
          final mine = plan.nextBool();
          note('${s.person.name} keeps ${mine ? 'their own' : 'the other'} '
              'change of ${conflict.entityType} ${_id(conflict.entityId)}');
          things[_tagOfId[conflict.entityId]]?.unsure = true;
          await run.does(
              'settling a conflict',
              () => mine
                  ? s.money.resolveConflictKeepLocal(conflict)
                  : s.money.resolveConflictAcceptServer(conflict));
        }
        // Time passes: nothing waits out a backoff.
        s.person.phone.raw.execute('UPDATE outbox_ops SET last_attempt_at = '
            'last_attempt_at - 600 WHERE last_attempt_at IS NOT NULL');
        unawaited(run.does('sending what is queued',
            () => run.coordinator.flushSession(reason: 'storm: quiet'),
            mayFail: true));
        waiting += s.person.phone
            .select('SELECT COUNT(*) AS c FROM outbox_ops '
                'WHERE attempt_count < 10')
            .first['c'] as int;
        waiting += run.underWay;
      }
      if (waiting == 0) return;
      if (DateTime.now().isAfter(until)) {
        for (final s in seats) {
          for (final op in s.person.phone
              .select('SELECT type, entity_id, attempt_count, last_error, '
                  'payload_json FROM outbox_ops')) {
            wrong('${s.run.label} still has ${op['type']} of '
                '${_id(op['entity_id'] as String?)} queued after 45 quiet '
                'seconds (${op['attempt_count']} tries): '
                '${op['last_error']} ${op['payload_json']}');
          }
        }
        if (faults.isEmpty) wrong('requests are still under way after 45 s');
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
  }

  Iterable<Thing> _about(String? id, String text) => {
        things[_tagOfId[id]],
        for (final m in _uuid.allMatches(text)) things[_tagOfId[m[0]]],
        for (final m in _texts.allMatches(text)) things['${m[1]}${m[2]}'],
      }.whereType<Thing>();

  static bool _changedUnder(Thing t) =>
      t.gone || t.unsure || t.writers.length > 1;

  /// No change was given up on, unless what it was about is gone.
  Future<void> _noneGivenUp() async {
    for (final s in seats) {
      final failed = await s.run.does(
              'reading failed changes', () => s.run.db.getFailedOutboxOps()) ??
          const <OutboxOp>[];
      for (final op in failed) {
        final why = [
          for (final t in _about(op.entityId, op.payloadJson))
            if (_changedUnder(t)) t.tag
        ];
        if (why.isEmpty) {
          wrong('${s.run.label} gave up on ${op.type} of '
              '${_id(op.entityId)}: ${op.lastError} ${op.payloadJson}');
        } else {
          note('${s.run.label} gave up on ${op.type} of ${_id(op.entityId)} '
              '(${why.join(', ')} changed under it): ${op.lastError}');
        }
        await s.run.does('discarding a failed change',
            () => s.run.coordinator.discardFailedOp(op.id));
      }
    }
  }

  static Map<String, List<String>> _byKind(List<Shown> rows) {
    final by = <String, List<String>>{};
    for (final row in rows) {
      (by[row.kind] ??= []).add(row.sig);
    }
    return by;
  }

  /// Every screen shows what the server has, on its own. Answers the
  /// server's rows.
  Future<List<Shown>?> _screensAgree() async {
    final until = DateTime.now().add(const Duration(seconds: 15));
    while (true) {
      final differences = <String>[];
      List<Shown>? truth;
      for (final s in seats) {
        final server = await held(s.person);
        truth ??= server;
        final has = _byKind(server), shows = _byKind(await s.shown());
        for (final kind in {...has.keys, ...shows.keys}) {
          final h = [...?has[kind]], sh = [...?shows[kind]];
          for (final row in [...sh]) {
            if (h.remove(row)) sh.remove(row);
          }
          for (final row in sh) {
            differences.add('${s.run.label} shows the $kind $row, which the '
                'server does not have');
          }
          for (final row in h) {
            differences.add('${s.run.label} does not show the $kind $row');
          }
        }
      }
      if (differences.isEmpty) return truth ?? await held(living.first);
      if (DateTime.now().isAfter(until)) {
        differences.forEach(wrong);
        return null;
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  }

  /// Nothing a person did is lost, doubled, brought back or reverted, and
  /// what is of something else is of it on the server too.
  void _nothingLost(List<Shown> truth) {
    final rows = <String, List<Shown>>{};
    var total = 0;
    final money = RegExp(r': (-?\d+)$');
    for (final row in truth) {
      if (row.kind == 'balance') {
        total += int.parse(money.firstMatch(row.sig)![1]!);
        continue;
      }
      (rows[row.tag] ??= []).add(row);
      if (row.torn) wrong('the ${row.kind} ${row.sig} is half changed');
    }
    if (total != 0) wrong('the balances add up to $total, not to nothing');
    for (final MapEntry(key: tag, value: found) in rows.entries) {
      if (found.length > 1) {
        wrong('the ${found.first.kind} $tag is there ${found.length} times: '
            '${[for (final f in found) f.sig]}');
      }
      if (!things.containsKey(tag)) {
        wrong('nobody made the ${found.first.kind} ${found.first.sig}');
      }
    }
    for (final thing in things.values) {
      final found = rows[thing.tag]?.first;
      if (thing.unsure) continue;
      if (thing.gone) {
        if (found != null) {
          wrong('the ${thing.kind} ${thing.tag} was deleted and is back: '
              '${found.sig}');
        }
        continue;
      }
      if (found == null) {
        wrong('the ${thing.kind} ${thing.text} is lost');
        continue;
      }
      final allowed =
          thing.writers.length > 1 ? thing.open.toSet() : {thing.open.last};
      if (_ticked.contains(thing.tag) && !found.sig.contains(' ticked for ')) {
        wrong('the tick of ${thing.tag} is lost: ${found.sig}');
      }
      if (!allowed.contains(found.v)) {
        wrong('the ${thing.kind} ${thing.tag} is at v${found.v}, '
            '${found.v < thing.open.last ? 'reverted from' : 'not'} '
            'v${thing.open.last} (written: ${thing.open}): ${found.sig}');
      }
      for (final MapEntry(key: what, value: tag) in thing.links.entries) {
        final of = things[tag]!;
        if (of.gone || of.unsure) continue;
        final id = rows[tag]?.first.id;
        if (id != null && found.links[what] != id) {
          wrong('the ${thing.kind} ${thing.tag} is not of the ${of.kind} '
              '$tag ($id): ${found.sig}');
        }
      }
    }
  }

  /// The server refuses nothing a phone sends, unless what it was about
  /// changed under it.
  void _refusalsExplained() {
    for (final r in _refusals) {
      if (_about(null, '${r.what} ${r.sent}').any(_changedUnder)) continue;
      wrong('the server refused what ${r.run.label} sent, and nothing had '
          'changed under it: ${r.what} ${r.sent} -> ${r.status} ${r.said}');
    }
  }
}
