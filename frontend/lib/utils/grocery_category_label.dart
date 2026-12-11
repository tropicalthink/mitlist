import '../l10n/app_localizations.dart';

/// The grocery catalog's category code ("dairy", "personal care") in the
/// reader's language; null for a code the app has no word for, so a screen
/// shows nothing rather than the catalog's English.
String? groceryCategoryLabel(AppLocalizations l10n, String code) =>
    switch (code.trim().toLowerCase()) {
      'pantry' => l10n.groceryCategoryPantry,
      'meat' => l10n.groceryCategoryMeat,
      'dairy' => l10n.groceryCategoryDairy,
      'beverages' => l10n.groceryCategoryBeverages,
      'international' => l10n.groceryCategoryInternational,
      'bakery' => l10n.groceryCategoryBakery,
      'produce' => l10n.groceryCategoryProduce,
      'spreads' => l10n.groceryCategorySpreads,
      'health' => l10n.groceryCategoryHealth,
      'flowers' => l10n.groceryCategoryFlowers,
      'personal care' => l10n.groceryCategoryPersonalCare,
      'frozen' => l10n.groceryCategoryFrozen,
      'baby' => l10n.groceryCategoryBaby,
      'household' => l10n.groceryCategoryHousehold,
      'fish' => l10n.groceryCategoryFish,
      'snacks' => l10n.groceryCategorySnacks,
      'pet' => l10n.groceryCategoryPet,
      _ => null,
    };
