import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/constants.dart';
import '../database/app_database.dart';
import '../models/kitchen_models.dart';
import '../repositories/kitchen_repository.dart';
import '../services/image_storage_service.dart';
import '../services/prefs_service.dart';

class SupabaseSyncService extends ChangeNotifier {
  final AppDatabase db;
  final KitchenRepository repository;
  final PrefsService prefs;
  final ImageStorageService imageStorage;

  SupabaseClient? _client;
  RealtimeChannel? _channel;
  StreamSubscription<List<ConnectivityResult>>? _connSub;
  StreamSubscription<List<SyncOutboxData>>? _outboxSub;
  Timer? _flushTimer;

  bool _isOnline = true;
  bool _isSyncing = false;
  bool _initialized = false;
  int _pendingCount = 0;
  int _errorCount = 0;
  String? _lastError;
  DateTime? _lastSyncedAt;

  SupabaseSyncService({
    required this.db,
    required this.repository,
    required this.prefs,
    required this.imageStorage,
  }) {
    _lastSyncedAt = prefs.lastSyncedAt;
    repository.onOutboxChanged = _scheduleFlush;
  }

  SyncStatusInfo get status {
    if (!prefs.hasSupabaseConfig) {
      return const SyncStatusInfo(
        phase: SyncPhase.localOnly,
        message: 'Local offline mode',
      );
    }
    if (_isSyncing) {
      return SyncStatusInfo(
        phase: SyncPhase.syncing,
        pendingCount: _pendingCount,
        errorCount: _errorCount,
        lastSyncedAt: _lastSyncedAt,
        message: 'Syncing changes...',
      );
    }
    if (!_isOnline) {
      return SyncStatusInfo(
        phase: SyncPhase.offline,
        pendingCount: _pendingCount,
        errorCount: _errorCount,
        lastSyncedAt: _lastSyncedAt,
        message: _pendingCount > 0
            ? 'Offline · $_pendingCount pending'
            : 'Offline',
      );
    }
    if (_errorCount > 0) {
      return SyncStatusInfo(
        phase: SyncPhase.error,
        pendingCount: _pendingCount,
        errorCount: _errorCount,
        lastSyncedAt: _lastSyncedAt,
        message: _lastError ?? 'Sync error — tap to retry',
      );
    }
    return SyncStatusInfo(
      phase: _pendingCount > 0 ? SyncPhase.syncing : SyncPhase.synced,
      pendingCount: _pendingCount,
      lastSyncedAt: _lastSyncedAt,
      message: _pendingCount > 0 ? '$_pendingCount pending' : 'Live · Synced',
    );
  }

  Future<void> start() async {
    _outboxSub?.cancel();
    _outboxSub = repository.watchOutbox().listen((rows) {
      _pendingCount = rows.length;
      _errorCount = rows.where((r) => (r.lastError ?? '').isNotEmpty).length;
      notifyListeners();
    });

    final connectivity = Connectivity();
    final initial = await connectivity.checkConnectivity();
    _isOnline = initial.any((r) => r != ConnectivityResult.none);
    _connSub?.cancel();
    _connSub = connectivity.onConnectivityChanged.listen((results) {
      final nowOnline = results.any((r) => r != ConnectivityResult.none);
      final cameBack = !_isOnline && nowOnline;
      _isOnline = nowOnline;
      notifyListeners();
      if (cameBack && prefs.hasSupabaseConfig) {
        syncNow();
      }
    });

    if (prefs.hasSupabaseConfig) {
      await _initSupabaseClient(prefs.supabaseUrl, prefs.supabaseAnonKey);
      if (_isOnline && prefs.isOnboarded) {
        await pullAll();
        await flushOutbox();
        _subscribeRealtime();
      }
    }
    notifyListeners();
  }

  Future<void> _initSupabaseClient(String url, String anonKey) async {
    if (_initialized && _client != null) return;
    await Supabase.initialize(
      url: url.trim(),
      publishableKey: anonKey.trim(),
    );
    _client = Supabase.instance.client;
    _initialized = true;
    await _ensureAuthSession();
  }

  Future<void> _ensureAuthSession() async {
    final client = _client;
    if (client == null) return;
    if (client.auth.currentSession == null) {
      await client.auth.signInAnonymously();
    }
  }

