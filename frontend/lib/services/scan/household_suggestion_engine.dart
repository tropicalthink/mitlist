import '../restock_service.dart';
import 'grocery_suggestion_service.dart';
import 'suggestion_ranking.dart';

export 'suggestion_ranking.dart'
    show HouseholdSuggestion, HouseholdSuggestionSource;

/// [SuggestionRanking] with everything the app knows to offer: what the
/// household buys, what it runs low on, the catalog.
class HouseholdSuggestionEngine extends SuggestionRanking {
  /// The household's own things that match the query, likeliest first. Once
  /// this is set the catalog only adds lines under the ones already there: it
  /// answers after the keystroke, and a line must not move from under a
  /// finger or a glance.
  void setHousehold(List<GrocerySuggestion> suggestions) =>
      setGrocerySuggestions(HouseholdSuggestionSource.household, suggestions);

  void setGrocerySuggestions(
    HouseholdSuggestionSource source,
    List<GrocerySuggestion> suggestions,
  ) {
    assert(source != HouseholdSuggestionSource.product);
    offer(source, [
      for (var i = 0; i < suggestions.length; i++)
        SourceSuggestion(
          source: source,
          sourceIndex: i,
          canonicalItemId: suggestions[i].canonicalItemId,
          name: suggestions[i].name,
          category: suggestions[i].category,
          unit: suggestions[i].unit,
          household: suggestions[i].household,
          matched: suggestions[i].matched,
          taught: suggestions[i].taught,
        ),
    ]);
  }

  void setRestockSuggestions(List<RestockSuggestion> suggestions) {
    offer(HouseholdSuggestionSource.restock, [
      for (var i = 0; i < suggestions.length; i++)
        SourceSuggestion(
          source: HouseholdSuggestionSource.restock,
          sourceIndex: i,
          canonicalItemId: suggestions[i].canonicalItemId,
          name: suggestions[i].name,
        ),
    ]);
  }
}
