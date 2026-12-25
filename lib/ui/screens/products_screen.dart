import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/theme.dart';
import '../../data/database/app_database.dart';
import '../../data/models/kitchen_models.dart';
import '../../data/repositories/kitchen_repository.dart';
import '../widgets/brand_mark.dart';
import 'product_form_screen.dart';

enum _StockFilter { all, inStock, lowStock, soldOut, archived }

enum _SortBy { name, bestSelling, lowestStock, highestProfit }

class ProductsScreen extends StatefulWidget {
  const ProductsScreen({super.key});

  @override
  State<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends State<ProductsScreen> {
  final _searchCtrl = TextEditingController();
  String _search = '';
  String? _selectedCategoryId;
  _StockFilter _stockFilter = _StockFilter.all;
  _SortBy _sortBy = _SortBy.name;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _openForm({Product? product}) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ProductFormScreen(existing: product),
      ),
    );
  }

  Future<void> _confirmDeleteOrArchive(Product product) async {
    final repo = context.read<KitchenRepository>();
    final historyCount = await repo.productHistoryCount(product.id);
    if (!mounted) return;

    final willArchive = historyCount > 0;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(willArchive ? 'Archive product?' : 'Delete product?'),
        content: Text(
          willArchive
              ? '"${product.name}" has $historyCount past sale/stock record(s). '
                  'It will be archived (hidden from Sell) so past daily profit reports stay accurate.'
              : '"${product.name}" has no sales history and will be permanently deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: willArchive ? AppTheme.warning : AppTheme.danger,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(willArchive ? 'Archive' : 'Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    final result = await repo.deleteOrArchiveProduct(product);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.archived
              ? 'Archived "${product.name}" (past profit preserved).'
              : 'Deleted "${product.name}".',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.read<KitchenRepository>();
    final today = FairDates.businessDate();

    return Scaffold(
      backgroundColor: AppTheme.background,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(),
        backgroundColor: AppTheme.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add Product'),
      ),
      body: Column(
        children: [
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
                        onChanged: (v) =>
                            setState(() => _search = v.trim().toLowerCase()),
                        decoration: InputDecoration(
                          hintText: 'Search catalog...',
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
                    PopupMenuButton<_SortBy>(
                      tooltip: 'Sort products',
                      initialValue: _sortBy,
                      onSelected: (v) => setState(() => _sortBy = v),
                      icon: const Icon(Icons.sort_rounded),
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: _SortBy.name, child: Text('Name (A–Z)')),
                        PopupMenuItem(
                          value: _SortBy.bestSelling,
                          child: Text('Best Selling Today'),
                        ),
                        PopupMenuItem(
                          value: _SortBy.lowestStock,
                          child: Text('Lowest Stock'),
                        ),
                        PopupMenuItem(
                          value: _SortBy.highestProfit,
                          child: Text('Highest Unit Profit'),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 34,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      _filterChip('All', _StockFilter.all),
                      _filterChip('In Stock', _StockFilter.inStock),
                      _filterChip('Low Stock', _StockFilter.lowStock),
                      _filterChip('Sold Out', _StockFilter.soldOut),
                      _filterChip('Archived', _StockFilter.archived),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                StreamBuilder<List<Category>>(
                  stream: repo.watchCategories(),
                  builder: (context, catSnap) {
                    final cats = catSnap.data ?? const [];
                    if (cats.isEmpty) return const SizedBox.shrink();
                    return SizedBox(
                      height: 34,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: const Text('All Categories'),
                              selected: _selectedCategoryId == null,
                              onSelected: (_) =>
                                  setState(() => _selectedCategoryId = null),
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
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: StreamBuilder<List<ProductWithStats>>(
              stream: repo.watchProductsWithStats(
                businessDate: today,
                includeArchived: _stockFilter == _StockFilter.archived,
              ),
              builder: (context, snap) {
                if (!snap.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }

                final list = snap.data!.where((item) {
                  final p = item.product;
                  if (_stockFilter == _StockFilter.archived) {
                    if (!p.isArchived) return false;
                  } else {
                    if (p.isArchived) return false;
                    if (_stockFilter == _StockFilter.inStock && p.cachedStock <= 0) {
                      return false;
                    }
                    if (_stockFilter == _StockFilter.lowStock && !item.isLowStock) {
                      return false;
                    }
                    if (_stockFilter == _StockFilter.soldOut && !item.isSoldOut) {
                      return false;
                    }
                  }
                  if (_selectedCategoryId != null &&
                      p.categoryId != _selectedCategoryId) {
                    return false;
                  }
                  if (_search.isNotEmpty) {
                    final hay =
                        '${p.name} ${p.sku} ${item.categoryName}'.toLowerCase();
                    if (!hay.contains(_search)) return false;
                  }
                  return true;
                }).toList();

                switch (_sortBy) {
                  case _SortBy.name:
                    list.sort((a, b) => a.product.name
                        .toLowerCase()
                        .compareTo(b.product.name.toLowerCase()));
                    break;
                  case _SortBy.bestSelling:
                    list.sort((a, b) => b.todaySoldQty.compareTo(a.todaySoldQty));
                    break;
                  case _SortBy.lowestStock:
                    list.sort((a, b) =>
                        a.product.cachedStock.compareTo(b.product.cachedStock));
                    break;
                  case _SortBy.highestProfit:
                    list.sort(
                        (a, b) => b.unitProfitPaisa.compareTo(a.unitProfitPaisa));
                    break;
                }

                if (list.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.inventory_2_outlined,
                            size: 48,
                            color: AppTheme.textMuted,
                          ),
                          const SizedBox(height: 10),
                          const Text(
                            'No products found',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 16,
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Tap "Add Product" to create your first fair item.',
                            style: TextStyle(color: AppTheme.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 92),
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, idx) {
                    final item = list[idx];
                    final p = item.product;
                    final profit = item.unitProfitPaisa;
                    final margin = item.marginPercent;

                    return Card(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => _openForm(product: p),
                        child: Padding(
                          padding: const EdgeInsets.all(11),
                          child: Row(
                            children: [
                              ProductThumbnail(
                                name: p.name,
                                thumbPath: p.localThumbPath,
                                fullPath: p.localImagePath,
                                width: 66,
                                height: 66,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            p.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                        if (!p.isActive && !p.isArchived)
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: AppTheme.surfaceMuted,
                                              borderRadius: BorderRadius.circular(6),
                                            ),
                                            child: const Text(
                                              'Hidden',
                                              style: TextStyle(
                                                fontSize: 10,
                                                color: AppTheme.textSecondary,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${item.categoryName}${p.sku.isEmpty ? '' : ' · ${p.sku}'}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: AppTheme.textSecondary,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 4,
                                      crossAxisAlignment: WrapCrossAlignment.center,
                                      children: [
                                        Text(
                                          'Sell ${MoneyFormat.formatBdt(p.sellingPricePaisa)}',
                                          style: AppTheme.tabularNumber.copyWith(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: AppTheme.primaryDark,
                                          ),
                                        ),
                                        Text(
                                          'Cost ${MoneyFormat.formatBdt(p.processingCostPaisa)}',
                                          style: AppTheme.tabularNumber.copyWith(
                                            fontSize: 12,
                                            color: AppTheme.textSecondary,
                                          ),
                                        ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: profit >= 0
                                                ? AppTheme.profitSoft
                                                : AppTheme.dangerSoft,
                                            borderRadius: BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            '${MoneyFormat.formatBdt(profit, showPlus: true)} · ${MoneyFormat.formatPercent(margin)}',
                                            style: AppTheme.tabularNumber.copyWith(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color: profit >= 0
                                                  ? AppTheme.profit
                                                  : AppTheme.danger,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Row(
                                      children: [
                                        StockBadge(
                                          stock: p.cachedStock,
                                          threshold: p.lowStockThreshold,
                                          unitLabel: p.unitLabel,
                                        ),
                                        if (item.todaySoldQty > 0) ...[
                                          const SizedBox(width: 8),
                                          Text(
                                            'Sold today: ${item.todaySoldQty}',
                                            style: AppTheme.tabularNumber.copyWith(
                                              fontSize: 11.5,
                                              color: AppTheme.textSecondary,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              PopupMenuButton<String>(
                                onSelected: (action) async {
                                  if (action == 'edit') {
                                    _openForm(product: p);
                                  } else if (action == 'dup') {
                                    await repo.duplicateProduct(p);
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(content: Text('Duplicated "${p.name}".')),
                                      );
                                    }
                                  } else if (action == 'restore') {
                                    await repo.restoreArchivedProduct(p);
                                  } else if (action == 'delete') {
                                    await _confirmDeleteOrArchive(p);
                                  }
                                },
                                itemBuilder: (_) => p.isArchived
                                    ? const [
                                        PopupMenuItem(
                                          value: 'restore',
                                          child: Text('Restore to Catalog'),
                                        ),
                                      ]
                                    : const [
                                        PopupMenuItem(
                                          value: 'edit',
                                          child: Text('Edit'),
                                        ),
                                        PopupMenuItem(
                                          value: 'dup',
                                          child: Text('Duplicate'),
                                        ),
                                        PopupMenuItem(
                                          value: 'delete',
                                          child: Text(
                                            'Delete / Archive',
                                            style: TextStyle(color: AppTheme.danger),
                                          ),
                                        ),
                                      ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _filterChip(String label, _StockFilter value) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        label: Text(label),
        selected: _stockFilter == value,
        onSelected: (_) => setState(() => _stockFilter = value),
      ),
    );
  }
}
