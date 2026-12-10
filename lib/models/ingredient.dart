import 'package:flutter/foundation.dart';

import 'shelf_category.dart';

/// Normalises an ingredient name for case-insensitive comparisons.
String normalizeIngredientName(String name) =>
    name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

({double amount, String unit})? _parseQuantity(String? raw) {
  if (raw == null) return null;
  var trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  if (trimmed.startsWith('×') || trimmed.startsWith('x')) {
    trimmed = trimmed.substring(1).trim();
  }
  final fracMatch = RegExp(r'^(\d+)\s*/\s*(\d+)\s*(.*)$').firstMatch(trimmed);
  if (fracMatch != null) {
    final num = double.tryParse(fracMatch.group(1)!);
    final den = double.tryParse(fracMatch.group(2)!);
    if (num != null && den != null && den != 0) {
      final unit = fracMatch.group(3)!.trim();
      return (amount: num / den, unit: unit.isEmpty ? 'pcs' : unit);
    }
  }
  final match = RegExp(r'^(\d+(?:\.\d+)?)\s*(.*)$').firstMatch(trimmed);
  if (match == null) return null;
  final amount = double.tryParse(match.group(1)!);
  if (amount == null) return null;
  final unit = match.group(2)!.trim();
  return (amount: amount, unit: unit.isEmpty ? 'pcs' : unit);
}

/// Formats a numeric amount cleanly without trailing `.0`.
String formatIngredientAmount(double value) =>
    value == value.roundToDouble() ? value.toInt().toString() : value.toString();

/// Formats an [amount] and [unit] pair such as `250 g` or `3 pcs`.
String formatIngredientQuantity(double amount, String unit) {
  final cleanUnit = unit.trim().isEmpty ? 'pcs' : unit.trim();
  return '${formatIngredientAmount(amount)} $cleanUnit';
}

/// Combines two optional quantity strings when merging duplicate ingredients.
/// A `null` quantity is treated as `1 pcs`.
String? mergeIngredientQuantities(String? existing, String? incoming) {
  final a = _parseQuantity(existing ?? '1 pcs');
  final b = _parseQuantity(incoming ?? '1 pcs');
  if (a != null && b != null) {
    final unitA = a.unit.toLowerCase();
    final unitB = b.unit.toLowerCase();
    if (unitA == unitB) {
      return formatIngredientQuantity(a.amount + b.amount, a.unit);
    }
    if ((unitA == 'g' && unitB == 'kg') || (unitA == 'kg' && unitB == 'g')) {
      final grams = (unitA == 'kg' ? a.amount * 1000 : a.amount) +
          (unitB == 'kg' ? b.amount * 1000 : b.amount);
      return formatIngredientQuantity(grams, 'g');
    }
    if ((unitA == 'ml' && unitB == 'l') || (unitA == 'l' && unitB == 'ml')) {
      final ml = (unitA == 'l' ? a.amount * 1000 : a.amount) +
          (unitB == 'l' ? b.amount * 1000 : b.amount);
      return formatIngredientQuantity(ml, 'ml');
    }
  }
  if (existing == null || existing.trim().isEmpty) return incoming;
  if (incoming == null || incoming.trim().isEmpty) return existing;
  return '$existing + $incoming';
}

/// Steps [current] by `delta * step` using the item's unit (or [defaultUnit]
/// when [current] is `null`). Sets `removed: true` when the amount drops to
/// `0` or below.
({bool removed, String? quantity}) stepIngredientQuantity(
    String? current,
    int delta, {
      double step = 1,
      String defaultUnit = 'pcs',
      double initialAmount = 1,
    }) {
  if (current == null || current.trim().isEmpty) {
    if (delta < 0) return (removed: true, quantity: null);
    final next =
    initialAmount > 1 ? initialAmount : initialAmount + delta * step;
    return (
    removed: false,
    quantity: formatIngredientQuantity(next, defaultUnit),
    );
  }
  final parsed = _parseQuantity(current);
  if (parsed == null) {
    return delta < 0
        ? (removed: true, quantity: null)
        : (removed: false, quantity: current);
  }
  final next = parsed.amount + delta * step;
  if (next <= 0) return (removed: true, quantity: null);
  return (
  removed: false,
  quantity: formatIngredientQuantity(next, parsed.unit),
  );
}

