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
}
