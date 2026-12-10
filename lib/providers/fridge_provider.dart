import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/services/ingredient_catalog.dart';
import '../data/services/recipe_matcher.dart';
import '../models/models.dart';
import 'repository_providers.dart';

/// Summary of a single fridge item deducted or removed after cooking a recipe.
typedef ConsumedIngredient = ({
String name,
String? remainingQuantity,
bool removed,
});

/// Everything currently in the fridge.
final fridgeProvider = NotifierProvider<FridgeNotifier, List<Ingredient>>(
  FridgeNotifier.new,
);

class FridgeNotifier extends Notifier<List<Ingredient>> {
  static const _catalog = IngredientCatalog();
  int _idCounter = 0;

  @override
  List<Ingredient> build() {
    final loaded = ref.watch(fridgeRepositoryProvider).loadIngredients();
    final merged = _mergeList(const [], loaded);
    if (merged.length != loaded.length) {
      ref.read(fridgeRepositoryProvider).saveIngredients(merged);
    }
    return List.unmodifiable(merged);
  }

  void _save(List<Ingredient> items) {
    ref.read(fridgeRepositoryProvider).saveIngredients(items);
    state = List.unmodifiable(items);
  }

  static List<Ingredient> _mergeList(
      List<Ingredient> base,
      Iterable<Ingredient> incomingItems,
      ) {
    final updated = [...base];
    for (final raw in incomingItems) {
      final canonical = _catalog.canonicalName(raw.name);
      final incoming =
      canonical == raw.name ? raw : raw.copyWith(name: canonical);
      final index = updated.indexWhere(
            (i) => i.normalizedName == incoming.normalizedName,
      );
      if (index == -1) {
        updated.add(incoming);
      } else {
        final existing = updated[index];
        final mergedExpiry = switch ((existing.expiresOn, incoming.expiresOn)) {
          (final a?, final b?) => a.isBefore(b) ? a : b,
          (final a?, null) => a,
          (null, final b?) => b,
          (null, null) => null,
        };
        updated[index] = existing.copyWith(
          quantity: mergeIngredientQuantities(
            existing.quantity,
            incoming.quantity,
          ),
          expiresOn: mergedExpiry,
        );
      }
    }
    return updated;
  }

  void add(Ingredient ingredient) => addAll([ingredient]);

  void addAll(Iterable<Ingredient> ingredients) =>
      _save(_mergeList(state, ingredients));

  void remove(String ingredientId) => _save([
    for (final i in state)
      if (i.id != ingredientId) i,
  ]);

  /// Replaces the entire fridge list (used when undoing a recipe deduction).
  void restoreIngredients(List<Ingredient> items) => _save(items);

  /// Deducts all non-pantry-staple ingredients used by [recipe] from the
  /// fridge, prioritizing items expiring soonest and removing any item whose
  /// quantity reaches `0`. Returns what was removed or reduced.
  List<ConsumedIngredient> consumeRecipeIngredients(
      Recipe recipe,
      DateTime now,
      ) {
    final updated = [...state];
    final consumed = <ConsumedIngredient>[];

    for (final line in recipe.keyIngredients) {
      var bestIndex = -1;
      for (var i = 0; i < updated.length; i++) {
        final candidate = updated[i];
        if (!RecipeMatcher.ingredientMatches(candidate.name, line.name)) {
          continue;
        }
        if (bestIndex == -1) {
          bestIndex = i;
          continue;
        }
        final a = candidate.daysUntilExpiry(now);
        final b = updated[bestIndex].daysUntilExpiry(now);
        if (a != null && (b == null || a < b)) bestIndex = i;
      }

      if (bestIndex == -1) continue;

      final current = updated[bestIndex];
      final result = deductIngredientQuantity(
        current.quantity,
        line.amount,
        fallbackStep: _catalog.stepFor(current.name),
      );

      if (result.removed) {
        updated.removeAt(bestIndex);
        consumed.add((
        name: current.name,
        remainingQuantity: null,
        removed: true,
        ));
      } else {
        final nextItem = result.quantity == null
            ? current.copyWith(clearQuantity: true)
            : current.copyWith(quantity: result.quantity);
        updated[bestIndex] = nextItem;
        consumed.add((
        name: current.name,
        remainingQuantity: nextItem.shelfQuantityBadge,
        removed: false,
        ));
      }
    }

    if (consumed.isNotEmpty) {
      _save(updated);
    }
    return consumed;
  }

  /// Increments or decrements the item's amount by [delta] scaled by its
  /// catalog step modifier (e.g. `1 pcs` for Lemon, `50 g` for Yogurt).
  void adjustQuantity(String ingredientId, int delta) {
    final index = state.indexWhere((i) => i.id == ingredientId);
    if (index == -1) return;
    final current = state[index];
    final step = stepIngredientQuantity(
      current.quantity,
      delta,
      step: _catalog.stepFor(current.name),
      defaultUnit: _catalog.unitFor(current.name),
      initialAmount: _catalog.defaultAmountFor(current.name),
    );
    if (step.removed) {
      remove(ingredientId);
      return;
    }
    _save([
      for (final i in state)
        if (i.id == ingredientId)
          step.quantity == null
              ? i.copyWith(clearQuantity: true)
              : i.copyWith(quantity: step.quantity)
        else
          i,
    ]);
  }

  /// Changes the expiry date of the item with [ingredientId] (or clears it
  /// when [expiresOn] is `null`) and persists the fridge immediately. The
  /// time of day is dropped so the item expires on a whole calendar day.
  /// Unknown ids are ignored.
  void updateExpiry(String ingredientId, DateTime? expiresOn) {
    if (!state.any((i) => i.id == ingredientId)) return;
    final day = expiresOn == null
        ? null
        : DateTime(expiresOn.year, expiresOn.month, expiresOn.day);
    _save([
      for (final i in state)
        if (i.id == ingredientId)
          day == null
              ? i.copyWith(clearExpiresOn: true)
              : i.copyWith(expiresOn: day)
        else
          i,
    ]);
  }

  /// Restores the mockup's demo fridge, discarding whatever is saved.
  void resetToDemo() {
    final repository = ref.read(fridgeRepositoryProvider);
    repository.resetToDemo();
    state = List.unmodifiable(repository.loadIngredients());
  }

  /// Builds a fridge-unique id such as `ing-spinach-3`.
  String newId(String name, {Set<String> reserved = const {}}) {
    final slug = normalizeIngredientName(name)
        .replaceAll(RegExp(r'[^a-z0-9ğüşıöç]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    final taken = {for (final i in state) i.id, ...reserved};
    String id;
    do {
      id = 'ing-${slug.isEmpty ? 'item' : slug}-${++_idCounter}';
    } while (taken.contains(id));
    return id;
  }
}