const _countableUnits = {
  'pcs',
  'pc',
  'piece',
  'pieces',
  'clove',
  'cloves',
  'fillet',
  'fillets',
  'slice',
  'slices',
  'whole',
  'head',
  'heads',
  'bunch',
  'bunches',
  'stalk',
  'stalks',
  'leaf',
  'leaves',
};

const _culinaryMeasureFactors = <String, double>{
  'tsp': 5,
  'tbsp': 15,
  'cup': 240,
  'cups': 240,
};

/// Deducts [usedAmount] (e.g. `200 g`, `2 pcs`, `250 ml`) from an existing fridge
/// item's [existing] quantity. Unmeasured items (`existing == null`) are
/// treated as a single item and removed once used.
({bool removed, String? quantity}) deductIngredientQuantity(
    String? existing,
    String? usedAmount, {
      double fallbackStep = 1,
    }) {
  if (existing == null || existing.trim().isEmpty) {
    return (removed: true, quantity: null);
  }
  final have = _parseQuantity(existing);
  if (have == null) {
    return (removed: true, quantity: null);
  }
  final used = _parseQuantity(usedAmount);
  if (used == null) {
    final next = have.amount - fallbackStep;
    return next <= 0
        ? (removed: true, quantity: null)
        : (
    removed: false,
    quantity: formatIngredientQuantity(next, have.unit),
    );
  }

  final haveUnit = have.unit.toLowerCase();
  final usedUnit = used.unit.toLowerCase();

  // 1. Exact same unit (e.g. g - g, pcs - pcs, ml - ml, L - L)
  if (haveUnit == usedUnit) {
    final next = have.amount - used.amount;
    return next <= 0
        ? (removed: true, quantity: null)
        : (
    removed: false,
    quantity: formatIngredientQuantity(next, have.unit),
    );
  }

  // 2. Weight conversions (g <-> kg, plus tsp/tbsp/cup onto g/kg)
  if (haveUnit == 'g' || haveUnit == 'kg') {
    final haveGrams = haveUnit == 'kg' ? have.amount * 1000 : have.amount;
    double? usedGrams;
    if (usedUnit == 'g') {
      usedGrams = used.amount;
    } else if (usedUnit == 'kg') {
      usedGrams = used.amount * 1000;
    } else if (_culinaryMeasureFactors.containsKey(usedUnit)) {
      usedGrams = used.amount * _culinaryMeasureFactors[usedUnit]!;
    }
    if (usedGrams != null) {
      final nextGrams = haveGrams - usedGrams;
      if (nextGrams <= 0) return (removed: true, quantity: null);
      if (haveUnit == 'kg' && nextGrams % 1000 == 0) {
        return (
        removed: false,
        quantity: formatIngredientQuantity(nextGrams / 1000, 'kg'),
        );
      }
      return (
      removed: false,
      quantity: formatIngredientQuantity(nextGrams, 'g'),
      );
    }
  }

  // 3. Volume conversions (ml <-> L, plus tsp/tbsp/cup onto ml/L)
  if (haveUnit == 'ml' || haveUnit == 'l') {
    final haveMl = haveUnit == 'l' ? have.amount * 1000 : have.amount;
    double? usedMl;
    if (usedUnit == 'ml') {
      usedMl = used.amount;
    } else if (usedUnit == 'l') {
      usedMl = used.amount * 1000;
    } else if (_culinaryMeasureFactors.containsKey(usedUnit)) {
      usedMl = used.amount * _culinaryMeasureFactors[usedUnit]!;
    }
    if (usedMl != null) {
      final nextMl = haveMl - usedMl;
      if (nextMl <= 0) return (removed: true, quantity: null);
      if (haveUnit == 'l' && nextMl % 1000 == 0) {
        return (
        removed: false,
        quantity: formatIngredientQuantity(nextMl / 1000, 'L'),
        );
      }
      return (
      removed: false,
      quantity: formatIngredientQuantity(nextMl, 'ml'),
      );
    }
  }

  // 4. Countable units (e.g. pcs vs cloves/fillets/slices/whole)
  if (_countableUnits.contains(haveUnit) &&
      _countableUnits.contains(usedUnit)) {
    final next = have.amount - used.amount;
    return next <= 0
        ? (removed: true, quantity: null)
        : (
    removed: false,
    quantity: formatIngredientQuantity(next, have.unit),
    );
  }

  // 5. Fallback for mismatched units (e.g. 2 tbsp lemon juice from 4 pcs Lemon)
  if (usedUnit == 'pinch' || usedUnit == 'dash') {
    return (removed: false, quantity: existing);
  }
  final next = have.amount - fallbackStep;
  return next <= 0
      ? (removed: true, quantity: null)
      : (removed: false, quantity: formatIngredientQuantity(next, have.unit));
}

