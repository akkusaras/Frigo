import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import '../../core/router/app_router.dart';
import '../../core/router/app_routes.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/date_format.dart';
import '../../core/widgets/frigo_widgets.dart';
import '../../data/services/ingredient_catalog.dart';
import '../../models/models.dart';
import '../../providers/fridge_provider.dart';
import '../../providers/repository_providers.dart';
import '../../providers/service_providers.dart';

/// `4. Add ingredients` — photo, receipt or manual entry.
class AddIngredientsScreen extends ConsumerStatefulWidget {
  const AddIngredientsScreen({super.key});

  @override
  ConsumerState<AddIngredientsScreen> createState() =>
      _AddIngredientsScreenState();
}

class _AddIngredientsScreenState extends ConsumerState<AddIngredientsScreen> {
  static const _units = ['pcs', 'g', 'ml', 'L'];

  final _nameController = TextEditingController();
  final _expiryController = TextEditingController();
  DateTime? _expiry;
  double _amount = 1;
  String _unit = 'pcs';

  /// Shelf picked by the user; `null` means "use the catalog's guess".
  ShelfCategory? _shelfOverride;

  @override
  void initState() {
    super.initState();
    _nameController.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _nameController.dispose();
    _expiryController.dispose();
    super.dispose();
  }

  String get _name => _nameController.text.trim();

  ShelfCategory get _shelf =>
      _shelfOverride ?? ref.read(ingredientCatalogProvider).shelfFor(_name);

  double get _step {
    if (_unit == 'g' || _unit == 'ml') {
      final catalogStep = ref.read(ingredientCatalogProvider).stepFor(_name);
      return catalogStep >= 25 ? catalogStep : 50;
    }
    return 1;
  }

  void _syncDefaultsForName(String name) {
    final catalog = ref.read(ingredientCatalogProvider);
    _shelfOverride = null;
    if (name.trim().isEmpty) {
      _amount = 1;
      _unit = 'pcs';
    } else {
      _unit = catalog.unitFor(name);
      _amount = catalog.defaultAmountFor(name);
    }
  }

  void _pickSuggestion(String name) {
    _nameController.value = TextEditingValue(
      text: name,
      selection: TextSelection.collapsed(offset: name.length),
    );
    setState(() => _syncDefaultsForName(name));
    FocusScope.of(context).unfocus();
  }

  void _selectUnit(String unit) {
    setState(() {
      _unit = unit;
      _amount = (unit == 'g' || unit == 'ml') ? 250 : 1;
    });
  }

