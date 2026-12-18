import '../services/buyer_contact_launcher.dart';
import 'order_store.dart';

/// Raised when an order cannot be turned into a payload the Delivery Partner
/// can accept. [issues] lists every missing/invalid field so the UI can show
/// one actionable message instead of a generic failure.
class DeliveryOrderPayloadException implements Exception {
  DeliveryOrderPayloadException(List<String> issues)
    : issues = List<String>.unmodifiable(issues);

  final List<String> issues;

  String get message => issues.join(' ');

  @override
  String toString() => message;
}

/// The JSON body for the agreed Delivery Partner seller-order endpoint.
///
/// Built strictly from the seller's own order row. It never contains partner
/// internals (hub, distance, pay amounts, crate/QR data) and never invents
/// coordinates: when the order has no buyer latitude/longitude, the fields are
/// omitted and [warnings] explains the gap.
class DeliveryOrderPayload {
  DeliveryOrderPayload._(this.json, this.warnings);

  final Map<String, dynamic> json;

  /// Non-fatal gaps that the Delivery Partner must resolve or be told about
  /// (currently: missing coordinates, long-term item weights, missing slot).
  final List<String> warnings;

  Map<String, dynamic> toJson() => json;

  bool get hasDeliveryCoordinates {
    final Object? delivery = json['delivery'];
    return delivery is Map &&
        delivery['latitude'] != null &&
        delivery['longitude'] != null;
  }

  /// Builds the payload for [order].
  ///
  /// Required fields are validated; missing delivery coordinates are recorded
  /// as a warning because the Seller schema cannot supply them today and the
  /// contract has not yet agreed whether the partner rejects or geocodes them.
  factory DeliveryOrderPayload.fromOrder(
    Order order, {
    String? sellerBusinessName,
    String? sellerPhone,
    String? sellerAddress,
    double? sellerLatitude,
    double? sellerLongitude,
    DateTime? confirmedAt,
    String? sellerIdOverride,
  }) {
    final List<String> issues = <String>[];
    final List<String> warnings = <String>[];

    final String sellerOrderId = order.orderId.trim();
    // Buyer-created rows can still have an empty `seller_id` while the buyer
    // backend has no seller mapping. Fall back to the signed-in seller so the
    // order stays dispatchable instead of failing validation.
    final String orderSellerId = order.sellerId.trim();
    final String sellerId = orderSellerId.isNotEmpty
        ? orderSellerId
        : (sellerIdOverride ?? '').trim();
    final String customerName = (order.buyerName ?? '').trim();
    final String? customerPhone = _normalizeIndianMobile(order.buyerPhone);
    final String deliveryAddress = (order.buyerLocation ?? '').trim();
    final String instructions = (order.buyerNote ?? '').trim();

    if (sellerOrderId.isEmpty) {
      issues.add('The seller order id is missing.');
    }
    if (sellerId.isEmpty) {
      issues.add('The seller id is missing.');
    }
    if (order.pickupType != PickupType.delivery) {
      issues.add('Only delivery orders can be sent to the delivery partner.');
    }
    if (customerName.isEmpty) {
      issues.add('The customer name is missing.');
    }
    if ((order.buyerPhone ?? '').trim().isEmpty) {
      issues.add('The customer phone number is missing.');
    } else if (customerPhone == null) {
      issues.add(
        'The customer phone number is not a valid Indian mobile number.',
      );
    }
    if (deliveryAddress.isEmpty) {
      issues.add('The delivery address is missing.');
    }
    if (order.items.isEmpty) {
      issues.add('The order has no product lines to send.');
    }

    final List<Map<String, dynamic>> itemPayload = <Map<String, dynamic>>[];
    for (final OrderItem item in order.items) {
      final String name = item.productName.trim();
      final String unit = item.unit.trim();
      if (name.isEmpty) {
        issues.add('A product line is missing its product name.');
      }
      if (item.quantity <= 0) {
        issues.add('${name.isEmpty ? 'A product line' : name} has no quantity.');
      }
      if (unit.isEmpty) {
        warnings.add('A product line has no unit; "kg" was assumed.');
      }
      itemPayload.add(<String, dynamic>{
        'seller_item_id': item.id.toString(),
        'product_id': item.productId.toString(),
        'product_name': name,
        'quantity': item.quantity,
        'unit': unit.isEmpty ? 'kg' : unit,
        'rate': _money(item.rate),
        'total_price': _money(item.lineTotal),
      });
    }

    if (!order.hasDeliveryCoordinates) {
      warnings.add(
        'The customer delivery latitude/longitude is not stored on this '
        'order. The delivery partner must reject or geocode the address.',
      );
    }
    if (order.expectedPickupDate == null) {
      warnings.add('No scheduled delivery date is set on this order.');
    }
    warnings.add(
      'Item weight in grams is not stored on seller order lines; the delivery '
      'partner must derive crate weights.',
    );

    if (issues.isNotEmpty) {
      throw DeliveryOrderPayloadException(issues);
    }

    final double subtotal = order.subtotal;
    final double deliveryCharges = order.deliveryCharges;
    final double total = order.totalAmount != 0
        ? order.totalAmount
        : order.finalTotal;

    final Map<String, dynamic> seller = <String, dynamic>{};
    _putTrimmed(seller, 'business_name', sellerBusinessName);
    _putTrimmed(seller, 'phone', _normalizeIndianMobile(sellerPhone));
    _putTrimmed(seller, 'pickup_address', sellerAddress);
    if (sellerLatitude != null) seller['pickup_latitude'] = sellerLatitude;
    if (sellerLongitude != null) seller['pickup_longitude'] = sellerLongitude;

    final Map<String, dynamic> delivery = <String, dynamic>{
      'address': deliveryAddress,
    };
    if (order.hasDeliveryCoordinates) {
      delivery['latitude'] = order.buyerLatitude;
      delivery['longitude'] = order.buyerLongitude;
    }
    if (instructions.isNotEmpty) {
      delivery['instructions'] = instructions;
    }
    if (order.expectedPickupDate != null) {
      delivery['scheduled_date'] = _dateOnly(order.expectedPickupDate!);
    }
    // There is no time slot on the Seller order; omit it instead of inventing
    // a delivery window.
    delivery['scheduled_slot'] = null;

    final Map<String, dynamic> orderPayload = <String, dynamic>{
      'pickup_type': order.pickupType.value,
      'seller_status': OrderStatus.confirmed.value,
      'confirmed_at': (confirmedAt ?? DateTime.now()).toUtc().toIso8601String(),
    };
    if (order.createdAt != null) {
      orderPayload['placed_at'] = order.createdAt!.toUtc().toIso8601String();
    }

    final Map<String, dynamic> json = <String, dynamic>{
      'source': 'seller_app',
      'seller_order_id': sellerOrderId,
      'seller_id': sellerId,
      if (seller.isNotEmpty) 'seller': seller,
      'customer': <String, dynamic>{
        'name': customerName,
        'phone': customerPhone,
      },
      'delivery': delivery,
      'items': itemPayload,
      'amounts': <String, dynamic>{
        'subtotal': _money(subtotal),
        'delivery_charges': _money(deliveryCharges),
        'total': _money(total),
        'currency': 'INR',
      },
      'order': orderPayload,
    };

    return DeliveryOrderPayload._(json, List<String>.unmodifiable(warnings));
  }
}

