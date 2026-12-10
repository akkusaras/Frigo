import 'dart:typed_data';

import '../../models/models.dart';
import 'gemini_ingredient_scanner.dart';

/// A known ingredient with its usual shelf, fridge life, and default unit/step.
class CatalogEntry {
  const CatalogEntry(
      this.name,
      this.shelf,
      this.shelfLifeDays, {
        this.unit = 'pcs',
        this.defaultAmount = 1,
        this.step = 1,
      });

  final String name;
  final ShelfCategory shelf;

  /// Typical number of days the item keeps in the fridge.
  final int shelfLifeDays;

  /// Default unit (`pcs`, `g`, `ml`, `L`).
  final String unit;

  /// Default quantity pre-selected when adding this item.
  final double defaultAmount;

  /// Quantity modifier applied on each `+` or `-` tap.
  final double step;
}

/// Local ingredient dictionary powering autocomplete chips, automatic shelf
/// assignment, default units/steps, and estimated expiry dates.
class IngredientCatalog {
  const IngredientCatalog({this.entries = defaultEntries});

  final List<CatalogEntry> entries;

  static const defaultEntries = <CatalogEntry>[
    // Dairy
    CatalogEntry('Milk', ShelfCategory.dairy, 5, unit: 'L', defaultAmount: 1, step: 1),
    CatalogEntry('Cheese', ShelfCategory.dairy, 14, unit: 'g', defaultAmount: 250, step: 50),
    CatalogEntry('Feta cheese', ShelfCategory.dairy, 10, unit: 'g', defaultAmount: 250, step: 50),
    CatalogEntry('Eggs', ShelfCategory.dairy, 14, unit: 'pcs', defaultAmount: 6, step: 1),
    CatalogEntry('Yogurt', ShelfCategory.dairy, 7, unit: 'g', defaultAmount: 250, step: 50),
    CatalogEntry('Butter', ShelfCategory.dairy, 30, unit: 'g', defaultAmount: 250, step: 50),
    CatalogEntry('Cream', ShelfCategory.dairy, 5, unit: 'ml', defaultAmount: 200, step: 50),
    CatalogEntry('Kefir', ShelfCategory.dairy, 7, unit: 'ml', defaultAmount: 250, step: 50),
    CatalogEntry('Ayran', ShelfCategory.dairy, 5, unit: 'ml', defaultAmount: 250, step: 50),
    // Meat and leftovers
    CatalogEntry('Chicken', ShelfCategory.meatAndLeftovers, 2, unit: 'g', defaultAmount: 500, step: 100),
    CatalogEntry('Chicken breast', ShelfCategory.meatAndLeftovers, 2, unit: 'g', defaultAmount: 500, step: 100),
    CatalogEntry('Ground beef', ShelfCategory.meatAndLeftovers, 2, unit: 'g', defaultAmount: 500, step: 100),
    CatalogEntry('Lamb', ShelfCategory.meatAndLeftovers, 3, unit: 'g', defaultAmount: 500, step: 100),
    CatalogEntry('Sea bass', ShelfCategory.meatAndLeftovers, 1, unit: 'pcs', defaultAmount: 1, step: 1),
    CatalogEntry('Salmon', ShelfCategory.meatAndLeftovers, 2, unit: 'g', defaultAmount: 300, step: 50),
    CatalogEntry('Sausage', ShelfCategory.meatAndLeftovers, 7, unit: 'g', defaultAmount: 250, step: 50),
    CatalogEntry('Lentil soup', ShelfCategory.meatAndLeftovers, 3, unit: 'ml', defaultAmount: 500, step: 250),
    CatalogEntry('Leftover rice', ShelfCategory.meatAndLeftovers, 3, unit: 'g', defaultAmount: 300, step: 100),
    // Vegetable drawer
    CatalogEntry('Spinach', ShelfCategory.vegetableDrawer, 4, unit: 'g', defaultAmount: 250, step: 50),
    CatalogEntry('Spinach, frozen', ShelfCategory.vegetableDrawer, 90, unit: 'g', defaultAmount: 450, step: 50),
    CatalogEntry('Tomato', ShelfCategory.vegetableDrawer, 6),
    CatalogEntry('Pepper', ShelfCategory.vegetableDrawer, 7),
    CatalogEntry('Carrot', ShelfCategory.vegetableDrawer, 14),
    CatalogEntry('Cucumber', ShelfCategory.vegetableDrawer, 6),
    CatalogEntry('Lemon', ShelfCategory.vegetableDrawer, 14),
    CatalogEntry('Onion', ShelfCategory.vegetableDrawer, 21),
    CatalogEntry('Garlic', ShelfCategory.vegetableDrawer, 30),
    CatalogEntry('Parsley', ShelfCategory.vegetableDrawer, 5, unit: 'g', defaultAmount: 50, step: 25),
    CatalogEntry('Dried mint', ShelfCategory.vegetableDrawer, 180, unit: 'g', defaultAmount: 50, step: 25),
    CatalogEntry('Zucchini', ShelfCategory.vegetableDrawer, 6),
    CatalogEntry('Eggplant', ShelfCategory.vegetableDrawer, 6),
    CatalogEntry('Lettuce', ShelfCategory.vegetableDrawer, 5),
    CatalogEntry('Mushrooms', ShelfCategory.vegetableDrawer, 5, unit: 'g', defaultAmount: 250, step: 50),
  ];

