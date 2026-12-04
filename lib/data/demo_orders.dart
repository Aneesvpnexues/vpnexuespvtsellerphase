import 'order_store.dart';

/// Sample orders shown when the backend has nothing to offer yet — first
/// run, offline, or before the seller has received a real order.
///
/// This is **data only**: every screen derives its item count, thumbnails,
/// quantities, prices and totals from the [OrderItem] lines below, so a row
/// here can never claim a different number of items than Order Details
/// renders for it (BUG-015). Real orders fetched from Supabase replace this
/// whole list.
class DemoOrders {
  const DemoOrders._();

  static const String tomatoes = 'assets/order/tomatoes.png';
  static const String chillies = 'assets/order/chillies.png';
  static const String chillies2 = 'assets/order/chillies2.png';

  /// Formats `12 Mar 2024, 10:30 AM` — the layout My Orders and the Order
  /// Details hero use for `createdAt` and, once delivered, `deliveredAt`.
  ///
  /// Backend timestamps arrive as UTC; convert to the seller's local zone
  /// before reading the clock fields so a restored delivery time matches the
  /// time the seller actually saw when they marked the order Delivered.
  static String formatDateTime(DateTime value, {String languageCode = 'en'}) {
    const List<String> enMonths = <String>[
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    const List<String> siMonths = <String>[
      '??', '???', '????', '????????', '????', '????',
      '????', '???', '????', '???', '????', '????',
    ];
    final List<String> months = languageCode == 'si' ? siMonths : enMonths;
    final DateTime local = value.toLocal();
    final int hour24 = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final String period = languageCode == 'si'
        ? (local.hour < 12 ? '??.?.' : '?.?.')
        : (local.hour < 12 ? 'AM' : 'PM');
    final String minute = local.minute.toString().padLeft(2, '0');
    if (languageCode == 'si') {
      return '${local.year} ${months[local.month - 1]} ${local.day}, '
          '$hour24:$minute $period';
    }
    return '${local.day} ${months[local.month - 1]} ${local.year}, '
        '$hour24:$minute $period';
  }

  /// Formats `25 Mar 2024` — the Expected Pickup Date line.
  static String formatDate(DateTime value, {String languageCode = 'en'}) {
    const List<String> enMonths = <String>[
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    const List<String> siMonths = <String>[
      '??', '???', '????', '????????', '????', '????',
      '????', '???', '????', '???', '????', '????',
    ];
    final List<String> months = languageCode == 'si' ? siMonths : enMonths;
    if (languageCode == 'si') {
      return '${value.year} ${months[value.month - 1]} ${value.day}';
    }
    final String day = value.day.toString().padLeft(2, '0');
    return '$day ${months[value.month - 1]} ${value.year}';
  }

  /// Demo order timestamps use today's date with distinct, arbitrary times so
  /// the My Orders list looks current without changing any real Supabase row.
  /// The instant is computed once when the sample catalog is first used.
  static DateTime _todayAt(int minutesOfDay) {
    final DateTime now = DateTime.now();
    return DateTime(
      now.year,
      now.month,
      now.day,
      minutesOfDay ~/ 60,
      minutesOfDay % 60,
    );
  }

  static final DateTime _akashDate = _todayAt(8 * 60 + 15);
  static final DateTime _hotelDate = _todayAt(11 * 60 + 40);
  static final DateTime _annapoornaDate = _todayAt(14 * 60 + 25);
  static final DateTime _dailyPollachiDate = _todayAt(16 * 60 + 50);
  static final DateTime _dailyKarurDate = _todayAt(19 * 60 + 10);

  /// Expected pickup is a calendar date, so all demo orders use midnight on
  /// the same local day rather than a clock time.
  static final DateTime _pickupDate = _todayAt(0);

  static final List<Order> catalog = <Order>[
    Order(
      id: 4582,
      orderId: '#NX4582',
      buyerId: 'demo-buyer-akash',
      sellerId: '',
      totalAmount: 2400,
      deliveryCharges: 0,
      status: OrderStatus.accepted,
      pickupType: PickupType.buyerPickup,
      expectedPickupDate: _pickupDate,
      buyerNote: 'Please ensure fresh quality and proper\n'
          'packing. Call me before ready for pickup.',
      createdAt: _akashDate,
      updatedAt: _akashDate,
      statusChangedAt: _akashDate,
      buyerName: 'Akash Stores',
      buyerLocation: 'Salem, Tamil Nadu',
      buyerPhone: '+91 98765 43210',
      buyerType: 'Retailer',
      items: const <OrderItem>[
        OrderItem(id: 1, orderId: 4582, productId: 1, quantity: 20, unit: 'kg', rate: 30, totalPrice: 600, productName: 'Fresh Tomatoes', imageUrl: tomatoes),
        OrderItem(id: 2, orderId: 4582, productId: 2, quantity: 15, unit: 'kg', rate: 40, totalPrice: 600, productName: 'Green Chillies', imageUrl: chillies),
        OrderItem(id: 3, orderId: 4582, productId: 3, quantity: 25, unit: 'kg', rate: 24, totalPrice: 600, productName: 'Green Chillies', imageUrl: chillies2),
        OrderItem(id: 4, orderId: 4582, productId: 4, quantity: 30, unit: 'kg', rate: 20, totalPrice: 600, productName: 'Fresh Tomatoes', imageUrl: tomatoes),
      ],
    ),
    Order(
      id: 4581,
      orderId: '#NX4581',
      buyerId: 'demo-buyer-hotel',
      sellerId: '',
      totalAmount: 1400,
      deliveryCharges: 0,
      status: OrderStatus.accepted,
      pickupType: PickupType.buyerPickup,
      expectedPickupDate: _pickupDate,
      buyerNote: 'Please pack the leaves separately.\nReach before 11 AM.',
      createdAt: _hotelDate,
      updatedAt: _hotelDate,
      statusChangedAt: _hotelDate,
      buyerName: 'Hotel Green Leaf',
      buyerLocation: 'Erode, Tamil Nadu',
      buyerPhone: '+91 98450 12345',
      buyerType: 'Hotel',
      items: const <OrderItem>[
        OrderItem(id: 5, orderId: 4581, productId: 1, quantity: 40, unit: 'kg', rate: 25, totalPrice: 1000, productName: 'Fresh Tomatoes', imageUrl: tomatoes),
        OrderItem(id: 6, orderId: 4581, productId: 2, quantity: 10, unit: 'kg', rate: 40, totalPrice: 400, productName: 'Green Chillies', imageUrl: chillies),
      ],
    ),
    Order(
      id: 4580,
      orderId: '#NX4580',
      buyerId: 'demo-buyer-mess',
      sellerId: '',
      totalAmount: 3400,
      deliveryCharges: 0,
      status: OrderStatus.pending,
      pickupType: PickupType.delivery,
      expectedPickupDate: _pickupDate,
      buyerNote: 'Deliver to the mess kitchen gate.\nCall on arrival.',
      createdAt: _annapoornaDate,
      updatedAt: _annapoornaDate,
      buyerName: 'Annapoorna Mess',
      buyerLocation: 'Trichy, Tamil Nadu',
      buyerPhone: '+91 90031 22448',
      buyerType: 'Mess',
      items: const <OrderItem>[
        OrderItem(id: 7, orderId: 4580, productId: 1, quantity: 25, unit: 'kg', rate: 24, totalPrice: 600, productName: 'Fresh Tomatoes', imageUrl: tomatoes),
        OrderItem(id: 8, orderId: 4580, productId: 2, quantity: 20, unit: 'kg', rate: 40, totalPrice: 800, productName: 'Green Chillies', imageUrl: chillies),
        OrderItem(id: 9, orderId: 4580, productId: 3, quantity: 30, unit: 'kg', rate: 22, totalPrice: 660, productName: 'Green Chillies', imageUrl: chillies2),
        OrderItem(id: 10, orderId: 4580, productId: 4, quantity: 30, unit: 'kg', rate: 30, totalPrice: 900, productName: 'Fresh Tomatoes', imageUrl: tomatoes),
        OrderItem(id: 11, orderId: 4580, productId: 2, quantity: 11, unit: 'kg', rate: 40, totalPrice: 440, productName: 'Green Chillies', imageUrl: chillies),
      ],
    ),
    Order(
      id: 4579,
      orderId: '#NX4579',
      buyerId: 'demo-buyer-daily-pollachi',
      sellerId: '',
      totalAmount: 3000,
      deliveryCharges: 0,
      status: OrderStatus.confirmed,
      pickupType: PickupType.buyerPickup,
      expectedPickupDate: _pickupDate,
      buyerNote: 'Need clean retail packaging.\nNo plastic covers please.',
      createdAt: _dailyPollachiDate,
      updatedAt: _dailyPollachiDate,
      statusChangedAt: _dailyPollachiDate,
      buyerName: 'Daily Needs',
      buyerLocation: 'Pollachi, Tamil Nadu',
      buyerPhone: '+91 90255 66778',
      buyerType: 'Shop',
      items: const <OrderItem>[
        OrderItem(id: 12, orderId: 4579, productId: 1, quantity: 30, unit: 'kg', rate: 30, totalPrice: 900, productName: 'Fresh Tomatoes', imageUrl: tomatoes),
        OrderItem(id: 13, orderId: 4579, productId: 2, quantity: 20, unit: 'kg', rate: 40, totalPrice: 800, productName: 'Green Chillies', imageUrl: chillies),
        OrderItem(id: 14, orderId: 4579, productId: 3, quantity: 50, unit: 'kg', rate: 22, totalPrice: 1100, productName: 'Green Chillies', imageUrl: chillies2),
        OrderItem(id: 15, orderId: 4579, productId: 4, quantity: 10, unit: 'kg', rate: 20, totalPrice: 200, productName: 'Fresh Tomatoes', imageUrl: tomatoes),
      ],
    ),
    Order(
      id: 4578,
      orderId: '#NX4578',
      buyerId: 'demo-buyer-daily-karur',
      sellerId: '',
      totalAmount: 3500,
      deliveryCharges: 0,
      status: OrderStatus.delivered,
      pickupType: PickupType.buyerPickup,
      expectedPickupDate: _pickupDate,
      buyerNote: 'Same quality expected for next week\'s order.',
      createdAt: _dailyKarurDate,
      updatedAt: _dailyKarurDate,
      // The delivered sample also needs a completion time, otherwise Order
      // Details would fall back to the old 2024 update time (BUG-002).
      statusChangedAt: _dailyKarurDate,
      deliveredAt: _dailyKarurDate,
      buyerName: 'Daily Needs',
      buyerLocation: 'Karur, Tamil Nadu',
      buyerPhone: '+91 93456 88990',
      buyerType: 'Trader',
      items: const <OrderItem>[
        OrderItem(id: 16, orderId: 4578, productId: 1, quantity: 50, unit: 'kg', rate: 30, totalPrice: 1500, productName: 'Fresh Tomatoes', imageUrl: tomatoes),
        OrderItem(id: 17, orderId: 4578, productId: 2, quantity: 40, unit: 'kg', rate: 40, totalPrice: 1600, productName: 'Green Chillies', imageUrl: chillies),
        OrderItem(id: 18, orderId: 4578, productId: 3, quantity: 20, unit: 'kg', rate: 20, totalPrice: 400, productName: 'Green Chillies', imageUrl: chillies2),
      ],
    ),
  ];
}
