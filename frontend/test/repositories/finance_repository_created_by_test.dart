import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/services/finance_service.dart';
import 'package:mitlist/storage/app_database.dart' hide FinanceSummary;

const _groupId = '11111111-1111-1111-1111-111111111111';
const _me = '22222222-2222-2222-2222-222222222222';
const _sam = '44444444-4444-4444-4444-444444444444';

Map<String, dynamic> _json(String id, {String? createdBy}) => {
      'id': id,
      'group_id': _groupId,
      'payer_id': _sam,
      'amount': 2000,
      'base_amount': 2000,
      'description': 'Shop',
      'category': 'groceries',
      'currency': 'EUR',
      'date': '2026-12-01T00:00:00Z',
      'created_at': '2026-12-01T10:00:00Z',
      'updated_at': '2026-12-01T10:00:00Z',
      'splits': [
        {
          'id': 's-$id',
          'expense_id': id,
          'user_id': _sam,
          'amount': 2000,
          'is_settled': true,
          'created_at': '2026-12-01T10:00:00Z',
        },
      ],
      if (createdBy != null) 'created_by': createdBy,
    };

class _Server implements FinanceService {
  _Server(this.expenses);
  final List<Expense> expenses;

  @override
  Future<List<Expense>> listExpenses(String groupId,
          {int limit = 50, int offset = 0}) async =>
      expenses;

  @override
  Future<FinanceSummary> getFinanceSummary(String groupId) async =>
      const FinanceSummary(balances: [], reimbursements: []);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  // D-82: whoever added an expense someone else paid may delete it. The
  // list says who (created_by), and the device keeps it, so the Money row
  // offers Delete offline too.
  test('who added an expense survives the offline copy', () async {
    final db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    addTearDown(db.close);
    final repo = FinanceRepository(
      db: db,
      remote: _Server([
        Expense.fromJson(_json('e-mine', createdBy: _me)),
        Expense.fromJson(_json('e-sams')),
      ]),
    );

    await repo.refreshGroup(_groupId);
    final cached = {
      for (final e in await repo.getExpensesByGroupOnce(_groupId)) e.id: e,
    };

    expect(cached['e-mine']!.createdBy, _me);
    expect(cached['e-mine']!.involves(_me), isFalse);
    expect(cached['e-mine']!.deletableBy(_me), isTrue);
    expect(cached['e-sams']!.createdBy, isNull);
    expect(cached['e-sams']!.deletableBy(_me), isFalse);
    expect(cached['e-sams']!.deletableBy(_sam), isTrue);
  });

  test('an older server sends no created_by: as before', () {
    final e = Expense.fromJson(_json('e1')..remove('splits'));
    expect(e.createdBy, isNull);
    expect(e.deletableBy(_me), isNull, reason: 'split unknown: server decides');
    expect(e.toJson().containsKey('created_by'), isFalse);
    expect(
      Expense.fromJson(_json('e2', createdBy: _me)).toJson()['created_by'],
      _me,
    );
  });

  test('a repeating expense is deletable by the people in it', () {
    RecurringExpense rule({String payer = _sam, bool? everyone = false}) =>
        RecurringExpense(
          id: 'r1',
          groupId: _groupId,
          payerId: payer,
          amount: 4000,
          description: 'Internet',
          category: 'utilities',
          currency: 'EUR',
          frequency: 'monthly',
          nextDue: DateTime.utc(2027, 1, 1),
          isActive: true,
          createdAt: DateTime.utc(2026, 1, 1),
          splitMode: 'equal',
          splitInputs: const [RecurringSplitInput(userId: _sam)],
          splitEveryone: everyone,
        );
    expect(rule().deletableBy(_me), isFalse);
    expect(rule().deletableBy(_sam), isTrue);
    expect(rule(payer: _me).deletableBy(_me), isTrue);
    expect(rule(everyone: true).deletableBy(_me), isTrue);
    expect(rule(everyone: null).deletableBy(_me), isNull);
  });
}
