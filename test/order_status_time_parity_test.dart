import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:seller_app/data/api_config.dart';
import 'package:seller_app/data/demo_orders.dart';
import 'package:seller_app/data/order_store.dart';
import 'package:seller_app/data/seller_order_repository.dart';
import 'package:seller_app/data/supabase_order_api.dart';
import 'package:seller_app/screens/my_orders_screen.dart';
import 'package:seller_app/services/auth_flow.dart';
import 'package:seller_app/widgets/page_header.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Option A: one `status_changed_at` instant per order, recording when the
/// order entered its current status.
///
/// Covered here:
///  - every transition (Accepted, Confirmed, Rejected, Cancelled, Delivered)
///    stamps its own time;
///  - Pending keeps the original creation time;
///  - My Orders and Order Details render the same timestamp for every status;
///  - the backend PATCH + response parsing carries `status_changed_at`;
///  - a failed backend write keeps the local fallback;
///  - UTC and local instants render identically.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final DateTime createdAt = DateTime.utc(2026, 12, 1, 8, 0);
  final DateTime acceptedAt = DateTime.utc(2026, 12, 2, 9, 0);
  final DateTime confirmedAt = DateTime.utc(2026, 12, 2, 10, 0);
  final DateTime rejectedAt = DateTime.utc(2026, 12, 2, 11, 0);
  final DateTime cancelledAt = DateTime.utc(2026, 12, 2, 12, 0);
  final DateTime deliveredAt = DateTime.utc(2026, 12, 2, 13, 0);

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await OrderStore.instance.clear();
    AuthFlow.debugOverride = null;
  });

  tearDown(() {
    AuthFlow.debugOverride = null;
  });

  // ------------------------------------------------------------- the store

  test('every status transition stamps its own instant', () async {
    final OrderStore store = OrderStore.instance;
    await store.setOrders(<Order>[
      _order(
        id: 1,
        orderId: '#TRANS',
        status: OrderStatus.pending,
        createdAt: createdAt,
      ),
    ]);

    await store.markOrder('#TRANS', OrderStatus.accepted, at: acceptedAt);
    _expectShown(store, '#TRANS', acceptedAt);

    await store.markOrder('#TRANS', OrderStatus.confirmed, at: confirmedAt);
    _expectShown(store, '#TRANS', confirmedAt);

    await store.markOrder('#TRANS', OrderStatus.rejected, at: rejectedAt);
    _expectShown(store, '#TRANS', rejectedAt);

    await store.markOrder('#TRANS', OrderStatus.cancelled, at: cancelledAt);
    _expectShown(store, '#TRANS', cancelledAt);

    await store.markDelivered('#TRANS', deliveredAt);
    _expectShown(store, '#TRANS', deliveredAt);

    final Order updated = store.orderById('#TRANS')!;
    expect(updated.createdAt, createdAt);
    expect(updated.status, OrderStatus.delivered);
    expect(updated.deliveredAt, deliveredAt);
  });

  test('pending keeps the original creation time', () async {
    final OrderStore store = OrderStore.instance;
    final Order pending = _order(
      id: 2,
      orderId: '#PENDING',
      status: OrderStatus.pending,
      createdAt: createdAt,
      // Even if a status time exists, Pending must show when it was placed.
      statusChangedAt: acceptedAt,
    );
    await store.setOrders(<Order>[pending]);

    _expectShown(store, '#PENDING', createdAt);

    // A move back to Pending (e.g. an undo) also shows the creation time.
    await store.markOrder('#PENDING', OrderStatus.accepted, at: acceptedAt);
    await store.markOrder('#PENDING', OrderStatus.pending, at: confirmedAt);
    _expectShown(store, '#PENDING', createdAt);
  });

  test('a repeated status call never overwrites the first instant', () async {
    final OrderStore store = OrderStore.instance;
    await store.setOrders(<Order>[
      _order(
        id: 3,
        orderId: '#ONCE',
        status: OrderStatus.pending,
        createdAt: createdAt,
      ),
    ]);

    await store.markOrder('#ONCE', OrderStatus.accepted, at: acceptedAt);
    await store.markOrder('#ONCE', OrderStatus.accepted, at: cancelledAt);
    _expectShown(store, '#ONCE', acceptedAt);
  });

  test(
    'an authoritative server instant wins over the local fallback',
    () async {
      final OrderStore store = OrderStore.instance;
      await store.setOrders(<Order>[
        _order(
          id: 4,
          orderId: '#REMOTE',
          status: OrderStatus.pending,
          createdAt: createdAt,
        ),
      ]);
      await store.markOrder('#REMOTE', OrderStatus.accepted, at: acceptedAt);

      final DateTime serverStamp = DateTime.utc(2026, 12, 2, 10, 15);
      await store.applyRemoteOrder(
        _order(
          id: 4,
          orderId: '#REMOTE',
          status: OrderStatus.accepted,
          createdAt: createdAt,
          statusChangedAt: serverStamp,
        ),
      );

      _expectShown(store, '#REMOTE', serverStamp);
    },
  );

  test(
    'the status instant survives a status-only persistence round trip',
    () async {
      final OrderStore store = OrderStore.instance;
      await store.setOrders(<Order>[
        _order(
          id: 5,
          orderId: '#PERSIST',
          status: OrderStatus.pending,
          createdAt: createdAt,
        ),
      ]);
      await store.markOrder('#PERSIST', OrderStatus.accepted, at: acceptedAt);

      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString('seller_order_status_times_v1'),
        contains(acceptedAt.toIso8601String()),
      );
    },
  );

  test('UTC and local instants of the same moment render identically', () {
    final DateTime local = DateTime(2026, 12, 2, 18, 30);
    final DateTime utc = local.toUtc();

    final String renderedLocal = DemoOrders.formatDateTime(
      OrderStore.instance.displayTimestampFor(
        _order(
          id: 6,
          orderId: '#LOCAL',
          status: OrderStatus.confirmed,
          createdAt: createdAt,
          statusChangedAt: local,
        ),
      )!,
    );
    final String renderedUtc = DemoOrders.formatDateTime(
      OrderStore.instance.displayTimestampFor(
        _order(
          id: 7,
          orderId: '#UTC',
          status: OrderStatus.confirmed,
          createdAt: createdAt,
          statusChangedAt: utc,
        ),
      )!,
    );

    expect(renderedLocal, renderedUtc);
    expect(renderedLocal, DemoOrders.formatDateTime(local));
  });

  test('Order.fromJson reads status_changed_at', () {
    final DateTime serverStamp = DateTime.utc(2026, 12, 2, 10, 30);
    final Order parsed = Order.fromJson(<String, dynamic>{
      'order_id': '#JSON',
      'status': 'confirmed',
      'created_at': createdAt.toIso8601String(),
      'status_changed_at': serverStamp.toIso8601String(),
    });

    expect(parsed.statusChangedAt, serverStamp);
  });

  // --------------------------------------------------------------- backend

  test(
    'updateOrderStatus PATCHes status and parses status_changed_at',
    () async {
      final DateTime serverStamp = DateTime.utc(2026, 12, 2, 10, 30);
      late http.Request captured;
      final http.Client client = MockClient((http.Request request) async {
        captured = request;
        return http.Response(
          jsonEncode(<Map<String, dynamic>>[
            <String, dynamic>{
              'order_id': '#API1',
              'status': 'accepted',
              'created_at': createdAt.toIso8601String(),
              'status_changed_at': serverStamp.toIso8601String(),
              'updated_at': serverStamp.toIso8601String(),
            },
          ]),
          200,
          headers: <String, String>{'content-type': 'application/json'},
        );
      });

      final SupabaseOrderApi api = SupabaseOrderApi(
        client: client,
        supabaseUrl: 'https://test.supabase.co',
        anonKey: 'test-anon-key',
      )..setUserId('seller-1');

      final Order updated = await api.updateOrderStatus(
        orderId: '#API1',
        status: OrderStatus.accepted,
      );

      expect(captured.method, 'PATCH');
      expect(captured.url.path, '/rest/v1/orders');
      expect(captured.url.queryParameters['order_id'], 'eq.#API1');
      expect(captured.url.queryParameters['seller_id'], 'eq.seller-1');
      final Map<String, dynamic> body =
          jsonDecode(captured.body) as Map<String, dynamic>;
      expect(body['status'], 'accepted');
      expect(updated.status, OrderStatus.accepted);
      expect(updated.statusChangedAt, serverStamp);
    },
  );

  test(
    'the repository syncs a status move and applies the server instant',
    () async {
      await _configureSupabaseThroughAssetMock();
      await OrderStore.instance.setOrders(<Order>[
        _order(
          id: 8,
          orderId: '#SYNC1',
          status: OrderStatus.pending,
          createdAt: createdAt,
        ),
      ]);
      final DateTime serverStamp = DateTime.utc(2026, 12, 2, 10, 45);
      final _FakeOrderApi api = _FakeOrderApi(
        result: _order(
          id: 8,
          orderId: '#SYNC1',
          status: OrderStatus.accepted,
          createdAt: createdAt,
          statusChangedAt: serverStamp,
        ),
      );
      AuthFlow.debugOverride = AuthFlow()..firebaseUid = 'seller-1';

      await SellerOrderRepository(api: api)
          .updateStatus('#SYNC1', OrderStatus.accepted);

      expect(api.lastOrderId, '#SYNC1');
      expect(api.lastStatus, OrderStatus.accepted);
      expect(OrderStore.instance.statusOf('#SYNC1'), OrderStatus.accepted);
      _expectShown(OrderStore.instance, '#SYNC1', serverStamp);
    },
  );

  test('a failed backend write keeps the local status instant', () async {
    await _configureSupabaseThroughAssetMock();
    await OrderStore.instance.setOrders(<Order>[
      _order(
        id: 9,
        orderId: '#OFFLINE',
        status: OrderStatus.pending,
        createdAt: createdAt,
      ),
    ]);
    final _FakeOrderApi api = _FakeOrderApi(error: Exception('offline'));
    AuthFlow.debugOverride = AuthFlow()..firebaseUid = 'seller-1';
    final DateTime before = DateTime.now().toUtc();

    await SellerOrderRepository(api: api)
        .updateStatus('#OFFLINE', OrderStatus.accepted);

    final DateTime after = DateTime.now().toUtc();
    final Order updated = OrderStore.instance.orderById('#OFFLINE')!;
    expect(updated.status, OrderStatus.accepted);
    final DateTime? stamped = updated.statusChangedAt;
    expect(stamped, isNotNull);
    expect(stamped!.isBefore(before), isFalse);
    expect(stamped.isAfter(after), isFalse);
    expect(OrderStore.instance.displayTimestampFor(updated), stamped);
  });

  test(
    'an unsynced local move keeps its newer instant after a refresh',
    () async {
      final OrderStore store = OrderStore.instance;
      await store.setOrders(<Order>[
        _order(
          id: 10,
          orderId: '#REFRESH',
          status: OrderStatus.pending,
          createdAt: createdAt,
        ),
      ]);
      await store.markOrder('#REFRESH', OrderStatus.accepted, at: acceptedAt);

      // The server has not received the move yet, so its row still says
      // Pending with the creation-time status instant.
      await store.setOrders(<Order>[
        _order(
          id: 10,
          orderId: '#REFRESH',
          status: OrderStatus.pending,
          createdAt: createdAt,
          statusChangedAt: createdAt,
        ),
      ]);

      expect(store.statusOf('#REFRESH'), OrderStatus.accepted);
      _expectShown(store, '#REFRESH', acceptedAt);
    },
  );

  // ---------------------------------------------------------------- widgets

  testWidgets('list and details agree for Accepted, Confirmed and Cancelled', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final List<Order> orders = <Order>[
      _order(
        id: 11,
        orderId: '#NXACCEPT',
        status: OrderStatus.accepted,
        createdAt: createdAt,
        statusChangedAt: acceptedAt,
      ),
      _order(
        id: 12,
        orderId: '#NXCONFIRM',
        status: OrderStatus.confirmed,
        createdAt: createdAt,
        statusChangedAt: confirmedAt,
      ),
      _order(
        id: 13,
        orderId: '#NXCANCEL',
        status: OrderStatus.cancelled,
        createdAt: createdAt,
        statusChangedAt: cancelledAt,
      ),
      _order(
        id: 14,
        orderId: '#NXREJECT',
        status: OrderStatus.rejected,
        createdAt: createdAt,
        statusChangedAt: rejectedAt,
      ),
    ];
    await OrderStore.instance.setOrders(orders);

    await tester.pumpWidget(const MaterialApp(home: MyOrdersScreen()));
    await tester.pumpAndSettle();

    // Accepted / Confirmed / Cancelled are visible in the "All" tab.
    for (final Order order in orders.take(3)) {
      final String expected = DemoOrders.formatDateTime(order.statusChangedAt!);
      expect(find.text(expected), findsWidgets, reason: order.orderId);
      final String createdLabel = DemoOrders.formatDateTime(createdAt);
      if (createdLabel != expected) {
        expect(
          find.text(createdLabel),
          findsNothing,
          reason: '${order.orderId}: list must not show creation time',
        );
      }
    }

    for (final Order order in orders.take(3)) {
      await _expectHeroMatchesList(tester, order);
    }

    // Rejected and cancelled orders share the Closed tab.
    await tester.tap(find.text('Closed').first);
    await tester.pumpAndSettle();
    await _expectHeroMatchesList(tester, orders.last);
  });

  testWidgets('completing an order shows one timestamp everywhere', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.runAsync(() async {
      await OrderStore.instance.setOrders(<Order>[
        _order(
          id: 15,
          orderId: '#NXFLOW',
          status: OrderStatus.confirmed,
          createdAt: createdAt,
          statusChangedAt: confirmedAt,
        ),
      ]);
      await OrderStore.instance.markDelivered('#NXFLOW', deliveredAt);
    });

    await tester.pumpWidget(const MaterialApp(home: MyOrdersScreen()));
    await tester.pumpAndSettle();

    final String expected = DemoOrders.formatDateTime(deliveredAt);
    expect(find.text(expected), findsWidgets);
    expect(find.text(DemoOrders.formatDateTime(createdAt)), findsNothing);
    await _expectHeroMatchesList(
      tester,
      OrderStore.instance.orderById('#NXFLOW')!,
    );
  });
}

