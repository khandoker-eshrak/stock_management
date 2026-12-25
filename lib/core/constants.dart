/// Shared domain constants for Papry's Kitchen Fair Stock & Profit Manager.
class AppConstants {
  static const String appName = "Papry's Kitchen";
  static const String appSubtitle = 'Fair Stock & Profit Manager';
  static const String appVersion = '1.0.0';

  static const List<String> defaultCategories = [
    'Snacks',
    'Meals',
    'Desserts',
    'Drinks',
    'Pickles & Jars',
    'Baked Goods',
    'Frozen',
  ];

  static const List<String> unitLabels = [
    'pcs',
    'box',
    'jar',
    'plate',
    'cup',
    'pack',
    'bottle',
    'slice',
  ];

  static const List<String> expenseCategories = [
    'Stall Rent',
    'Transport',
    'Ice / Cooling',
    'Packaging / Bags',
    'Utilities',
    'Team Meals',
    'Other',
  ];

  static const String storageBucket = 'product-images';
}

class MovementType {
  static const String opening = 'OPENING';
  static const String restock = 'RESTOCK';
  static const String sale = 'SALE';
  static const String voidReversal = 'VOID_REVERSAL';
  static const String reconciliation = 'RECONCILIATION';
  static const String manualAdjust = 'MANUAL_ADJUST';

  static String label(String type) {
    switch (type) {
      case opening:
        return 'Opening';
      case restock:
        return 'Restock';
      case sale:
        return 'Sale';
      case voidReversal:
        return 'Void Reversal';
      case reconciliation:
        return 'Reconciliation';
      case manualAdjust:
        return 'Manual Adjust';
      default:
        return type;
    }
  }
}

class SaleStatus {
  static const String completed = 'COMPLETED';
  static const String voided = 'VOIDED';
}

class SyncStatus {
  static const String local = 'LOCAL';
  static const String pending = 'PENDING';
  static const String synced = 'SYNCED';
  static const String error = 'ERROR';
}

class VarianceResolution {
  static const String unloggedSale = 'UNLOGGED_SALE';
  static const String countCorrection = 'COUNT_CORRECTION';
  static const String damagedMissing = 'DAMAGED_MISSING';
}
