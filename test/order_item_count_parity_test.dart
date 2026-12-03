import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/currency.dart';

import 'fixtures/demo_orders.dart';

import 'package:seller_app/data/order_store.dart';
import 'package:seller_app/screens/my_orders_screen.dart';
import 'package:seller_app/widgets/page_header.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// BUG-015 parity: the item count My Orders prints for an order must be
/// exactly the number of rows the Order Items card draws when that order is
/// opened — and both must come from the order's own `items` lines.
///
/// Deliberately data-driven: it walks whatever orders the store holds (the
/// sample catalog today, Supabase rows in the app) instead of naming order
/// ids or counts, so a new order is covered the moment it exists.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await OrderStore.instance.clear();
    OrderStore.instance.enterSampleMode(DemoOrders.catalog);
  });

  testWidgets('every order shows the same item count in list and details', (
    WidgetTester tester,
  ) async {
    // Tall viewport so the whole artboard (list and details) is on screen.
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: MyOrdersScreen()));
    await tester.pumpAndSettle();

    final List<Order> orders = OrderStore.instance.orders;
    expect(
      orders,
      isNotEmpty,
      reason: 'the orders screen must have orders to compare against',
    );

    for (final Order order in orders) {
      // The count itself: one label, derived from the order's lines.
      final String label = '${order.itemCount} items';
      expect(
        order.itemCount,
        order.items.length,
        reason: '${order.orderId}: itemCount must equal its own line count',
      );

      // The My Orders row for this order prints exactly that label, and it
      // is the label this order's own row carries (not a shared constant).
      expect(
        find.text(label),
        findsWidgets,
        reason: '${order.orderId}: the list must show "$label"',
      );

      // Open this order's details.
      await tester.tap(find.text(order.orderId));
      await tester.pumpAndSettle();

      expect(
        find.text('ORDER ${order.orderId}'),
        findsOneWidget,
        reason: '${order.orderId} must be shown on its own details page',
      );

      if (order.items.isEmpty) {
        expect(
          find.text('No items were added to this order.'),
          findsOneWidget,
          reason: '${order.orderId}: an empty order must say so',
        );
      } else {
        // Every line is drawn: name and quantity straight from the item.
        for (final OrderItem item in order.items) {
          final String name = item.productName.isEmpty
              ? 'Item'
              : item.productName;
          expect(
            find.text(name),
            findsWidgets,
            reason: '${order.orderId}: "$name" must be drawn (line ${item.id})',
          );
          expect(
            find.text(item.quantityLabel),
            findsWidgets,
            reason:
                '${order.orderId}: "${item.quantityLabel}" must be drawn '
                '(line ${item.id})',
          );
        }

        // And nothing beyond them: the rows on screen are exactly the
        // order's own quantity labels, so a fixed third row (the original
        // bug) or a leftover row from another order would fail here.
        final List<String> rendered = <String>[
          for (final Text text in tester.widgetList<Text>(find.byType(Text)))
            if (text.data != label &&
                _quantityPattern.hasMatch(text.data ?? ''))
              text.data!,
        ]..sort();
        final List<String> expected = <String>[
          for (final OrderItem item in order.items) item.quantityLabel,
        ]..sort();

        expect(
          rendered,
          expected,
          reason:
              '${order.orderId}: the Order Items card must draw exactly its '
              'own ${order.itemCount} line(s)',
        );
      }

      // The summary totals the same lines (items total and grand total can
      // both carry this string when there are no delivery charges).
      expect(
        find.text(formatAmount(order.finalTotal)),
        findsWidgets,
        reason: '${order.orderId}: summary must show the order total',
      );

      // Back to the list for the next order.
      await tester.tap(find.byKey(PageHeader.backKey));
      await tester.pumpAndSettle();
    }
  });

  test('sample catalog carries more than one item count', () {
    // Guards the seed itself: if every sample had the same number of lines
    // (what the hardcoded screens effectively did) the parity check above
    // could pass without proving anything.
    final List<int> counts = <int>[
      for (final Order order in DemoOrders.catalog) order.items.length,
    ];
    expect(counts, isNotEmpty);
    expect(
      counts.toSet().length,
      greaterThan(1),
      reason: 'samples must vary in line count to exercise the layout',
    );
  });
}

/// Quantity labels rendered by an item row: `20 kg`, `11 kg`, … Rate labels
/// are prefixed with `₹` and dates carry month names, so only the quantity
/// column matches.
final RegExp _quantityPattern = RegExp(r'^\d+ [a-z]+$');