// ------------------------------------------------------------------ helpers

Future<void> _expectHeroMatchesList(WidgetTester tester, Order order) async {
  final DateTime? timestamp = OrderStore.instance.displayTimestampFor(
    order,
    status: order.status,
  );
  final String expected = DemoOrders.formatDateTime(timestamp!);

  await tester.tap(find.text(order.orderId).first);
  await tester.pumpAndSettle();

  expect(
    tester
        .widget<Text>(
          find.descendant(
            of: find.byKey(const Key('order-hero-date')),
            matching: find.byType(Text),
          ),
        )
        .data,
    expected,
    reason: '${order.orderId}: details hero must match list "$expected"',
  );

  await tester.tap(find.byKey(PageHeader.backKey));
  await tester.pumpAndSettle();
}

void _expectShown(OrderStore store, String orderId, DateTime expected) {
  final Order order = store.orderById(orderId)!;
  expect(
    store.displayTimestampFor(order, status: order.status),
    expected,
    reason: orderId,
  );
  expect(
    DemoOrders.formatDateTime(
      store.displayTimestampFor(order, status: order.status)!,
    ),
    DemoOrders.formatDateTime(expected),
    reason: orderId,
  );
}

/// Makes [ApiConfig.hasSupabaseCredentials] true for this test file. The
/// runtime config is normally loaded from the gitignored
/// `assets/config/supabase.json`, so the asset bundle is mocked for exactly
/// the duration of [ApiConfig.load].
Future<void> _configureSupabaseThroughAssetMock() async {
  final TestDefaultBinaryMessenger messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMessageHandler('flutter/assets', (ByteData? message) async {
    if (message == null) return null;
    final String key = utf8.decode(
      message.buffer.asUint8List(message.offsetInBytes, message.lengthInBytes),
    );
    if (key != 'assets/config/supabase.json') return null;
    final Uint8List bytes = Uint8List.fromList(
      utf8.encode(
        '{"SUPABASE_URL":"https://test.supabase.co",'
        '"SUPABASE_ANON_KEY":"test-anon-key"}',
      ),
    );
    return ByteData.sublistView(bytes);
  });
  await ApiConfig.load();
  messenger.setMockMessageHandler('flutter/assets', null);
}