  static const _aliases = <String, String>{
    'tomatoes': 'Tomato',
    'peppers': 'Pepper',
    'carrots': 'Carrot',
    'cucumbers': 'Cucumber',
    'lemons': 'Lemon',
    'onions': 'Onion',
    'zucchinis': 'Zucchini',
    'courgette': 'Zucchini',
    'eggplants': 'Eggplant',
    'aubergine': 'Eggplant',
    'aubergines': 'Eggplant',
    'mushroom': 'Mushrooms',
    'egg': 'Eggs',
    'yoghurt': 'Yogurt',
  };

  static const _dairyWords = [
    'milk', 'cheese', 'yogurt', 'yoghurt', 'butter', 'cream', 'kefir', //
    'ayran', 'egg', 'labneh',
  ];
  static const _meatWords = [
    'chicken', 'beef', 'lamb', 'meat', 'mince', 'fish', 'bass', 'salmon', //
    'tuna', 'turkey', 'sausage', 'sucuk', 'leftover', 'soup', 'stew',
  ];
  static const _gramWords = [
    'cheese', 'yogurt', 'yoghurt', 'butter', 'labneh', 'chicken', 'beef', //
    'lamb', 'meat', 'mince', 'salmon', 'tuna', 'turkey', 'sausage', 'sucuk', //
    'rice', 'flour', 'sugar', 'lentil', 'pasta', 'spinach', 'mushroom', //
    'parsley', 'mint', 'herb',
  ];
  static const _liquidWords = [
    'milk', 'cream', 'kefir', 'ayran', 'juice', 'water', 'broth', 'soup', //
    'sauce', 'oil', 'vinegar',
  ];

  CatalogEntry? lookup(String name) {
    final rawKey = normalizeIngredientName(name);
    final key = normalizeIngredientName(_aliases[rawKey] ?? rawKey);
    for (final entry in entries) {
      if (normalizeIngredientName(entry.name) == key) return entry;
    }
    return null;
  }

  /// Autocomplete suggestions for [query]: prefix matches first, then other
  /// substring matches. An empty query returns no suggestions.
  List<String> suggestions(String query, {int limit = 6}) {
    final key = normalizeIngredientName(query);
    if (key.isEmpty) return const [];
    final prefix = <String>[];
    final contains = <String>[];
    for (final entry in entries) {
      final name = normalizeIngredientName(entry.name);
      if (name.startsWith(key)) {
        prefix.add(entry.name);
      } else if (name.contains(key)) {
        contains.add(entry.name);
      }
    }
    return [...prefix, ...contains].take(limit).toList();
  }

