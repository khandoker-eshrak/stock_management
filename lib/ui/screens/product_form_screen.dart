import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/money.dart';
import '../../core/theme.dart';
import '../../data/database/app_database.dart';
import '../../data/models/kitchen_models.dart';
import '../../data/repositories/kitchen_repository.dart';
import '../../data/services/image_storage_service.dart';

class ProductFormScreen extends StatefulWidget {
  final Product? existing;

  const ProductFormScreen({super.key, this.existing});

  @override
  State<ProductFormScreen> createState() => _ProductFormScreenState();
}

class _ProductFormScreenState extends State<ProductFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _skuCtrl = TextEditingController();
  final _unitCtrl = TextEditingController(text: 'pcs');
  final _costCtrl = TextEditingController();
  final _priceCtrl = TextEditingController();
  final _stockCtrl = TextEditingController(text: '0');
  final _thresholdCtrl = TextEditingController(text: '5');
  final _notesCtrl = TextEditingController();

  String? _categoryId;
  bool _isActive = true;
  String? _localImagePath;
  String? _localThumbPath;
  bool _removeImage = false;
  bool _pickingImage = false;
  bool _saving = false;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final p = widget.existing;
    if (p != null) {
      _nameCtrl.text = p.name;
      _skuCtrl.text = p.sku;
      _unitCtrl.text = p.unitLabel;
      _costCtrl.text = MoneyFormat.toInputString(p.processingCostPaisa);
      _priceCtrl.text = MoneyFormat.toInputString(p.sellingPricePaisa);
      _stockCtrl.text = p.cachedStock.toString();
      _thresholdCtrl.text = p.lowStockThreshold.toString();
      _notesCtrl.text = p.notes;
      _categoryId = p.categoryId;
      _isActive = p.isActive;
      _localImagePath = p.localImagePath;
      _localThumbPath = p.localThumbPath;
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _skuCtrl.dispose();
    _unitCtrl.dispose();
    _costCtrl.dispose();
    _priceCtrl.dispose();
    _stockCtrl.dispose();
    _thresholdCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  int get _previewCost => MoneyFormat.parseToPaisa(_costCtrl.text) ?? 0;
  int get _previewPrice => MoneyFormat.parseToPaisa(_priceCtrl.text) ?? 0;

  Future<void> _pickImage(ImageSource source) async {
    setState(() => _pickingImage = true);
    try {
      final storage = context.read<ImageStorageService>();
      final result = await storage.pickAndCompress(source);
      if (result == null) return;
      setState(() {
        _localImagePath = result.fullPath;
        _localThumbPath = result.thumbPath;
        _removeImage = false;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not pick image: $e')),
      );
    } finally {
      if (mounted) setState(() => _pickingImage = false);
    }
  }

  Future<void> _quickAddCategory() async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New Category'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(hintText: 'e.g. Biriyani, Cakes'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty || !mounted) return;
    final repo = context.read<KitchenRepository>();
    final created = await repo.addCategory(name);
    if (mounted) {
      setState(() => _categoryId = created.id);
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final costPaisa = MoneyFormat.parseToPaisa(_costCtrl.text) ?? 0;
    final pricePaisa = MoneyFormat.parseToPaisa(_priceCtrl.text) ?? 0;
    final initStock = int.tryParse(_stockCtrl.text.trim()) ?? 0;
    final threshold = int.tryParse(_thresholdCtrl.text.trim()) ?? 5;

    setState(() => _saving = true);
    try {
      final repo = context.read<KitchenRepository>();
      final draft = ProductDraft(
        name: _nameCtrl.text,
        categoryId: _categoryId,
        sku: _skuCtrl.text,
        unitLabel: _unitCtrl.text,
        processingCostPaisa: costPaisa,
        sellingPricePaisa: pricePaisa,
        initialStock: initStock,
        lowStockThreshold: threshold,
        notes: _notesCtrl.text,
        isActive: _isActive,
        localImagePath: _localImagePath,
        localThumbPath: _localThumbPath,
        removeImage: _removeImage,
      );

      if (_isEditing) {
        await repo.updateProduct(widget.existing!, draft);
      } else {
        await repo.createProduct(draft);
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to save product: $e')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.read<KitchenRepository>();
    final unitProfit = _previewPrice - _previewCost;
    final margin = MoneyFormat.marginPercent(
      sellingPricePaisa: _previewPrice,
      costPaisa: _previewCost,
    );
    final hasLocalFile = !_removeImage &&
        _localImagePath != null &&
        _localImagePath!.isNotEmpty &&
        File(_localImagePath!).existsSync();

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'Edit Product' : 'Add Product'),
        actions: [
          TextButton.icon(
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.check_rounded),
            label: const Text('Save'),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Photo Picker Card
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    Container(
                      height: 170,
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: AppTheme.surfaceMuted,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: _pickingImage
                          ? const Center(child: CircularProgressIndicator())
                          : hasLocalFile
                              ? Image.file(
                                  File(_localImagePath!),
                                  fit: BoxFit.cover,
                                )
                              : const Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      Icons.add_a_photo_outlined,
                                      size: 40,
                                      color: AppTheme.textMuted,
                                    ),
                                    SizedBox(height: 6),
                                    Text(
                                      'Add product photo (auto-compressed)',
                                      style: TextStyle(
                                        color: AppTheme.textSecondary,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ],
                                ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _pickingImage
                                ? null
                                : () => _pickImage(ImageSource.camera),
                            icon: const Icon(Icons.camera_alt_outlined, size: 18),
                            label: const Text('Camera'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _pickingImage
                                ? null
                                : () => _pickImage(ImageSource.gallery),
                            icon: const Icon(Icons.photo_library_outlined, size: 18),
                            label: const Text('Gallery'),
                          ),
                        ),
                        if (hasLocalFile) ...[
                          const SizedBox(width: 6),
                          IconButton(
                            tooltip: 'Remove photo',
                            onPressed: () => setState(() {
                              _removeImage = true;
                              _localImagePath = null;
                              _localThumbPath = null;
                            }),
                            icon: const Icon(Icons.delete_outline, color: AppTheme.danger),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            // Live Profit Preview Card
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: unitProfit >= 0 ? AppTheme.profitSoft : AppTheme.dangerSoft,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: (unitProfit >= 0 ? AppTheme.profit : AppTheme.danger)
                      .withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        unitProfit >= 0 ? 'Unit Profit Preview' : 'Selling Below Cost!',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: unitProfit >= 0 ? AppTheme.profit : AppTheme.danger,
                        ),
                      ),
                      Text(
                        MoneyFormat.formatBdt(unitProfit, showPlus: true),
                        style: AppTheme.tabularNumber.copyWith(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: unitProfit >= 0 ? AppTheme.profit : AppTheme.danger,
                        ),
                      ),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      const Text(
                        'Margin',
                        style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                      ),
                      Text(
                        MoneyFormat.formatPercent(margin),
                        style: AppTheme.tabularNumber.copyWith(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: unitProfit >= 0 ? AppTheme.profit : AppTheme.danger,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _nameCtrl,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Product Name *',
                hintText: 'e.g. Chocolate Cake / Mango Achar',
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Enter a product name' : null,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: StreamBuilder<List<Category>>(
                    stream: repo.watchCategories(),
                    builder: (context, snap) {
                      final cats = snap.data ?? const [];
                      final validIds = cats.map((c) => c.id).toSet();
                      final safeVal =
                          validIds.contains(_categoryId) ? _categoryId : null;
                      return DropdownButtonFormField<String?>(
                        initialValue: safeVal,
                        decoration: const InputDecoration(labelText: 'Category'),
                        items: [
                          const DropdownMenuItem(
                            value: null,
                            child: Text('Uncategorized'),
                          ),
                          ...cats.map(
                            (c) => DropdownMenuItem(value: c.id, child: Text(c.name)),
                          ),
                        ],
                        onChanged: (v) => setState(() => _categoryId = v),
                      );
                    },
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  tooltip: 'Add Category',
                  onPressed: _quickAddCategory,
                  style: IconButton.styleFrom(
                    minimumSize: const Size(48, 50),
                    backgroundColor: AppTheme.surfaceMuted,
                  ),
                  icon: const Icon(Icons.add_rounded),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _costCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Processing Cost (৳) *',
                      hintText: 'e.g. 85',
                    ),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) return 'Required';
                      if (MoneyFormat.parseToPaisa(v) == null) return 'Invalid ৳';
                      return null;
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _priceCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Selling Price (৳) *',
                      hintText: 'e.g. 160',
                    ),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) return 'Required';
                      if (MoneyFormat.parseToPaisa(v) == null) return 'Invalid ৳';
                      return null;
                    },
                  ),
                ),
              ],
            ),
            if (_isEditing) ...[
              const SizedBox(height: 6),
              const Text(
                'Editing cost or price applies only to future sales; past daily profit stays locked.',
                style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _unitCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Unit Label',
                      hintText: 'pcs, box, jar...',
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _skuCtrl,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                      labelText: 'SKU (optional)',
                      hintText: 'e.g. SNK-01',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              children: AppConstants.unitLabels
                  .map(
                    (u) => ActionChip(
                      label: Text(u, style: const TextStyle(fontSize: 12)),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => setState(() => _unitCtrl.text = u),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _stockCtrl,
                    enabled: !_isEditing,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: _isEditing
                          ? 'Current Stock (use Stock tab)'
                          : 'Opening Stock Qty',
                    ),
                    validator: (v) {
                      if (_isEditing) return null;
                      final n = int.tryParse((v ?? '').trim());
                      if (n == null || n < 0) return 'Enter 0 or more';
                      return null;
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _thresholdCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Low-Stock Alert At',
                    ),
                    validator: (v) {
                      final n = int.tryParse((v ?? '').trim());
                      if (n == null || n < 0) return 'Enter 0+';
                      return null;
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _notesCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Notes (optional)',
                hintText: 'e.g. Allergens, box size, prep reminders',
              ),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Show on Sell screen'),
              subtitle: const Text('Turn off to temporarily hide without deleting.'),
              value: _isActive,
              onChanged: (v) => setState(() => _isActive = v),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: const Icon(Icons.save_rounded),
              label: Text(_isEditing ? 'Save Changes' : 'Create Product'),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}