  Future<void> _pickExpiry() async {
    final now = ref.read(clockProvider)();
    final today = DateTime(now.year, now.month, now.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: _expiry ??
          ref.read(ingredientCatalogProvider).estimatedExpiry(_name, now) ??
          today.add(const Duration(days: 3)),
      firstDate: today,
      lastDate: today.add(const Duration(days: 365)),
      helpText: 'Expiry date',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _expiry = picked;
      _expiryController.text = formatShortDate(picked);
    });
  }

  Future<void> _startScan(ScanSource scanSource) async {
    // Keep mock flow instant for tests or when no API key is configured.
    if (ref.read(ingredientScannerProvider) is MockIngredientScanner) {
      context.pushScanConfirmation(scanSource);
      return;
    }

    final imageSource = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take a photo'),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from gallery'),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (imageSource == null || !mounted) return;

    final picked = await ImagePicker().pickImage(
      source: imageSource,
      imageQuality: 75,
      maxWidth: 1280,
    );
    if (picked == null || !mounted) return;

    final bytes = await picked.readAsBytes();
    if (!mounted) return;
    context.pushScanConfirmation(scanSource, imageBytes: bytes);
  }

  void _clearExpiry() => setState(() {
    _expiry = null;
    _expiryController.clear();
  });

  void _addToFridge() {
    if (_name.isEmpty) return;
    final catalog = ref.read(ingredientCatalogProvider);
    final notifier = ref.read(fridgeProvider.notifier);
    final name = catalog.canonicalName(_name);
    final now = ref.read(clockProvider)();
    final shelf = _shelf;
    final formattedQty = formatIngredientQuantity(_amount, _unit);
    notifier.add(
      Ingredient(
        id: notifier.newId(name),
        name: name,
        shelf: shelf,
        quantity: formattedQty,
        expiresOn: _expiry ?? catalog.estimatedExpiry(name, now),
      ),
    );
    final messenger = ScaffoldMessenger.of(context);
    context.goToFridge();
    messenger.showSnackBar(
      SnackBar(
        content: Text('$name ($formattedQty) added to ${shelf.displayName}'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final catalog = ref.watch(ingredientCatalogProvider);
    final suggestions = [
      for (final s in catalog.suggestions(_name))
        if (normalizeIngredientName(s) != normalizeIngredientName(_name)) s,
    ];
    final hasName = _name.isNotEmpty;
    final canonical = hasName ? catalog.canonicalName(_name) : '';
    final existingMatch = hasName
        ? ref
        .watch(fridgeProvider)
        .where(
          (i) => i.normalizedName == normalizeIngredientName(canonical),
    )
        .firstOrNull
        : null;
    final estimate = hasName
        ? catalog.estimatedExpiry(_name, ref.watch(clockProvider)())
        : null;
    final step = _step;

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            const ScreenHeader(title: 'Add ingredients', showBack: true),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _CaptureCard(
                          key: const Key('capture-photo'),
                          icon: Icons.photo_camera_outlined,
                          title: 'Take a photo',
                          subtitle: 'Of your fridge or groceries',
                          onTap: () => _startScan(ScanSource.photo),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _CaptureCard(
                          key: const Key('capture-receipt'),
                          icon: Icons.receipt_long_outlined,
                          title: 'Scan a receipt',
                          subtitle: 'We read the items for you',
                          onTap: () => _startScan(ScanSource.receipt),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 28),
                  const SectionLabel('Or type it in'),
                  const SizedBox(height: 12),
                  Text('Ingredient', style: textTheme.titleMedium),
                  const SizedBox(height: 8),
                  TextField(
                    key: const Key('ingredient-input'),
                    controller: _nameController,
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: TextInputAction.done,
                    onChanged: _syncDefaultsForName,
                    onSubmitted: (_) => _addToFridge(),
                    decoration: const InputDecoration(
                      hintText: 'e.g. Spinach',
                      prefixIcon: Icon(Icons.search_rounded),
                    ),
                  ),
                  if (suggestions.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final s in suggestions)
                          ActionChip(
                            key: Key('suggestion-$s'),
                            label: Text(s),
                            onPressed: () => _pickSuggestion(s),
                          ),
                      ],
                    ),
                  ],
                  if (hasName) ...[
                    const SizedBox(height: 18),
                    Text('Shelf', style: textTheme.titleMedium),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final shelf in ShelfCategory.values)
                          ChoiceChip(
                            key: Key('shelf-choice-${shelf.name}'),
                            label: Text(shelf.displayName),
                            selected: _shelf == shelf,
                            onSelected: (_) =>
                                setState(() => _shelfOverride = shelf),
                          ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Amount', style: textTheme.titleMedium),
                              if (existingMatch != null)
                                Text(
                                  'Already in fridge (${existingMatch.shelfQuantityBadge ?? '1 pcs'})',
                                  style: textTheme.bodySmall,
                                ),
                            ],
                          ),
                        ),
                        IconButton.outlined(
                          key: const Key('add-qty-minus'),
                          onPressed: _amount > step
                              ? () => setState(() => _amount -= step)
                              : null,
                          icon: const Icon(Icons.remove_rounded, size: 18),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Text(
                            formatIngredientQuantity(_amount, _unit),
                            style: textTheme.titleMedium,
                          ),
                        ),
                        IconButton.outlined(
                          key: const Key('add-qty-plus'),
                          onPressed: () => setState(() => _amount += step),
                          icon: const Icon(Icons.add_rounded, size: 18),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final u in _units)
                          ChoiceChip(
                            label: Text(u),
                            selected: _unit == u,
                            onSelected: (_) => _selectUnit(u),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Text('Expiry date', style: textTheme.titleMedium),
                      const SizedBox(width: 6),
                      Text('(optional)', style: textTheme.bodySmall),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    key: const Key('expiry-input'),
                    controller: _expiryController,
                    readOnly: true,
                    onTap: _pickExpiry,
                    decoration: InputDecoration(
                      hintText: 'e.g. 20 Nov',
                      prefixIcon: const Icon(Icons.event_outlined),
                      suffixIcon: _expiry == null
                          ? null
                          : IconButton(
                        tooltip: 'Clear expiry date',
                        onPressed: _clearExpiry,
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ),
                  ),
                  if (_expiry == null && estimate != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Leave empty and we will use ${formatShortDate(estimate)}.',
                      key: const Key('expiry-estimate'),
                      style: textTheme.bodySmall,
                    ),
                  ],
                  const SizedBox(height: 24),
                  FilledButton(
                    key: const Key('add-to-fridge'),
                    onPressed: hasName ? _addToFridge : null,
                    style: FilledButton.styleFrom(
                      disabledBackgroundColor: AppColors.border,
                      disabledForegroundColor: AppColors.mutedText,
                    ),
                    child: const Text('Add to fridge'),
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

class _CaptureCard extends StatelessWidget {
  const _CaptureCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.mint.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: AppColors.charcoal),
              ),
              const SizedBox(height: 14),
              Text(title, style: textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(subtitle, style: textTheme.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}