  /// Connects Supabase, creates the remote workspace, and queues local data.
  Future<void> connectAndCreateWorkspace({
    required String url,
    required String anonKey,
  }) async {
    await prefs.saveSupabaseConfig(url: url, anonKey: anonKey);
    await _initSupabaseClient(url, anonKey);
    final client = _client!;
    await _ensureAuthSession();

    final deviceId = await prefs.getOrCreateDeviceId();
    await client.rpc('create_workspace', params: {
      'p_workspace_id': prefs.workspaceId,
      'p_name': prefs.workspaceName ?? AppConstants.appName,
      'p_join_code': prefs.joinCode ?? KitchenRepository.generateJoinCode(),
      'p_display_name': prefs.userName ?? 'Owner',
      'p_device_id': deviceId,
    });

    await repository.enqueueAllLocalDataForInitialSync();
    await flushOutbox();
    await pullAll();
    _subscribeRealtime();
    notifyListeners();
  }

  /// Joins an existing Papry's Kitchen team workspace via its 6-character Join Code.
  Future<Map<String, dynamic>> connectAndJoinWorkspace({
    required String url,
    required String anonKey,
    required String joinCode,
    required String displayName,
  }) async {
    await prefs.saveSupabaseConfig(url: url, anonKey: anonKey);
    await _initSupabaseClient(url, anonKey);
    final client = _client!;
    await _ensureAuthSession();

    final deviceId = await prefs.getOrCreateDeviceId();
    final res = await client.rpc('join_workspace', params: {
      'p_join_code': joinCode.trim().toUpperCase(),
      'p_display_name': displayName.trim().isEmpty ? 'Teammate' : displayName.trim(),
      'p_device_id': deviceId,
    });

    final row = res is List && res.isNotEmpty
        ? Map<String, dynamic>.from(res.first as Map)
        : Map<String, dynamic>.from(res as Map);

    final wsId = row['workspace_id'] as String;
    final wsName = row['workspace_name'] as String;
    final code = row['join_code'] as String;
    final userId = row['user_id'] as String;

    await db.transaction(() async {
      await db.into(db.workspaces).insertOnConflictUpdate(
            WorkspacesCompanion.insert(
              id: wsId,
              name: wsName,
              joinCode: code,
              createdAt: DateTime.now().toUtc(),
            ),
          );
      await db.into(db.appUsers).insertOnConflictUpdate(
            AppUsersCompanion.insert(
              id: userId,
              workspaceId: wsId,
              displayName:
                  displayName.trim().isEmpty ? 'Teammate' : displayName.trim(),
              role: const Value('MEMBER'),
              deviceId: deviceId,
              createdAt: DateTime.now().toUtc(),
            ),
          );
    });

    await prefs.saveSession(
      workspaceId: wsId,
      workspaceName: wsName,
      joinCode: code,
      userId: userId,
      userName: displayName.trim().isEmpty ? 'Teammate' : displayName.trim(),
      role: 'MEMBER',
    );

    await pullAll();
    _subscribeRealtime();
    notifyListeners();
    return row;
  }

  Future<void> disconnectCloud() async {
    await _channel?.unsubscribe();
    _channel = null;
    await prefs.clearSupabaseConfig();
    _lastError = null;
    _errorCount = 0;
    notifyListeners();
  }

  void _scheduleFlush() {
    if (!prefs.hasSupabaseConfig) return;
    _flushTimer?.cancel();
    _flushTimer = Timer(const Duration(milliseconds: 500), () {
      if (_isOnline) {
        flushOutbox();
      }
    });
  }

  Future<void> syncNow() async {
    if (!prefs.hasSupabaseConfig || !prefs.isOnboarded) return;
    try {
      await _initSupabaseClient(prefs.supabaseUrl, prefs.supabaseAnonKey);
      await repository.clearOutboxErrorsAndRetry();
      await flushOutbox();
      await pullAll();
      if (_channel == null) _subscribeRealtime();
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
    }
  }

