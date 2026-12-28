import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/theme.dart';
import '../../data/database/app_database.dart';
import '../../data/models/kitchen_models.dart';
import '../../data/repositories/kitchen_repository.dart';
import '../widgets/brand_mark.dart';

class StockScreen extends StatefulWidget {
  const StockScreen({super.key});

  @override
  State<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends State<StockScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          color: AppTheme.surface,
          child: TabBar(
            controller: _tabController,
            labelColor: AppTheme.primaryDark,
            unselectedLabelColor: AppTheme.textSecondary,
            indicatorColor: AppTheme.primary,
            tabs: const [
              Tab(text: 'Restock / Adjust'),
              Tab(text: 'Closeout Count'),
              Tab(text: 'Audit Log'),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: TabBarView(
            controller: _tabController,
            children: const [
              _RestockAdjustTab(),
              _CloseoutReconciliationTab(),
              _AuditLogTab(),
            ],
          ),
        ),
      ],
    );
  }
}

class _RestockAdjustTab extends StatelessWidget {
  const _RestockAdjustTab();

  Future<void> _openAdjustDialog(BuildContext context, Product product) async {
    final qtyCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    String type = MovementType.restock;
    bool subtract = false;
    bool setExact = false;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text('Update Stock: ${product.name}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Current stock: ${product.cachedStock} ${product.unitLabel}',
                  style: const TextStyle(color: AppTheme.textSecondary),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: setExact ? 'SET_EXACT' : type,
                  decoration: const InputDecoration(labelText: 'Action'),
                  items: const [
                    DropdownMenuItem(
                      value: MovementType.restock,
                      child: Text('Add Stock / Restock (+)'),
                    ),
                    DropdownMenuItem(
                      value: 'SET_EXACT',
                      child: Text('Set Exact Stock Amount (=)'),
                    ),
                    DropdownMenuItem(
                      value: MovementType.opening,
                      child: Text('Opening Stock (+)'),
                    ),
                    DropdownMenuItem(
                      value: MovementType.manualAdjust,
                      child: Text('Manual Adjustment (±)'),
                    ),
                  ],
                  onChanged: (v) {
                    if (v == null) return;
                    setState(() {
                      if (v == 'SET_EXACT') {
                        setExact = true;
                        type = MovementType.manualAdjust;
                        subtract = false;
                      } else {
                        setExact = false;
                        type = v;
                        if (v != MovementType.manualAdjust) subtract = false;
                      }
                    });
                  },
                ),
                if (!setExact && type == MovementType.manualAdjust) ...[
                  const SizedBox(height: 10),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('Add (+)')),
                      ButtonSegment(value: true, label: Text('Remove (−)')),
                    ],
                    selected: {subtract},
                    onSelectionChanged: (s) => setState(() => subtract = s.first),
                  ),
                ],
                const SizedBox(height: 10),
                TextField(
                  controller: qtyCtrl,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: setExact
                        ? 'Exact New Stock (${product.unitLabel})'
                        : 'Quantity (${product.unitLabel})',
                    hintText: setExact ? '${product.cachedStock}' : 'e.g. 10',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: noteCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Note (optional)',
                    hintText: 'e.g. Fresh evening batch',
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
              onPressed: () {
                final qty = int.tryParse(qtyCtrl.text.trim());
                if (qty == null) return;
                if (setExact ? qty < 0 : qty <= 0) return;
                Navigator.pop(ctx, true);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    if (saved != true || !context.mounted) return;
    final qty = int.tryParse(qtyCtrl.text.trim());
    if (qty == null) return;
    final int delta;
    if (setExact) {
      delta = qty - product.cachedStock;
      if (delta == 0) return;
    } else {
      if (qty <= 0) return;
      delta = subtract ? -qty : qty;
    }
    await context.read<KitchenRepository>().adjustStock(
          product: product,
          movementType: type,
          qtyDelta: delta,
          note: noteCtrl.text.trim().isEmpty && setExact
              ? 'Set exact stock to $qty'
              : noteCtrl.text,
        );
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.read<KitchenRepository>();
    final today = FairDates.businessDate();

    return StreamBuilder<List<ProductWithStats>>(
      stream: repo.watchProductsWithStats(businessDate: today),
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final list = snap.data!;
        if (list.isEmpty) {
          return const Center(
            child: Text(
              'Add products first to manage stock.',
              style: TextStyle(color: AppTheme.textSecondary),
            ),
          );
        }

        return ListView.separated(
          padding: const EdgeInsets.all(14),
          itemCount: list.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, idx) {
            final item = list[idx];
            final p = item.product;
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    Row(
                      children: [
                        ProductThumbnail(
                          name: p.name,
                          thumbPath: p.localThumbPath,
                          fullPath: p.localImagePath,
                          width: 46,
                          height: 46,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                p.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14.5,
                                ),
                              ),
                              Text(
                                item.categoryName,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        StockBadge(
                          stock: p.cachedStock,
                          threshold: p.lowStockThreshold,
                          unitLabel: p.unitLabel,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        _quickChip(repo, p, 5, context),
                        const SizedBox(width: 6),
                        _quickChip(repo, p, 10, context),
                        const SizedBox(width: 6),
                        _quickChip(repo, p, 20, context),
                        const Spacer(),
                        OutlinedButton.icon(
                          onPressed: () => _openAdjustDialog(context, p),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(48, 36),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                          ),
                          icon: const Icon(Icons.tune_rounded, size: 16),
                          label: const Text('Adjust', style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _quickChip(
    KitchenRepository repo,
    Product p,
    int qty,
    BuildContext context,
  ) {
    return ActionChip(
      label: Text(
        '+$qty',
        style: AppTheme.tabularNumber.copyWith(
          fontWeight: FontWeight.w700,
          color: AppTheme.primaryDark,
        ),
      ),
      backgroundColor: AppTheme.primarySoft,
      side: BorderSide.none,
      onPressed: () async {
        await repo.adjustStock(
          product: p,
          movementType: MovementType.restock,
          qtyDelta: qty,
          note: 'Quick restock +$qty',
        );
        if (context.mounted) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text('Restocked +$qty ${p.unitLabel} of ${p.name}'),
                duration: const Duration(seconds: 2),
              ),
            );
        }
      },
    );
  }
}

class _CloseoutReconciliationTab extends StatefulWidget {
  const _CloseoutReconciliationTab();

  @override
  State<_CloseoutReconciliationTab> createState() =>
      _CloseoutReconciliationTabState();
}

class _CloseoutReconciliationTabState extends State<_CloseoutReconciliationTab> {
  String _businessDate = FairDates.businessDate();
  final Map<String, TextEditingController> _countCtrls = {};
  final Map<String, String> _resolutions = {};
  bool _applying = false;

  @override
  void dispose() {
    for (final c in _countCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _ctrlFor(String productId) =>
      _countCtrls.putIfAbsent(productId, TextEditingController.new);

  Future<void> _applyAll(List<ReconciliationRow> rows) async {
    final repo = context.read<KitchenRepository>();
    var appliedCount = 0;

    setState(() => _applying = true);
    try {
      for (final row in rows) {
        final raw = _countCtrls[row.product.id]?.text.trim() ?? '';
        if (raw.isEmpty) continue;
        final actual = int.tryParse(raw);
        if (actual == null) continue;
        final variance = actual - row.expectedStock;
        if (variance == 0) continue;

        final resolution = _resolutions[row.product.id] ??
            (variance < 0
                ? VarianceResolution.unloggedSale
                : VarianceResolution.countCorrection);

        await repo.applyReconciliation(
          product: row.product,
          actualCounted: actual,
          resolution: resolution,
          businessDate: _businessDate,
        );
        _countCtrls[row.product.id]?.clear();
        appliedCount++;
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            appliedCount == 0
                ? 'No stock variances to apply.'
                : 'Reconciled $appliedCount product${appliedCount == 1 ? '' : 's'} — profit updated!',
          ),
        ),
      );
      setState(() {});
    } finally {
      if (mounted) setState(() => _applying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.read<KitchenRepository>();

    return StreamBuilder<int>(
      stream: repo.watchDataRevision(),
      initialData: 0,
      builder: (context, _) {
        return FutureBuilder<List<ReconciliationRow>>(
          future: repo.getReconciliationRows(_businessDate),
          builder: (context, snap) {
            if (!snap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final rows = snap.data!;

            return Column(
              children: [
                Container(
                  color: AppTheme.surfaceMuted,
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.chevron_left_rounded),
                            onPressed: () => setState(() {
                              _businessDate = FairDates.shiftDay(_businessDate, -1);
                            }),
                          ),
                          Expanded(
                            child: Text(
                              'Closeout · ${FairDates.formatPretty(_businessDate)}',
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.chevron_right_rounded),
                            onPressed: () => setState(() {
                              _businessDate = FairDates.shiftDay(_businessDate, 1);
                            }),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Enter physical remaining stock at stall close. Missing units marked "Unlogged Sale" automatically update revenue & Net Daily Profit.',
                        style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: rows.isEmpty
                      ? const Center(
                          child: Text(
                            'No products to reconcile yet.',
                            style: TextStyle(color: AppTheme.textSecondary),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(14, 12, 14, 90),
                          itemCount: rows.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 10),
                          itemBuilder: (context, idx) {
                            final row = rows[idx];
                            final ctrl = _ctrlFor(row.product.id);
                            final actual = int.tryParse(ctrl.text.trim());
                            final variance =
                                actual == null ? null : actual - row.expectedStock;
                            final currentRes = _resolutions[row.product.id] ??
                                (variance != null && variance < 0
                                    ? VarianceResolution.unloggedSale
                                    : VarianceResolution.countCorrection);

                            return Card(
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            row.product.name,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 14.5,
                                            ),
                                          ),
                                        ),
                                        if (variance != null)
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 3,
                                            ),
                                            decoration: BoxDecoration(
                                              color: variance == 0
                                                  ? AppTheme.profitSoft
                                                  : variance < 0
                                                      ? AppTheme.dangerSoft
                                                      : AppTheme.warningSoft,
                                              borderRadius: BorderRadius.circular(14),
                                            ),
                                            child: Text(
                                              variance == 0
                                                  ? 'Match ✓'
                                                  : 'Var ${variance > 0 ? '+' : ''}$variance',
                                              style: AppTheme.tabularNumber.copyWith(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                                color: variance == 0
                                                    ? AppTheme.profit
                                                    : variance < 0
                                                        ? AppTheme.danger
                                                        : AppTheme.warning,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      'Open: ${row.openingQty}  ·  Restock: +${row.restockQty}  ·  Sold: ${row.soldQty}  ·  Expected: ${row.expectedStock} ${row.product.unitLabel}',
                                      style: AppTheme.tabularNumber.copyWith(
                                        fontSize: 12,
                                        color: AppTheme.textSecondary,
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    Row(
                                      children: [
                                        SizedBox(
                                          width: 130,
                                          child: TextField(
                                            controller: ctrl,
                                            keyboardType: TextInputType.number,
                                            onChanged: (_) => setState(() {}),
                                            decoration: InputDecoration(
                                              labelText: 'Actual Left',
                                              hintText: '${row.expectedStock}',
                                              isDense: true,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        if (variance != null && variance != 0)
                                          Expanded(
                                            child: DropdownButtonFormField<String>(
                                              initialValue: variance > 0 &&
                                                      currentRes ==
                                                          VarianceResolution
                                                              .unloggedSale
                                                  ? VarianceResolution
                                                      .countCorrection
                                                  : currentRes,
                                              isDense: true,
                                              decoration: const InputDecoration(
                                                labelText: 'Reason',
                                                isDense: true,
                                              ),
                                              items: [
                                                if (variance < 0)
                                                  const DropdownMenuItem(
                                                    value: VarianceResolution
                                                        .unloggedSale,
                                                    child: Text('Unlogged Sale'),
                                                  ),
                                                const DropdownMenuItem(
                                                  value: VarianceResolution
                                                      .countCorrection,
                                                  child: Text('Count Fix'),
                                                ),
                                                if (variance < 0)
                                                  const DropdownMenuItem(
                                                    value: VarianceResolution
                                                        .damagedMissing,
                                                    child: Text('Damaged / Note'),
                                                  ),
                                              ],
                                              onChanged: (v) {
                                                if (v != null) {
                                                  setState(() =>
                                                      _resolutions[row.product.id] = v);
                                                }
                                              },
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
                Container(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                  decoration: const BoxDecoration(
                    color: AppTheme.surface,
                    border: Border(top: BorderSide(color: AppTheme.border)),
                  ),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _applying || rows.isEmpty
                          ? null
                          : () => _applyAll(rows),
                      icon: const Icon(Icons.fact_check_rounded),
                      label: Text(_applying
                          ? 'Applying...'
                          : 'Apply Reconciliation Adjustments'),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _AuditLogTab extends StatelessWidget {
  const _AuditLogTab();

  @override
  Widget build(BuildContext context) {
    final repo = context.read<KitchenRepository>();
    return StreamBuilder<List<MovementWithProduct>>(
      stream: repo.watchMovements(limit: 200),
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final rows = snap.data!;
        if (rows.isEmpty) {
          return const Center(
            child: Text(
              'No stock movements recorded yet.',
              style: TextStyle(color: AppTheme.textSecondary),
            ),
          );
        }

        return ListView.separated(
          padding: const EdgeInsets.all(14),
          itemCount: rows.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (context, idx) {
            final item = rows[idx];
            final m = item.movement;
            final positive = m.qtyDelta >= 0;
            return Card(
              child: ListTile(
                dense: true,
                leading: CircleAvatar(
                  backgroundColor:
                      positive ? AppTheme.profitSoft : AppTheme.dangerSoft,
                  child: Text(
                    '${positive ? '+' : ''}${m.qtyDelta}',
                    style: AppTheme.tabularNumber.copyWith(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: positive ? AppTheme.profit : AppTheme.danger,
                    ),
                  ),
                ),
                title: Text(
                  '${item.productName} · ${MovementType.label(m.type)}',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                ),
                subtitle: Text(
                  '${FairDates.formatShort(m.businessDate)} ${FairDates.formatTime(m.createdAt)} · ${m.userName}'
                  '${m.note.isEmpty ? '' : '\n${m.note}'}',
                  style: const TextStyle(fontSize: 12),
                ),
                trailing: Text(
                  MoneyFormat.formatBdt(m.unitCostSnapshotPaisa),
                  style: AppTheme.tabularNumber.copyWith(
                    fontSize: 11.5,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}
