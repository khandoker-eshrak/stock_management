import '../database/app_database.dart';

class ProductWithStats {
  final Product product;
  final String categoryName;
  final int todaySoldQty;

  const ProductWithStats({
    required this.product,
    required this.categoryName,
    required this.todaySoldQty,
  });

  int get unitProfitPaisa =>
      product.sellingPricePaisa - product.processingCostPaisa;

  double get marginPercent => product.sellingPricePaisa <= 0
      ? 0
      : ((product.sellingPricePaisa - product.processingCostPaisa) /
              product.sellingPricePaisa) *
          100;

  bool get isSoldOut => product.cachedStock <= 0;
  bool get isLowStock =>
      product.cachedStock > 0 &&
      product.cachedStock <= product.lowStockThreshold;
}

class CartLine {
  final Product product;
  final int quantity;

  const CartLine({required this.product, required this.quantity});

  int get lineSubtotalPaisa => product.sellingPricePaisa * quantity;
  int get lineCostPaisa => product.processingCostPaisa * quantity;

  CartLine copyWith({int? quantity}) =>
      CartLine(product: product, quantity: quantity ?? this.quantity);
}

class SaleWithItems {
  final Sale sale;
  final List<SaleItem> items;

  const SaleWithItems({required this.sale, required this.items});

  int get totalUnits => items.fold(0, (sum, i) => sum + i.quantity);
}

class ProductProfitRow {
  final String productId;
  final String name;
  final String unitLabel;
  final int unitsSold;
  final int grossRevenuePaisa;
  final int netRevenuePaisa;
  final int cogsPaisa;
  final int remainingStock;
  final int currentCostPaisa;

  const ProductProfitRow({
    required this.productId,
    required this.name,
    required this.unitLabel,
    required this.unitsSold,
    required this.grossRevenuePaisa,
    required this.netRevenuePaisa,
    required this.cogsPaisa,
    required this.remainingStock,
    required this.currentCostPaisa,
  });

  int get profitPaisa => netRevenuePaisa - cogsPaisa;
  double get marginPercent =>
      netRevenuePaisa <= 0 ? 0 : (profitPaisa / netRevenuePaisa) * 100;
  int get unsoldStockCostValuePaisa =>
      remainingStock > 0 ? remainingStock * currentCostPaisa : 0;
}

class DailyProfitReport {
  final String businessDate;
  final int salesCount;
  final int itemsSold;
  final int grossSalesPaisa;
  final int discountsPaisa;
  final int netSalesPaisa;
  final int cogsPaisa;
  final int expensesPaisa;
  final int unsoldStockValuePaisa;
  final List<Expense> expenses;
  final List<ProductProfitRow> productRows;

  const DailyProfitReport({
    required this.businessDate,
    required this.salesCount,
    required this.itemsSold,
    required this.grossSalesPaisa,
    required this.discountsPaisa,
    required this.netSalesPaisa,
    required this.cogsPaisa,
    required this.expensesPaisa,
    required this.unsoldStockValuePaisa,
    required this.expenses,
    required this.productRows,
  });

  int get grossProfitPaisa => netSalesPaisa - cogsPaisa;
  int get netDailyProfitPaisa => grossProfitPaisa - expensesPaisa;
  double get netMarginPercent =>
      netSalesPaisa <= 0 ? 0 : (netDailyProfitPaisa / netSalesPaisa) * 100;
}

class ReconciliationRow {
  final Product product;
  final String categoryName;
  final int openingQty;
  final int restockQty;
  final int soldQty;
  final int otherDeltaQty;

  const ReconciliationRow({
    required this.product,
    required this.categoryName,
    required this.openingQty,
    required this.restockQty,
    required this.soldQty,
    required this.otherDeltaQty,
  });

  int get expectedStock => product.cachedStock;
}

enum SyncPhase {
  localOnly,
  synced,
  syncing,
  offline,
  error,
}

class SyncStatusInfo {
  final SyncPhase phase;
  final int pendingCount;
  final int errorCount;
  final DateTime? lastSyncedAt;
  final String? message;

  const SyncStatusInfo({
    required this.phase,
    this.pendingCount = 0,
    this.errorCount = 0,
    this.lastSyncedAt,
    this.message,
  });
}

class MovementWithProduct {
  final StockMovement movement;
  final String productName;
  final String unitLabel;

  const MovementWithProduct({
    required this.movement,
    required this.productName,
    required this.unitLabel,
  });
}

class ProductDraft {
  final String? id;
  final String name;
  final String? categoryId;
  final String sku;
  final String unitLabel;
  final int processingCostPaisa;
  final int sellingPricePaisa;
  final int initialStock;
  final int lowStockThreshold;
  final String notes;
  final bool isActive;
  final String? localImagePath;
  final String? localThumbPath;
  final bool removeImage;

  const ProductDraft({
    this.id,
    required this.name,
    this.categoryId,
    this.sku = '',
    this.unitLabel = 'pcs',
    required this.processingCostPaisa,
    required this.sellingPricePaisa,
    this.initialStock = 0,
    this.lowStockThreshold = 5,
    this.notes = '',
    this.isActive = true,
    this.localImagePath,
    this.localThumbPath,
    this.removeImage = false,
  });
}

class DeleteProductResult {
  final bool permanentlyDeleted;
  final bool archived;
  final int historyCount;

  const DeleteProductResult({
    required this.permanentlyDeleted,
    required this.archived,
    required this.historyCount,
  });
}

class PendingImagePaths {
  final String fullPath;
  final String thumbPath;

  const PendingImagePaths({required this.fullPath, required this.thumbPath});
}
