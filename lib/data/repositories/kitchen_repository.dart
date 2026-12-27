import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants.dart';
import '../../core/dates.dart';
import '../database/app_database.dart';
import '../models/kitchen_models.dart';
import '../services/image_storage_service.dart';
import '../services/prefs_service.dart';

class KitchenRepository {
  final AppDatabase db;
  final PrefsService prefs;
  final ImageStorageService imageStorage;
  final Uuid _uuid = const Uuid();

  /// Called after any local mutation so the sync engine can flush immediately.
  void Function()? onOutboxChanged;

  KitchenRepository({
    required this.db,
    required this.prefs,
    required this.imageStorage,
  });

  String get _workspaceId => prefs.workspaceId ?? '';
  String get _userId => prefs.userId ?? '';
  String get _userName => prefs.userName ?? 'Owner';
  String get _initialSyncStatus =>
      prefs.hasSupabaseConfig ? SyncStatus.pending : SyncStatus.local;

  static String generateJoinCode() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rand = Random.secure();
    return List.generate(6, (_) => chars[rand.nextInt(chars.length)]).join();
  }

  /// Creates the initial local workspace, owner user, and starter categories.
  Future<void> setupLocalWorkspace({
    required String workspaceName,
    required String displayName,
    bool loadDemoData = false,
    String? overrideWorkspaceId,
    String? overrideJoinCode,
    String role = 'OWNER',
  }) async {
    final deviceId = await prefs.getOrCreateDeviceId();
    final now = DateTime.now().toUtc();
    final wsId = overrideWorkspaceId ?? _uuid.v4();
    final joinCode = overrideJoinCode ?? generateJoinCode();
    final userId = _uuid.v4();

    await db.transaction(() async {
      await db.into(db.workspaces).insertOnConflictUpdate(
            WorkspacesCompanion.insert(
              id: wsId,
              name: workspaceName.trim().isEmpty
                  ? AppConstants.appName
                  : workspaceName.trim(),
              joinCode: joinCode.toUpperCase(),
              createdAt: now,
            ),
          );

      await db.into(db.appUsers).insertOnConflictUpdate(
            AppUsersCompanion.insert(
              id: userId,
              workspaceId: wsId,
              displayName:
                  displayName.trim().isEmpty ? 'Owner' : displayName.trim(),
              role: Value(role),
              deviceId: deviceId,
              createdAt: now,
            ),
          );

      final existingCats = await (db.select(db.categories)
            ..where((c) => c.workspaceId.equals(wsId)))
          .get();
      if (existingCats.isEmpty) {
        for (var i = 0; i < AppConstants.defaultCategories.length; i++) {
          final catId = _uuid.v4();
          final catName = AppConstants.defaultCategories[i];
          await db.into(db.categories).insert(
                CategoriesCompanion.insert(
                  id: catId,
                  workspaceId: wsId,
                  name: catName,
                  sortOrder: Value(i),
                  updatedAt: now,
                  syncStatus: Value(_initialSyncStatus),
                ),
              );
          if (prefs.hasSupabaseConfig) {
            await _enqueue('categories', catId, 'upsert', {
              'id': catId,
              'workspace_id': wsId,
              'name': catName,
              'sort_order': i,
              'is_deleted': false,
              'updated_at': now.toIso8601String(),
            });
          }
        }
      }
    });

    await prefs.saveSession(
      workspaceId: wsId,
      workspaceName: workspaceName.trim().isEmpty
          ? AppConstants.appName
          : workspaceName.trim(),
      joinCode: joinCode.toUpperCase(),
      userId: userId,
      userName: displayName.trim().isEmpty ? 'Owner' : displayName.trim(),
      role: role,
    );

    if (loadDemoData) {
      await seedSampleFairProducts();
    }

    onOutboxChanged?.call();
  }

  Future<void> updateUserDisplayName(String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return;
    await (db.update(db.appUsers)..where((u) => u.id.equals(_userId)))
        .write(AppUsersCompanion(displayName: Value(trimmed)));
    await prefs.updateUserName(trimmed);
  }

  /// Helper to enqueue an atomic sync operation inside an active transaction.
  Future<void> _enqueue(
    String entityType,
    String entityId,
    String operation,
    Map<String, Object?> payload,
  ) async {
    await db.into(db.syncOutbox).insert(
          SyncOutboxCompanion.insert(
            id: _uuid.v4(),
            entityType: entityType,
            entityId: entityId,
            operation: operation,
            payloadJson: jsonEncode(payload),
            createdAt: DateTime.now().toUtc(),
          ),
        );
  }

  /// Re-queues all existing local data when a user connects Supabase for the first time.
  Future<void> enqueueAllLocalDataForInitialSync() async {
    final wsId = _workspaceId;
    if (wsId.isEmpty) return;

    await db.transaction(() async {
      final cats = await (db.select(db.categories)
            ..where((c) => c.workspaceId.equals(wsId)))
          .get();
      for (final c in cats) {
        await _enqueue('categories', c.id, 'upsert', _categoryPayload(c));
        await (db.update(db.categories)..where((t) => t.id.equals(c.id)))
            .write(const CategoriesCompanion(syncStatus: Value(SyncStatus.pending)));
      }

      final prods = await (db.select(db.products)
            ..where((p) => p.workspaceId.equals(wsId)))
          .get();
      for (final p in prods) {
        await _enqueue('products', p.id, 'upsert', _productPayload(p));
        await (db.update(db.products)..where((t) => t.id.equals(p.id)))
            .write(const ProductsCompanion(syncStatus: Value(SyncStatus.pending)));
      }

      final salesRows = await (db.select(db.sales)
            ..where((s) => s.workspaceId.equals(wsId)))
          .get();
      for (final s in salesRows) {
        await _enqueue('sales', s.id, 'upsert', _salePayload(s));
        await (db.update(db.sales)..where((t) => t.id.equals(s.id)))
            .write(const SalesCompanion(syncStatus: Value(SyncStatus.pending)));
      }

      final items = await (db.select(db.saleItems)
            ..where((si) => si.workspaceId.equals(wsId)))
          .get();
      for (final si in items) {
        await _enqueue('sale_items', si.id, 'upsert', _saleItemPayload(si));
      }

      final moves = await (db.select(db.stockMovements)
            ..where((m) => m.workspaceId.equals(wsId)))
          .get();
      for (final m in moves) {
        await _enqueue('stock_movements', m.id, 'upsert', _movementPayload(m));
        await (db.update(db.stockMovements)..where((t) => t.id.equals(m.id)))
            .write(
              const StockMovementsCompanion(syncStatus: Value(SyncStatus.pending)),
            );
      }

      final expRows = await (db.select(db.expenses)
            ..where((e) => e.workspaceId.equals(wsId)))
          .get();
      for (final e in expRows) {
        await _enqueue('expenses', e.id, 'upsert', _expensePayload(e));
        await (db.update(db.expenses)..where((t) => t.id.equals(e.id)))
            .write(const ExpensesCompanion(syncStatus: Value(SyncStatus.pending)));
      }
    });

    onOutboxChanged?.call();
  }

  // ==================== CATEGORIES ====================

  Stream<List<Category>> watchCategories() {
    return (db.select(db.categories)
          ..where((c) =>
              c.workspaceId.equals(_workspaceId) & c.isDeleted.equals(false))
          ..orderBy([(c) => OrderingTerm.asc(c.sortOrder), (c) => OrderingTerm.asc(c.name)]))
        .watch();
  }

  Future<List<Category>> getCategories() {
    return (db.select(db.categories)
          ..where((c) =>
              c.workspaceId.equals(_workspaceId) & c.isDeleted.equals(false))
          ..orderBy([(c) => OrderingTerm.asc(c.sortOrder), (c) => OrderingTerm.asc(c.name)]))
        .get();
  }

  Future<Category> addCategory(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw ArgumentError('Category name is required.');
    final existing = await getCategories();
    final id = _uuid.v4();
    final now = DateTime.now().toUtc();
    final row = Category(
      id: id,
      workspaceId: _workspaceId,
      name: trimmed,
      sortOrder: existing.length,
      isDeleted: false,
      updatedAt: now,
      syncStatus: _initialSyncStatus,
    );

    await db.transaction(() async {
      await db.into(db.categories).insert(row);
      if (prefs.hasSupabaseConfig) {
        await _enqueue('categories', id, 'upsert', _categoryPayload(row));
      }
    });
    onOutboxChanged?.call();
    return row;
  }

  Future<void> renameCategory(String id, String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return;
    final now = DateTime.now().toUtc();
    await db.transaction(() async {
      await (db.update(db.categories)..where((c) => c.id.equals(id))).write(
        CategoriesCompanion(
          name: Value(trimmed),
          updatedAt: Value(now),
          syncStatus: Value(_initialSyncStatus),
        ),
      );
      if (prefs.hasSupabaseConfig) {
        final updated =
            await (db.select(db.categories)..where((c) => c.id.equals(id)))
                .getSingle();
        await _enqueue('categories', id, 'upsert', _categoryPayload(updated));
      }
    });
    onOutboxChanged?.call();
  }

  Future<bool> deleteCategoryIfUnused(String id) async {
    final countRow = await (db.selectOnly(db.products)
          ..addColumns([db.products.id.count()])
          ..where(db.products.categoryId.equals(id) &
              db.products.isArchived.equals(false)))
        .getSingle();
    final usedCount = countRow.read(db.products.id.count()) ?? 0;
    if (usedCount > 0) return false;

    final now = DateTime.now().toUtc();
    await db.transaction(() async {
      await (db.update(db.categories)..where((c) => c.id.equals(id))).write(
        CategoriesCompanion(
          isDeleted: const Value(true),
          updatedAt: Value(now),
          syncStatus: Value(_initialSyncStatus),
        ),
      );
      if (prefs.hasSupabaseConfig) {
        final updated =
            await (db.select(db.categories)..where((c) => c.id.equals(id)))
                .getSingle();
        await _enqueue('categories', id, 'upsert', _categoryPayload(updated));
      }
    });
    onOutboxChanged?.call();
    return true;
  }

  Future<int> categoryUsageCount(String id) async {
    final countRow = await (db.selectOnly(db.products)
          ..addColumns([db.products.id.count()])
          ..where(db.products.categoryId.equals(id) &
              db.products.isArchived.equals(false)))
        .getSingle();
    return countRow.read(db.products.id.count()) ?? 0;
  }

  /// Deletes a category and moves any active products in it to
  /// [reassignToCategoryId] (or null = Uncategorized).
  Future<void> deleteCategoryWithReassign(
    String id, {
    String? reassignToCategoryId,
  }) async {
    final now = DateTime.now().toUtc();
    await db.transaction(() async {
      await (db.update(db.products)..where((p) => p.categoryId.equals(id)))
          .write(
        ProductsCompanion(
          categoryId: Value(reassignToCategoryId),
          updatedAt: Value(now),
          syncStatus: Value(_initialSyncStatus),
        ),
      );
      await (db.update(db.categories)..where((c) => c.id.equals(id))).write(
        CategoriesCompanion(
          isDeleted: const Value(true),
          updatedAt: Value(now),
          syncStatus: Value(_initialSyncStatus),
        ),
      );
      if (prefs.hasSupabaseConfig) {
        final updated =
            await (db.select(db.categories)..where((c) => c.id.equals(id)))
                .getSingle();
        await _enqueue('categories', id, 'upsert', _categoryPayload(updated));
      }
    });
    onOutboxChanged?.call();
  }

  // ==================== PRODUCTS ====================

  Stream<List<ProductWithStats>> watchProductsWithStats({
    required String businessDate,
    bool includeArchived = false,
  }) {
    final query = db.select(db.products)
      ..where((p) => includeArchived
          ? p.workspaceId.equals(_workspaceId)
          : (p.workspaceId.equals(_workspaceId) & p.isArchived.equals(false)))
      ..orderBy([(p) => OrderingTerm.asc(p.name)]);

    return query.watch().asyncMap((products) async {
      final cats = await getCategories();
      final catMap = {for (final c in cats) c.id: c.name};

      // Units sold today per product (excluding VOIDED sales).
      final salesToday = await (db.select(db.sales)
            ..where((s) =>
                s.workspaceId.equals(_workspaceId) &
                s.businessDate.equals(businessDate) &
                s.status.equals(SaleStatus.completed)))
          .get();
      final saleIds = salesToday.map((s) => s.id).toList();
      final soldMap = <String, int>{};
      if (saleIds.isNotEmpty) {
        final items = await (db.select(db.saleItems)
              ..where((si) => si.saleId.isIn(saleIds)))
            .get();
        for (final item in items) {
          soldMap[item.productId] = (soldMap[item.productId] ?? 0) + item.quantity;
        }
      }

      return products
          .map(
            (p) => ProductWithStats(
              product: p,
              categoryName: catMap[p.categoryId] ?? 'Uncategorized',
              todaySoldQty: soldMap[p.id] ?? 0,
            ),
          )
          .toList();
    });
  }

  /// Watches a combined trigger stream so screens refresh whenever sales,
  /// movements, or products change.
  Stream<int> watchDataRevision() {
    final controller = StreamController<int>.broadcast();
    var rev = 0;
    void bump() {
      rev++;
      if (!controller.isClosed) controller.add(rev);
    }

    final subs = [
      db.select(db.products).watch().listen((_) => bump()),
      db.select(db.stockMovements).watch().listen((_) => bump()),
      db.select(db.sales).watch().listen((_) => bump()),
      db.select(db.expenses).watch().listen((_) => bump()),
      db.select(db.categories).watch().listen((_) => bump()),
    ];

    controller.onCancel = () async {
      for (final s in subs) {
        await s.cancel();
      }
      await controller.close();
    };
    return controller.stream;
  }

  Future<Product> createProduct(ProductDraft draft, {String? businessDate}) async {
    final id = draft.id ?? _uuid.v4();
    final now = DateTime.now().toUtc();
    final day = businessDate ?? FairDates.businessDate();

    final product = Product(
      id: id,
      workspaceId: _workspaceId,
      categoryId: draft.categoryId,
      sku: draft.sku.trim(),
      name: draft.name.trim(),
      notes: draft.notes.trim(),
      localImagePath: draft.localImagePath,
      localThumbPath: draft.localThumbPath,
      remoteImageUrl: null,
      unitLabel: draft.unitLabel.trim().isEmpty ? 'pcs' : draft.unitLabel.trim(),
      processingCostPaisa: max(0, draft.processingCostPaisa),
      sellingPricePaisa: max(0, draft.sellingPricePaisa),
      cachedStock: max(0, draft.initialStock),
      lowStockThreshold: max(0, draft.lowStockThreshold),
      isActive: draft.isActive,
      isArchived: false,
      createdAt: now,
      updatedAt: now,
      syncStatus: _initialSyncStatus,
    );

    await db.transaction(() async {
      await db.into(db.products).insert(product);
      if (prefs.hasSupabaseConfig) {
        await _enqueue('products', id, 'upsert', _productPayload(product));
      }

      if (draft.initialStock > 0) {
        final moveId = _uuid.v4();
        final move = StockMovement(
          id: moveId,
          workspaceId: _workspaceId,
          productId: id,
          userId: _userId,
          userName: _userName,
          businessDate: day,
          type: MovementType.opening,
          qtyDelta: draft.initialStock,
          unitCostSnapshotPaisa: max(0, draft.processingCostPaisa),
          referenceSaleId: null,
          note: 'Opening stock',
          syncStatus: _initialSyncStatus,
          createdAt: now,
        );
        await db.into(db.stockMovements).insert(move);
        if (prefs.hasSupabaseConfig) {
          await _enqueue('stock_movements', moveId, 'upsert', _movementPayload(move));
        }
      }
    });

    onOutboxChanged?.call();
    return product;
  }

  Future<Product> updateProduct(Product existing, ProductDraft draft) async {
    final now = DateTime.now().toUtc();
    String? newImagePath = existing.localImagePath;
    String? newThumbPath = existing.localThumbPath;
    String? newRemoteUrl = existing.remoteImageUrl;
    String? oldImageToDelete;
    String? oldThumbToDelete;

    if (draft.removeImage) {
      oldImageToDelete = existing.localImagePath;
      oldThumbToDelete = existing.localThumbPath;
      newImagePath = null;
      newThumbPath = null;
      newRemoteUrl = null;
    } else if (draft.localImagePath != null &&
        draft.localImagePath != existing.localImagePath) {
      oldImageToDelete = existing.localImagePath;
      oldThumbToDelete = existing.localThumbPath;
      newImagePath = draft.localImagePath;
      newThumbPath = draft.localThumbPath;
      newRemoteUrl = null; // triggers fresh upload on next sync
    }

    final updated = existing.copyWith(
      categoryId: Value(draft.categoryId),
      sku: draft.sku.trim(),
      name: draft.name.trim(),
      notes: draft.notes.trim(),
      localImagePath: Value(newImagePath),
      localThumbPath: Value(newThumbPath),
      remoteImageUrl: Value(newRemoteUrl),
      unitLabel: draft.unitLabel.trim().isEmpty ? 'pcs' : draft.unitLabel.trim(),
      processingCostPaisa: max(0, draft.processingCostPaisa),
      sellingPricePaisa: max(0, draft.sellingPricePaisa),
      lowStockThreshold: max(0, draft.lowStockThreshold),
      isActive: draft.isActive,
      updatedAt: now,
      syncStatus: _initialSyncStatus,
    );

    await db.transaction(() async {
      await (db.update(db.products)..where((p) => p.id.equals(existing.id)))
          .write(updated.toCompanion(true));
      if (prefs.hasSupabaseConfig) {
        await _enqueue('products', existing.id, 'upsert', _productPayload(updated));
      }
    });

    await imageStorage.deleteQuietly(oldImageToDelete);
    await imageStorage.deleteQuietly(oldThumbToDelete);
    onOutboxChanged?.call();
    return updated;
  }

  Future<Product> duplicateProduct(Product source, {String? businessDate}) async {
    return createProduct(
      ProductDraft(
        name: '${source.name} (Copy)',
        categoryId: source.categoryId,
        sku: source.sku.isEmpty ? '' : '${source.sku}-CP',
        unitLabel: source.unitLabel,
        processingCostPaisa: source.processingCostPaisa,
        sellingPricePaisa: source.sellingPricePaisa,
        initialStock: 0,
        lowStockThreshold: source.lowStockThreshold,
        notes: source.notes,
        isActive: source.isActive,
      ),
      businessDate: businessDate,
    );
  }

  Future<void> restoreArchivedProduct(Product product) async {
    final now = DateTime.now().toUtc();
    final updated = product.copyWith(
      isArchived: false,
      isActive: true,
      updatedAt: now,
      syncStatus: _initialSyncStatus,
    );
    await db.transaction(() async {
      await (db.update(db.products)..where((p) => p.id.equals(product.id)))
          .write(updated.toCompanion(true));
      if (prefs.hasSupabaseConfig) {
        await _enqueue('products', product.id, 'upsert', _productPayload(updated));
      }
    });
    onOutboxChanged?.call();
  }

  /// Counts total historical sale items + non-opening movements for safe delete.
  Future<int> productHistoryCount(String productId) async {
    final siCountRow = await (db.selectOnly(db.saleItems)
          ..addColumns([db.saleItems.id.count()])
          ..where(db.saleItems.productId.equals(productId)))
        .getSingle();
    final mCountRow = await (db.selectOnly(db.stockMovements)
          ..addColumns([db.stockMovements.id.count()])
          ..where(db.stockMovements.productId.equals(productId) &
              db.stockMovements.type.isNotValue(MovementType.opening)))
        .getSingle();
    return (siCountRow.read(db.saleItems.id.count()) ?? 0) +
        (mCountRow.read(db.stockMovements.id.count()) ?? 0);
  }

  /// Permanently deletes products with zero sales/adjustment history;
  /// soft-archives products that have historical records so profit reports stay exact.
  Future<DeleteProductResult> deleteOrArchiveProduct(Product product) async {
    final histCount = await productHistoryCount(product.id);
    if (histCount == 0) {
      await db.transaction(() async {
        await (db.delete(db.stockMovements)
              ..where((m) => m.productId.equals(product.id)))
            .go();
        await (db.delete(db.products)..where((p) => p.id.equals(product.id))).go();
        if (prefs.hasSupabaseConfig) {
          await _enqueue('products', product.id, 'delete', {'id': product.id});
        }
      });
      await imageStorage.deleteQuietly(product.localImagePath);
      await imageStorage.deleteQuietly(product.localThumbPath);
      onOutboxChanged?.call();
      return const DeleteProductResult(
        permanentlyDeleted: true,
        archived: false,
        historyCount: 0,
      );
    }

    final now = DateTime.now().toUtc();
    final archived = product.copyWith(
      isArchived: true,
      isActive: false,
      updatedAt: now,
      syncStatus: _initialSyncStatus,
    );
    await db.transaction(() async {
      await (db.update(db.products)..where((p) => p.id.equals(product.id)))
          .write(archived.toCompanion(true));
      if (prefs.hasSupabaseConfig) {
        await _enqueue('products', product.id, 'upsert', _productPayload(archived));
      }
    });
    onOutboxChanged?.call();
    return DeleteProductResult(
      permanentlyDeleted: false,
      archived: true,
      historyCount: histCount,
    );
  }

  // ==================== STOCK LEDGER & RECONCILIATION ====================

  /// Derives exact stock strictly as SUM(stock_movements.qty_delta).
  Future<int> recomputeCachedStock(String productId) async {
    final sumExpr = db.stockMovements.qtyDelta.sum();
    final row = await (db.selectOnly(db.stockMovements)
          ..addColumns([sumExpr])
          ..where(db.stockMovements.productId.equals(productId)))
        .getSingle();
    final total = row.read(sumExpr) ?? 0;
    await (db.update(db.products)..where((p) => p.id.equals(productId))).write(
      ProductsCompanion(cachedStock: Value(total)),
    );
    return total;
  }

  Future<void> adjustStock({
    required Product product,
    required String movementType,
    required int qtyDelta,
    String note = '',
    String? businessDate,
  }) async {
    if (qtyDelta == 0) return;
    final now = DateTime.now().toUtc();
    final day = businessDate ?? FairDates.businessDate();
    final moveId = _uuid.v4();
    final move = StockMovement(
      id: moveId,
      workspaceId: _workspaceId,
      productId: product.id,
      userId: _userId,
      userName: _userName,
      businessDate: day,
      type: movementType,
      qtyDelta: qtyDelta,
      unitCostSnapshotPaisa: product.processingCostPaisa,
      referenceSaleId: null,
      note: note.trim(),
      syncStatus: _initialSyncStatus,
      createdAt: now,
    );

    await db.transaction(() async {
      await db.into(db.stockMovements).insert(move);
      await recomputeCachedStock(product.id);
      if (prefs.hasSupabaseConfig) {
        await _enqueue('stock_movements', moveId, 'upsert', _movementPayload(move));
      }
    });
    onOutboxChanged?.call();
  }

  Future<List<ReconciliationRow>> getReconciliationRows(String businessDate) async {
    final prods = await (db.select(db.products)
          ..where((p) =>
              p.workspaceId.equals(_workspaceId) & p.isArchived.equals(false))
          ..orderBy([(p) => OrderingTerm.asc(p.name)]))
        .get();
    final cats = await getCategories();
    final catMap = {for (final c in cats) c.id: c.name};

    final moves = await (db.select(db.stockMovements)
          ..where((m) =>
              m.workspaceId.equals(_workspaceId) &
              m.businessDate.isSmallerOrEqualValue(businessDate)))
        .get();

    final openingMap = <String, int>{};
    final restockMap = <String, int>{};
    final soldMap = <String, int>{};
    final otherMap = <String, int>{};

    for (final m in moves) {
      // Carry over all net movements from previous days into today's opening stock.
      if (m.businessDate.compareTo(businessDate) < 0) {
        openingMap[m.productId] = (openingMap[m.productId] ?? 0) + m.qtyDelta;
        continue;
      }
      switch (m.type) {
        case MovementType.opening:
          openingMap[m.productId] = (openingMap[m.productId] ?? 0) + m.qtyDelta;
          break;
        case MovementType.restock:
          restockMap[m.productId] = (restockMap[m.productId] ?? 0) + m.qtyDelta;
          break;
        case MovementType.sale:
          soldMap[m.productId] = (soldMap[m.productId] ?? 0) + (-m.qtyDelta);
          break;
        case MovementType.voidReversal:
          soldMap[m.productId] = (soldMap[m.productId] ?? 0) - m.qtyDelta;
          break;
        default:
          otherMap[m.productId] = (otherMap[m.productId] ?? 0) + m.qtyDelta;
      }
    }

    return prods
        .map(
          (p) => ReconciliationRow(
            product: p,
            categoryName: catMap[p.categoryId] ?? 'Uncategorized',
            openingQty: openingMap[p.id] ?? 0,
            restockQty: restockMap[p.id] ?? 0,
            soldQty: max(0, soldMap[p.id] ?? 0),
            otherDeltaQty: otherMap[p.id] ?? 0,
          ),
        )
        .toList();
  }

  /// Resolves physical end-of-day variance for one product.
  /// If variance < 0 and resolution == UNLOGGED_SALE, creates an actual Sale
  /// with current price/cost snapshot so revenue and Net Daily Profit match reality!
  Future<void> applyReconciliation({
    required Product product,
    required int actualCounted,
    required String resolution,
    required String businessDate,
    String note = '',
  }) async {
    final variance = actualCounted - product.cachedStock;
    if (variance == 0) return;

    if (variance < 0 && resolution == VarianceResolution.unloggedSale) {
      final qtySold = -variance;
      await recordSale(
        lines: [CartLine(product: product, quantity: qtySold)],
        discountPaisa: 0,
        note: note.trim().isEmpty
            ? 'End-of-day reconciliation (unlogged sale)'
            : note.trim(),
        businessDate: businessDate,
      );
      return;
    }

    final reasonLabel = resolution == VarianceResolution.damagedMissing
        ? 'Damaged / missing at closeout'
        : 'Physical count correction';
    await adjustStock(
      product: product,
      movementType: MovementType.reconciliation,
      qtyDelta: variance,
      note: note.trim().isEmpty ? reasonLabel : '$reasonLabel: ${note.trim()}',
      businessDate: businessDate,
    );
  }

  Stream<List<MovementWithProduct>> watchMovements({
    String? businessDate,
    String? productId,
    int limit = 200,
  }) {
    final query = db.select(db.stockMovements)
      ..where((m) {
        Expression<bool> cond = m.workspaceId.equals(_workspaceId);
        if (businessDate != null && businessDate.isNotEmpty) {
          cond = cond & m.businessDate.equals(businessDate);
        }
        if (productId != null && productId.isNotEmpty) {
          cond = cond & m.productId.equals(productId);
        }
        return cond;
      })
      ..orderBy([(m) => OrderingTerm.desc(m.createdAt)])
      ..limit(limit);

    return query.watch().asyncMap((rows) async {
      final prods = await (db.select(db.products)
            ..where((p) => p.workspaceId.equals(_workspaceId)))
          .get();
      final prodMap = {for (final p in prods) p.id: p};
      return rows
          .map(
            (m) => MovementWithProduct(
              movement: m,
              productName: prodMap[m.productId]?.name ?? 'Deleted product',
              unitLabel: prodMap[m.productId]?.unitLabel ?? 'pcs',
            ),
          )
          .toList();
    });
  }

  // ==================== SALES ====================

  Future<SaleWithItems> recordSale({
    required List<CartLine> lines,
    int discountPaisa = 0,
    String note = '',
    String? businessDate,
  }) async {
    final validLines = lines.where((l) => l.quantity > 0).toList();
    if (validLines.isEmpty) {
      throw ArgumentError('Add at least one item to complete a sale.');
    }

    final now = DateTime.now().toUtc();
    final day = businessDate ?? FairDates.businessDate();
    final saleId = _uuid.v4();

    final subtotal = validLines.fold<int>(
      0,
      (sum, l) => sum + (l.product.sellingPricePaisa * l.quantity),
    );
    final clampedDiscount = discountPaisa.clamp(0, subtotal);
    final netTotal = subtotal - clampedDiscount;

    final sale = Sale(
      id: saleId,
      workspaceId: _workspaceId,
      userId: _userId,
      userName: _userName,
      businessDate: day,
      subtotalPaisa: subtotal,
      discountPaisa: clampedDiscount,
      netTotalPaisa: netTotal,
      status: SaleStatus.completed,
      note: note.trim(),
      syncStatus: _initialSyncStatus,
      createdAt: now,
      updatedAt: now,
    );

    final createdItems = <SaleItem>[];

    await db.transaction(() async {
      await db.into(db.sales).insert(sale);
      if (prefs.hasSupabaseConfig) {
        await _enqueue('sales', saleId, 'upsert', _salePayload(sale));
      }

      for (final line in validLines) {
        final itemId = _uuid.v4();
        final lineTotal = line.product.sellingPricePaisa * line.quantity;
        final item = SaleItem(
          id: itemId,
          workspaceId: _workspaceId,
          saleId: saleId,
          productId: line.product.id,
          productNameSnapshot: line.product.name,
          unitLabelSnapshot: line.product.unitLabel,
          quantity: line.quantity,
          unitCostSnapshotPaisa: line.product.processingCostPaisa,
          unitPriceSnapshotPaisa: line.product.sellingPricePaisa,
          lineTotalPaisa: lineTotal,
        );
        createdItems.add(item);
        await db.into(db.saleItems).insert(item);
        if (prefs.hasSupabaseConfig) {
          await _enqueue('sale_items', itemId, 'upsert', _saleItemPayload(item));
        }

        final moveId = _uuid.v4();
        final move = StockMovement(
          id: moveId,
          workspaceId: _workspaceId,
          productId: line.product.id,
          userId: _userId,
          userName: _userName,
          businessDate: day,
          type: MovementType.sale,
          qtyDelta: -line.quantity,
          unitCostSnapshotPaisa: line.product.processingCostPaisa,
          referenceSaleId: saleId,
          note: note.trim().isEmpty ? 'Fair sale' : note.trim(),
          syncStatus: _initialSyncStatus,
          createdAt: now,
        );
        await db.into(db.stockMovements).insert(move);
        if (prefs.hasSupabaseConfig) {
          await _enqueue(
            'stock_movements',
            moveId,
            'upsert',
            _movementPayload(move),
          );
        }

        await recomputeCachedStock(line.product.id);
      }
    });

    onOutboxChanged?.call();
    return SaleWithItems(sale: sale, items: createdItems);
  }

  /// Voids a sale atomically via `VOID_REVERSAL` movements so audit history stays intact.
  Future<void> voidSale(String saleId, {String reason = 'Voided sale'}) async {
    final sale = await (db.select(db.sales)..where((s) => s.id.equals(saleId)))
        .getSingleOrNull();
    if (sale == null || sale.status == SaleStatus.voided) return;

    final items = await (db.select(db.saleItems)
          ..where((si) => si.saleId.equals(saleId)))
        .get();
    final now = DateTime.now().toUtc();
    final updatedSale = sale.copyWith(
      status: SaleStatus.voided,
      updatedAt: now,
      syncStatus: _initialSyncStatus,
    );

    await db.transaction(() async {
      await (db.update(db.sales)..where((s) => s.id.equals(saleId)))
          .write(updatedSale.toCompanion(true));
      if (prefs.hasSupabaseConfig) {
        await _enqueue('sales', saleId, 'upsert', _salePayload(updatedSale));
      }

      for (final item in items) {
        final moveId = _uuid.v4();
        final move = StockMovement(
          id: moveId,
          workspaceId: _workspaceId,
          productId: item.productId,
          userId: _userId,
          userName: _userName,
          businessDate: sale.businessDate,
          type: MovementType.voidReversal,
          qtyDelta: item.quantity,
          unitCostSnapshotPaisa: item.unitCostSnapshotPaisa,
          referenceSaleId: saleId,
          note: reason,
          syncStatus: _initialSyncStatus,
          createdAt: now,
        );
        await db.into(db.stockMovements).insert(move);
        if (prefs.hasSupabaseConfig) {
          await _enqueue(
            'stock_movements',
            moveId,
            'upsert',
            _movementPayload(move),
          );
        }
        await recomputeCachedStock(item.productId);
      }
    });

    onOutboxChanged?.call();
  }

  Stream<List<SaleWithItems>> watchSalesForDate(String businessDate) {
    final query = db.select(db.sales)
      ..where((s) =>
          s.workspaceId.equals(_workspaceId) &
          s.businessDate.equals(businessDate))
      ..orderBy([(s) => OrderingTerm.desc(s.createdAt)]);

    return query.watch().asyncMap((saleRows) async {
      if (saleRows.isEmpty) return <SaleWithItems>[];
      final ids = saleRows.map((s) => s.id).toList();
      final items = await (db.select(db.saleItems)
            ..where((si) => si.saleId.isIn(ids)))
          .get();
      final grouped = <String, List<SaleItem>>{};
      for (final item in items) {
        grouped.putIfAbsent(item.saleId, () => []).add(item);
      }
      return saleRows
          .map((s) => SaleWithItems(sale: s, items: grouped[s.id] ?? []))
          .toList();
    });
  }

  // ==================== EXPENSES ====================

  Future<Expense> addExpense({
    required String businessDate,
    required String category,
    required String title,
    required int amountPaisa,
    String note = '',
  }) async {
    final id = _uuid.v4();
    final now = DateTime.now().toUtc();
    final row = Expense(
      id: id,
      workspaceId: _workspaceId,
      userId: _userId,
      userName: _userName,
      businessDate: businessDate,
      category: category,
      title: title.trim(),
      amountPaisa: max(0, amountPaisa),
      note: note.trim(),
      isDeleted: false,
      syncStatus: _initialSyncStatus,
      createdAt: now,
      updatedAt: now,
    );

    await db.transaction(() async {
      await db.into(db.expenses).insert(row);
      if (prefs.hasSupabaseConfig) {
        await _enqueue('expenses', id, 'upsert', _expensePayload(row));
      }
    });
    onOutboxChanged?.call();
    return row;
  }

  Future<void> updateExpense({
    required Expense existing,
    required String category,
    required String title,
    required int amountPaisa,
    String note = '',
  }) async {
    final now = DateTime.now().toUtc();
    final updated = existing.copyWith(
      category: category,
      title: title.trim(),
      amountPaisa: max(0, amountPaisa),
      note: note.trim(),
      updatedAt: now,
      syncStatus: _initialSyncStatus,
    );
    await db.transaction(() async {
      await (db.update(db.expenses)..where((e) => e.id.equals(existing.id)))
          .write(updated.toCompanion(true));
      if (prefs.hasSupabaseConfig) {
        await _enqueue('expenses', existing.id, 'upsert', _expensePayload(updated));
      }
    });
    onOutboxChanged?.call();
  }

  Future<void> deleteExpense(Expense existing) async {
    final now = DateTime.now().toUtc();
    final tomb = existing.copyWith(
      isDeleted: true,
      updatedAt: now,
      syncStatus: _initialSyncStatus,
    );
    await db.transaction(() async {
      await (db.update(db.expenses)..where((e) => e.id.equals(existing.id)))
          .write(tomb.toCompanion(true));
      if (prefs.hasSupabaseConfig) {
        await _enqueue('expenses', existing.id, 'upsert', _expensePayload(tomb));
      }
    });
    onOutboxChanged?.call();
  }

  // ==================== DAILY PROFIT REPORT ====================

  Future<DailyProfitReport> getDailyProfitReport(String businessDate) async {
    final completedSales = await (db.select(db.sales)
          ..where((s) =>
              s.workspaceId.equals(_workspaceId) &
              s.businessDate.equals(businessDate) &
              s.status.equals(SaleStatus.completed)))
        .get();

    final expensesRows = await (db.select(db.expenses)
          ..where((e) =>
              e.workspaceId.equals(_workspaceId) &
              e.businessDate.equals(businessDate) &
              e.isDeleted.equals(false))
          ..orderBy([(e) => OrderingTerm.desc(e.createdAt)]))
        .get();

    final allProducts = await (db.select(db.products)
          ..where((p) => p.workspaceId.equals(_workspaceId)))
        .get();
    final productMap = {for (final p in allProducts) p.id: p};

    var grossSales = 0;
    var totalDiscounts = 0;
    var totalItemsSold = 0;
    var totalCogs = 0;

    final prodSold = <String, int>{};
    final prodGross = <String, int>{};
    final prodNet = <String, int>{};
    final prodCogs = <String, int>{};
    final prodName = <String, String>{};
    final prodUnit = <String, String>{};

    if (completedSales.isNotEmpty) {
      final saleIds = completedSales.map((s) => s.id).toList();
      final allItems = await (db.select(db.saleItems)
            ..where((si) => si.saleId.isIn(saleIds)))
          .get();
      final itemsBySale = <String, List<SaleItem>>{};
      for (final item in allItems) {
        itemsBySale.putIfAbsent(item.saleId, () => []).add(item);
      }

      for (final sale in completedSales) {
        final items = itemsBySale[sale.id] ?? [];
        grossSales += sale.subtotalPaisa;
        totalDiscounts += sale.discountPaisa;

        // Allocate order discount proportionally in exact integer paisa so
        // SUM(productRow.netRevenuePaisa) == report.netSalesPaisa exactly.
        var allocatedDiscount = 0;
        for (var i = 0; i < items.length; i++) {
          final item = items[i];
          int itemDiscount = 0;
          if (sale.discountPaisa > 0 && sale.subtotalPaisa > 0) {
            if (i == items.length - 1) {
              itemDiscount = sale.discountPaisa - allocatedDiscount;
            } else {
              itemDiscount =
                  (sale.discountPaisa * item.lineTotalPaisa) ~/ sale.subtotalPaisa;
              allocatedDiscount += itemDiscount;
            }
          }
          final itemNet = item.lineTotalPaisa - itemDiscount;
          final itemCogs = item.unitCostSnapshotPaisa * item.quantity;

          totalItemsSold += item.quantity;
          totalCogs += itemCogs;

          final pid = item.productId;
          prodSold[pid] = (prodSold[pid] ?? 0) + item.quantity;
          prodGross[pid] = (prodGross[pid] ?? 0) + item.lineTotalPaisa;
          prodNet[pid] = (prodNet[pid] ?? 0) + itemNet;
          prodCogs[pid] = (prodCogs[pid] ?? 0) + itemCogs;
          prodName[pid] = productMap[pid]?.name ?? item.productNameSnapshot;
          prodUnit[pid] = productMap[pid]?.unitLabel ?? item.unitLabelSnapshot;
        }
      }
    }

    var unsoldStockValue = 0;
    final seenIds = <String>{...prodSold.keys};
    for (final p in allProducts) {
      if (!p.isArchived && p.cachedStock > 0) {
        unsoldStockValue += p.cachedStock * p.processingCostPaisa;
      }
      if (!p.isArchived) {
        seenIds.add(p.id);
      }
    }

    final productRows = seenIds.map((pid) {
      final p = productMap[pid];
      return ProductProfitRow(
        productId: pid,
        name: prodName[pid] ?? p?.name ?? 'Unknown',
        unitLabel: prodUnit[pid] ?? p?.unitLabel ?? 'pcs',
        unitsSold: prodSold[pid] ?? 0,
        grossRevenuePaisa: prodGross[pid] ?? 0,
        netRevenuePaisa: prodNet[pid] ?? 0,
        cogsPaisa: prodCogs[pid] ?? 0,
        remainingStock: p?.cachedStock ?? 0,
        currentCostPaisa: p?.processingCostPaisa ?? 0,
      );
    }).toList()
      ..sort((a, b) => b.profitPaisa.compareTo(a.profitPaisa));

    final expensesTotal =
        expensesRows.fold<int>(0, (sum, e) => sum + e.amountPaisa);

    return DailyProfitReport(
      businessDate: businessDate,
      salesCount: completedSales.length,
      itemsSold: totalItemsSold,
      grossSalesPaisa: grossSales,
      discountsPaisa: totalDiscounts,
      netSalesPaisa: grossSales - totalDiscounts,
      cogsPaisa: totalCogs,
      expensesPaisa: expensesTotal,
      unsoldStockValuePaisa: unsoldStockValue,
      expenses: expensesRows,
      productRows: productRows,
    );
  }

  // ==================== SYNC OUTBOX INSPECTOR ====================

  Stream<List<SyncOutboxData>> watchOutbox() {
    return (db.select(db.syncOutbox)
          ..orderBy([(o) => OrderingTerm.asc(o.createdAt)]))
        .watch();
  }

  Future<List<SyncOutboxData>> getPendingOutbox({int limit = 100}) {
    return (db.select(db.syncOutbox)
          ..orderBy([(o) => OrderingTerm.asc(o.createdAt)])
          ..limit(limit))
        .get();
  }

  Future<void> markOutboxSynced(SyncOutboxData item) async {
    await db.transaction(() async {
      await (db.delete(db.syncOutbox)..where((o) => o.id.equals(item.id))).go();
      switch (item.entityType) {
        case 'products':
          await (db.update(db.products)..where((p) => p.id.equals(item.entityId)))
              .write(const ProductsCompanion(syncStatus: Value(SyncStatus.synced)));
          break;
        case 'categories':
          await (db.update(db.categories)
                ..where((c) => c.id.equals(item.entityId)))
              .write(
                const CategoriesCompanion(syncStatus: Value(SyncStatus.synced)),
              );
          break;
        case 'sales':
          await (db.update(db.sales)..where((s) => s.id.equals(item.entityId)))
              .write(const SalesCompanion(syncStatus: Value(SyncStatus.synced)));
          break;
        case 'stock_movements':
          await (db.update(db.stockMovements)
                ..where((m) => m.id.equals(item.entityId)))
              .write(
                const StockMovementsCompanion(syncStatus: Value(SyncStatus.synced)),
              );
          break;
        case 'expenses':
          await (db.update(db.expenses)..where((e) => e.id.equals(item.entityId)))
              .write(const ExpensesCompanion(syncStatus: Value(SyncStatus.synced)));
          break;
      }
    });
  }

  Future<void> markOutboxError(SyncOutboxData item, String error) async {
    await (db.update(db.syncOutbox)..where((o) => o.id.equals(item.id))).write(
      SyncOutboxCompanion(
        attempts: Value(item.attempts + 1),
        lastError: Value(error),
      ),
    );
  }

  Future<void> clearOutboxErrorsAndRetry() async {
    await db.update(db.syncOutbox).write(
          const SyncOutboxCompanion(
            attempts: Value(0),
            lastError: Value(null),
          ),
        );
    onOutboxChanged?.call();
  }

  // ==================== BACKUP & DEMO SEED ====================

  Future<Map<String, Object?>> buildFullBackupJson() async {
    final wsId = _workspaceId;
    final cats = await (db.select(db.categories)
          ..where((c) => c.workspaceId.equals(wsId)))
        .get();
    final prods = await (db.select(db.products)
          ..where((p) => p.workspaceId.equals(wsId)))
        .get();
    final moves = await (db.select(db.stockMovements)
          ..where((m) => m.workspaceId.equals(wsId)))
        .get();
    final salesRows = await (db.select(db.sales)
          ..where((s) => s.workspaceId.equals(wsId)))
        .get();
    final items = await (db.select(db.saleItems)
          ..where((si) => si.workspaceId.equals(wsId)))
        .get();
    final exps = await (db.select(db.expenses)
          ..where((e) => e.workspaceId.equals(wsId)))
        .get();

    return {
      'app': AppConstants.appName,
      'version': AppConstants.appVersion,
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'workspace_id': wsId,
      'workspace_name': prefs.workspaceName,
      'categories': cats.map(_categoryPayload).toList(),
      'products': prods.map(_productPayload).toList(),
      'stock_movements': moves.map(_movementPayload).toList(),
      'sales': salesRows.map(_salePayload).toList(),
      'sale_items': items.map(_saleItemPayload).toList(),
      'expenses': exps.map(_expensePayload).toList(),
    };
  }

  Future<void> seedSampleFairProducts() async {
    final cats = await getCategories();
    String? catId(String name) {
      for (final c in cats) {
        if (c.name.toLowerCase() == name.toLowerCase()) return c.id;
      }
      return cats.isNotEmpty ? cats.first.id : null;
    }

    final samples = <ProductDraft>[
      ProductDraft(
        name: 'Chocolate Brownie Cake',
        categoryId: catId('Cake'),
        sku: 'CK-01',
        unitLabel: 'box',
        processingCostPaisa: 6500,
        sellingPricePaisa: 13000,
        initialStock: 30,
        lowStockThreshold: 5,
        notes: 'Fudgy dark chocolate cake box',
      ),
      ProductDraft(
        name: 'Vanilla Sponge Slice',
        categoryId: catId('Cake'),
        sku: 'CK-02',
        unitLabel: 'slice',
        processingCostPaisa: 4500,
        sellingPricePaisa: 9500,
        initialStock: 24,
        lowStockThreshold: 6,
      ),
      ProductDraft(
        name: 'Mango Achar (Sweet-Spicy)',
        categoryId: catId('Achar'),
        sku: 'AC-01',
        unitLabel: 'jar',
        processingCostPaisa: 12000,
        sellingPricePaisa: 25000,
        initialStock: 20,
        lowStockThreshold: 4,
        notes: '250g homemade glass jar',
      ),
      ProductDraft(
        name: 'Garlic & Chili Achar',
        categoryId: catId('Achar'),
        sku: 'AC-02',
        unitLabel: 'jar',
        processingCostPaisa: 10000,
        sellingPricePaisa: 21000,
        initialStock: 18,
        lowStockThreshold: 4,
      ),
      ProductDraft(
        name: 'Chicken Roll (Fried)',
        categoryId: catId('Fried Items'),
        sku: 'FR-01',
        unitLabel: 'pcs',
        processingCostPaisa: 3500,
        sellingPricePaisa: 7000,
        initialStock: 45,
        lowStockThreshold: 10,
      ),
      ProductDraft(
        name: 'Crispy Chicken Fry',
        categoryId: catId('Fried Items'),
        sku: 'FR-02',
        unitLabel: 'pcs',
        processingCostPaisa: 5500,
        sellingPricePaisa: 11000,
        initialStock: 35,
        lowStockThreshold: 8,
      ),
    ];

    for (final s in samples) {
      await createProduct(s);
    }
  }

  // ==================== PAYLOAD SERIALIZERS ====================

  Map<String, Object?> _categoryPayload(Category c) => {
        'id': c.id,
        'workspace_id': c.workspaceId,
        'name': c.name,
        'sort_order': c.sortOrder,
        'is_deleted': c.isDeleted,
        'updated_at': c.updatedAt.toUtc().toIso8601String(),
      };

  Map<String, Object?> _productPayload(Product p) => {
        'id': p.id,
        'workspace_id': p.workspaceId,
        'category_id': p.categoryId,
        'sku': p.sku,
        'name': p.name,
        'notes': p.notes,
        'remote_image_url': p.remoteImageUrl,
        'unit_label': p.unitLabel,
        'processing_cost_paisa': p.processingCostPaisa,
        'selling_price_paisa': p.sellingPricePaisa,
        'low_stock_threshold': p.lowStockThreshold,
        'is_active': p.isActive,
        'is_archived': p.isArchived,
        'created_at': p.createdAt.toUtc().toIso8601String(),
        'updated_at': p.updatedAt.toUtc().toIso8601String(),
      };

  Map<String, Object?> _movementPayload(StockMovement m) => {
        'id': m.id,
        'workspace_id': m.workspaceId,
        'product_id': m.productId,
        'user_id': m.userId,
        'user_name': m.userName,
        'business_date': m.businessDate,
        'type': m.type,
        'qty_delta': m.qtyDelta,
        'unit_cost_snapshot_paisa': m.unitCostSnapshotPaisa,
        'reference_sale_id': m.referenceSaleId,
        'note': m.note,
        'created_at': m.createdAt.toUtc().toIso8601String(),
      };

  Map<String, Object?> _salePayload(Sale s) => {
        'id': s.id,
        'workspace_id': s.workspaceId,
        'user_id': s.userId,
        'user_name': s.userName,
        'business_date': s.businessDate,
        'subtotal_paisa': s.subtotalPaisa,
        'discount_paisa': s.discountPaisa,
        'net_total_paisa': s.netTotalPaisa,
        'status': s.status,
        'note': s.note,
        'created_at': s.createdAt.toUtc().toIso8601String(),
        'updated_at': s.updatedAt.toUtc().toIso8601String(),
      };

  Map<String, Object?> _saleItemPayload(SaleItem si) => {
        'id': si.id,
        'workspace_id': si.workspaceId,
        'sale_id': si.saleId,
        'product_id': si.productId,
        'product_name_snapshot': si.productNameSnapshot,
        'unit_label_snapshot': si.unitLabelSnapshot,
        'quantity': si.quantity,
        'unit_cost_snapshot_paisa': si.unitCostSnapshotPaisa,
        'unit_price_snapshot_paisa': si.unitPriceSnapshotPaisa,
        'line_total_paisa': si.lineTotalPaisa,
      };

  Map<String, Object?> _expensePayload(Expense e) => {
        'id': e.id,
        'workspace_id': e.workspaceId,
        'user_id': e.userId,
        'user_name': e.userName,
        'business_date': e.businessDate,
        'category': e.category,
        'title': e.title,
        'amount_paisa': e.amountPaisa,
        'note': e.note,
        'is_deleted': e.isDeleted,
        'created_at': e.createdAt.toUtc().toIso8601String(),
        'updated_at': e.updatedAt.toUtc().toIso8601String(),
      };
}
