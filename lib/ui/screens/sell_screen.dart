import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/theme.dart';
import '../../data/database/app_database.dart';
import '../../data/models/kitchen_models.dart';
import '../../data/repositories/kitchen_repository.dart';
import '../../data/services/prefs_service.dart';
import '../widgets/brand_mark.dart';

class SellScreen extends StatefulWidget {
  const SellScreen({super.key});

  @override
  State<SellScreen> createState() => _SellScreenState();
}

class _SellScreenState extends State<SellScreen> {
  final _searchCtrl = TextEditingController();
  String _search = '';
  String? _selectedCategoryId;
  bool _quickMode = true;
  final Map<String, CartLine> _cart = {};

  @override
  void initState() {
    super.initState();
    _quickMode = context.read<PrefsService>().isQuickSellMode;
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  int get _cartUnits => _cart.values.fold(0, (s, l) => s + l.quantity);
  int get _cartSubtotal =>
      _cart.values.fold(0, (s, l) => s + l.lineSubtotalPaisa);

  void _toggleMode(bool quick) {
    setState(() => _quickMode = quick);
    context.read<PrefsService>().setQuickSellMode(quick);
  }

  Future<void> _handleCardTap(ProductWithStats item) async {
    final prod = item.product;
    HapticFeedback.lightImpact();

    if (!_quickMode) {
      setState(() {
        final existing = _cart[prod.id];
        if (existing == null) {
          _cart[prod.id] = CartLine(product: prod, quantity: 1);
        } else {
          _cart[prod.id] = CartLine(product: prod, quantity: existing.quantity + 1);
        }
      });
      return;
    }

    // Quick +1 sale with non-blocking oversell warning & 5-second Undo toast.
    final repo = context.read<KitchenRepository>();
    final wasOut = prod.cachedStock <= 0;
    final saleResult = await repo.recordSale(
      lines: [CartLine(product: prod, quantity: 1)],
      note: 'Quick +1 sale',
    );
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 5),
          backgroundColor: wasOut ? AppTheme.warning : AppTheme.textPrimary,
          content: Text(
            wasOut
                ? 'Sold 1 × ${prod.name} (${MoneyFormat.formatBdt(prod.sellingPricePaisa)}) — stock negative, reconcile later'
                : 'Sold 1 × ${prod.name} · ${MoneyFormat.formatBdt(prod.sellingPricePaisa)}',
          ),
          action: SnackBarAction(
            label: 'UNDO',
            textColor: Colors.amberAccent,
            onPressed: () {
              repo.voidSale(saleResult.sale.id, reason: 'Quick undo');
            },
          ),
        ),
      );
  }

  Future<void> _openBatchSaleDialog(ProductWithStats item) async {
    final prod = item.product;
    final qtyCtrl = TextEditingController(text: '1');
    final discountCtrl = TextEditingController(text: '0');

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) {
          final qty = int.tryParse(qtyCtrl.text.trim()) ?? 0;
          final discount = MoneyFormat.parseToPaisa(discountCtrl.text) ?? 0;
          final subtotal = prod.sellingPricePaisa * (qty > 0 ? qty : 0);
          final netTotal = (subtotal - discount).clamp(0, subtotal);

          return AlertDialog(
            title: Text('Sell: ${prod.name}'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Unit price: ${MoneyFormat.formatBdt(prod.sellingPricePaisa)} · Available: ${prod.cachedStock} ${prod.unitLabel}',
                    style: const TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: qtyCtrl,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: 'Quantity Sold (${prod.unitLabel}) *',
                      hintText: 'e.g. 5',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: discountCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Discount (৳, optional)',
                      hintText: '0',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppTheme.profitSoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Sale Total',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          MoneyFormat.formatBdt(netTotal),
                          style: AppTheme.tabularNumber.copyWith(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.profit,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: qty > 0 ? () => Navigator.pop(ctx, true) : null,
                child: const Text('Record Sale'),
              ),
            ],
          );
        },
      ),
    );

    if (ok != true || !mounted) return;
    final qty = int.tryParse(qtyCtrl.text.trim()) ?? 0;
    if (qty <= 0) return;
    final discountPaisa = MoneyFormat.parseToPaisa(discountCtrl.text) ?? 0;
    final repo = context.read<KitchenRepository>();
    final saleResult = await repo.recordSale(
      lines: [CartLine(product: prod, quantity: qty)],
      discountPaisa: discountPaisa,
      note: 'Batch sale ($qty ${prod.unitLabel})',
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 5),
          content: Text(
            'Sold $qty × ${prod.name} · ${MoneyFormat.formatBdt(saleResult.sale.netTotalPaisa)}',
          ),
          action: SnackBarAction(
            label: 'UNDO',
            textColor: Colors.amberAccent,
            onPressed: () => repo.voidSale(saleResult.sale.id, reason: 'Batch undo'),
          ),
        ),
      );
  }

  void _decrementCart(String productId) {
    setState(() {
      final existing = _cart[productId];
      if (existing == null) return;
      if (existing.quantity <= 1) {
        _cart.remove(productId);
      } else {
        _cart[productId] = existing.copyWith(quantity: existing.quantity - 1);
      }
    });
  }

  Future<void> _openCheckoutSheet() async {
    if (_cart.isEmpty) return;
    final completed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _CheckoutSheet(
        lines: _cart.values.toList(),
        onUpdateQty: (id, qty) {
          setState(() {
            if (qty <= 0) {
              _cart.remove(id);
            } else if (_cart.containsKey(id)) {
              _cart[id] = _cart[id]!.copyWith(quantity: qty);
            }
          });
        },
      ),
    );

    if (completed == true && mounted) {
      setState(() => _cart.clear());
    }
  }

  void _openTodaySalesSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => const _TodaySalesSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.read<KitchenRepository>();
    final today = FairDates.businessDate();

    return Column(
      children: [
        // Top controls bar: Search + Mode toggle + Today's sales history
        Container(
          color: AppTheme.surface,
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchCtrl,
                      onChanged: (v) => setState(() => _search = v.trim().toLowerCase()),
                      decoration: InputDecoration(
                        hintText: 'Search products or SKU...',
                        prefixIcon: const Icon(Icons.search_rounded, size: 20),
                        suffixIcon: _search.isEmpty
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.close_rounded, size: 18),
                                onPressed: () {
                                  _searchCtrl.clear();
                                  setState(() => _search = '');
                                },
                              ),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    tooltip: "Today's Sales & Void",
                    onPressed: _openTodaySalesSheet,
                    style: IconButton.styleFrom(
                      backgroundColor: AppTheme.surfaceMuted,
                      minimumSize: const Size(46, 46),
                    ),
                    icon: const Icon(Icons.receipt_long_rounded, color: AppTheme.textPrimary),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: SegmentedButton<bool>(
                      style: ButtonStyle(
                        visualDensity: VisualDensity.compact,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      segments: const [
                        ButtonSegment(
                          value: true,
                          icon: Icon(Icons.flash_on_rounded, size: 16),
                          label: Text('Quick +1'),
                        ),
                        ButtonSegment(
                          value: false,
                          icon: Icon(Icons.shopping_cart_outlined, size: 16),
                          label: Text('Cart'),
                        ),
                      ],
                      selected: {_quickMode},
                      onSelectionChanged: (s) => _toggleMode(s.first),
                    ),
                  ),
                  if (!_quickMode && _cart.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: () => setState(() => _cart.clear()),
                      child: const Text('Clear'),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        // Category chips
        Container(
          color: AppTheme.surface,
          padding: const EdgeInsets.only(bottom: 10),
          child: StreamBuilder<List<Category>>(
            stream: repo.watchCategories(),
            builder: (context, catSnap) {
              final cats = catSnap.data ?? const [];
              return SizedBox(
                height: 36,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: const Text('All'),
                        selected: _selectedCategoryId == null,
                        onSelected: (_) => setState(() => _selectedCategoryId = null),
                      ),
                    ),
                    ...cats.map(
                      (c) => Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(c.name),
                          selected: _selectedCategoryId == c.id,
                          onSelected: (_) => setState(
                            () => _selectedCategoryId =
                                _selectedCategoryId == c.id ? null : c.id,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        const Divider(height: 1),
        // Product Grid
        Expanded(
          child: StreamBuilder<List<ProductWithStats>>(
            stream: repo.watchProductsWithStats(businessDate: today),
            builder: (context, snap) {
              if (!snap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final filtered = snap.data!.where((item) {
                if (!item.product.isActive) return false;
                if (_selectedCategoryId != null &&
                    item.product.categoryId != _selectedCategoryId) {
                  return false;
                }
                if (_search.isNotEmpty) {
                  final matchName =
                      item.product.name.toLowerCase().contains(_search);
                  final matchSku =
                      item.product.sku.toLowerCase().contains(_search);
                  final matchCat =
                      item.categoryName.toLowerCase().contains(_search);
                  return matchName || matchSku || matchCat;
                }
                return true;
              }).toList();

              if (filtered.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.storefront_outlined,
                          size: 48,
                          color: AppTheme.textMuted,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          snap.data!.isEmpty
                              ? 'No products yet'
                              : 'No matching products',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          snap.data!.isEmpty
                              ? 'Switch to the Products tab to add your fair items with photos.'
                              : 'Try clearing your search or category filter.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: AppTheme.textSecondary),
                        ),
                      ],
                    ),
                  ),
                );
              }

              final screenW = MediaQuery.sizeOf(context).width;
              final crossAxis = screenW >= 640 ? 3 : 2;

              return GridView.builder(
                padding: EdgeInsets.fromLTRB(
                  14,
                  14,
                  14,
                  !_quickMode && _cart.isNotEmpty ? 96 : 20,
                ),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: crossAxis,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 0.78,
                ),
                itemCount: filtered.length,
                itemBuilder: (context, idx) {
                  final item = filtered[idx];
                  final prod = item.product;
                  final cartQty = _cart[prod.id]?.quantity ?? 0;

                  return Card(
                    clipBehavior: Clip.antiAlias,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                        color: cartQty > 0 ? AppTheme.primary : AppTheme.border,
                        width: cartQty > 0 ? 2 : 1,
                      ),
                    ),
                    child: InkWell(
                      onTap: () => _handleCardTap(item),
                      onLongPress: () => _openBatchSaleDialog(item),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                ProductThumbnail(
                                  name: prod.name,
                                  thumbPath: prod.localThumbPath,
                                  fullPath: prod.localImagePath,
                                  borderRadius: BorderRadius.zero,
                                ),
                                Positioned(
                                  top: 8,
                                  left: 8,
                                  child: StockBadge(
                                    stock: prod.cachedStock,
                                    threshold: prod.lowStockThreshold,
                                    unitLabel: prod.unitLabel,
                                    compact: true,
                                  ),
                                ),
                                if (cartQty > 0)
                                  Positioned(
                                    top: 6,
                                    right: 6,
                                    child: GestureDetector(
                                      onTap: () => _decrementCart(prod.id),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppTheme.primary,
                                          borderRadius: BorderRadius.circular(16),
                                        ),
                                        child: Text(
                                          '×$cartQty',
                                          style: AppTheme.tabularNumber.copyWith(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w800,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  prod.name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.textPrimary,
                                    height: 1.2,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    Text(
                                      MoneyFormat.formatBdt(prod.sellingPricePaisa),
                                      style: AppTheme.tabularNumber.copyWith(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                        color: AppTheme.primaryDark,
                                      ),
                                    ),
                                    const Spacer(),
                                    Text(
                                      _quickMode ? '+1 Tap' : '+ Add',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: prod.cachedStock <= 0
                                            ? AppTheme.danger
                                            : AppTheme.textMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
        // Sticky Cart bar
        if (!_quickMode && _cart.isNotEmpty)
          Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            decoration: const BoxDecoration(
              color: AppTheme.surface,
              border: Border(top: BorderSide(color: AppTheme.border)),
              boxShadow: [
                BoxShadow(
                  color: Color(0x14000000),
                  blurRadius: 10,
                  offset: Offset(0, -3),
                ),
              ],
            ),
            child: FilledButton(
              onPressed: _openCheckoutSheet,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '$_cartUnits item${_cartUnits == 1 ? '' : 's'} · Checkout',
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  Text(
                    MoneyFormat.formatBdt(_cartSubtotal),
                    style: AppTheme.tabularNumber.copyWith(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _CheckoutSheet extends StatefulWidget {
  final List<CartLine> lines;
  final void Function(String productId, int qty) onUpdateQty;

  const _CheckoutSheet({required this.lines, required this.onUpdateQty});

  @override
  State<_CheckoutSheet> createState() => _CheckoutSheetState();
}

class _CheckoutSheetState extends State<_CheckoutSheet> {
  late List<CartLine> _lines;
  final _discountCtrl = TextEditingController();
  final _cashCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  bool _discountPercent = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _lines = List.of(widget.lines);
  }

  @override
  void dispose() {
    _discountCtrl.dispose();
    _cashCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  int get _subtotal =>
      _lines.fold(0, (s, l) => s + l.product.sellingPricePaisa * l.quantity);

  int get _discountPaisa {
    final raw = _discountCtrl.text.trim();
    if (raw.isEmpty) return 0;
    if (_discountPercent) {
      final pct = double.tryParse(raw) ?? 0;
      if (pct <= 0) return 0;
      return ((_subtotal * pct.clamp(0, 100)) / 100).round();
    }
    return (MoneyFormat.parseToPaisa(raw) ?? 0).clamp(0, _subtotal);
  }

  int get _netTotal => (_subtotal - _discountPaisa).clamp(0, _subtotal);

  int? get _changeDuePaisa {
    final paid = MoneyFormat.parseToPaisa(_cashCtrl.text);
    if (paid == null) return null;
    return paid - _netTotal;
  }

  void _changeQty(int idx, int newQty) {
    final id = _lines[idx].product.id;
    widget.onUpdateQty(id, newQty);
    setState(() {
      if (newQty <= 0) {
        _lines.removeAt(idx);
      } else {
        _lines[idx] = _lines[idx].copyWith(quantity: newQty);
      }
    });
    if (_lines.isEmpty && mounted) {
      Navigator.of(context).pop(false);
    }
  }

  Future<void> _completeSale() async {
    if (_lines.isEmpty) return;
    setState(() => _saving = true);
    try {
      final repo = context.read<KitchenRepository>();
      final result = await repo.recordSale(
        lines: _lines,
        discountPaisa: _discountPaisa,
        note: _noteCtrl.text,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 5),
          content: Text(
            'Sale logged: ${MoneyFormat.formatBdt(result.sale.netTotalPaisa)} (${result.items.fold(0, (s, i) => s + i.quantity)} items)',
          ),
          action: SnackBarAction(
            label: 'UNDO',
            textColor: Colors.amberAccent,
            onPressed: () => repo.voidSale(result.sale.id, reason: 'Undo checkout'),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasOversell =
        _lines.any((l) => l.quantity > l.product.cachedStock);
    final change = _changeDuePaisa;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        18,
        14,
        18,
        MediaQuery.of(context).viewInsets.bottom + 18,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppTheme.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Order Checkout',
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            ...List.generate(_lines.length, (i) {
              final line = _lines[i];
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            line.product.name,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                            ),
                          ),
                          Text(
                            '${MoneyFormat.formatBdt(line.product.sellingPricePaisa)} each · Stock: ${line.product.cachedStock}',
                            style: AppTheme.tabularNumber.copyWith(
                              fontSize: 12,
                              color: line.quantity > line.product.cachedStock
                                  ? AppTheme.warning
                                  : AppTheme.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => _changeQty(i, line.quantity - 1),
                      icon: const Icon(Icons.remove_circle_outline),
                    ),
                    Text(
                      '${line.quantity}',
                      style: AppTheme.tabularNumber.copyWith(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    IconButton(
                      onPressed: () => _changeQty(i, line.quantity + 1),
                      icon: const Icon(Icons.add_circle_outline, color: AppTheme.primary),
                    ),
                    SizedBox(
                      width: 68,
                      child: Text(
                        MoneyFormat.formatBdt(line.lineSubtotalPaisa),
                        textAlign: TextAlign.right,
                        style: AppTheme.tabularNumber.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
            if (hasOversell) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppTheme.warningSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.warning_amber_rounded, color: AppTheme.warning, size: 18),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Some items exceed current stock. You can still complete this sale and reconcile later.',
                        style: TextStyle(fontSize: 12, color: AppTheme.warning),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const Divider(height: 22),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _discountCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: _discountPercent ? 'Discount (%)' : 'Discount (৳)',
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('৳')),
                    ButtonSegment(value: true, label: Text('%')),
                  ],
                  selected: {_discountPercent},
                  onSelectionChanged: (s) => setState(() => _discountPercent = s.first),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _cashCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Cash Received (৳, optional)',
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                if (change != null)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        change >= 0 ? 'Change Due' : 'Short',
                        style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                      ),
                      Text(
                        MoneyFormat.formatBdt(change.abs()),
                        style: AppTheme.tabularNumber.copyWith(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: change >= 0 ? AppTheme.profit : AppTheme.danger,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _noteCtrl,
              decoration: const InputDecoration(
                labelText: 'Note (optional)',
                hintText: 'e.g. Stall neighbor combo',
                isDense: true,
              ),
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Subtotal', style: TextStyle(color: AppTheme.textSecondary)),
                Text(MoneyFormat.formatBdt(_subtotal), style: AppTheme.tabularNumber),
              ],
            ),
            if (_discountPaisa > 0)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Discount', style: TextStyle(color: AppTheme.danger)),
                  Text(
                    '-${MoneyFormat.formatBdt(_discountPaisa)}',
                    style: AppTheme.tabularNumber.copyWith(color: AppTheme.danger),
                  ),
                ],
              ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Total Due',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
                Text(
                  MoneyFormat.formatBdt(_netTotal),
                  style: AppTheme.tabularNumber.copyWith(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.primaryDark,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _saving ? null : _completeSale,
              icon: const Icon(Icons.check_circle_rounded),
              label: Text('Complete Sale · ${MoneyFormat.formatBdt(_netTotal)}'),
            ),
          ],
        ),
      ),
    );
  }
}

class _TodaySalesSheet extends StatelessWidget {
  const _TodaySalesSheet();

  @override
  Widget build(BuildContext context) {
    final repo = context.read<KitchenRepository>();
    final today = FairDates.businessDate();

    return DraggableScrollableSheet(
      initialChildSize: 0.72,
      minChildSize: 0.4,
      maxChildSize: 0.94,
      expand: false,
      builder: (context, controller) {
        return Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppTheme.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(18, 12, 18, 8),
              child: Row(
                children: [
                  Text(
                    "Today's Sales Log",
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: StreamBuilder<List<SaleWithItems>>(
                stream: repo.watchSalesForDate(today),
                builder: (context, snap) {
                  if (!snap.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final sales = snap.data!;
                  if (sales.isEmpty) {
                    return const Center(
                      child: Text(
                        'No sales logged yet today.',
                        style: TextStyle(color: AppTheme.textSecondary),
                      ),
                    );
                  }
                  return ListView.separated(
                    controller: controller,
                    padding: const EdgeInsets.all(14),
                    itemCount: sales.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, idx) {
                      final row = sales[idx];
                      final isVoided = row.sale.status == SaleStatus.voided;
                      final summary = row.items
                          .map((i) => '${i.quantity}× ${i.productNameSnapshot}')
                          .join(', ');
                      return Card(
                        color: isVoided ? AppTheme.surfaceMuted : AppTheme.surface,
                        child: ListTile(
                          title: Text(
                            summary.isEmpty ? 'Sale' : summary,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                              decoration: isVoided ? TextDecoration.lineThrough : null,
                              color: isVoided ? AppTheme.textMuted : AppTheme.textPrimary,
                            ),
                          ),
                          subtitle: Text(
                            '${FairDates.formatTime(row.sale.createdAt)} · ${row.sale.userName}'
                            '${isVoided ? ' · VOIDED' : ''}'
                            '${row.sale.discountPaisa > 0 ? ' · Disc ${MoneyFormat.formatBdt(row.sale.discountPaisa)}' : ''}',
                            style: const TextStyle(fontSize: 12),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                MoneyFormat.formatBdt(row.sale.netTotalPaisa),
                                style: AppTheme.tabularNumber.copyWith(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15,
                                  color: isVoided ? AppTheme.textMuted : AppTheme.profit,
                                  decoration: isVoided ? TextDecoration.lineThrough : null,
                                ),
                              ),
                              if (!isVoided)
                                IconButton(
                                  tooltip: 'Void Sale',
                                  icon: const Icon(Icons.undo_rounded, color: AppTheme.danger),
                                  onPressed: () async {
                                    final ok = await showDialog<bool>(
                                      context: context,
                                      builder: (ctx) => AlertDialog(
                                        title: const Text('Void this sale?'),
                                        content: Text(
                                          'Stock for "$summary" will be restored via a reversal entry and daily profit will update.',
                                        ),
                                        actions: [
                                          TextButton(
                                            onPressed: () => Navigator.pop(ctx, false),
                                            child: const Text('Cancel'),
                                          ),
                                          FilledButton(
                                            style: FilledButton.styleFrom(
                                              backgroundColor: AppTheme.danger,
                                            ),
                                            onPressed: () => Navigator.pop(ctx, true),
                                            child: const Text('Void Sale'),
                                          ),
                                        ],
                                      ),
                                    );
                                    if (ok == true) {
                                      await repo.voidSale(row.sale.id);
                                    }
                                  },
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}
