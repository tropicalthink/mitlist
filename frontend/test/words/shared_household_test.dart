// An older app and this one in one household, through the real server.
//
// Each side writes what it sends to contracts/grocery (UPDATE=1 rewrites it;
// the older app's half was written by the code before the word list, at
// TINY_WORDS=false). backend/internal/api/handlers/grocery_contract_test.go
// posts both to the real handlers and keeps the answer in graph.json, which a
// phone of either kind reads here.
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/repositories/grocery_repository.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/services/canonical_display.dart';
import 'package:mitlist/services/learning_service.dart';
import 'package:mitlist/services/scan/canonical_link_service.dart';
import 'package:mitlist/services/scan/canonical_resolver_service.dart';
import 'package:mitlist/services/scan/receipt_purchase_matcher.dart';
import 'package:mitlist/services/words/word_layer.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/utils/uuid_validation.dart';

import '../support/fakes.dart';
import '../support/grocery_seed_test_helper.dart';
import '../support/words.dart';

const _home = '11111111-1111-1111-1111-111111111111';
const _me = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
const _dir = '../contracts/grocery';

class _Sent extends Interceptor {
  final List<Map<String, Object?>> requests = [];
  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    requests.add({
      'method': options.method,
      'path': options.path.replaceFirst('/groups/$_home/grocery', ''),
      'body': options.data,
    });
    handler.resolve(Response(requestOptions: options, statusCode: 200));
  }
}

/// What this phone sends after a shopping trip and two corrections.
Future<List<Map<String, Object?>>> _trip(
    List<String> bought, Map<String, String> means, String refused) async {
  final db = memoryDb();
  attachCatalog(db);
  final lists = FakeListService();
  final repo = ListRepository(db: db, remote: lists, autoSync: false);
  await repo.recordReceiptPurchases(
    groupId: _home,
    purchases: [
      for (final id in bought) ReceiptPurchase(canonicalItemId: id, name: id),
    ],
    purchasedAt: DateTime.utc(2026, 12, 20, 17),
  );
  final lessons = LearningService(db);
  for (final MapEntry(key: word, value: id) in means.entries) {
    await lessons.wordMeans(
        groupId: _home, userId: _me, word: word, canonicalItemId: id);
  }
  await lessons.wordIsNot(
      groupId: _home, userId: _me, word: 'zopf', canonicalItemId: refused);
  final sent = _Sent();
  final dio = Dio(BaseOptions(baseUrl: 'http://server'))
    ..interceptors.add(sent);
  final grocery = GroceryRepository(db: db, dio: dio);
  for (final op in await db.select(db.outboxOps).get()) {
    final payload = jsonDecode(op.payloadJson) as Map<String, dynamic>;
    if (op.type == 'recordPurchase') {
      sent.requests.add({
        'method': 'POST',
        'path': '/purchases',
        'body': {'events': payload['events']},
      });
    } else {
      await grocery.sendLesson(payload, idempotencyKey: op.idempotencyKey!);
    }
  }
  await db.close();
  return sent.requests;
}

/// [json] with the ids made at random numbered instead, from [first] on.
String _steady(Object json, int first) {
  final ids = <String, String>{};
  return '${const JsonEncoder.withIndent('  ').convert(json).replaceAllMapped(RegExp('[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[0-9a-f]{4}-[0-9a-f]{12}'), (m) => ids[m[0]!] ??= '${(first + ids.length).toString().padLeft(8, '0')}-0000-4000-8000-000000000000')}\n';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final update = Platform.environment['UPDATE'] == '1';

  test('what this app sends is what the server is tested with', () async {
    final sent = _steady(
        await (kTinyWords
            ? _trip(['milk', 'raisins', 'beans'],
                {'rosinchen': 'raisins', 'böhnchen': 'beans'}, 'milk_bread')
            : _trip(['milk', 'medlar'], {'blubberwasser': 'mineral_water'},
                'raisin_braid')),
        kTinyWords ? 200 : 100);
    final file = File('$_dir/${kTinyWords ? 'new' : 'old'}_app.json');
    if (update) {
      file
        ..createSync(recursive: true)
        ..writeAsStringSync(sent);
    }
    expect(sent, file.readAsStringSync());
  });

  test('either app reads what both have written', () async {
    final graph = File('$_dir/graph.json');
    if (!graph.existsSync()) fail('run grocery_contract_test.go first');
    final db = memoryDb();
    addTearDown(db.close);
    attachCatalog(db);
    setGroceryDisplayLang('en');
    addTearDown(() => setGroceryDisplayLang(null));
    await GroceryRepository(db: db, dio: Dio()).applyDeltaForTesting(
        _home, jsonDecode(graph.readAsStringSync()) as Map<String, dynamic>);

    // The older app has no such things of its own: it keeps them under the
    // server's id, as the household's.
    String here(String id) => kTinyWords ? id : apiCanonicalId(id);
    final raisins = here('raisins'), beans = here('beans');
    expect(await db.getGroupPurchaseCountsForPrior(groupId: _home),
        {'milk': 2, 'medlar': 1, raisins: 1, beans: 1});
    final names = {
      for (final row in await db
          .getCanonicalItemsByIds(['milk', 'medlar', raisins, beans]))
        row.id: (row.nameEn, row.nameDe, row.category.isNotEmpty),
    };
    expect(names[raisins], ('Raisins', 'Rosinen', true));
    expect(names[beans], ('Beans', 'Bohnen', true));
    expect(names.keys, containsAll(['milk', 'medlar']));

    final link = CanonicalLinkService(CanonicalResolverService(db));
    for (final (line, id) in [
      ('milk', 'milk'), ('Mispel', 'medlar'), ('Raisins', raisins), //
      ('Rosinen', raisins), ('rosinchen', raisins), ('böhnchen', beans),
      ('blubberwasser', 'mineral_water'),
    ]) {
      final linked = await link.resolveHighConfidence(line, _home);
      // The older app may not know a thing it never had by name, as before;
      // it may not take it for another.
      final strange = !kTinyWords && {'Raisins', 'Rosinen'}.contains(line);
      expect(linked, strange ? anyOf(id, isNull) : id, reason: line);
    }
    final refused = await link.resolveHighConfidence('zopf', _home);
    expect(refused, isNot('raisin_braid'));
    expect(refused, isNot('milk_bread'));
  });
}