  /// Best-guess shelf for any ingredient name, known or not.
  ShelfCategory shelfFor(String name) {
    final known = lookup(name);
    if (known != null) return known.shelf;
    final key = normalizeIngredientName(name);
    if (_meatWords.any(key.contains)) return ShelfCategory.meatAndLeftovers;
    if (_dairyWords.any(key.contains)) return ShelfCategory.dairy;
    return ShelfCategory.vegetableDrawer;
  }

  /// Default unit (`pcs`, `g`, `ml`, `L`) for [name].
  String unitFor(String name) {
    final known = lookup(name);
    if (known != null) return known.unit;
    final key = normalizeIngredientName(name);
    if (key.contains('milk')) return 'L';
    if (_liquidWords.any(key.contains)) return 'ml';
    if (_gramWords.any(key.contains)) return 'g';
    return 'pcs';
  }

  /// Default starting quantity for [name] (e.g. `250` for Yogurt, `1` for Lemon).
  double defaultAmountFor(String name) {
    final known = lookup(name);
    if (known != null) return known.defaultAmount;
    final unit = unitFor(name);
    return (unit == 'g' || unit == 'ml') ? 250 : 1;
  }

  /// Step modifier per `+` / `-` button press for [name].
  double stepFor(String name) {
    final known = lookup(name);
    if (known != null) return known.step;
    final unit = unitFor(name);
    return (unit == 'g' || unit == 'ml') ? 50 : 1;
  }

  /// Estimated expiry for a known ingredient, `null` for unknown ones.
  DateTime? estimatedExpiry(String name, DateTime now) {
    final known = lookup(name);
    if (known == null) return null;
    return DateTime(now.year, now.month, now.day + known.shelfLifeDays);
  }

  /// Display-friendly casing: the catalog spelling when known, otherwise the
  /// trimmed input with an upper-case first letter.
  String canonicalName(String raw) {
    final cleaned = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (cleaned.isEmpty) return cleaned;
    final known = lookup(cleaned);
    if (known != null) return known.name;
    final aliased = _aliases[normalizeIngredientName(cleaned)];
    if (aliased != null) return aliased;
    return cleaned[0].toUpperCase() + cleaned.substring(1);
  }
}

/// One ingredient detected by a (mock) photo or receipt scan.
class DetectedIngredient {
  const DetectedIngredient({
    required this.name,
    required this.shelf,
    this.confident = true,
  });

  final String name;
  final ShelfCategory shelf;

  /// Low-confidence detections start unticked so the user can opt in.
  final bool confident;
}

/// Mock vision / OCR scanner. Returns realistic, deterministic detections so
/// the confirmation flow can be exercised end to end before a real Vision
/// API is wired in.
class MockIngredientScanner implements IngredientScanner {
  const MockIngredientScanner();

  @override
  Future<List<DetectedIngredient>> scanPhoto([Uint8List? imageBytes]) async =>
      const [
        DetectedIngredient(
          name: 'Cucumber',
          shelf: ShelfCategory.vegetableDrawer,
        ),
        DetectedIngredient(
          name: 'Spinach',
          shelf: ShelfCategory.vegetableDrawer,
        ),
        DetectedIngredient(name: 'Feta cheese', shelf: ShelfCategory.dairy),
        DetectedIngredient(name: 'Garlic', shelf: ShelfCategory.vegetableDrawer),
        DetectedIngredient(
          name: 'Zucchini',
          shelf: ShelfCategory.vegetableDrawer,
          confident: false,
        ),
      ];

  @override
  Future<List<DetectedIngredient>> scanReceipt([Uint8List? imageBytes]) async =>
      const [
        DetectedIngredient(name: 'Milk', shelf: ShelfCategory.dairy),
        DetectedIngredient(
          name: 'Cucumber',
          shelf: ShelfCategory.vegetableDrawer,
        ),
        DetectedIngredient(
          name: 'Ground beef',
          shelf: ShelfCategory.meatAndLeftovers,
        ),
        DetectedIngredient(name: 'Kefir', shelf: ShelfCategory.dairy),
        DetectedIngredient(
          name: 'Parsley',
          shelf: ShelfCategory.vegetableDrawer,
          confident: false,
        ),
      ];
}