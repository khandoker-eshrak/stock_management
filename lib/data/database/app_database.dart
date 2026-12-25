import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'app_database.g.dart';

class Workspaces extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get currencyCode => text().withDefault(const Constant('BDT'))();
  TextColumn get joinCode => text()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class AppUsers extends Table {
  TextColumn get id => text()();
  TextColumn get workspaceId => text()();
  TextColumn get displayName => text()();
  TextColumn get role => text().withDefault(const Constant('MEMBER'))();
  TextColumn get deviceId => text()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class Categories extends Table {
  TextColumn get id => text()();
  TextColumn get workspaceId => text()();
  TextColumn get name => text()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();
  DateTimeColumn get updatedAt => dateTime()();
  TextColumn get syncStatus => text().withDefault(const Constant('LOCAL'))();

  @override
  Set<Column> get primaryKey => {id};
}

class Products extends Table {
  TextColumn get id => text()();
  TextColumn get workspaceId => text()();
  TextColumn get categoryId => text().nullable()();
  TextColumn get sku => text().withDefault(const Constant(''))();
  TextColumn get name => text()();
  TextColumn get notes => text().withDefault(const Constant(''))();
  TextColumn get localImagePath => text().nullable()();
  TextColumn get localThumbPath => text().nullable()();
  TextColumn get remoteImageUrl => text().nullable()();
  TextColumn get unitLabel => text().withDefault(const Constant('pcs'))();
  IntColumn get processingCostPaisa => integer().withDefault(const Constant(0))();
  IntColumn get sellingPricePaisa => integer().withDefault(const Constant(0))();
  IntColumn get cachedStock => integer().withDefault(const Constant(0))();
  IntColumn get lowStockThreshold => integer().withDefault(const Constant(5))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  TextColumn get syncStatus => text().withDefault(const Constant('LOCAL'))();

  @override
  Set<Column> get primaryKey => {id};
}

class StockMovements extends Table {
  TextColumn get id => text()();
  TextColumn get workspaceId => text()();
  TextColumn get productId => text()();
  TextColumn get userId => text()();
  TextColumn get userName => text()();
  TextColumn get businessDate => text()();
  TextColumn get type => text()();
  IntColumn get qtyDelta => integer()();
  IntColumn get unitCostSnapshotPaisa => integer()();
  TextColumn get referenceSaleId => text().nullable()();
  TextColumn get note => text().withDefault(const Constant(''))();
  TextColumn get syncStatus => text().withDefault(const Constant('LOCAL'))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class Sales extends Table {
  TextColumn get id => text()();
  TextColumn get workspaceId => text()();
  TextColumn get userId => text()();
  TextColumn get userName => text()();
  TextColumn get businessDate => text()();
  IntColumn get subtotalPaisa => integer()();
  IntColumn get discountPaisa => integer().withDefault(const Constant(0))();
  IntColumn get netTotalPaisa => integer()();
  TextColumn get status => text().withDefault(const Constant('COMPLETED'))();
  TextColumn get note => text().withDefault(const Constant(''))();
  TextColumn get syncStatus => text().withDefault(const Constant('LOCAL'))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class SaleItems extends Table {
  TextColumn get id => text()();
  TextColumn get workspaceId => text()();
  TextColumn get saleId => text()();
  TextColumn get productId => text()();
  TextColumn get productNameSnapshot => text()();
  TextColumn get unitLabelSnapshot => text()();
  IntColumn get quantity => integer()();
  IntColumn get unitCostSnapshotPaisa => integer()();
  IntColumn get unitPriceSnapshotPaisa => integer()();
  IntColumn get lineTotalPaisa => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

class Expenses extends Table {
  TextColumn get id => text()();
  TextColumn get workspaceId => text()();
  TextColumn get userId => text()();
  TextColumn get userName => text()();
  TextColumn get businessDate => text()();
  TextColumn get category => text()();
  TextColumn get title => text()();
  IntColumn get amountPaisa => integer()();
  TextColumn get note => text().withDefault(const Constant(''))();
  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();
  TextColumn get syncStatus => text().withDefault(const Constant('LOCAL'))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class SyncOutbox extends Table {
  TextColumn get id => text()();
  TextColumn get entityType => text()();
  TextColumn get entityId => text()();
  TextColumn get operation => text()();
  TextColumn get payloadJson => text()();
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  TextColumn get lastError => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(tables: [
  Workspaces,
  AppUsers,
  Categories,
  Products,
  StockMovements,
  Sales,
  SaleItems,
  Expenses,
  SyncOutbox,
])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
      : super(executor ?? driftDatabase(name: 'paprys_kitchen'));

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_movements_product ON stock_movements (product_id);',
          );
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_movements_date ON stock_movements (business_date);',
          );
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_sales_date ON sales (business_date);',
          );
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_sale_items_sale ON sale_items (sale_id);',
          );
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_expenses_date ON expenses (business_date);',
          );
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = OFF;');
        },
      );
}
