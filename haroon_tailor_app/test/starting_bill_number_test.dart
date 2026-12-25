import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:haroon_tailor_app/screens/orders_screen.dart';
import 'package:haroon_tailor_app/services/local_storage_service.dart';
import 'package:haroon_tailor_app/services/karigar_service.dart';
import 'package:haroon_tailor_app/services/api_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalStorageService.clearAll();
  });

  test('Default starting bill number starts at 1 when no orders exist', () async {
    final nextBill = await LocalStorageService.getNextBillNumber();
    expect(nextBill, equals('Bill-000001'));
  });

  test('Setting custom starting bill number to 1001 generates Bill-001001', () async {
    await LocalStorageService.saveCustomStartingBillNumber(1001);
    final saved = await LocalStorageService.getCustomStartingBillNumber();
    expect(saved, equals(1001));

    final nextBill = await LocalStorageService.getNextBillNumber();
    expect(nextBill, equals('Bill-001001'));
  });

  test('Orders created advance the bill number sequentially from custom starting number', () async {
    await LocalStorageService.saveCustomStartingBillNumber(500);

    // Create first order
    final order1 = await LocalStorageService.saveOrderOffline({
      'customer_name': 'Test Customer',
      'items': [],
      'total_amount': 1000.0,
    });
    expect(order1['order_number'], equals('Bill-000500'));

    // Check next bill number preview
    final nextBill2 = await LocalStorageService.getNextBillNumber();
    expect(nextBill2, equals('Bill-000501'));

    // Create second order
    final order2 = await LocalStorageService.saveOrderOffline({
      'customer_name': 'Second Customer',
      'items': [],
      'total_amount': 500.0,
    });
    expect(order2['order_number'], equals('Bill-000501'));

    // Check next bill number preview
    final nextBill3 = await LocalStorageService.getNextBillNumber();
    expect(nextBill3, equals('Bill-000502'));
  });

  test('Resetting custom starting bill number restores standard max+1 numbering', () async {
    await LocalStorageService.saveCustomStartingBillNumber(100);
    await LocalStorageService.saveOrderOffline({
      'customer_name': 'Test',
      'items': [],
    });

    // Reset starting bill number to null
    await LocalStorageService.saveCustomStartingBillNumber(null);
    final saved = await LocalStorageService.getCustomStartingBillNumber();
    expect(saved, isNull);

    // Next bill should naturally be Bill-000101 (max 100 + 1)
    final nextBill = await LocalStorageService.getNextBillNumber();
    expect(nextBill, equals('Bill-000101'));
  });

  test('Thermal paper size defaults to 80mm and can be toggled', () async {
    // Default should be 80mm
    final defaultSize = await LocalStorageService.getThermalPaperSize();
    expect(defaultSize, equals('80mm'));

    // Change to 58mm
    await LocalStorageService.saveThermalPaperSize('58mm');
    final updated = await LocalStorageService.getThermalPaperSize();
    expect(updated, equals('58mm'));

    // Switch back to 80mm
    await LocalStorageService.saveThermalPaperSize('80mm');
    final restored = await LocalStorageService.getThermalPaperSize();
    expect(restored, equals('80mm'));
  });

  test('Large collections (orders, customers) do not pollute SharedPreferences', () async {
    final prefs = await SharedPreferences.getInstance();

    await LocalStorageService.saveOrders([
      {'id': 1, 'order_number': 'Bill-000001', 'total_amount': 500}
    ]);
    await LocalStorageService.saveCustomers([
      {'id': 1, 'name': 'Haroon Customer', 'mobile': '9881432195'}
    ]);

    // SharedPreferences should NOT contain the massive cache keys
    expect(prefs.containsKey('ht_cache_orders'), isFalse);
    expect(prefs.containsKey('ht_cache_customers'), isFalse);

    // But data is still fully accessible via LocalStorageService
    final orders = await LocalStorageService.getCachedOrders();
    expect(orders, isNotNull);
    expect(orders!.length, equals(1));
    expect(orders[0]['order_number'], equals('Bill-000001'));

    final customers = await LocalStorageService.getCachedCustomers();
    expect(customers, isNotNull);
    expect(customers!.length, equals(1));
    expect(customers[0]['name'], equals('Haroon Customer'));
  });

  test('Custom clothing rates are saved and loaded correctly', () async {
    final defaultRates = await LocalStorageService.getDefaultRates();
    expect(defaultRates['Shirt'], equals(400.0));
    expect(defaultRates['Pant'], equals(500.0));

    // Update rates in settings
    final updated = Map<String, double>.from(defaultRates);
    updated['Shirt'] = 350.0;
    updated['Pant'] = 450.0;
    updated['Sadri'] = 900.0;
    await LocalStorageService.saveDefaultRates(updated);

    final reloaded = await LocalStorageService.getDefaultRates();
    expect(reloaded['Shirt'], equals(350.0));
    expect(reloaded['Pant'], equals(450.0));
    expect(reloaded['Sadri'], equals(900.0));
  });

  test('Cutting Complete flag toggles is_cut without changing order status', () async {
    final order = await LocalStorageService.saveOrderOffline({
      'customer_name': 'Cutting Test Customer',
      'items': [],
      'total_amount': 800.0,
    });
    final int orderId = order['id'] as int;
    expect(order['is_cut'], isNot(true));

    await LocalStorageService.updateOrderCuttingOffline(orderId: orderId, isCut: true);
    final ordersAfterCut = await LocalStorageService.getCachedOrders();
    expect(ordersAfterCut, isNotNull);
    final cutOrder = ordersAfterCut!.firstWhere((o) => o['id'] == orderId);
    expect(cutOrder['is_cut'], isTrue);
    expect(cutOrder['cut_at'], isNotNull);
    expect(cutOrder['status'], equals('NEW'));

    await LocalStorageService.updateOrderCuttingOffline(orderId: orderId, isCut: false);
    final ordersAfterUndo = await LocalStorageService.getCachedOrders();
    final undoOrder = ordersAfterUndo!.firstWhere((o) => o['id'] == orderId);
    expect(undoOrder['is_cut'], isFalse);
    expect(undoOrder['cut_at'], isNull);
    expect(undoOrder['cut_by'], isNull);
    expect(undoOrder['status'], equals('NEW'));
  });

  test('Cutting workers list can be added, loaded, and removed', () async {
    expect(await LocalStorageService.getCuttingWorkers(), isEmpty);

    await LocalStorageService.addCuttingWorker('Imran');
    await LocalStorageService.addCuttingWorker('Raju');
    final duplicate = await LocalStorageService.addCuttingWorker('imran');
    expect(duplicate, isFalse);

    final list = await LocalStorageService.getCuttingWorkers();
    expect(list, equals(['Imran', 'Raju']));

    await LocalStorageService.removeCuttingWorker('Imran');
    expect(await LocalStorageService.getCuttingWorkers(), equals(['Raju']));
  });

  test('updateOrderCuttingOffline stores cut_by worker name', () async {
    final order = await LocalStorageService.saveOrderOffline({
      'customer_name': 'Worker Test Customer',
      'items': [],
      'total_amount': 500.0,
    });
    final int orderId = order['id'] as int;

    await LocalStorageService.updateOrderCuttingOffline(
      orderId: orderId,
      isCut: true,
      cutBy: 'Imran',
    );
    final orders = await LocalStorageService.getCachedOrders();
    final updated = orders!.firstWhere((o) => o['id'] == orderId);
    expect(updated['is_cut'], isTrue);
    expect(updated['cut_by'], equals('Imran'));
  });

  test('Editing customer name propagates to existing orders', () async {
    final cust = await LocalStorageService.saveCustomerOffline(
      name: 'Old Name',
      mobile: '9876543210',
    );
    final custId = cust['id'] as int;

    final order = await LocalStorageService.saveOrderOffline({
      'customer_id': custId,
      'customer_name': 'Old Name',
      'customer_mobile': '9876543210',
      'items': [],
      'total_amount': 400.0,
    });
    final int orderId = order['id'] as int;

    await LocalStorageService.saveCustomerOffline(
      id: custId,
      name: 'New Corrected Name',
      mobile: '9876543210',
    );

    final orders = await LocalStorageService.getCachedOrders();
    final updatedOrder = orders!.firstWhere((o) => o['id'] == orderId);
    expect(updatedOrder['customer_name'], equals('New Corrected Name'));
  });

  test('KarigarService common rates, default garment, advance & monthly carry-forward', () async {
    // 1. Common rates by role (Cutting vs Stitching)
    final rates = await KarigarService.getCommonRates();
    rates['Cutting']!['Shirt'] = 35.0;
    rates['Stitching']!['Shirt'] = 130.0;
    rates['Stitching']!['Pant'] = 175.0;
    await KarigarService.saveCommonRates(rates);

    expect(KarigarService.lookupRate(rates, 'Cutting', 'Shirt'), equals(35.0));
    expect(KarigarService.lookupRate(rates, 'Stitching', 'Shirt'), equals(130.0));
    expect(KarigarService.lookupRate(rates, 'Stitching', 'Pant'), equals(175.0));

    // 2. Worker with default garment (runtime override supported)
    final worker = await KarigarService.saveWorker(
      name: 'Imran Master',
      role: 'Stitching',
      defaultGarment: 'Shirt',
    );
    final int wid = worker['id'] as int;
    expect(worker['default_garment'], equals('Shirt'));

    // Nov 2026: Earned 3 * 130 = 390, Advance paid = 1000 => Closing net = -610 (Adv baki 610)
    await KarigarService.saveEntry(
      workerId: wid,
      date: '2026-11-15',
      workType: 'Stitching',
      garment: 'Shirt',
      quantity: 3,
      rate: 130.0,
      advance: 1000.0,
    );

    final novStmt = await KarigarService.computeMonthlyStatement(workerId: wid, year: 2026, month: 11);
    expect(novStmt.openingNet, equals(0.0));
    expect(novStmt.monthEarned, equals(390.0));
    expect(novStmt.monthAdvance, equals(1000.0));
    expect(novStmt.closingNet, equals(-610.0));

    // Dec 2026: Runtime override worker stitches Pant (5 * 175 = 875), Advance = 100
    // Opening = -610, Closing = -610 + 875 - 100 = +165 payable
    await KarigarService.saveEntry(
      workerId: wid,
      date: '2026-12-10',
      workType: 'Stitching',
      garment: 'Pant',
      quantity: 5,
      rate: 175.0,
      advance: 100.0,
    );

    final decStmt = await KarigarService.computeMonthlyStatement(workerId: wid, year: 2026, month: 12);
    expect(decStmt.openingNet, equals(-610.0));
    expect(decStmt.monthPieces, equals(5));
    expect(decStmt.monthEarned, equals(875.0));
    expect(decStmt.monthAdvance, equals(100.0));
    expect(decStmt.closingNet, equals(165.0));
    expect(decStmt.entries.length, equals(1));
    expect(decStmt.entries.first['running_balance'], equals(165.0));
  });

  test('Unified getCuttingWorkerNames returns only Cutting workers and migrates legacy Settings list', () async {
    await LocalStorageService.addCuttingWorker('Legacy Cutter');
    await KarigarService.saveWorker(name: 'Imran Stitcher', role: 'Stitching', defaultGarment: 'Shirt');
    await KarigarService.saveWorker(name: 'Raju Cutter', role: 'Cutting', defaultGarment: 'Pant');

    final names = await KarigarService.getCuttingWorkerNames();
    expect(names, containsAll(['Raju Cutter', 'Legacy Cutter']));
    expect(names, isNot(contains('Imran Stitcher')));
    // Legacy list is cleaned after migration
    expect(await LocalStorageService.getCuttingWorkers(), isEmpty);
  });

  test('Daily wage worker attendance, extra charges with reason, and daily status tracking', () async {
    final dailyWorker = await KarigarService.saveWorker(
      name: 'Salim Helper',
      role: 'Daily',
      dailyRate: 500.0,
    );
    final int dwId = dailyWorker['id'] as int;
    expect(dailyWorker['daily_rate'], equals(500.0));

    final pendingWorker = await KarigarService.saveWorker(
      name: 'Akram Master',
      role: 'Stitching',
      defaultGarment: 'Shirt',
    );
    final int pwId = pendingWorker['id'] as int;

    // Half Day (0.5 * 500 = 250) + Extra Charges 100 (Overtime) - Advance 50 => Net = 300
    await KarigarService.saveEntry(
      workerId: dwId,
      date: '2026-12-22',
      workType: 'Daily',
      rate: 500.0,
      attendance: 'Half Day',
      dayUnits: 0.5,
      extraCharges: 100.0,
      extraChargesReason: 'Overtime',
      advance: 50.0,
    );

    final stmt = await KarigarService.computeMonthlyStatement(workerId: dwId, year: 2026, month: 12);
    expect(stmt.monthEarned, equals(350.0));
    expect(stmt.monthAdvance, equals(50.0));
    expect(stmt.closingNet, equals(300.0));
    expect(stmt.entries.first['extra_charges'], equals(100.0));
    expect(stmt.entries.first['extra_charges_reason'], equals('Overtime'));
    expect(stmt.entries.first['attendance'], equals('Half Day'));

    // Daily status tracking check for 2026-12-22: dwId Done, pwId Pending
    final statusMap = await KarigarService.computeDailyStatusMap('2026-12-22');
    expect(statusMap.containsKey(dwId), isTrue);
    expect(statusMap[dwId]!['earned'], equals(350.0));
    expect(statusMap.containsKey(pwId), isFalse);
  });

  test('Recent activity timestamps put latest completed order at top of deliveries and support bulk deliver', () async {
    final o1 = await LocalStorageService.saveOrderOffline({
      'order_number': 'Bill-000010',
      'customer_name': 'First',
      'total_amount': 500.0,
      'items': [],
    });
    final o2 = await LocalStorageService.saveOrderOffline({
      'order_number': 'Bill-000011',
      'customer_name': 'Second',
      'total_amount': 600.0,
      'items': [],
    });
    final id1 = o1['id'] as int;
    final id2 = o2['id'] as int;

    // Mark o2 complete first, then o1 complete later -> o1 must be at top of deliveries!
    await LocalStorageService.updateOrderStatusOffline(orderId: id2, status: 'STITCHING_COMPLETE');
    await Future.delayed(const Duration(milliseconds: 20));
    await LocalStorageService.updateOrderStatusOffline(orderId: id1, status: 'STITCHING_COMPLETE');

    await LocalStorageService.setOfflineMode(true);
    // Cached deliveries in memory must ALREADY reflect id1 at index 0 immediately after updateOrderStatusOffline!
    final instantCached = await LocalStorageService.getCachedDeliveries();
    expect(instantCached, isNotNull);
    expect((instantCached!['deliveries'] as List).first['id'], equals(id1));

    final deliveriesData = await ApiService.getDeliveriesDashboard();
    final list = deliveriesData['deliveries'] as List;
    expect(list.first['id'], equals(id1));
    expect(list.first['completed_at'], isNotNull);

    // Bulk mark both as DELIVERED
    await LocalStorageService.updateOrderStatusOffline(orderId: id1, status: 'DELIVERED');
    await LocalStorageService.updateOrderStatusOffline(orderId: id2, status: 'DELIVERED');

    final orders = await LocalStorageService.getCachedOrders();
    for (final o in orders!) {
      if (o['id'] == id1 || o['id'] == id2) {
        expect(o['status'], equals('DELIVERED'));
        expect(o['delivered_at'], isNotNull);
      }
    }
    final afterBulkCached = await LocalStorageService.getCachedDeliveries();
    final remainingIds = (afterBulkCached?['deliveries'] as List? ?? []).map((e) => e['id']).toList();
    expect(remainingIds, isNot(contains(id1)));
    expect(remainingIds, isNot(contains(id2)));
  });

  test('Orders with overlapping numeric id vs bill digits are never falsely deleted', () async {
    await LocalStorageService.setOfflineMode(true);
    await LocalStorageService.saveOrders([
      {
        'id': 5,
        'order_number': 'Bill-000123',
        'customer_name': 'Order 123',
        'status': 'NEW',
        'total_amount': 700.0,
        'advance_amount': 0.0,
        'remaining_amount': 700.0,
        'items': [],
      },
      {
        'id': 123,
        'order_number': 'Bill-000005',
        'customer_name': 'Order 5',
        'status': 'NEW',
        'total_amount': 400.0,
        'advance_amount': 0.0,
        'remaining_amount': 400.0,
        'items': [],
      },
    ]);

    await LocalStorageService.createPaymentOffline(
      orderId: 5,
      orderNumber: 'Bill-000123',
      amount: 700.0,
    );
    await LocalStorageService.updateOrderStatusOffline(
      orderId: 5,
      orderNumber: 'Bill-000123',
      status: 'DELIVERED',
    );

    final cached = await LocalStorageService.getCachedOrders();
    expect(cached!.length, equals(2));
    final bill123 = cached.firstWhere((o) => o['order_number'] == 'Bill-000123');
    final bill5 = cached.firstWhere((o) => o['order_number'] == 'Bill-000005');
    expect(bill123['status'], equals('DELIVERED'));
    expect(bill123['remaining_amount'], equals(0.0));
    expect(bill5['status'], equals('NEW'));
    expect(bill5['remaining_amount'], equals(400.0));
  });

  testWidgets('OrdersScreen renders Scrollbar and supports direct multi-select bulk deliver & full paid', (tester) async {
    late int id1;
    late int id2;
    await tester.runAsync(() async {
      await LocalStorageService.setOfflineMode(true);
      await LocalStorageService.saveCustomers([
        {'id': 42, 'name': 'Aman Khan', 'mobile': '9876543210'},
      ]);
      final o1 = await LocalStorageService.saveOrderOffline({
        'order_number': 'Bill-000101',
        'customer_id': 42,
        'customer_name': 'Aman Khan',
        'customer_mobile': '9876543210',
        'total_amount': 500.0,
        'advance_amount': 300.0,
        'remaining_amount': 200.0,
        'items': [],
      });
      final o2 = await LocalStorageService.saveOrderOffline({
        'order_number': 'Bill-000102',
        'customer_name': 'Bilal Shaikh',
        'total_amount': 800.0,
        'remaining_amount': 0.0,
        'items': [],
      });
      id1 = o1['id'] as int;
      id2 = o2['id'] as int;
    });

    int statusCallbackCount = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: OrdersScreen(
          initialStatus: 'INCOMPLETE',
          onOrderStatusChanged: () => statusCallbackCount++,
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(Scrollbar), findsOneWidget);
    expect(find.text('Select'), findsOneWidget);
    expect(find.text('Bill-000101'), findsOneWidget);
    expect(find.text('Bill-000102'), findsOneWidget);

    await tester.tap(find.text('Select'));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Select All'), findsOneWidget);
    await tester.tap(find.text('Bill-000101'));
    await tester.tap(find.text('Bill-000102'));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Deliver Selected (2)'), findsOneWidget);
    await tester.tap(find.text('Deliver Selected (2)'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('2 Orders Deliver?'), findsOneWidget);
    await tester.tap(find.text('Yes, Deliver & Paid'));
    for (int i = 0; i < 40 && statusCallbackCount == 0; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    }
    await tester.pump(const Duration(milliseconds: 300));

    expect(statusCallbackCount, greaterThanOrEqualTo(1));
    // Switched to Delivered list automatically and displays both orders as DELIVERED & Paid!
    expect(find.text('Bill-000101'), findsOneWidget);
    expect(find.text('Bill-000102'), findsOneWidget);
    expect(find.text('DELIVERED'), findsNWidgets(2));
    expect(find.text('Paid'), findsNWidgets(2));

    final cachedOrders = await tester.runAsync(() => LocalStorageService.getCachedOrders());
    final mapById = {for (final o in cachedOrders!) o['id']: o};
    expect(mapById[id1]?['status'], equals('DELIVERED'));
    expect(mapById[id1]?['remaining_amount'], equals(0.0));
    expect(mapById[id1]?['advance_amount'], equals(500.0));
    expect(mapById[id2]?['status'], equals('DELIVERED'));

    final custHistory = await tester.runAsync(() => LocalStorageService.computeCustomerDetailsOffline(42));
    final histOrders = custHistory?['orders'] as List;
    expect(histOrders.any((o) => o['order_number'] == 'Bill-000101' && o['status'] == 'DELIVERED' && (o['remaining_amount'] as num) == 0), isTrue);
  });
}