/// An item currently stored in the user's fridge.
@immutable
class Ingredient {
  const Ingredient({
    required this.id,
    required this.name,
    required this.shelf,
    this.quantity,
    this.expiresOn,
  });

  /// Items expiring within this many days are flagged as "expiring soon".
  static const int expiringSoonDays = 2;

  final String id;
  final String name;
  final ShelfCategory shelf;

  /// Free-form amount, e.g. `1 L`, `250 g`, or `6 pcs`.
  final String? quantity;

  /// Calendar day the item expires on (time of day is ignored).
  final DateTime? expiresOn;

  String get normalizedName => normalizeIngredientName(name);

  /// Compact pill shown on the fridge shelf (e.g. `4 pcs`, `250 g`, `1 L`),
  /// normalizing legacy `×3` / bare numbers into `3 pcs`.
  String? get shelfQuantityBadge {
    final raw = quantity?.trim();
    if (raw == null || raw.isEmpty) return null;
    final parsed = _parseQuantity(raw);
    if (parsed != null) {
      return formatIngredientQuantity(parsed.amount, parsed.unit);
    }
    return raw;
  }

  /// Whole days from [now] until expiry; negative when already expired,
  /// `null` when there is no expiry date.
  int? daysUntilExpiry(DateTime now) {
    final expiry = expiresOn;
    if (expiry == null) return null;
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(expiry.year, expiry.month, expiry.day);
    return (day.difference(today).inHours / 24).round();
  }

  bool isExpiringSoon(DateTime now) {
    final days = daysUntilExpiry(now);
    return days != null && days <= expiringSoonDays;
  }

  bool isExpired(DateTime now) {
    final days = daysUntilExpiry(now);
    return days != null && days < 0;
  }

  /// Short badge shown on the fridge shelf (`1d`, `2d`), or `null` when the
  /// item is not expiring soon.
  String? expiryBadge(DateTime now) {
    if (!isExpiringSoon(now)) return null;
    final days = daysUntilExpiry(now)!;
    return days < 0 ? 'expired' : '${days}d';
  }

  Ingredient copyWith({
    String? id,
    String? name,
    ShelfCategory? shelf,
    String? quantity,
    DateTime? expiresOn,
    bool clearQuantity = false,
    bool clearExpiresOn = false,
  }) {
    return Ingredient(
      id: id ?? this.id,
      name: name ?? this.name,
      shelf: shelf ?? this.shelf,
      quantity: clearQuantity ? null : quantity ?? this.quantity,
      expiresOn: clearExpiresOn ? null : expiresOn ?? this.expiresOn,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Ingredient &&
          other.id == id &&
          other.name == name &&
          other.shelf == shelf &&
          other.quantity == quantity &&
          other.expiresOn == expiresOn;

  @override
  int get hashCode => Object.hash(id, name, shelf, quantity, expiresOn);

  @override
  String toString() => 'Ingredient($name, ${shelf.displayName})';
}