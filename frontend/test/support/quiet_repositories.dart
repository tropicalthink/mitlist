import 'package:mitlist/repositories/chore_repository.dart';
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/repositories/pinwall_repository.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/services/chore_service.dart';
import 'package:mitlist/services/pinwall_service.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/storage/app_database.dart';

import 'fakes.dart';

// Repositories with nothing to drain, for an OutboxCoordinator under test
// whose interesting work is the list repository's.

class _NoRecipes implements RecipeService {
  @override
  dynamic noSuchMethod(Invocation i) =>
      throw UnimplementedError('${i.memberName}');
}

class _NoChores implements ChoreService {
  @override
  dynamic noSuchMethod(Invocation i) =>
      throw UnimplementedError('${i.memberName}');
}

class _NoPinwall implements PinwallService {
  @override
  dynamic noSuchMethod(Invocation i) =>
      throw UnimplementedError('${i.memberName}');
}

class QuietFinanceRepository extends FinanceRepository {
  QuietFinanceRepository(AppDatabase db)
      : super(db: db, remote: FakeFinanceService());
  @override
  Future<void> drainOutboxOnce() async {}
}

class QuietRecipeRepository extends RecipeRepository {
  QuietRecipeRepository(AppDatabase db) : super(db: db, remote: _NoRecipes());
  @override
  Future<void> drainOutboxOnce() async {}
}

class QuietChoreRepository extends ChoreRepository {
  QuietChoreRepository(AppDatabase db) : super(db: db, remote: _NoChores());
  @override
  Future<void> drainOutboxOnce() async {}
}

class QuietPinwallRepository extends PinwallRepository {
  QuietPinwallRepository(AppDatabase db) : super(db: db, remote: _NoPinwall());
  @override
  Future<void> drainOutboxOnce() async {}
}