void _putTrimmed(Map<String, dynamic> map, String key, String? value) {
  final String trimmed = (value ?? '').trim();
  if (trimmed.isNotEmpty) map[key] = trimmed;
}

/// Returns an Indian E.164 number (`+91` + 10 digits) or null.
///
/// The Delivery Partner's own phone schema accepts Indian mobiles only, so the
/// same rule is enforced here before a request is sent.
String? _normalizeIndianMobile(String? value) {
  final String? compact = BuyerContactLauncher.normalizePhone(value);
  if (compact == null) return null;

  String digits = compact;
  if (digits.startsWith('+')) {
    if (RegExp(r'^\+91[6-9]\d{9}$').hasMatch(digits)) return digits;
    return null;
  }
  if (RegExp(r'^0[6-9]\d{9}$').hasMatch(digits)) {
    digits = digits.substring(1);
  } else if (RegExp(r'^91[6-9]\d{9}$').hasMatch(digits)) {
    digits = digits.substring(2);
  }
  if (!RegExp(r'^[6-9]\d{9}$').hasMatch(digits)) return null;
  return '+91$digits';
}

double _money(double value) => double.parse(value.toStringAsFixed(2));

String _dateOnly(DateTime value) {
  final String year = value.year.toString().padLeft(4, '0');
  final String month = value.month.toString().padLeft(2, '0');
  final String day = value.day.toString().padLeft(2, '0');
  return '$year-$month-$day';
}
