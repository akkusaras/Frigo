import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/router/app_router.dart';
import '../../core/router/app_routes.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/frigo_widgets.dart';
import '../../models/models.dart';
import '../../providers/fridge_provider.dart';
import '../../providers/repository_providers.dart';
import '../../providers/service_providers.dart';

/// `5. Check what we found` — confirm ingredients detected from a scan.
class ScanConfirmationScreen extends ConsumerStatefulWidget {
  const ScanConfirmationScreen({
    super.key,
    required this.source,
    this.imageBytes,
  });

  final ScanSource source;
  final Uint8List? imageBytes;

  @override
  ConsumerState<ScanConfirmationScreen> createState() =>
      _ScanConfirmationScreenState();
}

class _ScanConfirmationScreenState
    extends ConsumerState<ScanConfirmationScreen> {
  final _missedController = TextEditingController();
  final List<_ScanRow> _rows = [];
  int _foundCount = 0;
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _runScan();
  }

  Future<void> _runScan() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final scanner = ref.read(ingredientScannerProvider);
      final catalog = ref.read(ingredientCatalogProvider);
      final detected = widget.source == ScanSource.receipt
          ? await scanner.scanReceipt(widget.imageBytes)
          : await scanner.scanPhoto(widget.imageBytes);
      if (!mounted) return;

      final grouped = <String, _ScanRow>{};
      for (final d in detected) {
        final canonical = catalog.canonicalName(d.name);
        final key = normalizeIngredientName(canonical);
        final step = catalog.stepFor(canonical);
        final defaultAmount = catalog.defaultAmountFor(canonical);
        final unit = catalog.unitFor(canonical);
        final existing = grouped[key];
        if (existing != null) {
          existing.amount += defaultAmount;
          existing.checked = existing.checked || d.confident;
        } else {
          grouped[key] = _ScanRow(
            name: canonical,
            shelf: d.shelf,
            checked: d.confident,
            amount: defaultAmount,
            unit: unit,
            step: step,
          );
        }
      }

      setState(() {
        _rows
          ..clear()
          ..addAll(grouped.values);
        _foundCount = _rows.length;
        _isLoading = false;
      });
    } catch (e) {
      debugPrint('Scan error: $e');
      if (!mounted) return;
      setState(() {
        _error = 'Scan failed: $e';
        _isLoading = false;
      });
    }
  }

  @override
  void dispose() {
    _missedController.dispose();
    super.dispose();
  }

  int get _selectedCount => _rows.where((r) => r.checked).length;

  void _addMissed() {
    final catalog = ref.read(ingredientCatalogProvider);
    final name = catalog.canonicalName(_missedController.text);
    if (name.isEmpty) return;
    final key = normalizeIngredientName(name);
    final defaultAmount = catalog.defaultAmountFor(name);
    setState(() {
      _missedController.clear();
      for (final row in _rows) {
        if (normalizeIngredientName(row.name) == key) {
          if (row.checked) {
            row.amount += row.step;
          } else {
            row.checked = true;
          }
          return;
        }
      }
      _rows.add(
        _ScanRow(
          name: name,
          shelf: catalog.shelfFor(name),
          checked: true,
          amount: defaultAmount,
          unit: catalog.unitFor(name),
          step: catalog.stepFor(name),
        ),
      );
    });
  }

  void _save() {
    final selected = _rows.where((r) => r.checked).toList();
    if (selected.isEmpty) return;
    final catalog = ref.read(ingredientCatalogProvider);
    final notifier = ref.read(fridgeProvider.notifier);
    final now = ref.read(clockProvider)();
    final reserved = <String>{};
    final items = <Ingredient>[];
    for (final row in selected) {
      final id = notifier.newId(row.name, reserved: reserved);
      reserved.add(id);
      items.add(
        Ingredient(
          id: id,
          name: row.name,
          shelf: row.shelf,
          quantity: formatIngredientQuantity(row.amount, row.unit),
          expiresOn: catalog.estimatedExpiry(row.name, now),
        ),
      );
    }
    notifier.addAll(items);
    final messenger = ScaffoldMessenger.of(context);
    context.goToFridge();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          items.length == 1
              ? '${items.single.name} added to your fridge'
              : '${items.length} items added to your fridge',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final isReceipt = widget.source == ScanSource.receipt;
    final selected = _selectedCount;
    final existingByKey = {
      for (final item in ref.watch(fridgeProvider)) item.normalizedName: item,
    };

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            const ScreenHeader(title: 'Check what we found', showBack: true),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    key: const Key('scan-preview'),
                    height: 160,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: AppColors.mint.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: widget.imageBytes != null
                        ? Image.memory(widget.imageBytes!, fit: BoxFit.cover)
                        : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          isReceipt
                              ? Icons.receipt_long_outlined
                              : Icons.photo_outlined,
                          size: 48,
                          color: AppColors.charcoal,
                        ),
                        const SizedBox(height: 8),
                        Text(isReceipt ? 'Receipt scan' : 'Fridge photo'),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (_isLoading)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 32),
                      child: Column(
                        children: [
                          CircularProgressIndicator(),
                          SizedBox(height: 12),
                          Text('Analyzing ingredients...'),
                        ],
                      ),
                    )
                  else if (_error != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Column(
                        children: [
                          Text(_error!, style: textTheme.bodyMedium),
                          const SizedBox(height: 12),
                          OutlinedButton(
                            onPressed: _runScan,
                            child: const Text('Try again'),
                          ),
                        ],
                      ),
                    )
                  else ...[
                      Text(
                        '$_foundCount ingredients found. Untick anything that is '
                            'wrong.',
                        style: textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 12),
                      if (_rows.isNotEmpty)
                        Card(
                          child: Column(
                            children: [
                              for (var i = 0; i < _rows.length; i++) ...[
                                if (i > 0) const Divider(height: 1),
                                _ScanTile(
                                  row: _rows[i],
                                  existingInFridge:
                                  existingByKey[normalizeIngredientName(
                                    _rows[i].name,
                                  )],
                                  onChanged: (value) =>
                                      setState(() => _rows[i].checked = value),
                                  onAmountChanged: (amt) =>
                                      setState(() => _rows[i].amount = amt),
                                  onShelfChanged: (shelf) =>
                                      setState(() => _rows[i].shelf = shelf),
                                ),
                              ],
                            ],
                          ),
                        ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              key: const Key('scan-missed-input'),
                              controller: _missedController,
                              textCapitalization: TextCapitalization.sentences,
                              textInputAction: TextInputAction.done,
                              onSubmitted: (_) => _addMissed(),
                              decoration: const InputDecoration(
                                hintText: 'Add something we missed',
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          IconButton.filled(
                            key: const Key('scan-missed-add'),
                            tooltip: 'Add ingredient',
                            style: IconButton.styleFrom(
                              backgroundColor: AppColors.charcoal,
                              foregroundColor: Colors.white,
                              minimumSize: const Size(52, 52),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            onPressed: _addMissed,
                            icon: const Icon(Icons.add_rounded),
                          ),
                        ],
                      ),
                    ],
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: BottomActions(
        children: [
          FilledButton(
            key: const Key('scan-save'),
            onPressed: (_isLoading || selected == 0) ? null : _save,
            style: FilledButton.styleFrom(
              disabledBackgroundColor: AppColors.border,
              disabledForegroundColor: AppColors.mutedText,
            ),
            child: Text('Save $selected to my fridge'),
          ),
        ],
      ),
    );
  }
}

