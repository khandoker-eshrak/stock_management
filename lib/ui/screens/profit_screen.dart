import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/theme.dart';
import '../../data/database/app_database.dart';
import '../../data/models/kitchen_models.dart';
import '../../data/repositories/kitchen_repository.dart';
import '../../data/services/export_service.dart';
import '../../data/services/prefs_service.dart';

class ProfitScreen extends StatefulWidget {
  final VoidCallback? onQuickRecordSale;
  final VoidCallback? onQuickAddStock;

  const ProfitScreen({
    super.key,
    this.onQuickRecordSale,
    this.onQuickAddStock,
  });

  @override
  State<ProfitScreen> createState() => _ProfitScreenState();
}

class _ProfitScreenState extends State<ProfitScreen> {
  String _selectedDate = FairDates.businessDate();
  String _sortMode = 'profit';

  Future<void> _pickDate() async {
    final current = FairDates.parseBusinessDate(_selectedDate);
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2024),
      lastDate: DateTime(2032),
    );
    if (picked != null) {
      setState(() => _selectedDate = FairDates.businessDate(picked));
    }
  }

  Future<void> _openExpenseDialog({Expense? existing}) async {
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final amountCtrl = TextEditingController(
      text: existing == null ? '' : MoneyFormat.toInputString(existing.amountPaisa),
    );
    final noteCtrl = TextEditingController(text: existing?.note ?? '');
    String category = existing?.category ?? AppConstants.expenseCategories.first;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text(existing == null ? 'Add Daily Expense' : 'Edit Expense'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: category,
                  decoration: const InputDecoration(labelText: 'Category'),
                  items: AppConstants.expenseCategories
                      .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => category = v);
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: titleCtrl,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Description *',
                    hintText: 'e.g. Stall rent share / Extra boxes',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: amountCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Amount (৳) *',
                    hintText: 'e.g. 1500',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: noteCtrl,
                  decoration: const InputDecoration(labelText: 'Note (optional)'),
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
                if (titleCtrl.text.trim().isEmpty) return;
                if (MoneyFormat.parseToPaisa(amountCtrl.text) == null) return;
                Navigator.pop(ctx, true);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    if (ok != true || !mounted) return;
    final repo = context.read<KitchenRepository>();
    final amountPaisa = MoneyFormat.parseToPaisa(amountCtrl.text) ?? 0;

    if (existing == null) {
      await repo.addExpense(
        businessDate: _selectedDate,
        category: category,
        title: titleCtrl.text,
        amountPaisa: amountPaisa,
        note: noteCtrl.text,
      );
    } else {
      await repo.updateExpense(
        existing: existing,
        category: category,
        title: titleCtrl.text,
        amountPaisa: amountPaisa,
        note: noteCtrl.text,
      );
    }
  }

  Future<void> _shareSummary(DailyProfitReport report) async {
    final wsName = context.read<PrefsService>().workspaceName ?? AppConstants.appName;
    final text = ExportService.buildWhatsAppSummary(
      workspaceName: wsName,
      report: report,
    );
    await ExportService.shareText(
      text,
      subject: '$wsName — ${report.businessDate}',
    );
  }

  Future<void> _shareCsv(DailyProfitReport report) async {
    final csv = ExportService.buildDailyProfitCsv(report);
    await ExportService.shareCsvFile(
      filename: 'paprys_kitchen_${report.businessDate}.csv',
      csvContent: csv,
      subject: "Papry's Kitchen Daily Report (${report.businessDate})",
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.read<KitchenRepository>();

    return StreamBuilder<int>(
      stream: repo.watchDataRevision(),
      initialData: 0,
      builder: (context, _) {
        return FutureBuilder<DailyProfitReport>(
          future: repo.getDailyProfitReport(_selectedDate),
          builder: (context, snap) {
            if (!snap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final report = snap.data!;
            final isProfit = report.netDailyProfitPaisa >= 0;

            final productRows = List.of(report.productRows);
            switch (_sortMode) {
              case 'sold':
                productRows.sort((a, b) => b.unitsSold.compareTo(a.unitsSold));
                break;
              case 'revenue':
                productRows.sort(
                  (a, b) => b.netRevenuePaisa.compareTo(a.netRevenuePaisa),
                );
                break;
              case 'stock':
                productRows.sort(
                  (a, b) => b.remainingStock.compareTo(a.remainingStock),
                );
                break;
              default:
                productRows.sort((a, b) => b.profitPaisa.compareTo(a.profitPaisa));
            }

            return ListView(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
              children: [
                // Date picker row
                Card(
                  child: Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.chevron_left_rounded),
                        onPressed: () => setState(() {
                          _selectedDate = FairDates.shiftDay(_selectedDate, -1);
                        }),
                      ),
                      Expanded(
                        child: InkWell(
                          onTap: _pickDate,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(
                                  Icons.calendar_today_outlined,
                                  size: 16,
                                  color: AppTheme.primary,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  FairDates.formatPretty(_selectedDate),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 15,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.chevron_right_rounded),
                        onPressed: () => setState(() {
                          _selectedDate = FairDates.shiftDay(_selectedDate, 1);
                        }),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                // Hero Net Daily Profit Card
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: isProfit
                          ? [const Color(0xFF15803D), const Color(0xFF166534)]
                          : [const Color(0xFFB91C1C), const Color(0xFF991B1B)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'NET DAILY PROFIT',
                            style: TextStyle(
                              color: Colors.white70,
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                              letterSpacing: 1.0,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Text(
                              'Margin ${MoneyFormat.formatPercent(report.netMarginPercent)}',
                              style: AppTheme.tabularNumber.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        MoneyFormat.formatBdt(
                          report.netDailyProfitPaisa,
                          showPlus: true,
                        ),
                        style: AppTheme.tabularNumber.copyWith(
                          color: Colors.white,
                          fontSize: 34,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${report.salesCount} order${report.salesCount == 1 ? '' : 's'}  ·  ${report.itemsSold} items sold  ·  Unsold stock cost: ${MoneyFormat.formatBdt(report.unsoldStockValuePaisa)}',
                        style: AppTheme.tabularNumber.copyWith(
                          color: Colors.white.withValues(alpha: 0.9),
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                // Quick Actions for single-device workflow
                if (widget.onQuickAddStock != null || widget.onQuickRecordSale != null) ...[
                  Row(
                    children: [
                      if (widget.onQuickAddStock != null)
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: widget.onQuickAddStock,
                            style: FilledButton.styleFrom(
                              backgroundColor: AppTheme.primary,
                              minimumSize: const Size(48, 44),
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                            ),
                            icon: const Icon(Icons.add_box_outlined, size: 18),
                            label: const Text('Add Stock', style: TextStyle(fontSize: 13)),
                          ),
                        ),
                      if (widget.onQuickAddStock != null && widget.onQuickRecordSale != null)
                        const SizedBox(width: 8),
                      if (widget.onQuickRecordSale != null)
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: widget.onQuickRecordSale,
                            style: FilledButton.styleFrom(
                              backgroundColor: AppTheme.profit,
                              minimumSize: const Size(48, 44),
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                            ),
                            icon: const Icon(Icons.point_of_sale_rounded, size: 18),
                            label: const Text('Record Sale', style: TextStyle(fontSize: 13)),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                ],
                // 2x2 KPI Summary Grid
                Row(
                  children: [
                    Expanded(
                      child: _kpiTile(
                        label: 'Total Sales',
                        value: MoneyFormat.formatBdt(report.netSalesPaisa),
                        icon: Icons.payments_outlined,
                        color: AppTheme.profit,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _kpiTile(
                        label: 'Stock Value (Cost)',
                        value: MoneyFormat.formatBdt(report.unsoldStockValuePaisa),
                        icon: Icons.inventory_2_outlined,
                        color: AppTheme.primaryDark,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _kpiTile(
                        label: 'Item Cost (COGS)',
                        value: MoneyFormat.formatBdt(report.cogsPaisa),
                        icon: Icons.receipt_long_outlined,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _kpiTile(
                        label: 'Expenses',
                        value: MoneyFormat.formatBdt(report.expensesPaisa),
                        icon: Icons.money_off_csred_outlined,
                        color: report.expensesPaisa > 0 ? AppTheme.danger : AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                // Share / Export buttons
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _shareSummary(report),
                        icon: const Icon(Icons.share_rounded, size: 18),
                        label: const Text('Share Summary'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _shareCsv(report),
                        icon: const Icon(Icons.download_rounded, size: 18),
                        label: const Text('Export CSV'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // Profit Breakdown Card
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Profit Breakdown',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 10),
                        _kvRow('Gross Sales', MoneyFormat.formatBdt(report.grossSalesPaisa)),
                        _kvRow(
                          'Discounts',
                          '-${MoneyFormat.formatBdt(report.discountsPaisa)}',
                          valueColor: report.discountsPaisa > 0 ? AppTheme.danger : AppTheme.textSecondary,
                        ),
                        const Divider(height: 16),
                        _kvRow(
                          'Net Sales',
                          MoneyFormat.formatBdt(report.netSalesPaisa),
                          bold: true,
                        ),
                        _kvRow(
                          'COGS (Processing Cost)',
                          '-${MoneyFormat.formatBdt(report.cogsPaisa)}',
                          valueColor: AppTheme.textSecondary,
                        ),
                        _kvRow(
                          'Gross Profit',
                          MoneyFormat.formatBdt(report.grossProfitPaisa),
                          bold: true,
                          valueColor: report.grossProfitPaisa >= 0
                              ? AppTheme.profit
                              : AppTheme.danger,
                        ),
                        _kvRow(
                          'Daily Operating Expenses',
                          '-${MoneyFormat.formatBdt(report.expensesPaisa)}',
                          valueColor: report.expensesPaisa > 0
                              ? AppTheme.danger
                              : AppTheme.textSecondary,
                        ),
                        const Divider(height: 16),
                        _kvRow(
                          'Net Daily Profit',
                          MoneyFormat.formatBdt(report.netDailyProfitPaisa, showPlus: true),
                          bold: true,
                          valueColor: isProfit ? AppTheme.profit : AppTheme.danger,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                // Daily Operating Expenses Section
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Daily Expenses (${report.expenses.length})',
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            FilledButton.tonalIcon(
                              onPressed: () => _openExpenseDialog(),
                              style: FilledButton.styleFrom(
                                backgroundColor: AppTheme.primarySoft,
                                foregroundColor: AppTheme.primaryDark,
                                minimumSize: const Size(48, 36),
                                padding: const EdgeInsets.symmetric(horizontal: 12),
                              ),
                              icon: const Icon(Icons.add_rounded, size: 18),
                              label: const Text('Add Expense'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        if (report.expenses.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 12),
                            child: Text(
                              'No expenses logged yet (stall rent, transport, ice, packaging bags...).',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: AppTheme.textSecondary,
                              ),
                            ),
                          )
                        else
                          ...report.expenses.map(
                            (e) => ListTile(
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              title: Text(
                                e.title,
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              ),
                              subtitle: Text(
                                '${e.category}${e.note.isEmpty ? '' : ' · ${e.note}'}',
                                style: const TextStyle(fontSize: 12),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    MoneyFormat.formatBdt(e.amountPaisa),
                                    style: AppTheme.tabularNumber.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.danger,
                                    ),
                                  ),
                                  PopupMenuButton<String>(
                                    onSelected: (act) async {
                                      if (act == 'edit') {
                                        await _openExpenseDialog(existing: e);
                                      } else if (act == 'delete') {
                                        await repo.deleteExpense(e);
                                      }
                                    },
                                    itemBuilder: (_) => const [
                                      PopupMenuItem(value: 'edit', child: Text('Edit')),
                                      PopupMenuItem(
                                        value: 'delete',
                                        child: Text(
                                          'Delete',
                                          style: TextStyle(color: AppTheme.danger),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                // By Product Breakdown
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Profit by Product',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            DropdownButton<String>(
                              value: _sortMode,
                              underline: const SizedBox.shrink(),
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: AppTheme.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                              items: const [
                                DropdownMenuItem(value: 'profit', child: Text('Sort: Profit')),
                                DropdownMenuItem(value: 'sold', child: Text('Sort: Qty Sold')),
                                DropdownMenuItem(value: 'revenue', child: Text('Sort: Revenue')),
                                DropdownMenuItem(value: 'stock', child: Text('Sort: Unsold')),
                              ],
                              onChanged: (v) {
                                if (v != null) setState(() => _sortMode = v);
                              },
                            ),
                          ],
                        ),
                        if (productRows.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 12),
                            child: Text(
                              'No products recorded yet.',
                              style: TextStyle(color: AppTheme.textSecondary),
                            ),
                          )
                        else
                          ...productRows.map((row) {
                            return Column(
                              children: [
                                const Divider(height: 14),
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            row.name,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 13.5,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            'Sold: ${row.unitsSold} ${row.unitLabel} · Rev: ${MoneyFormat.formatBdt(row.netRevenuePaisa)} · Cost: ${MoneyFormat.formatBdt(row.cogsPaisa)} · Left: ${row.remainingStock}',
                                            style: AppTheme.tabularNumber.copyWith(
                                              fontSize: 11.5,
                                              color: AppTheme.textSecondary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Column(
                                      crossAxisAlignment: CrossAxisAlignment.end,
                                      children: [
                                        Text(
                                          MoneyFormat.formatBdt(
                                            row.profitPaisa,
                                            showPlus: true,
                                          ),
                                          style: AppTheme.tabularNumber.copyWith(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 13.5,
                                            color: row.profitPaisa >= 0
                                                ? AppTheme.profit
                                                : AppTheme.danger,
                                          ),
                                        ),
                                        if (row.unitsSold > 0)
                                          Text(
                                            MoneyFormat.formatPercent(row.marginPercent),
                                            style: AppTheme.tabularNumber.copyWith(
                                              fontSize: 11,
                                              color: AppTheme.textMuted,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ],
                            );
                          }),
                      ],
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

  Widget _kvRow(
    String label,
    String value, {
    bool bold = false,
    Color? valueColor,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3.5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
              color: bold ? AppTheme.textPrimary : AppTheme.textSecondary,
            ),
          ),
          Text(
            value,
            style: AppTheme.tabularNumber.copyWith(
              fontSize: 14,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              color: valueColor ?? AppTheme.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _kpiTile({
    required String label,
    required String value,
    required IconData icon,
    required Color color,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 15, color: color),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              value,
              style: AppTheme.tabularNumber.copyWith(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
