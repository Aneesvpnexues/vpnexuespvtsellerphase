import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/order_store.dart';

void main() {
  test('reads the image_url column when product_image is absent', () {
    final OrderItem item = OrderItem.fromJson(<String, dynamic>{
      'id': 1,
      'order_id': 2,
      'product_id': 3,
      'quantity': 1,
      'unit': 'kg',
      'rate': 20,
      'total_price': 20,
      'product_name': 'Onion',
      'image_url': ' https://images.example.test/onion.jpg ',
    });

    expect(item.imageUrl, 'https://images.example.test/onion.jpg');
    expect(item.displayImageUrl, 'https://images.example.test/onion.jpg');
  });

  test('uses a matching bundled photo for supported sample produce', () {
    const OrderItem item = OrderItem(
      id: 1,
      orderId: 2,
      productId: 3,
      quantity: 1,
      unit: 'kg',
      rate: 20,
      totalPrice: 20,
      productName: 'Fresh Tomatoes',
    );

    expect(item.displayImageUrl, 'assets/order/tomatoes.png');
  });

  test('does not substitute an unrelated photo for unknown products', () {
    const OrderItem item = OrderItem(
      id: 1,
      orderId: 2,
      productId: 3,
      quantity: 1,
      unit: 'kg',
      rate: 20,
      totalPrice: 20,
      productName: 'Brinjal',
    );

    expect(item.displayImageUrl, isNull);
  });

  test('reads the live name/current_price columns for order details', () {
    final OrderItem item = OrderItem.fromJson(<String, dynamic>{
      'order_id': 'a8a7c439-51a8-4613-80f4-6f67a0c2e7ce',
      'product_id': null,
      'quantity': 2,
      'unit': 'kg',
      'rate': 0,
      'current_price': 30,
      'total_price': 0,
      'product_name': '',
      'name': 'Onion',
      'image_url': 'https://images.example.test/onion.jpg',
    });

    expect(item.productName, 'Onion');
    expect(item.rate, 30);
    expect(item.quantity, 2);
    expect(item.lineTotal, 60);
    expect(item.imageUrl, 'https://images.example.test/onion.jpg');
  });

  test('keeps the newer product_name/rate columns when both exist', () {
    final OrderItem item = OrderItem.fromJson(<String, dynamic>{
      'quantity': 1,
      'unit': 'bundle',
      'rate': 45,
      'current_price': 30,
      'total_price': 45,
      'product_name': 'Carrot',
      'name': 'Stale name',
    });

    expect(item.productName, 'Carrot');
    expect(item.rate, 45);
    expect(item.lineTotal, 45);
  });
}
