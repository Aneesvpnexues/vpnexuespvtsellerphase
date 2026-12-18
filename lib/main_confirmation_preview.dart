import 'package:flutter/material.dart';

import 'data/order_store.dart';
import 'screens/order_confirmation_screen.dart';

/// Standalone Zeplin 259 preview. The design-copy order is passed
/// explicitly — the screen itself never invents a buyer, order id, item
/// count or amount (BUG-013).
const Order _designOrder = Order(
  id: 4582,
  orderId: '#NX4582',
  buyerId: 'buyer-akash',
  sellerId: 'seller-1',
  totalAmount: 2840,
  deliveryCharges: 0,
  status: OrderStatus.delivered,
  pickupType: PickupType.buyerPickup,
  buyerName: 'Akash Stores',
  items: <OrderItem>[
    OrderItem(
      id: 1,
      orderId: 4582,
      productId: 1,
      quantity: 1,
      unit: 'kg',
      rate: 1000,
      totalPrice: 1000,
      productName: 'Tomatoes',
    ),
    OrderItem(
      id: 2,
      orderId: 4582,
      productId: 2,
      quantity: 1,
      unit: 'kg',
      rate: 1000,
      totalPrice: 1000,
      productName: 'Chillies',
    ),
    OrderItem(
      id: 3,
      orderId: 4582,
      productId: 3,
      quantity: 1,
      unit: 'kg',
      rate: 840,
      totalPrice: 840,
      productName: 'Carrots',
    ),
  ],
);

void main() {
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(fontFamily: 'Inter'),
      home: const OrderConfirmationScreen(order: _designOrder),
    ),
  );
}