class _ScanRow {
  _ScanRow({
    required this.name,
    required this.shelf,
    required this.checked,
    required this.amount,
    required this.unit,
    required this.step,
  });

  final String name;
  ShelfCategory shelf;
  bool checked;
  double amount;
  final String unit;
  final double step;
}

class _ScanTile extends StatelessWidget {
  const _ScanTile({
    required this.row,
    required this.existingInFridge,
    required this.onChanged,
    required this.onAmountChanged,
    required this.onShelfChanged,
  });

  final _ScanRow row;
  final Ingredient? existingInFridge;
  final ValueChanged<bool> onChanged;
  final ValueChanged<double> onAmountChanged;
  final ValueChanged<ShelfCategory> onShelfChanged;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return InkWell(
      key: Key('scan-row-${row.name}'),
      onTap: () => onChanged(!row.checked),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 6, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Checkbox(
                  value: row.checked,
                  onChanged: (value) => onChanged(value ?? false),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        row.name,
                        style: textTheme.titleMedium?.copyWith(
                          color: row.checked
                              ? AppColors.charcoal
                              : AppColors.mutedText,
                          decoration:
                          row.checked ? null : TextDecoration.lineThrough,
                        ),
                      ),
                      if (existingInFridge != null)
                        Text(
                          'In fridge: ${existingInFridge!.shelfQuantityBadge ?? '1 pcs'}',
                          style: textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
                if (!row.checked)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Text(
                      'Not added',
                      style:
                      textTheme.bodySmall?.copyWith(color: AppColors.coral),
                    ),
                  ),
              ],
            ),
            if (row.checked)
              Padding(
                padding: const EdgeInsets.only(left: 44, top: 2),
                child: Row(
                  children: [
                    IconButton(
                      key: Key('scan-qty-minus-${row.name}'),
                      tooltip: 'Decrease amount',
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints:
                      const BoxConstraints(minWidth: 28, minHeight: 28),
                      icon: const Icon(Icons.remove_circle_outline, size: 18),
                      onPressed: row.amount > row.step
                          ? () => onAmountChanged(row.amount - row.step)
                          : null,
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        formatIngredientQuantity(row.amount, row.unit),
                        style: textTheme.labelMedium,
                      ),
                    ),
                    IconButton(
                      key: Key('scan-qty-plus-${row.name}'),
                      tooltip: 'Increase amount',
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints:
                      const BoxConstraints(minWidth: 28, minHeight: 28),
                      icon: const Icon(Icons.add_circle_outline, size: 18),
                      onPressed: () => onAmountChanged(row.amount + row.step),
                    ),
                    const Spacer(),
                    PopupMenuButton<ShelfCategory>(
                      key: Key('scan-shelf-${row.name}'),
                      tooltip: 'Change shelf',
                      initialValue: row.shelf,
                      onSelected: onShelfChanged,
                      itemBuilder: (_) => [
                        for (final shelf in ShelfCategory.values)
                          PopupMenuItem(
                            value: shelf,
                            child: Text(shelf.displayName),
                          ),
                      ],
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              row.shelf.displayName,
                              style: textTheme.bodySmall,
                            ),
                            const Icon(
                              Icons.expand_more_rounded,
                              size: 18,
                              color: AppColors.mutedText,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}