Order _order({
  required int id,
  required String orderId,
  required OrderStatus status,
  required DateTime createdAt,
  DateTime? statusChangedAt,
}) => Order(
  id: id,
  orderId: orderId,
  buyerId: 'buyer-$id',
  sellerId: 'seller-1',
  totalAmount: 100,
  deliveryCharges: 0,
  status: status,
  pickupType: PickupType.buyerPickup,
  createdAt: createdAt,
  updatedAt: createdAt,
  statusChangedAt: statusChangedAt,
  buyerName: 'Buyer $id',
  items: <OrderItem>[
    OrderItem(
      id: id * 10,
      orderId: id,
      productId: 1,
      quantity: 2,
      unit: 'kg',
      rate: 50,
      totalPrice: 100,
      productName: 'Fresh Tomatoes',
    ),
  ],
);

/// Stubs only the network write; every other behaviour stays real.
class _FakeOrderApi extends SupabaseOrderApi {
  _FakeOrderApi({this.result, this.error})
    : super(supabaseUrl: 'https://test.supabase.co', anonKey: 'test-anon-key');

  final Order? result;
  final Object? error;
  String? lastOrderId;
  OrderStatus? lastStatus;

  @override
  void setUserId(String? userId) {}

  @override
  Future<Order> updateOrderStatus({
    required Object orderId,
    required OrderStatus status,
    OrderStatus? expectedStatus,
  }) async {
    lastOrderId = orderId.toString();
    lastStatus = status;
    if (error != null) throw error!;
    return result!;
  }
}
