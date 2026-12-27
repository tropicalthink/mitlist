import 'dart:async';
import 'dart:convert';
import 'dart:io' show IOException, Platform;
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart' show RequestOptions;
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/cleaning_models.dart';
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
import 'package:mitlist/providers/household_departure_provider.dart';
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
import 'package:mitlist/services/chore_service.dart' show ChoreService;
import 'package:mitlist/storage/app_database.dart' show Conflict, OutboxOp;
import 'package:mitlist/utils/cleaning_draft.dart';
import 'package:mitlist/utils/cleaning_plan.dart';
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

  /// People come and go: someone leaves, is removed and let back in, signs
  /// out and in again, and a guest who lost their phone comes back as
  /// someone new and says "that was me".
  people,

  /// The app open twice in one browser: two tabs over one database, each
  /// sending, reading and hearing the live stream for itself, opened,
  /// closed and reloaded at any moment. With the bad network, too.
  tabs,

  /// A self-host that was not updated: all rounds but the last are lived on
  /// the server of World.oldRelease, with the bad network, and then the
  /// server is updated under the open apps.
  old,
}

const _kinds = {
  'x': 'expense',
  'p': 'payment',
  'b': 'bill',
  'c': 'chore',
  's': 'subtask',
  'q': 'plan',
  'a': 'area',
  'w': 'swap',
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

  /// Two tabs of one browser changed it in the same moment: either was last.
  bool raced = false;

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

  /// The how-manieth to move in: whoever came first may remove who came
  /// after.
  int joined = 0;

  /// Their account's address, so they can sign out and in again; a guest
  /// has none.
  String? email;
  bool signedOut = false;

  /// Their phone is gone for good.
  bool lost = false;

  /// Who removed them, while that can be undone.
  Person? removedBy;

  /// The run of the app that last had the household open.
  AppRun? satIn;

  /// The app is open on their phone, signed in, in the household.
  Seat? seat;

  /// The same in the second tab of their browser.
  Seat? secondSeat;

  /// [run] is gone: a tab closed, or the app killed. The one that is left
  /// is their seat.
  void rises(AppRun run) {
    if (identical(secondSeat?.run, run)) secondSeat = null;
    if (identical(seat?.run, run)) {
      seat = secondSeat;
      secondSeat = null;
    }
  }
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
        _closing.add(app.listen(householdLiveProvider(g), (_, __) {}).close);
        _closing.add(app.listen(householdCooksProvider(g), (_, __) {}).close);
        // Read once after sign-in: the app moves off a household that is no
        // longer this person's.
        app.listen(householdDepartureProvider, (_, __) {});
        // Home's notes.
        board.attachSse(sse, g);
        // Home and the lists tab: the household's lists and their lines.
        lists.attachSse(sse, g);
        // Kitchen, the meal plan, the repeating expenses and the
        // household's name are read again by their screens, on the events
        // each names (utils/live_events.dart).
        final again = CoalescedRefresh<String>(_read);
        final heard = sse.events.listen((event) {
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
        _closing.add(heard.cancel);
        unawaited(readAll());
        return true;
      }) ??
      false;

  final List<void Function()> _closing = [];

  /// The household's screens are gone (signed out): what kept them in step
  /// goes with them, and is built again by the next sign-in.
  void close() {
    for (final close in _closing) {
      close();
    }
    _closing.clear();
  }

  /// Every tab, read from the server.
  Future<void> readAll() => Future.wait([
        for (final tab in const [
          'money', 'bills', 'chores', 'recipes', 'meals', 'notes', //
          'household', 'list',
        ])
          run.inside(() => _read(tab)),
      ]);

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
      for (final c in turns) ...l.ofChore(c),
      ...l.ofPlan(turns),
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
class Life extends Surroundings {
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

  /// The server is an older one, until [upgraded].
  late bool old = mix == Mix.old;

  /// The runs that were open while it was: what such a run has learned of
  /// the server's features it may keep to until the app is opened again.
  final Set<AppRun> _metTheOld = {};

  /// Lines whose dinner or chore, and lines whose receipt, were said to an
  /// older server, or by a run that takes this one for it. Such a server
  /// has no place for either, so they stay on the phone that said them, for
  /// good: they are asked of nobody else.
  final Set<String> _forUntold = {}, _receiptUntold = {};
  bool _untold(Seat s) => old || _metTheOld.contains(s.run);

  /// Dinners eaten out that an older server cannot save. The phone keeps
  /// each as a failed change, and its person sends it again once the server
  /// was updated.
  final Set<String> _outUnsaved = {};

  /// What an older server has no place for at all: the phones keep it.
  bool _keptBack(String kind, String tag) =>
      old && (kind == 'cook' || _outUnsaved.contains(tag));

  /// On an older server the household has an admin, whoever made it, and
  /// some things are theirs alone.
  bool _may(Seat s) => !old || s.person == people.first;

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
    return _named(
        'expense',
        e.description,
        e.id,
        '${e.amount} paid by ${who(e.payerId)}'
            // The list of an older server does not say it.
            '${old ? '' : ', split ${splits.join(', ')}'}',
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

  String _turn(ChoreAssignment? a) => a == null
      ? '-'
      : '${a.id} ${[a.userId, ...a.sharedWith].map(who).join('+')} ${a.status}';

  /// A chore, who was thanked for it, and its subtasks as they are ticked.
  /// An older server says neither with the chores.
  List<Shown?> ofChore(CurrentChore c) => [
        _named(
            c.isArea ? 'area' : 'chore',
            c.chore.name,
            c.chore.id,
            'turn ${_turn(c.pendingAssignment)}, '
            'last ${_turn(c.lastAssignment)}${old ? '' : _thanked(c)}'),
        if (!old)
          for (final s in c.subtasks ?? const <ChoreSubtask>[])
            _named(
                'subtask',
                s.title,
                s.id,
                'of ${c.chore.id}, '
                    '${s.completed ? 'ticked by ${who(s.tickedBy)}' : 'to do'}',
                links: {'chore': c.chore.id}),
      ];

  /// The household's cleaning plan and the swaps made in it. Its areas are
  /// among the chores.
  List<Shown> ofPlan(List<CurrentChore> chores) {
    final it = cleaningPlanOf(chores);
    if (it == null) return const [];
    return [
      Shown(
          'plan',
          _tagOfId[it.id] ?? '?${it.id}',
          1,
          it.id,
          '${it.id} from ${cleaningDate(it.weekOn)} to '
              '${cleaningDate(it.swapsOn)}, every ${it.everyWeeks}, '
              '${it.share ? 'shared' : 'weeks off'}, '
              '${it.everyone ? 'everyone' : 'chosen'} '
              '${it.people.map(who).join(' ')} from ${it.nextNo}, areas '
              '${[
            for (final a in it.areas)
              '${_id(a.id)}${a.undone ? ' left ${a.left.map(_id)}' : ''}'
          ].join(' ')}'),
      for (final s in it.swaps)
        Shown('swap', _tagOfId[s.id] ?? '?${s.id}', 1, s.id,
            '${s.id} ${cleaningDate(s.weekOn)} ${who(s.a)} and ${who(s.b)}'),
    ];
  }

  String _thanked(CurrentChore c) => [
        for (final m in c.marks ?? const <TimeDone>[])
          if (m.thanks.isNotEmpty)
            ', ${m.turnId} thanked by ${([
              for (final id in m.thanks) who(id)
            ]..sort()).join(' and ')}'
      ].join();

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
  Shown? ofLine(ListItem i, Set<String> held) {
    final tag = named(i.name)?.tag;
    final untold = _forUntold.contains(tag);
    final meal = untold ? null : i.forMealPlanId;
    final chore = untold ? null : i.forChoreId;
    final receipt = _receiptUntold.contains(tag) ? null : i.tickedByExpenseId;
    return _named(
        'line',
        i.name,
        i.id,
        '${i.checked ? 'ticked' : 'open'} for the meal ${_id(_there(meal, held))}, '
            'the chore ${_id(_there(chore, held))}, by the receipt '
            '${_id(receipt)}',
        links: {'meal': meal, 'chore': chore, 'receipt': receipt});
  }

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
      for (var tries = 0;; tries++) {
        try {
          final answer = await ask(p, 'GET', path);
          if (answer.ok) return answer;
          if (answer.status != 503 || tries == 5) {
            throw StateError('GET $path as ${p.name}: $answer');
          }
        } on IOException {
          if (tries == 5) rethrow;
        }
        // Busy, or it cut the line: it is asked again, as an app would.
        await Future<void>.delayed(const Duration(seconds: 2));
      }
    }

    Future<List<Map<String, dynamic>>> rows(String path) async =>
        (await get(path)).rows;

    final at = 'group_id=$g';
    final turns = ChoreService.readCurrentChores(
        (await get('/chores/current?$at${old ? '' : '&include=plan,cleaning'}'))
            .body);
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
      for (final c in turns) ...ofChore(c),
      ...ofPlan(turns),
      for (final r in await rows('/recipes?$at&limit=100'))
        ofRecipe(Recipe.fromJson(r)),
      for (final m in dinners) ofMeal(m),
      if (!old)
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
    if (status >= 500 && status != 503 && old) {
      // Nobody mends that server any more: the app has to live with it.
      note('  the older server answered $status to $what: ${said()}');
    } else if (status >= 500 && status != 503) {
      wrong('the server answered $status to $what: ${said()}');
    } else if (status >= 400 &&
        options.method != 'GET' &&
        path != '/reads' &&
        !const {401, 408, 429, 503}.contains(status) &&
        // The other tab is sending the same change: not refused, asked to
        // wait. The app sends it again and gets the answer of the first.
        !(status == 409 && said().contains('still processing'))) {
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

  /// Every id a server's answer held, and what [leaves] adds.
  final Set<String> _given = {};

  /// A cook's id is the phone's own and stays its id on the server. Once
  /// its record has left the phone the server may know it, whether or not
  /// an answer came, or the request got anywhere: taking that cook back then
  /// has to name it, and a server that never heard of it says so and nothing
  /// is lost. Taking back one whose record never left still names an id the
  /// server cannot know.
  @override
  void leaves(AppRun run, RequestOptions options, List<Uint8List>? body) {
    // A cleaning plan's id, its areas' and a swap's are the phone's own, too.
    if (options.method == 'PUT' &&
        options.uri.path.contains('/cleaning-plans/')) {
      _given.addAll(_uuid.allMatches(options.uri.path).map((m) => m[0]!));
      final sent = _json(utf8.decode([for (final b in body ?? const []) ...b],
          allowMalformed: true));
      if (sent case {'areas': final List<dynamic> areas}) {
        for (final a in areas.whereType<Map<String, dynamic>>()) {
          _given.add('${a['id']}');
          for (final p in a['parts'] as List<dynamic>? ?? const []) {
            _given.add('${(p as Map)['id']}');
          }
        }
      }
    }
    if (options.method != 'POST' ||
        body == null ||
        !options.uri.path.endsWith('/cooks')) {
      return;
    }
    final cook =
        _json(utf8.decode([for (final b in body) ...b], allowMalformed: true));
    if (cook case {'id': final String id}) _given.add(id);
  }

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
          for (final seat in [p.seat, p.secondSeat])
            if (seat != null && seat.run.alive) seat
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
    if (_racers case final racers?) {
      if (!identical(racers.putIfAbsent(thing, () => by), by)) {
        thing.raced = true;
      }
    }
  }

  /// While both tabs of a browser are used at once: which touched what.
  Map<Thing, Seat>? _racers;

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
    if (thing.raced) thing.unsure = true;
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
    (2, _addSubtask),
    (3, _tickSubtask),
    (1, _dropSubtask),
    (2, _thank),
    (3, _keepCleaning),
    (3, _doArea),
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
    final payer = _may(s) ? pick(livingIds) : s.me;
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
                description: t.text,
                amount: t.cents,
                // The form leaves it out where the server does not say
                // expense_split_edit.
                baseAmount: _untold(s) ? null : t.cents)));
    return true;
  }

  Future<bool> _deleteExpense(Seat s) async {
    // Delete is offered to whoever added it or has money in it (D-82).
    final rows = [
      for (final e in await _expenses(s))
        if (old ? _may(s) : e.deletableBy(s.me) == true) e
    ];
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
    final rows = [
      for (final b in await _bills(s))
        if (old ? _may(s) : b.deletableBy(s.me) == true) b
    ];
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
            effort: _effort(t),
            rotationType: 'round-robin',
            startDate: DateTime.now().toUtc(),
            assignmentConfig: livingIds)));
    return true;
  }

  /// How much work a chore is, which an older server refuses.
  int? _effort(Thing t) => mix == Mix.old ? 1 + t.v % 3 : null;

  Future<List<CurrentChore>> _chores(Seat s, {bool areas = false}) async => [
        for (final c in await s.current)
          if (c.isArea == areas && named(c.chore.name) != null) c
      ];

  Future<bool> _renameChore(Seat s) async {
    final rows = await _chores(s);
    if (rows.isEmpty) return false;
    final c = pick(rows), t = named(c.chore.name)!;
    wrote(t, s);
    say(s, 'renames the chore "${c.chore.name}" to ${t.text}');
    await s.run.does(
        'renaming a chore',
        () => s.chores.updateOfflineFirst(
            c.chore, UpdateChoreRequest(name: t.text, effort: _effort(t))));
    return true;
  }

  Future<bool> _turnChore(Seat s) async {
    final rows = await _chores(s);
    if (rows.isEmpty) return false;
    final c = pick(rows), t = named(c.chore.name)!, id = c.chore.id;
    switch (plan.nextInt(5)) {
      case 0 when c.lastAssignment?.status == 'completed':
        say(s, 'takes back the last turn of "${c.chore.name}"');
        _turnedWithSubtasks(t, s);
        await s.run.does(
            'undoing a chore',
            () => s.chores
                .undoOfflineFirst(id, groupId: g, turnId: c.lastTurnId));
      case 1 when c.pendingAssignment != null:
        say(s, 'skips "${c.chore.name}"');
        _turnedWithSubtasks(t, s);
        await s.run.does('skipping a chore',
            () => s.chores.skipOfflineFirst(id, groupId: g));
      case _ when c.pendingAssignment != null:
        say(s, 'does "${c.chore.name}"');
        _turnedWithSubtasks(t, s);
        await s.run.does('doing a chore',
            () => s.chores.completeOfflineFirst(id, groupId: g));
      default:
        return false;
    }
    return true;
  }

  /// A turn that ends takes the ticks of its subtasks along: one ticked by
  /// somebody who had not heard comes too late.
  void _turnedWithSubtasks(Thing chore, Seat s) {
    turned(chore, s);
    for (final part in things.values) {
      if (part.links['chore'] == chore.tag && part.kind == 'subtask') {
        _touch(part, s);
      }
    }
  }

  /// The chores whose subtasks and thanks this app and its server share.
  Future<List<CurrentChore>> _shared(Seat s) async => [
        if (!_untold(s))
          for (final c in await _chores(s))
            if (c.sharesSubtasks) c
      ];

  Future<bool> _addSubtask(Seat s) async {
    final rows = await _shared(s);
    if (rows.isEmpty || count('subtask') >= 20) return false;
    final c = pick(rows), t = born('s', s);
    t.links['chore'] = named(c.chore.name)!.tag;
    say(s, 'adds the subtask ${t.text} to "${c.chore.name}"');
    await s.run.does('adding a subtask',
        () => s.chores.addSubtaskOfflineFirst(c.chore, t.text));
    return true;
  }

  Future<List<(CurrentChore, ChoreSubtask)>> _subtasks(Seat s,
          {bool areas = false}) async =>
      [
        for (final c in [
          ...await _shared(s),
          if (areas && !_untold(s)) ...await _chores(s, areas: true),
        ])
          for (final part in c.subtasks ?? const <ChoreSubtask>[])
            if (named(part.title) != null) (c, part)
      ];

  Future<bool> _tickSubtask(Seat s) async {
    final rows = await _subtasks(s, areas: true);
    if (rows.isEmpty) return false;
    final (c, part) = pick(rows);
    say(
        s,
        '${part.completed ? 'unticks' : 'ticks'} "${part.title}" of '
        '"${c.chore.name}"');
    _touch(named(part.title)!, s);
    _touch(named(c.chore.name)!, s);
    await s.run.does(
        'ticking a subtask',
        () => s.chores.tickSubtaskOfflineFirst(
            c.chore, part.id, !part.completed,
            me: s.me));
    return true;
  }

  Future<bool> _dropSubtask(Seat s) async {
    final rows = await _subtasks(s);
    if (rows.isEmpty) return false;
    final (c, part) = pick(rows);
    ended(named(part.title)!, s);
    say(s, 'deletes the subtask "${part.title}" of "${c.chore.name}"');
    await s.run.does('deleting a subtask',
        () => s.chores.deleteSubtaskOfflineFirst(c.chore, part.id));
    return true;
  }

  Future<bool> _thank(Seat s) async {
    final rows = [
      for (final c in await _shared(s))
        for (final m in c.marks ?? const <TimeDone>[])
          if (m.turnId != null && m.by != s.me) (c, m)
    ];
    if (rows.isEmpty) return false;
    final (c, m) = pick(rows);
    final thanks = !m.thanks.contains(s.me);
    say(
        s,
        '${thanks ? 'says thanks to' : 'takes the thanks back from'} '
        '${who(m.by)} for "${c.chore.name}"');
    _touch(named(c.chore.name)!, s);
    await s.run.does(
        'saying thanks',
        () => s.chores
            .thankOfflineFirst(c.chore, m.turnId!, thanks: thanks, me: s.me));
    return true;
  }

  /// Chores a plan took in, which rest until it is stopped.
  final Set<Thing> _resting = {};

  /// What becomes of [thing], and of what is of it, is for the server to say.
  void _unsettled(Thing thing) {
    thing.unsure = true;
    for (final part in things.values) {
      if (part.links.containsValue(thing.tag)) part.unsure = true;
    }
  }

  /// The cleaning plan is made, changed or stopped, or two people swap a
  /// week of it.
  Future<bool> _keepCleaning(Seat s) async {
    if (_untold(s) || living.length < 2) return false;
    final rows = await s.current, runs = cleaningPlanOf(rows);
    if (runs == null) return _startPlan(s, rows);
    final it = known(runs.id);
    if (it == null) return false;
    // Only what was not under way when somebody else changed the plan is
    // sure to stay.
    void shaken() {
      turned(it, s);
      for (final t in things.values) {
        if (const {'area', 'swap'}.contains(t.kind) && !t.gone) turned(t, s);
      }
    }

    switch (plan.nextInt(8)) {
      case 0:
        say(s, 'stops the cleaning plan ${it.tag}');
        shaken();
        for (final t in things.values) {
          if (const {'area', 'swap'}.contains(t.kind)) ended(t, s);
        }
        ended(it, s);
        _resting
          ..forEach(_unsettled)
          ..clear();
        await s.run.does('stopping the cleaning plan',
            () => s.chores.stopCleaningPlan(g, runs.id));
      case < 4:
        await _changePlan(s, rows, runs, shaken);
      default:
        await _swapWeek(s, runs);
    }
    return true;
  }

  /// An area nobody had, with two things to do in it.
  DraftArea _newArea(Seat s) {
    final t = born('a', s);
    final parts = [
      for (var i = 0; i < 2; i++) born('s', s)..links['chore'] = t.tag
    ];
    return DraftArea(
        id: _idFor(t),
        name: t.text,
        parts: [for (final p in parts) DraftPart(_idFor(p), p.text)]);
  }

  /// An id the phone gives [t] itself.
  String _idFor(Thing t) {
    final id = const Uuid().v4();
    _tagOfId[id] = t.tag;
    return id;
  }

  Future<bool> _startPlan(Seat s, List<CurrentChore> rows) async {
    // Somebody else has one, or had until now: whoever is second gets that.
    final race = [
      for (final t in things.values)
        if (t.kind == 'plan' &&
            (!t.gone || t.writers.any((w) => w != s.person.phone)))
          t
    ];
    final draft = CleaningDraft.fresh(
        groupId: g,
        lang: 'en',
        living: livingIds,
        chores: rows,
        today: DateTime.now());
    draft
      ..keep = true
      ..share = plan.nextBool()
      ..every = pick(const [1, 1, 2])
      ..day = 1 + plan.nextInt(7);
    final t = born('q', s);
    draft.areas
      ..clear()
      ..addAll([
        for (var i = 2 + plan.nextInt(3); i > 0; i--) _newArea(s),
      ]);
    if (race.isNotEmpty) {
      for (final t in things.values) {
        if (const {'plan', 'area', 'swap'}.contains(t.kind)) _unsettled(t);
      }
    }
    final own = await _chores(s);
    final takes = own.isEmpty || plan.nextInt(3) > 0 ? null : pick(own);
    if (takes != null) {
      final rests = named(takes.chore.name)!;
      _touch(rests, s);
      _unsettled(rests);
      _resting.add(rests);
    }
    _tagOfId[draft.id] = t.tag;
    say(
        s,
        'makes the cleaning plan ${t.tag} of '
        '${draft.areas.map((a) => a.name).join(', ')}'
        '${takes == null ? '' : ', which takes in "${takes.chore.name}"'}');
    await s.run.does(
        'making a cleaning plan',
        () => s.chores.saveCleaningPlan(
            g,
            draft.id,
            {
              ...draft.request,
              if (takes != null) 'takes': [takes.chore.id],
            },
            show: draft.show));
    return true;
  }

  Future<void> _changePlan(Seat s, List<CurrentChore> rows, CleaningPlan runs,
      void Function() shaken) async {
    final draft = CleaningDraft.of(runs,
        lang: 'en', living: livingIds, chores: rows, now: DateTime.now());
    shaken();
    final String what;
    switch (plan.nextInt(4)) {
      case 0 when draft.areas.length > 1:
        final area = pick(draft.areas);
        draft.remove(area);
        if (named(area.name) case final t?) ended(t, s);
        what = 'takes out ${area.name}';
      case 1:
        draft.share = !draft.share;
        what = draft.share ? 'lets two share' : 'gives weeks off';
      case 2:
        draft.day = 1 + plan.nextInt(7);
        what = 'swaps on day ${draft.day}';
      default:
        final area = _newArea(s);
        draft.areas.add(area);
        what = 'adds ${area.name}';
    }
    say(s, '$what in the cleaning plan');
    if (known(runs.id)!.unsure) {
      for (final a in draft.areas) {
        if (known(a.id) case final t?) _unsettled(t);
      }
    }
    if (!draft.changed) return;
    await s.run.does(
        'changing the cleaning plan',
        () => s.chores
            .saveCleaningPlan(g, runs.id, draft.request, show: draft.show));
  }

  Future<void> _swapWeek(Seat s, CleaningPlan runs) async {
    final mine = [
      for (final w in runs.swaps)
        if (known(w.id) != null) w
    ];
    if (mine.isNotEmpty && plan.nextInt(3) == 0) {
      final swap = pick(mine);
      say(s, 'takes back the swap ${_id(swap.id)}');
      ended(known(swap.id)!, s);
      await s.run.does(
          'taking back a swap',
          () =>
              s.chores.swapCleaningWeek(g, runs.id, swap.toJson(), undo: true));
      return;
    }
    final there = runs.people.where(livingIds.contains).toList();
    if (there.length < 2) return;
    final ahead = plan.nextInt(3);
    final a = pick(there), b = pick([...there]..remove(a));
    final week = ahead == 0 ? null : runs.week(ahead);
    // Two with the week off have nothing to swap.
    if (week != null &&
        !week.holders.values.any((h) => h.contains(a) != h.contains(b))) {
      return;
    }
    final t = born('w', s);
    // The open week is rows, and what they are now depends on who was first;
    // a plan that another came before takes its swaps along.
    // One changed by somebody else since may have no such week any more.
    final it = known(runs.id)!;
    if (ahead == 0 || it.unsure || it.writers.any((w) => w != s.person.phone)) {
      t.unsure = true;
    }
    final swap = CleaningSwap(
        id: _idFor(t), weekOn: week?.on ?? runs.weekOn, a: a, b: b);
    say(
        s,
        'swaps ${who(a)} and ${who(b)} in the week of '
        '${cleaningDate(swap.weekOn)}: ${t.tag}');
    await s.run.does('swapping a week',
        () => s.chores.swapCleaningWeek(g, runs.id, swap.toJson()));
  }

  /// A week's turn at an area is done, or it is not after all.
  Future<bool> _doArea(Seat s) async {
    final rows = _untold(s)
        ? const <CurrentChore>[]
        : [
            for (final c in await _chores(s, areas: true))
              if (c.pendingAssignment != null) c
          ];
    if (rows.isEmpty) return false;
    final c = pick(rows), done = c.pendingAssignment!.status == 'completed';
    say(s, '${done ? 'takes back' : 'does'} "${c.chore.name}" this week');
    _turnedWithSubtasks(named(c.chore.name)!, s);
    await s.run.does(
        'doing an area',
        () => done
            ? s.chores.undoOfflineFirst(c.chore.id,
                groupId: g, turnId: c.pendingAssignment!.id)
            : s.chores.completeOfflineFirst(c.chore.id, groupId: g));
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
    if (r == null && _untold(s)) _outUnsaved.add(t.tag);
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
    // The other tab was quicker with either.
    if (named(r.title) == null || (of != null && _meal(of) == null)) {
      return false;
    }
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
    // An older server knows no link: the note goes up without.
    if (of != null && !old) t.links['link'] = of;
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
    if (_untold(s)) {
      _forUntold.add(t.tag);
    } else if (of != null) {
      t.links[meal != null ? 'meal' : 'chore'] = of;
    }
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
    if (_untold(s)) {
      _receiptUntold.add(l.tag);
    } else {
      l.links['receipt'] = x.tag;
    }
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
    if (!_may(s)) return false;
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
    if (mix == Mix.tabs && plan.nextInt(3) == 0) return _tabs(s.person);
    final bad = const {Mix.bad, Mix.tabs, Mix.old}.contains(mix);
    switch (plan.nextInt(bad ? 14 : 9)) {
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

  /// A tab that died while it sent something in the background is no seat.
  void _deadAreGone() {
    for (final p in people) {
      for (final seat in [p.secondSeat, p.seat]) {
        if (seat != null && !seat.run.alive) p.rises(seat.run);
      }
    }
  }

  /// What was done before is saved: the app answers a tap only once it is.
  Future<void> _kill(Person p) async {
    p.seat = p.secondSeat = null;
    await p.phone.kill();
    p.phone.killed = true;
  }

  /// The app is opened in a second tab, or one of the two is closed or
  /// loaded anew.
  Future<void> _tabs(Person p) async {
    final phone = p.phone;
    if (!phone.web || p.seat == null || phone.killed) return;
    if (p.secondSeat == null) return _opensTab(p);
    final gone = pick([p.seat!, p.secondSeat!]);
    final again = plan.nextBool();
    note('${gone.run.label} is ${again ? 'loaded anew' : 'closed'}');
    await phone.closeTab(gone.run);
    p.rises(gone.run);
    if (again) await _opensTab(p);
  }

  Future<void> _opensTab(Person p) async {
    final run = await p.phone.openTab();
    note('${p.name} opens the app in another tab (${run.label})');
    if (!run.inside(() => run.app.read(authStateProvider))) {
      wrong('${p.name} is signed out in a new tab');
      return;
    }
    final seat = Seat(this, p, run);
    if (await seat.open()) p.secondSeat = seat;
  }

  /// What [phone] was writing when it died may or may not be written.
  void _unsureOf(Phone phone) {
    for (final thing in _touched) {
      if (thing.writers.contains(phone)) thing.unsure = true;
    }
  }

  Future<void> _reopen(Person p) async {
    note('${p.phone.name} is opened again');
    p.seat = p.secondSeat = null;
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
    if (await seat.open()) {
      p
        ..seat = seat
        ..satIn = seat.run;
    }
  }

  Future<void> _pause(int most) =>
      Future<void>.delayed(Duration(milliseconds: plan.nextInt(most + 1)));

  // --------------------------------------------------------------- people

  static const _password = 'storm-Passw0rd-9!';
  int _movedIn = 0;
  bool _cameBack = false;

  Person _personOf(AppRun run) =>
      people.firstWhere((p) => identical(p.phone, run.phone));

  /// [p] opens the app for the first time: as a guest, or with an account
  /// they can sign out of and into again.
  Future<void> _arrives(Person p, {required bool guest}) async {
    final run = p.phone.run;
    await run.start();
    final id = await run.does('starting', () async {
      if (guest) {
        await run.auth.createGuest(firstName: p.name);
      } else {
        p.email = 'storm.${DateTime.now().microsecondsSinceEpoch}.${p.n}'
            '@example.com';
        final made = await run.auth.register(RegisterRequest(
            email: p.email!,
            password: _password,
            firstName: p.name,
            lastName: 'Storm'));
        if (made.session == null) {
          throw StateError('this server wants a code sent by mail');
        }
      }
      run.app.read(authStateProvider.notifier).state = true;
      return (run.auth.cachedMe ?? await run.auth.getMe()).id;
    });
    if (id == null) throw StateError('${p.name} could not start');
    p.id = id;
  }

  /// [p] moves in, invited by [host].
  Future<bool> _movesIn(Person p, Person host) async {
    final from = host.phone.run, run = p.phone.run;
    final invite = await from.does('inviting', () async {
      final service = await from.app.read(groupServiceProviderAsync.future);
      return service.inviteMember(g, const InviteMemberRequest(role: 'member'));
    },
        mayFail:
            p.joined == 0 && _movedIn > 0 && g.isNotEmpty && things.length > 1);
    if (invite == null) return false;
    final joined = await run.does('joining', () async {
      final service = await run.app.read(groupServiceProviderAsync.future);
      await service.joinGroup(JoinGroupRequest(code: invite.code));
      return true;
    });
    if (joined != true) return false;
    p
      ..member = true
      ..joined = ++_movedIn;
    return true;
  }

  /// Who lives there is the server's to say: a leave whose answer was lost
  /// still happened.
  /// The server's own rows: whoever could be asked may be signed out, or
  /// the one who has just left.
  Future<void> _whoLivesHere() async {
    final lives = {
      for (final row in await world.rows('SELECT user_id::text AS id FROM '
          "group_memberships WHERE group_id = '$g' AND left_at IS NULL"))
        row['id'] as String
    };
    for (final p in people) {
      if (p.member && !lives.contains(p.id)) {
        note('  ${p.name} no longer lives there');
        p
          ..member = false
          ..seat = null;
      } else if (!p.member && lives.contains(p.id)) {
        note('  ${p.name} lives there again');
        p.member = true;
      }
    }
  }

  /// What [phone] had not sent is refused from now on, or its phone is
  /// gone: it may have arrived or not.
  void _unsureAllOf(Phone phone) {
    for (final thing in things.values) {
      if (thing.writers.contains(phone)) thing.unsure = true;
    }
  }

  /// Someone is no longer who an expense, a payment, a repeating expense or
  /// a chore still on its way names: the server may refuse it for that, and
  /// that is not timing alone.
  void _unsureOfThoseNamingPeople() {
    for (final thing in things.values) {
      if (thing.writers.isNotEmpty &&
          const {'expense', 'payment', 'bill', 'chore'}.contains(thing.kind)) {
        thing.unsure = true;
      }
    }
  }

  Future<void> _peopleChange() async {
    switch (plan.nextInt(8)) {
      case 0 || 1:
        await _leaves();
      case 2 || 3:
        await _removed();
      case 4:
        await _letBackIn();
      case 5 || 6:
        await _signsOut();
      case 7:
        await _thatWasMe();
    }
  }

  /// The seats whose phone has a network: who would remove a housemate, or
  /// leave, with the offline bar on screen?
  List<Seat> get _reaching => [
        for (final s in seats)
          if (s.person.phone.online) s
      ];

  Future<void> _leaves() async {
    final at = _reaching;
    if (living.length <= 2 || at.isEmpty) return;
    final s = pick(at), p = s.person;
    say(s, 'leaves the household');
    // They went to its settings for that, and leaving a screen sends what
    // was done on it.
    await s.run.does('sending the changes of a visit',
        () => s.run.coordinator.flushSession(reason: 'storm: to the settings'),
        mayFail: true);
    await s.run.does('leaving the household',
        () => s.run.app.read(leaveHouseholdProvider)(g, p.id),
        mayFail: true);
    await _whoLivesHere();
    if (!p.member) _unsureOfThoseNamingPeople();
  }

  Future<void> _removed() async {
    if (living.length <= 2) return;
    final pairs = [
      for (final s in _reaching)
        for (final other in living)
          if (other.joined > s.person.joined) (s, other)
    ];
    if (pairs.isEmpty) return;
    final (s, gone) = pick(pairs);
    say(s, 'removes ${gone.name}');
    await s.run.does('removing someone', () async {
      final service = await s.run.app.read(groupServiceProviderAsync.future);
      await service.removeMember(g, gone.id);
    }, mayFail: true);
    await _whoLivesHere();
    if (gone.member) return;
    gone.removedBy = s.person;
    _unsureAllOf(gone.phone);
    _unsureOfThoseNamingPeople();
  }

  Future<void> _letBackIn() async {
    final out = [
      for (final p in people)
        if (!p.member &&
            !p.lost &&
            p.removedBy?.seat != null &&
            p.removedBy!.phone.online)
          p
    ];
    if (out.isEmpty) return;
    final p = pick(out), by = p.removedBy!.seat!;
    say(by, 'lets ${p.name} back in');
    await by.run.does('undoing a removal', () async {
      final service = await by.run.app.read(groupServiceProviderAsync.future);
      await service.restoreMember(g, p.id);
    }, mayFail: true);
    await _whoLivesHere();
    if (!p.member) return;
    p.removedBy = null;
    await _comesBack(p);
  }

  /// Someone who lives there again opens the app, which reads their
  /// households.
  Future<void> _comesBack(Person p) async {
    if (p.signedOut) return;
    if (p.phone.run.alive) await p.phone.kill();
    final run = await p.phone.open();
    // What they had not sent when they were removed was refused since, or
    // goes out now: the life no longer says what became of it.
    for (final op
        in p.phone.select('SELECT entity_id, payload_json FROM outbox_ops')) {
      for (final thing
          in _about(op['entity_id'] as String?, op['payload_json'] as String)) {
        thing.unsure = true;
      }
    }
    final failed = await run.does(
            'reading failed changes', () => run.db.getFailedOutboxOps()) ??
        const <OutboxOp>[];
    for (final op in failed) {
      await run.does('discarding a failed change',
          () => run.coordinator.discardFailedOp(op.id));
    }
    await _sit(p);
  }

  Future<void> _signsOut() async {
    final able = [
      for (final s in _reaching)
        if (s.person.email != null) s
    ];
    if (able.isEmpty) return;
    final s = pick(able), p = s.person, run = s.run;
    // The account page sends what is queued first, and keeps the person
    // while something still waits.
    await run.does('sending what is queued',
        () => run.coordinator.flushSession(reason: 'storm: signing out'),
        mayFail: true);
    final waiting = p.phone
        .select('SELECT COUNT(*) AS c FROM outbox_ops')
        .first['c'] as int;
    if (waiting != 0 || run.underWay != 0) {
      say(s, 'would sign out, but changes are still waiting');
      return;
    }
    // And asks which stays of a change that met a housemate's: their side
    // of it is on this phone alone, which signing out wipes.
    final met = p.phone
        .select('SELECT COUNT(*) AS c FROM conflicts WHERE resolved_at IS NULL')
        .first['c'] as int;
    if (met != 0) {
      say(s, 'would sign out, and is asked which of two changes stays');
      return;
    }
    say(s, 'signs out');
    s.close();
    await run.does('signing out', () async {
      await run.auth.logout();
      run.app.read(authStateProvider.notifier).state = false;
      await run.db.clearAllUserData();
    });
    p
      ..seat = null
      ..signedOut = true;
  }

  Future<void> _signsIn(Person p) async {
    if (!p.phone.online) return;
    // On the app as it was left, or opened anew.
    if (!p.phone.run.alive || plan.nextBool()) {
      if (p.phone.run.alive) await p.phone.kill();
      await p.phone.open();
    }
    final run = p.phone.run;
    note('${p.name} signs in again (${run.label})');
    final ok = await run.does('signing in', () async {
      await run.auth.login(LoginRequest(email: p.email!, password: _password));
      run.app.read(authStateProvider.notifier).state = true;
      return true;
    }, mayFail: true);
    if (ok != true) return;
    p.signedOut = false;
    if (p.member) await _sit(p);
  }

  /// A guest loses their phone, comes back as a new guest on a new one and
  /// says the lost one was them; a housemate says so too, and everything
  /// the lost one did is the new one's.
  Future<void> _thatWasMe() async {
    if (_cameBack || living.length < 3) return;
    final guests = [
      for (final p in living)
        if (p.email == null && !p.lost && p != people.first) p
    ];
    if (guests.isEmpty) return;
    final lost = guests.first;
    final others = [
      for (final s in seats)
        if (s.person != lost && s.person.phone.online) s
    ];
    if (others.isEmpty) return;
    _cameBack = true;
    note('${lost.name} loses their phone');
    if (lost.phone.run.alive) await lost.phone.kill();
    lost
      ..lost = true
      ..seat = null;
    _unsureAllOf(lost.phone);
    // Hours pass, for them alone: after two the server takes a guest for
    // lost.
    await world.exec('UPDATE users SET guest_last_seen_at = '
        "now() - interval '3 hours' WHERE id = '${lost.id}'");
    final back = Person(
        people.length, Phone(this, people.length + 1, node: people.length));
    people.add(back);
    await _arrives(back, guest: true);
    if (!await _movesIn(back, pick(others).person)) return;
    note('${back.name} is ${lost.name} on a new phone, and says so');
    final run = back.phone.run;
    await run.does('saying "that was me"', () async {
      final service = await run.app.read(groupServiceProviderAsync.future);
      await service.claimMember(g, lost.id);
    }, mayFail: true);
    final yes = pick(others);
    say(yes, 'says it is them');
    await yes.run.does('saying who someone is', () async {
      final service = await yes.run.app.read(groupServiceProviderAsync.future);
      await service.confirmMemberClaim(g, lost.id);
    }, mayFail: true);
    await _whoLivesHere();
    if (!lost.member) {
      back.joined = lost.joined;
      for (final thing in things.values) {
        if (thing.by == lost.id) thing.by = back.id;
      }
      _unsureOfThoseNamingPeople();
    }
    await _sit(back);
  }

  /// Nobody who no longer lives there is shown the household, by the server
  /// or by their own phone. Of its money they still read what they are in.
  Future<void> _formerSeeNothing() async {
    for (final p in people) {
      if (p.member || p.lost || p.signedOut || p.joined == 0) continue;
      final at = 'group_id=$g';
      for (final path in [
        '/lists?$at',
        '/lists/$listId/items',
        '/chores/current?$at',
        '/pinwall/posts?$at',
        '/recurring-expenses?$at',
        '/meal-plans?$at&from=${day(0)}&to=${day(days - 1)}',
        '/recipes/cooks?$at',
      ]) {
        final answer = await ask(p, 'GET', path);
        if (answer.ok && answer.rows.isNotEmpty) {
          wrong('${p.name} no longer lives there, and the server still '
              'answers them GET $path: $answer');
        }
      }
      final expenses = await ask(p, 'GET', '/expenses?$at&limit=100');
      for (final e in expenses.ok ? expenses.rows : const <Map>[]) {
        final shares = e['splits'];
        final theirs = e['payer_id'] == p.id ||
            e['created_by'] == p.id ||
            shares is List &&
                shares.any((s) => s is Map && s['user_id'] == p.id);
        if (!theirs) {
          wrong('${p.name} no longer lives there, and is told of an expense '
              'they have no part in: ${jsonEncode(e)}');
        }
      }
      final payments =
          await ask(p, 'GET', '/finance/settlements?$at&limit=100');
      for (final s in payments.ok ? payments.rows : const <Map>[]) {
        if (s['from_user_id'] != p.id && s['to_user_id'] != p.id) {
          wrong('${p.name} no longer lives there, and is told of a payment '
              'between others: ${jsonEncode(s)}');
        }
      }
      // Their phone, where the app was open on the household.
      final run = p.phone.run;
      if (!run.alive || !identical(p.satIn, run)) continue;
      final patience = Patience(this, const Duration(seconds: 10));
      while (true) {
        final still = await run.does(
            'reading the households',
            () async => (await run.app.read(groupRepositoryProvider.future))
                .getCachedGroup(g));
        if (still == null) break;
        if (patience.over) {
          wrong('${run.label} still shows the household, where ${p.name} '
              'no longer lives');
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    }
  }

  // ----------------------------------------------------------------- life

  /// [s] does something.
  Future<void> _does(Seat s) async {
    final all = _steps.fold(0, (sum, step) => sum + step.$1);
    for (var tries = 0; tries < 6 && s.run.alive; tries++) {
      var roll = plan.nextInt(all);
      final step = _steps.firstWhere((step) => (roll -= step.$1) < 0);
      if (await step.$2(s)) break;
    }
  }

  /// Whether the household was set up, so that there is something to judge.
  bool _begun = false;

  /// The server had no time to set the household up (it timed out, or said
  /// it is busy: a machine doing too much else). Nothing was lived yet.
  bool get neverBegan =>
      !_begun &&
      faults.any((fault) => RegExp(r'timed out|\b503\b').hasMatch(fault));

  Future<void> live() async {
    try {
      await _begin();
      await _rounds(1, rounds);
    } catch (e, st) {
      wrong('the life itself broke: $e\n$st');
    } finally {
      ends();
    }
  }

  /// Every round but the last, on an older server. The apps stay open.
  Future<void> livesOnTheOld() async {
    try {
      await _begin();
      await _rounds(1, rounds - 1);
    } catch (e, st) {
      wrong('the life itself broke: $e\n$st');
    }
  }

  /// The last round, on the server that took the older one's place.
  Future<void> upgraded() async {
    try {
      if (faults.isNotEmpty) return;
      note('—— the server was updated ——');
      old = false;
      _metTheOld.addAll([for (final p in people) ...p.phone.pages]);
      await _rounds(rounds, rounds);
    } catch (e, st) {
      wrong('the life itself broke: $e\n$st');
    } finally {
      ends();
    }
  }

  bool _ended = false;

  /// Every phone is put away.
  void ends() {
    if (_ended) return;
    _ended = true;
    for (final p in people) {
      p.phone.dispose();
    }
  }

  Future<void> _rounds(int first, int last) async {
    for (var round = first; round <= last && faults.isEmpty; round++) {
      note('—— round $round ——');
      for (var step = 0; step < steps && faults.isEmpty; step++) {
        _deadAreGone();
        for (final p in living) {
          if (p.phone.killed &&
              !p.lost &&
              !p.signedOut &&
              plan.nextInt(3) == 0) {
            await _reopen(p);
          }
        }
        if (mix == Mix.people) {
          for (final p in [...people]) {
            if (p.signedOut && plan.nextInt(4) == 0) await _signsIn(p);
          }
          if (plan.nextInt(5) == 0) await _peopleChange();
        }
        if (plan.nextInt(4) == 0) await _weather();
        final at = seats;
        if (at.isEmpty) continue;
        final s = pick(at);
        _touched.clear();
        final both = [
          for (final other in at)
            if (identical(other.person, s.person)) other
        ];
        if (both.length > 1 && plan.nextInt(3) == 0) {
          note('both tabs of ${s.person.name} at once:');
          _racers = {};
          await Future.wait([for (final tab in both) _does(tab)]);
          _racers = null;
        } else {
          await _does(s);
        }
        // Killed while it was written: written or not.
        for (final seat in both) {
          if (seat.run.alive) continue;
          note('  ${seat.run.label} died in the middle of that');
          seat.person.rises(seat.run);
          if (seat.person.seat == null) seat.person.phone.killed = true;
          _unsureOf(seat.person.phone);
        }
        await _pause(mix == Mix.calm ? 30 : 60);
      }
      await _quiet();
    }
  }

  /// An app is opened in the moment a housemate changes things: its first
  /// reads are answered, the changes land, and only then does its live
  /// stream join. What happened in between is in neither the reads nor the
  /// stream, unless the stream starts with it.
  Future<void> opensAmidChanges() async {
    try {
      await _begin();
      final ada = people[0].seat!, ben = people[1];
      Future<void> sends() => ada.run.does('sending the changes of a visit',
          () => ada.run.coordinator.flushSession(reason: 'storm: a visit'));
      await _addExpense(ada);
      await _addExpense(ada);
      await _addRecipe(ada);
      await sends();
      await _quiet();
      if (faults.isNotEmpty) return;
      note('${ben.phone.name} is opened on a network slow to connect');
      ben.phone.streamTakes = 1500;
      await _reopen(ben);
      // Its reads are answered; its stream has not joined.
      await Future<void>.delayed(const Duration(milliseconds: 600));
      await _deleteExpense(ada);
      await _planMeal(ada);
      await _addNote(ada);
      await sends();
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      ben.phone.streamTakes = 0;
      await _quiet();
    } catch (e, st) {
      wrong('the life itself broke: $e\n$st');
    } finally {
      for (final p in people) {
        p.phone.dispose();
      }
    }
  }

  Future<void> _begin() async {
    final count = (mix == Mix.people ? 3 : 2) + plan.nextInt(2);
    for (var i = 0; i < count; i++) {
      // Two of them in a browser, one on a phone.
      final web = mix == Mix.tabs && i != 1;
      people.add(Person(i, Phone(this, i + 1, web: web, node: i)));
    }
    for (final p in people) {
      // Where people come and go, the second is a guest (who can lose their
      // phone) and the others have accounts (which they can sign out of).
      await _arrives(p, guest: mix != Mix.people || p.n == 1);
      if (p == people.first) {
        final run = p.phone.run;
        final home = await run.does('making the household', () async {
          final service = await run.app.read(groupServiceProviderAsync.future);
          return service.createGroup(const CreateGroupRequest(
              name: 'h0 v1', currency: 'EUR', timeZone: 'UTC'));
        });
        g = home!.id;
        things['h0'] = Thing('h0');
        p
          ..member = true
          ..joined = ++_movedIn;
      } else if (!await _movesIn(p, people.first)) {
        throw StateError('${p.name} could not move in');
      }
    }
    final list = await ask(people.first, 'POST', '/lists',
        body: {'group_id': g, 'name': 'Groceries', 'type': 'shopping'});
    if (!list.ok) throw StateError('no list: $list');
    listId = list.map['id'] as String;
    // Asked for here and not by a phone, whose answers are what counts as
    // given: one that is quick puts something on the list before its own first
    // read of it is answered.
    _given.add(listId);
    for (final p in people) {
      await _sit(p);
      if (p.phone.web) await _opensTab(p);
    }
    note('seed $seed, ${mix.name}: ${[
      for (final p in people) p.name
    ].join(', ')} live in $g');
    _begun = faults.isEmpty;
  }

  // ----------------------------------------------------------------- laws

  /// The storm stops, everything queued is sent, and then every law must
  /// hold. Nobody pulls to refresh.
  Future<void> _quiet() async {
    note('—— quiet ——');
    _deadAreGone();
    for (final p in people) {
      final phone = p.phone;
      phone.reaches = true;
      phone.radio.set(true);
      phone.losesAnswers = phone.losesRequests = 0;
      phone.diesOnAnswer = 0;
      phone.latency = 3;
      phone.cursorExpires = false;
      if (p.member &&
          !p.lost &&
          !p.signedOut &&
          (phone.killed ||
              !phone.run.alive ||
              !old && _metTheOld.contains(phone.run))) {
        await _reopen(p);
      }
    }
    if (mix == Mix.old && !old) await _sendsWhatWaited();
    for (final p in [...people]) {
      if (p.signedOut) await _signsIn(p);
      if (p.member &&
          !p.lost &&
          !p.signedOut &&
          p.seat == null &&
          p.phone.run.alive) {
        await _sit(p);
      }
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
    await _formerSeeNothing();
    // The life and the server agree from here.
    for (final thing in things.values) {
      if (_keptBack(thing.kind, thing.tag)) continue;
      final rows =
          truth.where((r) => r.tag == thing.tag && r.kind == thing.kind);
      thing.gone = rows.isEmpty;
      if (rows.isNotEmpty) thing.v = rows.first.v;
      // Nobody can say what became of a change to it (its person was
      // removed while it waited, and dropped it when they were back): what
      // it is of, and whether it is ticked, is then what the server says, as
      // its words are.
      if (thing.unsure && rows.isNotEmpty) {
        if (!rows.first.sig.contains(' ticked for ')) _ticked.remove(thing.tag);
        thing.links.removeWhere((what, tag) =>
            rows.first.links[what] !=
            truth.where((r) => r.tag == tag).firstOrNull?.id);
      }
      thing.open
        ..clear()
        ..add(thing.v);
      // A phone that is not here (its person was removed, or left) may
      // still hold what they did to it, and send it when they are back: an
      // answer to a payment is theirs to give even then (D-82).
      final away = thing.writers
          .where((phone) => !seats.any((s) => s.person.phone == phone))
          .toSet();
      thing.writers
        ..clear()
        ..addAll(away);
      thing.unsure = away.isNotEmpty;
      thing.raced = false;
    }
    _refusals.clear();
  }

  /// The updated server takes what the older one could not: an app opened
  /// again sends the cooks it kept as soon as it has read the cooks, and a
  /// dinner eaten out when its person says so, among the failed changes.
  Future<void> _sendsWhatWaited() async {
    for (final s in seats) {
      await s.cooked;
      await s.run.does(
          'sending failed changes again', () => s.run.coordinator.retryFailed(),
          mayFail: true);
    }
  }

  static bool _tooNew(String? error) =>
      error?.contains(MealPlanRepository.entriesUnsupportedError) ?? false;

  Future<void> _sendEverything() async {
    final patience = Patience(this, const Duration(seconds: 45));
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
        final ops = s.person.phone
            .select('SELECT type, entity_id, attempt_count, payload_json '
                'FROM outbox_ops');
        final refused = {
          for (final op in ops)
            if ((op['attempt_count'] as int) >= 10 &&
                (op['type'] as String).startsWith('create'))
              op['entity_id']
        }.whereType<String>();
        // A change to something whose create the server refused waits with
        // it, for the person to send both again or drop them.
        waiting += ops
            .where((op) =>
                (op['attempt_count'] as int) < 10 &&
                !refused
                    .any((id) => (op['payload_json'] as String).contains(id)))
            .length;
        waiting += run.underWay;
      }
      if (waiting == 0) return;
      if (patience.over) {
        for (final s in seats) {
          for (final op in s.person.phone
              .select('SELECT type, entity_id, attempt_count, last_error, '
                  'payload_json FROM outbox_ops')) {
            wrong('${s.run.label} still has ${op['type']} of '
                '${_id(op['entity_id'] as String?)} queued, and does not '
                'send it (${op['attempt_count']} tries): '
                '${op['last_error']} ${op['payload_json']}');
          }
        }
        if (faults.isEmpty) wrong('requests are still under way');
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
  }

  Iterable<Thing> _about(String? id, String text) {
    final named = {
      things[_tagOfId[id]],
      for (final m in _uuid.allMatches(text)) things[_tagOfId[m[0]]],
      for (final m in _texts.allMatches(text)) things['${m[1]}${m[2]}'],
    }.whereType<Thing>();
    return {
      ...named,
      // A tick is of its chore's turn, which somebody may have ended.
      for (final t in named)
        if (t.kind == 'subtask')
          if (things[t.links['chore']] case final chore?) chore,
    };
  }

  static bool _changedUnder(Thing t) =>
      t.gone || t.unsure || t.raced || t.writers.length > 1;

  /// No change was given up on, unless what it was about is gone. The
  /// person drops each such change. What only waited on it is not theirs
  /// to drop: a note about an expense the server refused goes out without
  /// it, and that note's edit behind the note. So each pass judges what
  /// waits on nothing else that failed, then everything is sent again: a
  /// change that still stands as failed after that was given up on.
  Future<void> _noneGivenUp() async {
    for (var pass = 0; pass < 5; pass++) {
      var dropped = false;
      for (final s in seats) {
        final failed = await s.run.does('reading failed changes',
                () => s.run.db.getFailedOutboxOps()) ??
            const <OutboxOp>[];
        // It waits on the create of what it names, and a change to
        // something on that thing's own create.
        bool waits(OutboxOp op) => failed.any((other) =>
            other.id != op.id &&
            other.entityId != null &&
            (op.entityId == other.entityId
                ? other.type.startsWith('create') &&
                    !op.type.startsWith('create')
                : op.payloadJson.contains(other.entityId!)));
        for (final op in failed.where((op) => !waits(op))) {
          // Its person keeps it until the server is updated.
          if (old && _tooNew(op.lastError)) continue;
          final why = [
            for (final t in _about(op.entityId, op.payloadJson))
              if (_changedUnder(t)) t.tag
          ];
          if (why.isEmpty) {
            wrong('${s.run.label} gave up on ${op.type} of '
                '${_id(op.entityId)}: ${op.lastError} ${op.payloadJson}');
          } else {
            note('${s.run.label} gave up on ${op.type} of '
                '${_id(op.entityId)} (${why.join(', ')} changed under it): '
                '${op.lastError}');
          }
          await s.run.does('discarding a failed change',
              () => s.run.coordinator.discardFailedOp(op.id));
          dropped = true;
        }
      }
      if (!dropped) return;
      await _sendEverything();
    }
    wrong('changes still stand as failed after five rounds of dropping');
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
    final patience = Patience(this, const Duration(seconds: 15));
    // What the server has is read once a person, and again when a phone has
    // asked for something since, or a while has passed: read for every look,
    // it used up the thousand questions a person may ask at once.
    final read = <Person, List<Shown>>{};
    final age = Stopwatch()..start();
    var seen = moves;
    for (var looks = 1;; looks++) {
      final differences = <String>[];
      List<Shown>? truth;
      if (old) {
        // Its live news says less than what the screens of today listen to:
        // here people pull to refresh.
        await Future.wait([for (final s in seats) s.readAll()]);
      }
      if (old || moves != seen || age.elapsed > const Duration(seconds: 3)) {
        read.clear();
        age.reset();
        seen = moves;
      }
      for (final s in seats) {
        final server = read[s.person] ??= await held(s.person);
        truth ??= server;
        final has = _byKind(server),
            shows = _byKind([
              for (final row in await s.shown())
                if (!_keptBack(row.kind, row.tag)) row
            ]);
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
      if (differences.isEmpty) {
        return truth ?? await held(living.firstWhere((p) => !p.lost));
      }
      // On an older server each look is a request.
      if (old ? looks > 25 : patience.over) {
        differences.forEach(wrong);
        // What each phone still holds says why.
        for (final s in seats) {
          for (final op in s.person.phone
              .select('SELECT type, entity_id, attempt_count, last_error, '
                  'payload_json FROM outbox_ops')) {
            note('  ${s.run.label} holds ${op['type']} of '
                '${_id(op['entity_id'] as String?)} (${op['attempt_count']} '
                'tries, ${op['last_error']}): ${op['payload_json']}');
          }
        }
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
      if (thing.unsure || _keptBack(thing.kind, thing.tag)) continue;
      if (thing.gone) {
        if (found != null) {
          wrong('the ${thing.kind} ${thing.tag} was deleted and is back: '
              '${found.sig}');
        }
        continue;
      }
      if (found == null) {
        // The server takes a recipe's dinners and cooks away with it. Its
        // recipe is gone, or nobody can say (deleted by someone who was
        // then removed, whose phone sent it later): whoever had not heard
        // could still plan and cook it meanwhile.
        final recipe = things[thing.links['recipe']];
        if (const {'meal', 'cook'}.contains(thing.kind) &&
            recipe != null &&
            (recipe.gone || recipe.unsure) &&
            rows[recipe.tag] == null) {
          continue;
        }
        wrong('the ${thing.kind} ${thing.text} is lost');
        continue;
      }
      final allowed = thing.writers.length > 1 || thing.raced
          ? thing.open.toSet()
          : {thing.open.last};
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
    // From an older server the app learns by a refusal what it does not
    // take. A change it then gave up on is found by [_noneGivenUp].
    if (old) return;
    for (final r in _refusals) {
      // Who may remove or let back whom depends on who is there by then,
      // and someone who no longer lives there is refused for that.
      if (r.what.contains('/members') || !_personOf(r.run).member) continue;
      if (_about(null, '${r.what} ${r.sent}').any(_changedUnder)) continue;
      wrong('the server refused what ${r.run.label} sent, and nothing had '
          'changed under it: ${r.what} ${r.sent} -> ${r.status} ${r.said}');
    }
  }
}
