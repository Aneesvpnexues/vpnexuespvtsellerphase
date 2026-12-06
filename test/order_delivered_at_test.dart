import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fixtures/demo_orders.dart';

import 'package:seller_app/data/order_store.dart';
import 'package:seller_app/data/seller_order_repository.dart';
import 'package:seller_app/data/supabase_order_api.dart';
import 'package:seller_app/screens/order_details_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// BUG-002: once an order becomes Delivered, Order Details must show when
/// that status change happened — not the original order date.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const String deliveryStorageKey = 'seller_order_delivery_times_v1';
  final DateTime createdAt = DateTime(2024, 3, 12, 4, 20);

  Order makeOrder(OrderStatus status, {DateTime? deliveredAt}) => Order(
    id: 42,
    orderId: '#NX9001',
    buyerId: 'buyer-1',
    sellerId: 'seller-1',
    totalAmount: 100,
    deliveryCharges: 0,
    status: status,
    pickupType: PickupType.buyerPickup,
    createdAt: createdAt,
    updatedAt: createdAt,
    deliveredAt: deliveredAt,
    buyerName: 'Akash Stores',
    items: <OrderItem>[
      OrderItem(
        id: 1,
        orderId: 42,
        productId: 1,
        quantity: 2,
        unit: 'kg',
        rate: 50,
        totalPrice: 100,
        productName: 'Fresh Tomatoes',
      ),
    ],
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await OrderStore.instance.clear();
  });

  Future<void> pumpDetails(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    // A fresh key forces a new Navigator, so a previous Back-to-orders
    // route cannot stay on screen when the test reopens Order Details.
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        home: const OrderDetailsScreen(orderId: '#NX9001'),
      ),
    );
    await tester.pumpAndSettle();
  }

  test('delivered_at is parsed from the API row and survives copyWith', () {
    const String iso = '2026-11-30T10:15:00Z';
    final Order parsed = Order.fromJson(<String, dynamic>{
      'id': 42,
      'order_id': '#NX9001',
      'status': 'delivered',
      'created_at': '2024-03-12T04:20:00Z',
      'delivered_at': iso,
    });

    expect(parsed.deliveredAt, DateTime.parse(iso));
    expect(
      parsed.copyWith(status: OrderStatus.delivered).deliveredAt,
      DateTime.parse(iso),
    );
    expect(
      Order.fromJson(<String, dynamic>{'status': 'delivered'}).deliveredAt,
      isNull,
    );
  });

  test('live UUID ids parse without breaking the orders response', () {
    const String uuid = 'a8a7c439-51a8-4613-80f4-6f67a0c2e7ce';
    final Order parsed = Order.fromJson(<String, dynamic>{
      'id': uuid,
      'order_id': '#ONa8a7c4',
      'status': 'delivered',
      'order_items': <Object>[
        <String, dynamic>{
          'id': uuid,
          'order_id': uuid,
          'product_id': uuid,
          'product_name': 'Fresh Tomato',
        },
      ],
    });

    expect(parsed.id, 0);
    expect(parsed.orderId, '#ONa8a7c4');
    expect(parsed.items, hasLength(1));
    expect(parsed.items.single.orderId, 0);
  });

  test('timestamps are rendered in the seller local timezone', () {
    final DateTime utc = DateTime.utc(2026, 11, 30, 10, 15);
    expect(
      DemoOrders.formatDateTime(utc),
      DemoOrders.formatDateTime(utc.toLocal()),
    );
  });

  test(
    'markDelivered captures and persists the first completion time only',
    () async {
      await OrderStore.instance.setOrders(<Order>[
        makeOrder(OrderStatus.confirmed),
      ]);
      final DateTime completion = DateTime.utc(2026, 11, 30, 10, 15);

      await OrderStore.instance.markDelivered('#NX9001', completion);

      final Order updated = OrderStore.instance.orderById('#NX9001')!;
      expect(updated.status, OrderStatus.delivered);
      expect(updated.deliveredAt, completion);
      expect(updated.createdAt, createdAt);
      expect(OrderStore.instance.deliveredAtOf('#NX9001'), completion);

      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString(deliveryStorageKey),
        contains(completion.toIso8601String()),
      );

      await OrderStore.instance.markDelivered(
        '#NX9001',
        DateTime.utc(2030, 1, 1),
      );
      expect(OrderStore.instance.deliveredAtOf('#NX9001'), completion);
    },
  );

  test(
    'the repository stamps delivery locally without a backend write',
    () async {
      await OrderStore.instance.setOrders(<Order>[
        makeOrder(OrderStatus.confirmed),
      ]);
      final DateTime before = DateTime.now().toUtc();

      await SellerOrderRepository.instance.markDelivered(
        '#NX9001',
        order: OrderStore.instance.orderById('#NX9001'),
      );

      final DateTime after = DateTime.now().toUtc();
      final DateTime? stamped = OrderStore.instance.deliveredAtOf('#NX9001');
      expect(stamped, isNotNull);
      expect(stamped!.isBefore(before), isFalse);
      expect(stamped.isAfter(after), isFalse);
      expect(
        OrderStore.instance.orderById('#NX9001')!.status,
        OrderStatus.delivered,
      );
    },
  );

  testWidgets('details show delivered_at below the Order Delivered heading', (
    WidgetTester tester,
  ) async {
    final DateTime completion = DateTime(2026, 11, 30, 10, 15);
    await OrderStore.instance.setOrders(<Order>[
      makeOrder(OrderStatus.delivered, deliveredAt: completion),
    ]);

    await pumpDetails(tester);

    expect(find.text('Order Delivered'), findsOneWidget);
    expect(find.text(DemoOrders.formatDateTime(completion)), findsOneWidget);
    expect(find.text(DemoOrders.formatDateTime(createdAt)), findsNothing);

    final Rect date = tester.getRect(find.byKey(const Key('order-hero-date')));
    final Rect heading = tester.getRect(find.text('Order Delivered'));
    expect(date.top, greaterThan(heading.bottom));
  });

  testWidgets('order summary amounts stay inside their coloured bands', (
    WidgetTester tester,
  ) async {
    await OrderStore.instance.setOrders(<Order>[
      makeOrder(OrderStatus.confirmed),
    ]);
    await pumpDetails(tester);

    final Rect itemsBand = tester.getRect(
      find.byKey(const Key('order-summary-items-band')),
    );
    final Rect totalBand = tester.getRect(
      find.byKey(const Key('order-summary-total-band')),
    );
    final Rect itemsAmount = tester.getRect(
      find.byKey(const Key('order-summary-items-amount')),
    );
    final Rect deliveryAmount = tester.getRect(
      find.byKey(const Key('order-summary-delivery-amount')),
    );
    final Rect totalAmount = tester.getRect(
      find.byKey(const Key('order-summary-total-amount')),
    );

    for (final Rect amount in <Rect>[itemsAmount, deliveryAmount]) {
      expect(amount.right, lessThanOrEqualTo(itemsBand.right));
      expect(amount.top, greaterThanOrEqualTo(itemsBand.top));
      expect(amount.bottom, lessThanOrEqualTo(itemsBand.bottom));
    }
    expect(totalAmount.right, lessThanOrEqualTo(totalBand.right));
    expect(totalAmount.top, greaterThanOrEqualTo(totalBand.top));
    expect(totalAmount.bottom, lessThanOrEqualTo(totalBand.bottom));

    // Both labels keep the same 16px design inset from the band's right edge.
    expect(
      itemsBand.right - itemsAmount.right,
      closeTo(itemsBand.right - deliveryAmount.right, 0.5),
    );
    expect(
      totalBand.right - totalAmount.right,
      closeTo(itemsBand.right - itemsAmount.right, 0.5),
    );
  });

  testWidgets('a refreshed server timestamp wins over the local fallback', (
    WidgetTester tester,
  ) async {
    final DateTime localStamp = DateTime(2026, 11, 30, 10, 15);
    final DateTime serverStamp = DateTime(2026, 11, 30, 12, 0);
    await OrderStore.instance.setOrders(<Order>[
      makeOrder(OrderStatus.confirmed),
    ]);
    // SharedPreferences method-channel writes cannot complete inside
    // `testWidgets`' fake-async zone; run this one persistence-backed call
    // in the real async zone.
    await tester.runAsync(
      () => OrderStore.instance.markDelivered('#NX9001', localStamp),
    );

    // A later fetch replaces the row; the old local time may still be in the
    // fallback map, but the backend value must be the one shown.
    await OrderStore.instance.setOrders(<Order>[
      makeOrder(OrderStatus.delivered, deliveredAt: serverStamp),
    ]);

    await pumpDetails(tester);
    expect(find.text(DemoOrders.formatDateTime(serverStamp)), findsOneWidget);
    expect(find.text(DemoOrders.formatDateTime(localStamp)), findsNothing);
  });

  testWidgets('the full delivery flow keeps the captured timestamp', (
    WidgetTester tester,
  ) async {
    OrderStore.instance.enterSampleMode(<Order>[
      makeOrder(OrderStatus.confirmed),
    ]);

    await pumpDetails(tester);
    final DateTime before = DateTime.now().toUtc();
    await tester.tap(find.text('Slide to complete order'));
    await tester.pumpAndSettle();
    final DateTime after = DateTime.now().toUtc();

    expect(find.text('Order completed'), findsOneWidget);
    final DateTime? stamped = OrderStore.instance.deliveredAtOf('#NX9001');
    expect(stamped, isNotNull);
    expect(stamped!.isBefore(before), isFalse);
    expect(stamped.isAfter(after), isFalse);

    await tester.tap(find.text('Back to orders'));
    await tester.pumpAndSettle();
    expect(OrderStore.instance.deliveredAtOf('#NX9001'), stamped);

    await pumpDetails(tester);
    expect(find.text('Order Delivered'), findsOneWidget);
    expect(find.text(DemoOrders.formatDateTime(stamped)), findsOneWidget);
    expect(find.text(DemoOrders.formatDateTime(createdAt)), findsNothing);
  });

  test(
    'the status PATCH response carries delivered_at into the model',
    () async {
      http.Request? captured;
      final SupabaseOrderApi api = SupabaseOrderApi(
        client: MockClient((http.Request request) async {
          captured = request;
          return http.Response(
            jsonEncode(<Object>[
              <String, dynamic>{
                'id': 42,
                'order_id': '#NX9001',
                'status': 'delivered',
                'created_at': '2024-03-12T04:20:00Z',
                'updated_at': '2026-11-30T10:15:00Z',
                'delivered_at': '2026-11-30T10:15:00Z',
              },
            ]),
            200,
            headers: <String, String>{'content-type': 'application/json'},
          );
        }),
        supabaseUrl: 'https://example.supabase.co',
        anonKey: 'anon-key',
      );
      api.setUserId('seller-1');

      final Order updated = await api.updateOrderStatus(
        orderId: '#NX9001',
        status: OrderStatus.delivered,
      );

      expect(updated.deliveredAt, DateTime.parse('2026-11-30T10:15:00Z'));
      expect(captured, isNotNull);
      expect(captured!.method, 'PATCH');
      // Live rows have a UUID `id`; the business key `order_id` is the only
      // filter that can match them.
      expect(captured!.url.queryParameters['order_id'], 'eq.#NX9001');
      expect(captured!.url.queryParameters['id'], isNull);
      final Map<String, dynamic> body =
          jsonDecode(captured!.body) as Map<String, dynamic>;
      expect(body['status'], 'delivered');
      expect(body['updated_at'], isNotNull);
    },
  );
}