  Future<void> flushOutbox() async {
    final client = _client;
    if (client == null || !prefs.hasSupabaseConfig || !_isOnline || _isSyncing) {
      return;
    }

    _isSyncing = true;
    _lastError = null;
    notifyListeners();

    try {
      await _ensureAuthSession();
      final pending = await repository.getPendingOutbox(limit: 100);
      for (final item in pending) {
        try {
          final payload =
              Map<String, dynamic>.from(jsonDecode(item.payloadJson) as Map);

          if (item.entityType == 'products' && item.operation == 'upsert') {
            final localProd = await (db.select(db.products)
                  ..where((p) => p.id.equals(item.entityId)))
                .getSingleOrNull();
            if (localProd != null &&
                localProd.remoteImageUrl == null &&
                localProd.localImagePath != null) {
              final url = await _uploadProductImage(localProd);
              if (url != null) {
                payload['remote_image_url'] = url;
                await (db.update(db.products)
                      ..where((p) => p.id.equals(localProd.id)))
                    .write(ProductsCompanion(remoteImageUrl: Value(url)));
              }
            }
          }

          if (item.operation == 'delete') {
            await client
                .from(item.entityType)
                .delete()
                .eq('id', item.entityId);
          } else {
            await client
                .from(item.entityType)
                .upsert(payload, onConflict: 'id');
          }

          await repository.markOutboxSynced(item);
        } catch (err) {
          _lastError = err.toString();
          await repository.markOutboxError(item, err.toString());
        }
      }

      final now = DateTime.now().toUtc();
      _lastSyncedAt = now;
      await prefs.setLastSyncedAt(now);
    } catch (e) {
      _lastError = e.toString();
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  Future<String?> _uploadProductImage(Product product) async {
    final client = _client;
    if (client == null || product.localImagePath == null) return null;
    final file = File(product.localImagePath!);
    if (!await file.exists()) return null;

    final remotePath =
        '${product.workspaceId}/${product.id}_${DateTime.now().millisecondsSinceEpoch}.jpg';
    await client.storage.from(AppConstants.storageBucket).upload(
          remotePath,
          file,
          fileOptions: const FileOptions(
            contentType: 'image/jpeg',
            upsert: true,
          ),
        );
    return client.storage.from(AppConstants.storageBucket).getPublicUrl(remotePath);
  }

  Future<void> pullAll() async {
    final client = _client;
    final wsId = prefs.workspaceId;
    if (client == null || wsId == null || wsId.isEmpty || !_isOnline) return;

    await _ensureAuthSession();

    final cats = await client
        .from('categories')
        .select()
        .eq('workspace_id', wsId);
    for (final raw in cats) {
      await _mergeCategory(Map<String, dynamic>.from(raw));
    }

    final prods = await client
        .from('products')
        .select()
        .eq('workspace_id', wsId);
    for (final raw in prods) {
      await _mergeProduct(Map<String, dynamic>.from(raw));
    }

    final salesRows = await client
        .from('sales')
        .select()
        .eq('workspace_id', wsId);
    for (final raw in salesRows) {
      await _mergeSale(Map<String, dynamic>.from(raw));
    }

    final items = await client
        .from('sale_items')
        .select()
        .eq('workspace_id', wsId);
    for (final raw in items) {
      await _mergeSaleItem(Map<String, dynamic>.from(raw));
    }

    final moves = await client
        .from('stock_movements')
        .select()
        .eq('workspace_id', wsId);
    final affectedProducts = <String>{};
    for (final raw in moves) {
      final m = Map<String, dynamic>.from(raw);
      await _mergeMovement(m);
      affectedProducts.add(m['product_id'] as String);
    }

    for (final pid in affectedProducts) {
      await repository.recomputeCachedStock(pid);
    }

    final exps = await client
        .from('expenses')
        .select()
        .eq('workspace_id', wsId);
    for (final raw in exps) {
      await _mergeExpense(Map<String, dynamic>.from(raw));
    }

    final now = DateTime.now().toUtc();
    _lastSyncedAt = now;
    await prefs.setLastSyncedAt(now);
    notifyListeners();
  }

  void _subscribeRealtime() {
    final client = _client;
    final wsId = prefs.workspaceId;
    if (client == null || wsId == null || wsId.isEmpty) return;

    _channel?.unsubscribe();
    final filter = PostgresChangeFilter(
      type: PostgresChangeFilterType.eq,
      column: 'workspace_id',
      value: wsId,
    );

    _channel = client
        .channel('pk_ws_$wsId')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'categories',
          filter: filter,
          callback: (payload) async {
            if (payload.newRecord.isNotEmpty) {
              await _mergeCategory(Map<String, dynamic>.from(payload.newRecord));
            }
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'products',
          filter: filter,
          callback: (payload) async {
            if (payload.eventType == PostgresChangeEvent.delete) {
              final id = payload.oldRecord['id'] as String?;
              if (id != null) {
                await (db.delete(db.products)..where((p) => p.id.equals(id))).go();
              }
            } else if (payload.newRecord.isNotEmpty) {
              await _mergeProduct(Map<String, dynamic>.from(payload.newRecord));
            }
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'stock_movements',
          filter: filter,
          callback: (payload) async {
            if (payload.newRecord.isNotEmpty) {
              final m = Map<String, dynamic>.from(payload.newRecord);
              await _mergeMovement(m);
              await repository.recomputeCachedStock(m['product_id'] as String);
            }
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'sales',
          filter: filter,
          callback: (payload) async {
            if (payload.newRecord.isNotEmpty) {
              await _mergeSale(Map<String, dynamic>.from(payload.newRecord));
            }
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'sale_items',
          filter: filter,
          callback: (payload) async {
            if (payload.newRecord.isNotEmpty) {
              await _mergeSaleItem(Map<String, dynamic>.from(payload.newRecord));
            }
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'expenses',
          filter: filter,
          callback: (payload) async {
            if (payload.newRecord.isNotEmpty) {
              await _mergeExpense(Map<String, dynamic>.from(payload.newRecord));
            }
          },
        )
        .subscribe();
  }

  Future<void> _mergeCategory(Map<String, dynamic> r) async {
    final id = r['id'] as String;
    final remoteUpdated = DateTime.parse(r['updated_at'] as String).toUtc();
    final local = await (db.select(db.categories)..where((c) => c.id.equals(id)))
        .getSingleOrNull();
    if (local != null && local.updatedAt.toUtc().isAfter(remoteUpdated)) return;

    await db.into(db.categories).insertOnConflictUpdate(
          CategoriesCompanion.insert(
            id: id,
            workspaceId: r['workspace_id'] as String,
            name: r['name'] as String,
            sortOrder: Value((r['sort_order'] as num?)?.toInt() ?? 0),
            isDeleted: Value((r['is_deleted'] as bool?) ?? false),
            updatedAt: remoteUpdated,
            syncStatus: const Value(SyncStatus.synced),
          ),
        );
  }

  Future<void> _mergeProduct(Map<String, dynamic> r) async {
    final id = r['id'] as String;
    final remoteUpdated = DateTime.parse(r['updated_at'] as String).toUtc();
    final remoteArchived = (r['is_archived'] as bool?) ?? false;
    final local = await (db.select(db.products)..where((p) => p.id.equals(id)))
        .getSingleOrNull();

    // Last-write-wins, and archived state stays sticky over stale unarchived edits.
    if (local != null &&
        local.updatedAt.toUtc().isAfter(remoteUpdated) &&
        !remoteArchived) {
      return;
    }

    final remoteImageUrl = r['remote_image_url'] as String?;
    String? localImg = local?.localImagePath;
    String? localThumb = local?.localThumbPath;

    if (remoteImageUrl != null &&
        remoteImageUrl.isNotEmpty &&
        (local == null ||
            local.remoteImageUrl != remoteImageUrl ||
            localImg == null ||
            !File(localImg).existsSync())) {
      try {
        final resp = await http.get(Uri.parse(remoteImageUrl));
        if (resp.statusCode == 200) {
          localImg = await imageStorage.saveDownloadedImage(id, resp.bodyBytes);
          localThumb = localImg;
        }
      } catch (_) {
        // Retry lazily on next pull.
      }
    }

    await db.into(db.products).insertOnConflictUpdate(
          ProductsCompanion.insert(
            id: id,
            workspaceId: r['workspace_id'] as String,
            categoryId: Value(r['category_id'] as String?),
            sku: Value((r['sku'] as String?) ?? ''),
            name: r['name'] as String,
            notes: Value((r['notes'] as String?) ?? ''),
            localImagePath: Value(localImg),
            localThumbPath: Value(localThumb),
            remoteImageUrl: Value(remoteImageUrl),
            unitLabel: Value((r['unit_label'] as String?) ?? 'pcs'),
            processingCostPaisa:
                Value((r['processing_cost_paisa'] as num?)?.toInt() ?? 0),
            sellingPricePaisa:
                Value((r['selling_price_paisa'] as num?)?.toInt() ?? 0),
            cachedStock: Value(local?.cachedStock ?? 0),
            lowStockThreshold:
                Value((r['low_stock_threshold'] as num?)?.toInt() ?? 5),
            isActive: Value((r['is_active'] as bool?) ?? true),
            isArchived: Value(remoteArchived || (local?.isArchived ?? false)),
            createdAt: DateTime.parse(r['created_at'] as String).toUtc(),
            updatedAt: remoteUpdated,
            syncStatus: const Value(SyncStatus.synced),
          ),
        );
  }

  Future<void> _mergeMovement(Map<String, dynamic> r) async {
    final id = r['id'] as String;
    await db.into(db.stockMovements).insertOnConflictUpdate(
          StockMovementsCompanion.insert(
            id: id,
            workspaceId: r['workspace_id'] as String,
            productId: r['product_id'] as String,
            userId: r['user_id'] as String,
            userName: (r['user_name'] as String?) ?? 'Teammate',
            businessDate: r['business_date'] as String,
            type: r['type'] as String,
            qtyDelta: (r['qty_delta'] as num).toInt(),
            unitCostSnapshotPaisa:
                (r['unit_cost_snapshot_paisa'] as num?)?.toInt() ?? 0,
            referenceSaleId: Value(r['reference_sale_id'] as String?),
            note: Value((r['note'] as String?) ?? ''),
            syncStatus: const Value(SyncStatus.synced),
            createdAt: DateTime.parse(r['created_at'] as String).toUtc(),
          ),
        );
  }

  Future<void> _mergeSale(Map<String, dynamic> r) async {
    final id = r['id'] as String;
    final remoteUpdated = DateTime.parse(r['updated_at'] as String).toUtc();
    final local = await (db.select(db.sales)..where((s) => s.id.equals(id)))
        .getSingleOrNull();
    if (local != null && local.updatedAt.toUtc().isAfter(remoteUpdated)) return;

    await db.into(db.sales).insertOnConflictUpdate(
          SalesCompanion.insert(
            id: id,
            workspaceId: r['workspace_id'] as String,
            userId: r['user_id'] as String,
            userName: (r['user_name'] as String?) ?? 'Teammate',
            businessDate: r['business_date'] as String,
            subtotalPaisa: (r['subtotal_paisa'] as num).toInt(),
            discountPaisa: Value((r['discount_paisa'] as num?)?.toInt() ?? 0),
            netTotalPaisa: (r['net_total_paisa'] as num).toInt(),
            status: Value((r['status'] as String?) ?? SaleStatus.completed),
            note: Value((r['note'] as String?) ?? ''),
            syncStatus: const Value(SyncStatus.synced),
            createdAt: DateTime.parse(r['created_at'] as String).toUtc(),
            updatedAt: remoteUpdated,
          ),
        );
  }

  Future<void> _mergeSaleItem(Map<String, dynamic> r) async {
    await db.into(db.saleItems).insertOnConflictUpdate(
          SaleItemsCompanion.insert(
            id: r['id'] as String,
            workspaceId: r['workspace_id'] as String,
            saleId: r['sale_id'] as String,
            productId: r['product_id'] as String,
            productNameSnapshot: (r['product_name_snapshot'] as String?) ?? '',
            unitLabelSnapshot: (r['unit_label_snapshot'] as String?) ?? 'pcs',
            quantity: (r['quantity'] as num).toInt(),
            unitCostSnapshotPaisa:
                (r['unit_cost_snapshot_paisa'] as num).toInt(),
            unitPriceSnapshotPaisa:
                (r['unit_price_snapshot_paisa'] as num).toInt(),
            lineTotalPaisa: (r['line_total_paisa'] as num).toInt(),
          ),
        );
  }

  Future<void> _mergeExpense(Map<String, dynamic> r) async {
    final id = r['id'] as String;
    final remoteUpdated = DateTime.parse(r['updated_at'] as String).toUtc();
    final local = await (db.select(db.expenses)..where((e) => e.id.equals(id)))
        .getSingleOrNull();
    if (local != null && local.updatedAt.toUtc().isAfter(remoteUpdated)) return;

    await db.into(db.expenses).insertOnConflictUpdate(
          ExpensesCompanion.insert(
            id: id,
            workspaceId: r['workspace_id'] as String,
            userId: r['user_id'] as String,
            userName: (r['user_name'] as String?) ?? 'Teammate',
            businessDate: r['business_date'] as String,
            category: r['category'] as String,
            title: r['title'] as String,
            amountPaisa: (r['amount_paisa'] as num).toInt(),
            note: Value((r['note'] as String?) ?? ''),
            isDeleted: Value((r['is_deleted'] as bool?) ?? false),
            syncStatus: const Value(SyncStatus.synced),
            createdAt: DateTime.parse(r['created_at'] as String).toUtc(),
            updatedAt: remoteUpdated,
          ),
        );
  }

  @override
  void dispose() {
    _flushTimer?.cancel();
    _connSub?.cancel();
    _outboxSub?.cancel();
    _channel?.unsubscribe();
    super.dispose();
  }
}
