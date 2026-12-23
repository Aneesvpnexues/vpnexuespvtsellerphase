import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/order_store.dart';
import 'package:seller_app/data/wallet_store.dart';
import 'package:seller_app/screens/profile_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Order order(String id, DateTime createdAt) => Order(
    id: id.hashCode,
    orderId: id,
    buyerId: 'buyer-$id',
    sellerId: 'seller-1',
    totalAmount: 100,
    deliveryCharges: 0,
    status: OrderStatus.delivered,
    pickupType: PickupType.buyerPickup,
    createdAt: createdAt,
    items: <OrderItem>[
      OrderItem(
        id: 1,
        orderId: id.hashCode,
        productId: 1,
        quantity: 1,
        unit: 'kg',
        rate: 100,
        totalPrice: 100,
        productName: 'Tomatoes',
      ),
    ],
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await OrderStore.instance.clear();
    WalletStore.instance.reset();
    WalletStore.instance.period = WalletPeriod.month;
  });

  testWidgets('profile tabs slide to their own section', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 917));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(const MaterialApp(home: ProfileScreen()));
    // The balance card runs a repeating chart pulse, so settle on a fixed
    // duration instead of waiting for every animation to stop.
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Personal Details'), findsOneWidget);

    await tester.tap(find.text('Business'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Wallet & Transactions'), findsOneWidget);

    await tester.tap(find.text('App'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Settings'), findsOneWidget);

    // Drain the balance card's one-shot entrance timers.
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('profile Orders stat follows the shared reporting period', (
    tester,
  ) async {
    final DateTime now = DateTime.now();
    await OrderStore.instance.setOrders(<Order>[
      order('#PROFILE-TODAY', now),
      order('#PROFILE-EARLIER', now.subtract(const Duration(days: 7))),
    ]);

    await tester.binding.setSurfaceSize(const Size(412, 917));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: ProfileScreen()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));

    expect(
      OrderStore.instance.dashboardCountsForPeriod(WalletPeriod.month).complete,
      2,
    );
    expect(
      OrderStore.instance.dashboardCountsForPeriod(WalletPeriod.today).complete,
      1,
    );

    // Drain the balance card one-shot timers.
    await tester.pump(const Duration(seconds: 2));
  });
}