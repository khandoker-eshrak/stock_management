import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:paprys_kitchen/core/constants.dart';
import 'package:paprys_kitchen/data/database/app_database.dart';
import 'package:paprys_kitchen/data/models/kitchen_models.dart';
import 'package:paprys_kitchen/data/repositories/kitchen_repository.dart';
import 'package:paprys_kitchen/data/services/image_storage_service.dart';
import 'package:paprys_kitchen/data/services/prefs_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late AppDatabase db;
  late PrefsService prefs;
  late KitchenRepository repo;
  const testDay = '2026-12-25';

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await PrefsService.load();
    db = AppDatabase(NativeDatabase.memory());
    repo = KitchenRepository(
      db: db,
      prefs: prefs,
      imageStorage: ImageStorageService(),
    );
    await repo.setupLocalWorkspace(
      workspaceName: "Papry's Kitchen",
      displayName: 'Papry',
    );
  });

  tearDown(() async {
    await db.close();
  });

  test('cost & price snapshots protect historical profit after edits', () async {
    final momo = await repo.createProduct(
      const ProductDraft(
        name: 'Chicken Momo',
        unitLabel: 'box',
        processingCostPaisa: 8000, // ৳80
        sellingPricePaisa: 16000, // ৳160
        initialStock: 20,
      ),
      businessDate: testDay,
    );

    await repo.recordSale(
      lines: [CartLine(product: momo, quantity: 3)],
      businessDate: testDay,
    );

    // Edit price & cost later (should NOT affect earlier sale profit!)
    final updatedMomo = await repo.updateProduct(
      momo,
      const ProductDraft(
        name: 'Chicken Momo',
        unitLabel: 'box',
        processingCostPaisa: 11000, // ৳110
        sellingPricePaisa: 20000, // ৳200
        initialStock: 20,
      ),
    );

    await repo.recordSale(
      lines: [CartLine(product: updatedMomo, quantity: 2)],
      businessDate: testDay,
    );

    final report = await repo.getDailyProfitReport(testDay);
    // Sale 1: 3 * 160 = 480 rev, 3 * 80 = 240 cost
    // Sale 2: 2 * 200 = 400 rev, 2 * 110 = 220 cost
    expect(report.itemsSold, 5);
    expect(report.netSalesPaisa, 88000);
    expect(report.cogsPaisa, 46000);
    expect(report.grossProfitPaisa, 42000);
    expect(report.netDailyProfitPaisa, 42000);
  });

  test('discounts reconcile exactly across product rows + expenses deduct', () async {
    final p1 = await repo.createProduct(
      const ProductDraft(
        name: 'Beef Tehari',
        processingCostPaisa: 15000,
        sellingPricePaisa: 25000,
        initialStock: 10,
      ),
      businessDate: testDay,
    );
    final p2 = await repo.createProduct(
      const ProductDraft(
        name: 'Cold Coffee',
        processingCostPaisa: 4000,
        sellingPricePaisa: 10000,
        initialStock: 10,
      ),
      businessDate: testDay,
    );

    await repo.recordSale(
      lines: [
        CartLine(product: p1, quantity: 2), // 500
        CartLine(product: p2, quantity: 1), // 100
      ],
      discountPaisa: 5000, // ৳50 off
      businessDate: testDay,
    );

    await repo.addExpense(
      businessDate: testDay,
      category: 'Stall Rent',
      title: 'Day 1 booth share',
      amountPaisa: 10000, // ৳100
    );

    final report = await repo.getDailyProfitReport(testDay);
    expect(report.grossSalesPaisa, 60000);
    expect(report.discountsPaisa, 5000);
    expect(report.netSalesPaisa, 55000);
    expect(report.cogsPaisa, 34000); // 2*150 + 1*40
    expect(report.grossProfitPaisa, 21000);
    expect(report.expensesPaisa, 10000);
    expect(report.netDailyProfitPaisa, 11000); // ৳110

    final sumProductNet =
        report.productRows.fold<int>(0, (s, r) => s + r.netRevenuePaisa);
    expect(sumProductNet, report.netSalesPaisa);
  });

  test('voiding sale restores stock cleanly via movement ledger', () async {
    final brownie = await repo.createProduct(
      const ProductDraft(
        name: 'Brownie',
        processingCostPaisa: 6000,
        sellingPricePaisa: 12000,
        initialStock: 15,
      ),
      businessDate: testDay,
    );

    final sale = await repo.recordSale(
      lines: [CartLine(product: brownie, quantity: 4)],
      businessDate: testDay,
    );
    expect(await repo.recomputeCachedStock(brownie.id), 11);

    await repo.voidSale(sale.sale.id);
    expect(await repo.recomputeCachedStock(brownie.id), 15);

    final report = await repo.getDailyProfitReport(testDay);
    expect(report.salesCount, 0);
    expect(report.netSalesPaisa, 0);
  });

  test('reconciliation unlogged sale adjusts stock AND daily profit', () async {
    final jar = await repo.createProduct(
      const ProductDraft(
        name: 'Mango Pickle',
        unitLabel: 'jar',
        processingCostPaisa: 12000,
        sellingPricePaisa: 25000,
        initialStock: 10,
      ),
      businessDate: testDay,
    );

    // Physical count shows only 8 jars left (expected 10 -> variance -2)
    await repo.applyReconciliation(
      product: jar,
      actualCounted: 8,
      resolution: VarianceResolution.unloggedSale,
      businessDate: testDay,
    );

    expect(await repo.recomputeCachedStock(jar.id), 8);
    final report = await repo.getDailyProfitReport(testDay);
    expect(report.itemsSold, 2);
    expect(report.netSalesPaisa, 50000);
    expect(report.cogsPaisa, 24000);
    expect(report.netDailyProfitPaisa, 26000);
  });

  test('unused products hard-delete; sold products soft-archive', () async {
    final unused = await repo.createProduct(
      const ProductDraft(
        name: 'Temp Item',
        processingCostPaisa: 1000,
        sellingPricePaisa: 2000,
        initialStock: 5,
      ),
      businessDate: testDay,
    );
    final sold = await repo.createProduct(
      const ProductDraft(
        name: 'Sold Item',
        processingCostPaisa: 1000,
        sellingPricePaisa: 2000,
        initialStock: 5,
      ),
      businessDate: testDay,
    );
    await repo.recordSale(
      lines: [CartLine(product: sold, quantity: 1)],
      businessDate: testDay,
    );

    final delUnused = await repo.deleteOrArchiveProduct(unused);
    expect(delUnused.permanentlyDeleted, isTrue);

    final delSold = await repo.deleteOrArchiveProduct(sold);
    expect(delSold.archived, isTrue);

    // Historical profit remains intact for archived item!
    final report = await repo.getDailyProfitReport(testDay);
    expect(report.netSalesPaisa, 2000);
  });
}
