import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/services/gemini_ingredient_scanner.dart';
import '../data/services/ingredient_catalog.dart';
import '../data/services/recipe_matcher.dart';

/// Stateless recipe ranking / allergy engine.
final recipeMatcherProvider = Provider<RecipeMatcher>(
      (ref) => const RecipeMatcher(),
);

/// Ingredient dictionary for autocomplete, shelves and expiry estimates.
final ingredientCatalogProvider = Provider<IngredientCatalog>(
      (ref) => const IngredientCatalog(),
);

const _geminiApiKey = String.fromEnvironment('GEMINI_API_KEY');

/// Photo / receipt scanner (uses Gemini when GEMINI_API_KEY is set, otherwise mock).
final ingredientScannerProvider = Provider<IngredientScanner>((ref) {
  if (_geminiApiKey.isEmpty) {
    return const MockIngredientScanner();
  }
  return GeminiIngredientScanner(
    apiKey: _geminiApiKey,
    catalog: ref.read(ingredientCatalogProvider),
  );
});