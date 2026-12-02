import 'dart:async';

import 'package:flutter/material.dart';

import '../data/order_store.dart';
import '../services/buyer_contact_launcher.dart';
import '../l10n/app_strings.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../widgets/app_navigation.dart';
import '../widgets/design_canvas.dart';
import '../widgets/hover_press.dart';
import '../widgets/page_header.dart';
import '../widgets/slide_drag_detector.dart';

/// Order Details — static replica of Zeplin "Android Compact - 135"
/// (project 6a8d49709e27bd8b35213d35,
/// screen 6ad1ae16aa9fda71b12bf121).
///
/// Built against a 412x1567 artboard: fit width, scroll vertically for the
/// tall content. Slide-to-accept hands over to [OrderPickupCodeScreen];
/// "Reject order" asks for confirmation and pops back to My Orders.
///
/// The page tracks [orderId] through the local status store: pending ->
/// accepted on slide to accept, confirmed on the pickup OTP, delivered on
/// the completed state. TEMPORARY: those moves are in memory only until the
/// database is wired in.
class OrderDetailsScreen extends StatelessWidget {
  const OrderDetailsScreen({
    super.key,
    this.orderId = '#NX4582',
    this.initialStatus = OrderStatus.pending,
  });

  static const double designWidth = 412;
  static const double designHeight = 1567;
  static const double trimTop = 49;

  /// Order this page shows; also the key the local status store tracks.
  final String orderId;

  /// Status the order was opened with — the seeded status from My Orders —
  /// used until the local status store moves it.
  final OrderStatus initialStatus;

  Future<void> _confirmReject(BuildContext context) async {
    final bool? reject = await showDialog<bool>(
      context: context,
      barrierColor: const Color(0x66000000),
      builder: (BuildContext dialogContext) => const _RejectConfirmDialog(),
    );
    if (reject == true && context.mounted) {
      // TEMPORARY: local status only — swap for the backend write later.
      OrderStore.instance.markOrder(orderId, OrderStatus.rejected);
      Navigator.of(context).pop();
    }
  }

  /// Bottom slide action for the order's current status.
  ///
  /// pending  -> marks accepted and opens the pickup code (OTP) screen
  /// accepted -> opens the pickup code screen, the OTP there confirms it
  /// confirmed -> marks delivered and opens the completed state
  void _onSlide(BuildContext context, OrderStatus status) {
    switch (status) {
      case OrderStatus.pending:
        OrderStore.instance.markOrder(orderId, OrderStatus.accepted);
        goToOrderPickupCode(context, orderId: orderId);
      case OrderStatus.accepted:
        goToOrderPickupCode(context, orderId: orderId);
      case OrderStatus.confirmed:
        OrderStore.instance.markOrder(orderId, OrderStatus.delivered);
        goToOrderConfirmation(
          context,
          orderId: orderId,
          dateTime: DateTime.now(),
        );
      case OrderStatus.delivered:
      case OrderStatus.rejected:
      case OrderStatus.cancelled:
        break;
    }
  }

  /// Slide label for [status]; null hides the bar because the order is
  /// already finished (delivered or rejected).
  static String? _slideLabelFor(OrderStatus status) => switch (status) {
    OrderStatus.pending => 'Slide to accept order',
    OrderStatus.accepted => 'Slide to confirm pickup',
    OrderStatus.confirmed => 'Slide to complete order',
    OrderStatus.delivered ||
    OrderStatus.rejected ||
    OrderStatus.cancelled => null,
  };

  @override
  Widget build(BuildContext context) {
    // The order this page renders is resolved *by the id handed to this
    // screen*: the seeded row, then a real order loaded into OrderStore, then
    // a neutral empty placeholder. Never borrow another order's buyer.
    // The items card grows with the line count (see [_ItemsCard.heightFor]);
    // every card below it shifts by the same delta and the artboard grows
    // with it, so the design spacing — and therefore scrolling — stays
    // intact for 2-, 4- or 5-line orders.
    final OrderDetail detail = OrderDetail.forOrderId(orderId);
    final double delta =
        _ItemsCard.heightFor(detail.items.length) - _ItemsCard.designHeight;
    // TEMPORARY: rebuild straight from the local status store so the page
    // (hero, progress strip, actions) reflects the move immediately.
    return AnimatedBuilder(
      animation: OrderStore.instance,
      builder: (BuildContext context, _) {
        final OrderStatus status = OrderStore.instance.statusOf(
          orderId,
          fallback: initialStatus,
        );
        final String? slideLabel = _slideLabelFor(status);
        final bool canReject =
            status == OrderStatus.pending || status == OrderStatus.accepted;
        return Scaffold(
          backgroundColor: AppColors.homeBg,
          body: SafeArea(
            bottom: false,
            child: DesignCanvas(
              designWidth: designWidth,
              designHeight: designHeight + delta,
              trimTop: trimTop,
              child: Stack(
                children: [
                  Positioned(
                    left: 0,
                    top: 73,
                    child: PageHeader(
                      title: AppStrings.trOf(context, 'Order Details'),
                    ),
                  ),
                  Positioned(
                    left: 22,
                    top: 117,
                    child: _SegmentTabs(pickupType: detail.pickupType),
                  ),
                  Positioned(
                    left: 25,
                    top: 172,
                    child: _OrderHero(
                      orderId: orderId,
                      status: status,
                      date: detail.date,
                    ),
                  ),
                  Positioned(
                    left: 22,
                    top: 394,
                    child: _BuyerCard(order: detail),
                  ),
                  Positioned(
                    left: 22,
                    top: 588,
                    child: _ItemsCard(order: detail),
                  ),
                  Positioned(
                    left: 22,
                    top: 862 + delta,
                    child: _SummaryCard(order: detail),
                  ),
                  Positioned(
                    left: 22,
                    top: 1082 + delta,
                    child: _DeliveryCard(order: detail),
                  ),
                  if (canReject)
                    Positioned(
                      left: 21,
                      top: 1424 + delta,
                      width: 364,
                      height: 48,
                      child: _RejectButton(
                        onTap: () => _confirmReject(context),
                      ),
                    ),
                  if (slideLabel != null)
                    Positioned(
                      left: 21,
                      top: 1494 + delta,
                      child: _SlideAccept(
                        label: slideLabel,
                        onAccept: () => _onSlide(context, status),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Destructive "Reject order" action below the content cards.
///
/// It is drawn as a full-width tinted pill that shares the exact horizontal
/// box of the slide-to-accept bar below it (`left: 21, width: 364` on the
/// 412-wide artboard), so the two bottom actions line up edge to edge.
class _RejectButton extends StatelessWidget {
  const _RejectButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: HoverPress.button(
        child: Container(
          key: const ValueKey('reject-order-button'),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppColors.attentionRedBg,
            borderRadius: const BorderRadius.all(Radius.circular(24)),
            border: Border.all(color: const Color(0x59E4604F)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.close_rounded,
                size: 17,
                color: AppColors.attentionRed,
              ),
              const SizedBox(width: 7),
              Text(
                AppStrings.trOf(context, 'Reject order'),
                maxLines: 1,
                softWrap: false,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.2,
                  color: AppColors.attentionRed,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Confirmation sheet for rejecting an order: rounded white card, warning
/// icon tile, and a neutral/confirm action pair (outlined "Cancel" +
/// filled red "Reject").

class _RejectConfirmDialog extends StatelessWidget {
  const _RejectConfirmDialog();

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: const Key('reject-order-dialog'),
      backgroundColor: AppColors.cardWhite,
      elevation: 8,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(24)),
      ),

      // Overall dialog spacing
      titlePadding: const EdgeInsets.fromLTRB(24, 28, 24, 0),
      contentPadding: const EdgeInsets.fromLTRB(28, 16, 28, 8),
      actionsPadding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
      actionsAlignment: MainAxisAlignment.center,
      actionsOverflowButtonSpacing: 12,

      title: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: const BoxDecoration(
              color: AppColors.attentionRedBg,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.highlight_off_rounded,
              size: 30,
              color: AppColors.attentionRed,
            ),
          ),
          const SizedBox(height: 20),
          Text(
            AppStrings.trOf(context, 'Reject this order?'),
            textAlign: TextAlign.center,
            style: AppTextStyles.sectionHeader,
          ),
        ],
      ),

      content: Text(
        AppStrings.trOf(
          context,
          'The buyer will be notified that you declined this order.',
        ),
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 14,
          height: 1.6,
          color: AppColors.textSecondary,
        ),
      ),

      actions: [
        SizedBox(
          width: 116,
          height: 46,
          child: HoverPress.button(
            child: OutlinedButton(
              key: const ValueKey('reject-dialog-cancel'),
              onPressed: () => Navigator.of(context).pop(false),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.darkGreenInk,
                side: const BorderSide(color: AppColors.fieldBorder),
                backgroundColor: AppColors.surface,
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.all(Radius.circular(23)),
                ),
              ),
              child: Text(AppStrings.trOf(context, 'Cancel')),
            ),
          ),
        ),
        SizedBox(
          width: 116,
          height: 46,
          child: HoverPress.button(
            child: FilledButton(
              key: const ValueKey('reject-dialog-confirm'),
              onPressed: () => Navigator.of(context).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.attentionRed,
                foregroundColor: Colors.white,
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.all(Radius.circular(23)),
                ),
              ),
              child: Text(AppStrings.trOf(context, 'Reject')),
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Order data shown by this screen
// ---------------------------------------------------------------------------

/// One product line of an order, exactly as the Order Items card lists it.
class OrderDetailItem {
  const OrderDetailItem({
    required this.image,
    required this.name,
    required this.quantity,
    required this.rate,
  });

  /// Thumbnail shown in the row (and in the My Orders list tile).
  final String image;
  final String name;

  /// Quantity in kilograms and rate in rupees per kilogram. The line total
  /// is derived from them so the Order Summary can never disagree with the
  /// items displayed above it.
  final int quantity;
  final int rate;

  int get total => quantity * rate;
  String get quantityLabel => '$quantity kg';
  String get rateLabel => '\u20B9$rate/kg';
  String get totalLabel => _rupees(total);
}

/// Everything the Order Details screen displays for one selected order:
/// identity, buyer, products, totals, status and progress stage.
class OrderDetail {
  const OrderDetail({
    required this.orderId,
    required this.date,
    required this.status,
    required this.pickupType,
    required this.buyerName,
    required this.buyerLocation,
    required this.buyerPhone,
    required this.buyerType,
    required this.items,
    required this.expectedPickupDate,
    required this.buyerNote,
    this.deliveryCharges = 0,
  });

  /// Order id including the leading '#', e.g. `#NX4582`.
  final String orderId;

  /// Placed-on timestamp shown in the hero card.
  final String date;

  final OrderStatus status;
  final PickupType pickupType;

  final String buyerName;
  final String buyerLocation;
  final String buyerPhone;
  final String buyerType;

  final List<OrderDetailItem> items;
  final String expectedPickupDate;
  final String buyerNote;

  /// Flat delivery fee in rupees (0 for buyer-pickup orders).
  final int deliveryCharges;

  int get itemsTotal =>
      items.fold(0, (int sum, OrderDetailItem item) => sum + item.total);
  int get totalAmount => itemsTotal + deliveryCharges;

  String get itemsTotalLabel => _rupees(itemsTotal);
  String get deliveryChargesLabel => _rupees(deliveryCharges);
  String get totalAmountLabel => _rupees(totalAmount);

  /// The seeded demo orders My Orders can open. Every row of the list maps
  /// to exactly one entry here, so opening a different row always shows that
  /// order's own buyer, products and totals (SELLER-020).
  static const List<OrderDetail> samples = <OrderDetail>[
    OrderDetail(
      orderId: '#NX4582',
      date: '12 Mar 2024, 10:30 AM',
      status: OrderStatus.accepted,
      pickupType: PickupType.buyerPickup,
      buyerName: 'Akash Stores',
      buyerLocation: 'Salem, Tamil Nadu',
      buyerPhone: '+91 98765 43210',
      buyerType: 'Retailer',
      items: <OrderDetailItem>[
        OrderDetailItem(
          image: 'assets/order/tomatoes.png',
          name: 'Fresh Tomatoes',
          quantity: 20,
          rate: 50,
        ),
        OrderDetailItem(
          image: 'assets/order/chillies.png',
          name: 'Green Chillies',
          quantity: 15,
          rate: 40,
        ),
        OrderDetailItem(
          image: 'assets/order/chillies2.png',
          name: 'Green Chillies',
          quantity: 25,
          rate: 24,
        ),
        OrderDetailItem(
          image: 'assets/order/tomatoes.png',
          name: 'Fresh Tomatoes',
          quantity: 30,
          rate: 50,
        ),
      ],
      expectedPickupDate: '25 Mar 2024',
      buyerNote: 'Please ensure fresh quality and proper\npacking. Call me before ready for pickup.',
    ),
    OrderDetail(
      orderId: '#NX4581',
      date: '12 Mar 2024, 4:20 AM',
      status: OrderStatus.accepted,
      pickupType: PickupType.buyerPickup,
      buyerName: 'Hotel Green Leaf',
      buyerLocation: 'Erode, Tamil Nadu',
      buyerPhone: '+91 98450 12345',
      buyerType: 'Hotel',
      items: <OrderDetailItem>[
        OrderDetailItem(
          image: 'assets/order/tomatoes.png',
          name: 'Fresh Tomatoes',
          quantity: 40,
          rate: 50,
        ),
        OrderDetailItem(
          image: 'assets/order/chillies.png',
          name: 'Green Chillies',
          quantity: 10,
          rate: 40,
        ),
      ],
      expectedPickupDate: '14 Mar 2024',
      buyerNote: 'Please pack the leaves separately.\nReach before 11 AM.',
    ),
    OrderDetail(
      orderId: '#NX4580',
      date: '9 Mar 2024, 1:20 PM',
      status: OrderStatus.pending,
      pickupType: PickupType.delivery,
      buyerName: 'Annapoorna Mess',
      buyerLocation: 'Trichy, Tamil Nadu',
      buyerPhone: '+91 90031 22448',
      buyerType: 'Mess',
      items: <OrderDetailItem>[
        OrderDetailItem(
          image: 'assets/order/tomatoes.png',
          name: 'Fresh Tomatoes',
          quantity: 25,
          rate: 50,
        ),
        OrderDetailItem(
          image: 'assets/order/chillies.png',
          name: 'Green Chillies',
          quantity: 20,
          rate: 40,
        ),
        OrderDetailItem(
          image: 'assets/order/chillies2.png',
          name: 'Green Chillies',
          quantity: 30,
          rate: 22,
        ),
        OrderDetailItem(
          image: 'assets/order/tomatoes.png',
          name: 'Fresh Tomatoes',
          quantity: 30,
          rate: 50,
        ),
        OrderDetailItem(
          image: 'assets/order/chillies.png',
          name: 'Green Chillies',
          quantity: 11,
          rate: 40,
        ),
      ],
      expectedPickupDate: '13 Mar 2024',
      buyerNote: 'Deliver to the mess kitchen gate.\nCall on arrival.',
    ),
    OrderDetail(
      orderId: '#NX4579',
      date: '12 Mar 2024, 4:20 AM',
      status: OrderStatus.confirmed,
      pickupType: PickupType.buyerPickup,
      buyerName: 'Daily Needs',
      buyerLocation: 'Pollachi, Tamil Nadu',
      buyerPhone: '+91 90255 66778',
      buyerType: 'Shop',
      items: <OrderDetailItem>[
        OrderDetailItem(
          image: 'assets/order/tomatoes.png',
          name: 'Fresh Tomatoes',
          quantity: 30,
          rate: 50,
        ),
        OrderDetailItem(
          image: 'assets/order/chillies.png',
          name: 'Green Chillies',
          quantity: 20,
          rate: 40,
        ),
        OrderDetailItem(
          image: 'assets/order/chillies2.png',
          name: 'Green Chillies',
          quantity: 50,
          rate: 22,
        ),
        OrderDetailItem(
          image: 'assets/order/tomatoes.png',
          name: 'Fresh Tomatoes',
          quantity: 10,
          rate: 50,
        ),
      ],
      expectedPickupDate: '15 Mar 2024',
      buyerNote: 'Need clean retail packaging.\nNo plastic covers please.',
    ),
    OrderDetail(
      orderId: '#NX4578',
      date: '12 Mar 2024, 4:20 AM',
      status: OrderStatus.delivered,
      pickupType: PickupType.buyerPickup,
      buyerName: 'Daily Needs',
      buyerLocation: 'Karur, Tamil Nadu',
      buyerPhone: '+91 93456 88990',
      buyerType: 'Trader',
      items: <OrderDetailItem>[
        OrderDetailItem(
          image: 'assets/order/tomatoes.png',
          name: 'Fresh Tomatoes',
          quantity: 50,
          rate: 50,
        ),
        OrderDetailItem(
          image: 'assets/order/chillies.png',
          name: 'Green Chillies',
          quantity: 40,
          rate: 40,
        ),
        OrderDetailItem(
          image: 'assets/order/chillies2.png',
          name: 'Green Chillies',
          quantity: 20,
          rate: 20,
        ),
      ],
      expectedPickupDate: '12 Mar 2024',
      buyerNote: 'Same quality expected for next week\'s order.',
    ),
  ];

  /// The seeded order with [orderId], or null when the id is not one of the
  /// demo rows (e.g. an id handed over by the backend later).
  static OrderDetail? byOrderId(String orderId) {
    for (final OrderDetail order in samples) {
      if (order.orderId == orderId) return order;
    }
    return null;
  }

  /// Resolves the detail data for exactly the selected id. Buyer details are
  /// never taken from a different order: an unknown id with no buyer record
  /// renders an empty buyer card instead of another seller's customer.
  static OrderDetail forOrderId(String orderId) {
    final OrderDetail? seeded = byOrderId(orderId);
    if (seeded != null) return seeded;

    final Order? stored = OrderStore.instance.orderForId(orderId);
    if (stored != null) return OrderDetail.fromOrder(stored);

    return unavailable(orderId);
  }

  /// Builds the details from a real [Order] already loaded for this seller.
  /// All three buyer fields are optional on the wire; missing values stay
  /// empty so the UI can say "Not available" instead of inventing a contact.
  factory OrderDetail.fromOrder(Order order) => OrderDetail(
    orderId: order.orderId,
    date: order.createdAt?.toIso8601String() ?? '',
    status: order.status,
    pickupType: order.pickupType,
    buyerName: (order.buyerName ?? '').trim(),
    buyerLocation: (order.buyerLocation ?? '').trim(),
    buyerPhone: (order.buyerPhone ?? '').trim(),
    buyerType: '',
    items: <OrderDetailItem>[
      for (final OrderItem item in order.items)
        OrderDetailItem(
          image: 'assets/order/ic_tile_box.png',
          name: item.productName,
          quantity: item.quantity,
          rate: item.rate.round(),
        ),
    ],
    expectedPickupDate: order.expectedPickupDate?.toIso8601String() ?? '',
    buyerNote: order.buyerNote ?? '',
    deliveryCharges: order.deliveryCharges.round(),
  );

  /// Neutral placeholder for an id with no data at all. It deliberately
  /// carries no buyer identity — neither name, location nor phone.
  static OrderDetail unavailable(String orderId) => OrderDetail(
    orderId: orderId,
    date: '',
    status: OrderStatus.pending,
    pickupType: PickupType.buyerPickup,
    buyerName: '',
    buyerLocation: '',
    buyerPhone: '',
    buyerType: '',
    items: const <OrderDetailItem>[],
    expectedPickupDate: '',
    buyerNote: '',
  );
}

/// Groups the last three digits so totals read like the design (`\u20B92,840`).
String _rupees(int value) {
  final String digits = value.toString();
  if (digits.length <= 3) return '\u20B9$digits';
  final int cut = digits.length - 3;
  return '\u20B9${digits.substring(0, cut)},${digits.substring(cut)}';
}

/// Small helper that places a text inside the exact Zeplin text box so the
/// glyphs sit at the same vertical offset as the design.
///
/// `height` is the line height Zeplin reports for the layer, so the style gets
/// an explicit `height` (box / font size) with even leading distribution to
/// reproduce the design's half-leading.
///
/// Zeplin boxes hug the text, so the Inter advance plus Flutter's trailing
/// letter spacing can be a hair wider than the box. Every label in the design
/// is single line, so wrapping is disabled instead of widening the box.
class _Label extends StatelessWidget {
  const _Label(
    this.text,
    this.style, {
    super.key,
    required this.width,
    this.height = 25,
  });

  final String text;
  final TextStyle style;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final double? fontSize = style.fontSize;
    final TextStyle effective = fontSize == null || fontSize == 0
        ? style
        : style.copyWith(
            height: height / fontSize,
            leadingDistribution: TextLeadingDistribution.even,
          );
    return SizedBox(
      width: width,
      height: height,
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(text, style: effective, maxLines: 1, softWrap: false),
      ),
    );
  }
}

class _SegmentTabs extends StatelessWidget {
  const _SegmentTabs({required this.pickupType});

  /// The order's own fulfilment mode: the active half of the toggle and the
  /// delivery copy below follow it.
  final PickupType pickupType;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 368,
      height: 45,
      child: Stack(
        children: [
          Container(
            width: 368,
            height: 45,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: const BorderRadius.all(Radius.circular(28)),
              border: Border.all(color: const Color(0x14000000)),
            ),
          ),
          if (pickupType == PickupType.buyerPickup) ...[
            Positioned(
              left: 4,
              top: 4,
              child: Container(
                width: 177,
                height: 37,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: AppColors.orderDark,
                  borderRadius: BorderRadius.all(Radius.circular(23)),
                ),
                child: Text(
                  AppStrings.trOf(context, 'Buyer Pickup'),
                  style: AppTextStyles.orderSegmentActive,
                ),
              ),
            ),
            Positioned(
              left: 238,
              top: 10,
              child: _Label(
                AppStrings.trOf(context, 'Delivery'),
                AppTextStyles.orderSegmentIdle,
                width: 50,
              ),
            ),
          ] else ...[
            Positioned(
              left: 187,
              top: 4,
              child: Container(
                width: 177,
                height: 37,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: AppColors.orderDark,
                  borderRadius: BorderRadius.all(Radius.circular(23)),
                ),
                child: Text(
                  AppStrings.trOf(context, 'Delivery'),
                  style: AppTextStyles.orderSegmentActive,
                ),
              ),
            ),
            Positioned(
              left: 50,
              top: 10,
              child: _Label(
                AppStrings.trOf(context, 'Buyer Pickup'),
                AppTextStyles.orderSegmentIdle,
                width: 92,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Hero copy per order status. TEMPORARY: in-memory only until the order
/// data comes from the database.
String _heroTitle(OrderStatus status) => switch (status) {
  OrderStatus.pending => 'New Order',
  OrderStatus.accepted => 'Order Accepted',
  OrderStatus.confirmed => 'Order Confirmed',
  OrderStatus.delivered => 'Order Delivered',
  OrderStatus.rejected => 'Order Rejected',
  OrderStatus.cancelled => 'Order Cancelled',
};

String _heroCaption(OrderStatus status) => switch (status) {
  OrderStatus.pending => 'Waiting for your response',
  OrderStatus.accepted => 'Waiting for the buyer to arrive',
  OrderStatus.confirmed => 'Pickup code verified with the buyer',
  OrderStatus.delivered => 'Order completed and collected',
  OrderStatus.rejected => 'You declined this order',
  OrderStatus.cancelled => 'This order was cancelled',
};

String _statusPillLabel(OrderStatus status) => switch (status) {
  OrderStatus.pending => 'Active',
  OrderStatus.accepted => 'Accepted',
  OrderStatus.confirmed => 'Confirmed',
  OrderStatus.delivered => 'Completed',
  OrderStatus.rejected => 'Rejected',
  OrderStatus.cancelled => 'Cancelled',
};

/// Progress strip step that is highlighted for [status]: 0 Active while the
/// order waits, 1 Pickup once it is confirmed, 2 Completed when delivered.
/// -1 highlights nothing (rejected).
int _activeStepIndex(OrderStatus status) => switch (status) {
  OrderStatus.pending || OrderStatus.accepted => 0,
  OrderStatus.confirmed => 1,
  OrderStatus.delivered => 2,
  OrderStatus.rejected || OrderStatus.cancelled => -1,
};

class _OrderHero extends StatelessWidget {
  const _OrderHero({
    required this.orderId,
    required this.status,
    required this.date,
  });

  final String orderId;
  final OrderStatus status;

  /// Placed-on timestamp of the order this page shows.
  final String date;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 362,
      height: 210,
      decoration: BoxDecoration(
        borderRadius: const BorderRadius.all(Radius.circular(22)),
        gradient: const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [Color(0xFFC9EA73), Color(0xFFC8EAA5)],
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1A000000),
            offset: Offset(0, 1),
            blurRadius: 3,
          ),
          BoxShadow(
            color: Color(0x17000000),
            offset: Offset(0, 5),
            blurRadius: 5,
          ),
          BoxShadow(
            color: Color(0x0D000000),
            offset: Offset(0, 11),
            blurRadius: 7,
          ),
          BoxShadow(
            color: Color(0x03000000),
            offset: Offset(0, 20),
            blurRadius: 8,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.all(Radius.circular(22)),
        child: Stack(
          children: [
            Positioned(
              left: 238,
              top: -44,
              child: Container(
                width: 164,
                height: 164,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                    colors: [
                      AppColors.orderCircleStart,
                      AppColors.orderCircleEnd,
                    ],
                  ),
                  border: Border.all(color: const Color(0x51FDF9F0)),
                ),
              ),
            ),
            Positioned(
              left: 16,
              top: 12,
              child: _Label(
                AppStrings.trOf(context, 'ORDER $orderId'),
                AppTextStyles.orderId,
                width: 107,
                height: 15,
              ),
            ),
            Positioned(
              left: 16,
              top: 32,
              child: _Label(
                AppStrings.trOf(context, _heroTitle(status)),
                AppTextStyles.orderHeroTitle,
                width: 200,
                height: 34,
              ),
            ),
            Positioned(
              left: 16,
              top: 67,
              child: _Label(
                AppStrings.trOf(context, _heroCaption(status)),
                AppTextStyles.orderHeroCaption,
                width: 240,
                height: 13,
              ),
            ),
            Positioned(
              left: 16,
              top: 90,
              child: _Label(
                date,
                AppTextStyles.orderHeroMeta,
                width: 113,
                height: 13,
              ),
            ),
            Positioned(
              right: 17,
              top: 15,
              child: _StatusPill(label: _statusPillLabel(status)),
            ),
            Positioned(
              left: 17,
              top: 118,
              child: _ProgressStrip(activeIndex: _activeStepIndex(status)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Dark status chip in the hero card: dot + label, sized to its text so the
/// longer labels (Accepted, Confirmed) still fit inside the card.
class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 19,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: const BoxDecoration(
        color: AppColors.orderDark,
        borderRadius: BorderRadius.all(Radius.circular(10)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const _Dot(size: 5, color: AppColors.orderDivider),
          const SizedBox(width: 4),
          Text(
            AppStrings.trOf(context, label),
            maxLines: 1,
            softWrap: false,
            style: AppTextStyles.orderPillLabel.copyWith(
              color: AppColors.orderDivider,
            ),
          ),
        ],
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

class _ProgressStrip extends StatelessWidget {
  const _ProgressStrip({this.activeIndex = 0});

  /// Index of the highlighted step (0 Active, 1 Pickup, 2 Completed);
  /// -1 leaves every step idle, which is how a rejected order reads.
  final int activeIndex;

  static const List<_Step> steps = [
    _Step('Active', _StepIcon.bolt, 38),
    _Step('Pickup', _StepIcon.download, 146),
    _Step('Completed', _StepIcon.flag, 256),
  ];

  static const List<double> centers = [56, 164, 274];

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 332,
      height: 79,
      decoration: const BoxDecoration(
        color: AppColors.orderMint,
        borderRadius: BorderRadius.all(Radius.circular(24)),
      ),
      child: Stack(
        children: [
          const Positioned(
            left: 74,
            top: 33,
            child: CustomPaint(size: Size(182, 1), painter: _DashedLine()),
          ),
          for (int i = 0; i < steps.length; i++)
            Positioned(
              left: steps[i].left,
              top: 16,
              child: _StepCircle(step: steps[i], active: i == activeIndex),
            ),
          for (int i = 0; i < steps.length; i++)
            Positioned(
              left: centers[i] - 30,
              top: 55,
              child: SizedBox(
                width: 60,
                height: 15,
                child: Text(
                  AppStrings.trOf(context, steps[i].label),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: i == activeIndex
                        ? AppColors.orderDark
                        : const Color(0x8C0D3B20),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

enum _StepIcon { bolt, download, flag }

class _Step {
  const _Step(this.label, this.icon, this.left);

  final String label;
  final _StepIcon icon;
  final double left;
}

class _StepCircle extends StatelessWidget {
  const _StepCircle({required this.step, required this.active});

  final _Step step;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final Widget icon;
    switch (step.icon) {
      case _StepIcon.bolt:
        icon = CustomPaint(
          size: const Size(15, 19),
          painter: _BoltPainter(color: AppColors.orderLime),
        );
      case _StepIcon.download:
        icon = Image.asset(
          'assets/order/ic_step_download.png',
          width: 18,
          height: 18,
        );
      case _StepIcon.flag:
        icon = Image.asset(
          'assets/order/ic_step_flag.png',
          width: 16,
          height: 16,
        );
    }
    return Container(
      width: 36,
      height: 36,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: active ? AppColors.orderDark : Colors.white,
        shape: BoxShape.circle,
        border: Border.all(
          color: active ? const Color(0xFFE1F8A4) : const Color(0xFFE9E9E9),
          width: 2,
        ),
      ),
      child: icon,
    );
  }
}

class _BoltPainter extends CustomPainter {
  const _BoltPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final Paint paint = Paint()
      ..color = color
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    final Path path = Path()
      ..moveTo(w * 0.58, h * 0.05)
      ..lineTo(w * 0.27, h * 0.57)
      ..lineTo(w * 0.55, h * 0.57)
      ..lineTo(w * 0.45, h * 0.95)
      ..lineTo(w * 0.84, h * 0.4)
      ..lineTo(w * 0.55, h * 0.4)
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _DashedLine extends CustomPainter {
  const _DashedLine();

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = AppColors.orderDivider
      ..strokeWidth = 1;
    const double dash = 5;
    const double gap = 5;
    double x = 0;
    while (x < size.width) {
      canvas.drawLine(Offset(x, 0), Offset(x + dash, 0), paint);
      x += dash + gap;
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _BuyerCard extends StatelessWidget {
  const _BuyerCard({required this.order});

  /// The selected order's buyer: name, location, phone and buyer type.
  final OrderDetail order;

  /// Empty fields (an order with no buyer record yet) say so explicitly
  /// instead of showing another order's contact details.
  static String _value(BuildContext context, String value) {
    final String trimmed = value.trim();
    return trimmed.isEmpty
        ? AppStrings.trOf(context, 'Not available')
        : trimmed;
  }

  /// Reports contact failures inline. No snackbar timer is involved, so the
  /// message cannot outlive the order this card belongs to.
  void _showError(String message) {
    BuyerContactLauncher.lastError.value = message;
  }

  /// Opens the dialer ([call]) or the SMS composer with the selected order's
  /// validated number. `tel:`/`sms:` always hand off to an external app, so a
  /// call is never placed silently.
  Future<void> _contact({required bool call}) async {
    BuyerContactLauncher.clearError();
    final String? phone = BuyerContactLauncher.normalizePhone(order.buyerPhone);
    if (phone == null) {
      _showError('Buyer phone number is unavailable.');
      return;
    }

    final Uri uri = call
        ? Uri(scheme: 'tel', path: phone)
        : Uri(scheme: 'sms', path: phone);
    try {
      final bool launched = await BuyerContactLauncher.open(uri);
      if (!launched) _showError('Could not open this right now.');
    } catch (_) {
      _showError('Could not open this right now.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 368,
      height: 181,
      decoration: BoxDecoration(
        color: AppColors.orderCardDark,
        borderRadius: const BorderRadius.all(Radius.circular(24)),
        border: Border.all(color: const Color(0x12000000)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1A000000),
            offset: Offset(0, 1),
            blurRadius: 3,
          ),
          BoxShadow(
            color: Color(0x17000000),
            offset: Offset(0, 5),
            blurRadius: 5,
          ),
          BoxShadow(
            color: Color(0x0D000000),
            offset: Offset(0, 12),
            blurRadius: 7,
          ),
          BoxShadow(
            color: Color(0x03000000),
            offset: Offset(0, 21),
            blurRadius: 8,
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            left: 17,
            top: 15,
            child: _Label(
              AppStrings.trOf(context, 'BUYER DETAILS'),
              AppTextStyles.orderSectionLabel,
              width: 102,
              height: 15,
            ),
          ),
          Positioned(
            left: 17,
            top: 44,
            child: Container(
              alignment: Alignment.center,
              width: 64,
              height: 64,
              decoration: const BoxDecoration(
                color: AppColors.orderAvatar,
                borderRadius: BorderRadius.all(Radius.circular(16)),
              ),
              child: const Image(
                image: AssetImage('assets/order/ic_shop.png'),
                width: 30,
                height: 30,
              ),
            ),
          ),
          Positioned(
            left: 95,
            top: 44,
            child: _Label(
              _value(context, order.buyerName),
              AppTextStyles.orderStoreName,
              width: 133,
            ),
          ),
          const Positioned(
            left: 94,
            top: 77,
            child: Image(
              image: AssetImage('assets/order/ic_location.png'),
              width: 9,
              height: 9,
            ),
          ),
          Positioned(
            left: 109,
            top: 75,
            child: _Label(
              _value(context, order.buyerLocation),
              AppTextStyles.orderMuted,
              width: 90,
              height: 13,
            ),
          ),
          const Positioned(
            left: 95,
            top: 96,
            child: Image(
              image: AssetImage('assets/order/ic_phone_sm.png'),
              width: 9,
              height: 12,
            ),
          ),
          Positioned(
            left: 109,
            top: 95,
            child: _Label(
              _value(context, order.buyerPhone),
              AppTextStyles.orderMuted,
              width: 86,
              height: 13,
            ),
          ),
          Positioned(
            left: 241,
            top: 48,
            child: Container(
              width: 61,
              height: 19,
              decoration: const BoxDecoration(
                color: AppColors.orderLime,
                borderRadius: BorderRadius.all(Radius.circular(10)),
              ),
            ),
          ),
          Positioned(
            left: 253,
            top: 45,
            child: _Label(
              AppStrings.trOf(context, order.buyerType),
              AppTextStyles.orderBuyerType,
              width: 49,
              height: 20,
            ),
          ),
          Positioned(
            left: 18,
            top: 122,
            child: GestureDetector(
              key: const Key('buyer-call-button'),
              behavior: HitTestBehavior.opaque,
              onTap: () => unawaited(_contact(call: true)),
              child: Container(
                alignment: Alignment.center,
                width: 162,
                height: 38,
                decoration: BoxDecoration(
                  color: AppColors.orderLime,
                  borderRadius: const BorderRadius.all(Radius.circular(28)),
                  border: Border.all(color: const Color(0x14000000)),
                ),
                child: Stack(
                  children: [
                    const Positioned(
                      left: 58,
                      top: 14,
                      child: Image(
                        image: AssetImage('assets/order/ic_phone.png'),
                        width: 10,
                        height: 12,
                      ),
                    ),
                    Positioned(
                      left: 74,
                      top: 11,
                      child: _Label(
                        AppStrings.trOf(context, 'Call'),
                        AppTextStyles.orderCallLabel,
                        width: 27,
                        height: 17,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: 188,
            top: 122,
            child: GestureDetector(
              key: const Key('buyer-message-button'),
              behavior: HitTestBehavior.opaque,
              onTap: () => unawaited(_contact(call: false)),
              child: Container(
                alignment: Alignment.center,
                width: 162,
                height: 38,
                decoration: BoxDecoration(
                  color: AppColors.orderSecondary,
                  borderRadius: const BorderRadius.all(Radius.circular(28)),
                  border: Border.all(color: const Color(0x14000000)),
                ),
                child: Stack(
                  children: [
                    const Positioned(
                      left: 52,
                      top: 13,
                      child: Image(
                        image: AssetImage('assets/order/ic_message.png'),
                        width: 14,
                        height: 14,
                      ),
                    ),
                    Positioned(
                      left: 72,
                      top: 11,
                      child: _Label(
                        AppStrings.trOf(context, 'Message'),
                        const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.12,
                          color: Colors.white,
                        ),
                        width: 56,
                        height: 17,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          ValueListenableBuilder<String?>(
            valueListenable: BuyerContactLauncher.lastError,
            builder: (BuildContext context, String? error, _) {
              if (error == null) return const SizedBox.shrink();
              return Positioned(
                left: 18,
                top: 162,
                child: _Label(
                  AppStrings.trOf(context, error),
                  const TextStyle(fontSize: 10, color: Color(0xFFB7C9A8)),
                  key: const Key('buyer-contact-error'),
                  width: 332,
                  height: 12,
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Order Items card: lists the selected order's own products and
/// quantities. Its height grows with the line count ([heightFor]); the
/// Order Details layout shifts everything below by the same delta.
class _ItemsCard extends StatelessWidget {
  const _ItemsCard({required this.order});

  final OrderDetail order;

  /// Height of the card in the design for three rows (the reference the
  /// artboard offsets below are measured from).
  static const double designHeight = 260;

  /// Card height for [itemCount] rows: first row at y=58, rows pitched 63
  /// apart, 17px bottom padding (58 + 59 + 63*(n-1) + 17 = 71 + 63n).
  static double heightFor(int itemCount) => 71.0 + 63 * itemCount;

  @override
  Widget build(BuildContext context) {
    final List<OrderDetailItem> items = order.items;
    return Container(
      width: 368,
      height: heightFor(items.length),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.all(Radius.circular(24)),
        border: Border.all(color: const Color(0x12000000)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1A9E9E9E),
            offset: Offset(0, 2),
            blurRadius: 4,
          ),
          BoxShadow(
            color: Color(0x179E9E9E),
            offset: Offset(0, 7),
            blurRadius: 7,
          ),
          BoxShadow(
            color: Color(0x0D9E9E9E),
            offset: Offset(0, 16),
            blurRadius: 10,
          ),
          BoxShadow(
            color: Color(0x039E9E9E),
            offset: Offset(0, 29),
            blurRadius: 11,
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            left: 17,
            top: 17,
            child: Container(
              alignment: Alignment.center,
              width: 30,
              height: 30,
              decoration: const BoxDecoration(
                color: AppColors.orderTile,
                borderRadius: BorderRadius.all(Radius.circular(10)),
              ),
              child: const Image(
                image: AssetImage('assets/order/ic_tile_box.png'),
                width: 18,
                height: 18,
              ),
            ),
          ),
          Positioned(
            left: 56,
            top: 19,
            child: _Label(
              AppStrings.trOf(context, 'Order Items'),
              AppTextStyles.orderCardTitle,
              width: 98,
            ),
          ),
          for (int i = 0; i < items.length; i++)
            Positioned(
              left: 16,
              top: 58 + i * 63.0,
              child: _ItemRow(
                image: items[i].image,
                name: items[i].name,
                qty: items[i].quantityLabel,
                rate: items[i].rateLabel,
                price: items[i].totalLabel,
              ),
            ),
        ],
      ),
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({
    required this.image,
    required this.name,
    required this.qty,
    required this.rate,
    required this.price,
  });

  final String image;
  final String name;
  final String qty;
  final String rate;
  final String price;

  @override
  Widget build(BuildContext context) {
    return Container(
      alignment: Alignment.center,
      width: 331,
      height: 59,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.all(Radius.circular(14)),
        border: Border.all(color: const Color(0x12000000)),
      ),
      child: Stack(
        children: [
          Positioned(
            left: 5,
            top: 5,
            child: ClipRRect(
              borderRadius: const BorderRadius.all(Radius.circular(10)),
              child: Image(image: AssetImage(image), width: 49, height: 49),
            ),
          ),
          Positioned(
            left: 67,
            top: 8,
            child: _Label(name, AppTextStyles.orderItemName, width: 120),
          ),
          Positioned(
            left: 67,
            top: 26,
            child: _Label(qty, AppTextStyles.orderItemMeta, width: 60),
          ),
          Positioned(
            left: 206,
            top: 18,
            child: _Label(rate, AppTextStyles.orderItemMeta, width: 58),
          ),
          Positioned(
            left: 264,
            top: 19,
            child: _Label(price, AppTextStyles.orderItemPrice, width: 60),
          ),
        ],
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.order});

  /// The selected order's own totals: items total, delivery charges and
  /// grand total (derived from its item lines, so they always add up).
  final OrderDetail order;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 368,
      height: 206,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.all(Radius.circular(24)),
        border: Border.all(color: const Color(0x12000000)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1A9E9E9E),
            offset: Offset(0, 2),
            blurRadius: 4,
          ),
          BoxShadow(
            color: Color(0x179E9E9E),
            offset: Offset(0, 7),
            blurRadius: 7,
          ),
          BoxShadow(
            color: Color(0x0D9E9E9E),
            offset: Offset(0, 16),
            blurRadius: 10,
          ),
          BoxShadow(
            color: Color(0x039E9E9E),
            offset: Offset(0, 29),
            blurRadius: 11,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.all(Radius.circular(24)),
        child: Stack(
          children: [
            Positioned(
              left: 17,
              top: 17,
              child: Container(
                alignment: Alignment.center,
                width: 30,
                height: 30,
                decoration: const BoxDecoration(
                  color: AppColors.orderTile,
                  borderRadius: BorderRadius.all(Radius.circular(10)),
                ),
                child: const Image(
                  image: AssetImage('assets/order/ic_tile_box2.png'),
                  width: 18,
                  height: 18,
                ),
              ),
            ),
            Positioned(
              left: 56,
              top: 19,
              child: _Label(
                AppStrings.trOf(context, 'Order Summary'),
                AppTextStyles.orderCardTitle,
                width: 128,
              ),
            ),
            Positioned(
              left: 16,
              top: 64,
              child: Container(
                width: 330,
                height: 72,
                color: AppColors.orderPale,
              ),
            ),
            Positioned(
              left: 32,
              top: 76,
              child: _Label(
                AppStrings.trOf(context, 'Items Total'),
                AppTextStyles.orderRowLabel,
                width: 120,
              ),
            ),
            Positioned(
              left: 287,
              top: 76,
              child: _Label(
                order.itemsTotalLabel,
                AppTextStyles.orderRowValue,
                width: 65,
              ),
            ),
            Positioned(
              left: 32,
              top: 105,
              child: _Label(
                AppStrings.trOf(context, 'Delivery Charges'),
                AppTextStyles.orderRowLabel,
                width: 140,
              ),
            ),
            Positioned(
              left: 318,
              top: 104,
              child: _Label(
                order.deliveryChargesLabel,
                AppTextStyles.orderRowValue,
                width: 30,
              ),
            ),
            Positioned(
              left: 16,
              top: 136,
              child: Container(
                width: 330,
                height: 51,
                color: AppColors.orderBand,
              ),
            ),
            Positioned(
              left: 32,
              top: 148,
              child: _Label(
                AppStrings.trOf(context, 'Total Amount'),
                AppTextStyles.orderTotalLabel,
                width: 120,
              ),
            ),
            Positioned(
              left: 264,
              top: 148,
              child: _Label(
                order.totalAmountLabel,
                AppTextStyles.orderTotalValue,
                width: 84,
              ),
            ),
            Positioned(
              left: 32,
              top: 188,
              child: _Label(
                AppStrings.trOf(context, 'Prices shown are at time of purchase'),
                AppTextStyles.orderRowLabel.copyWith(
                  fontSize: 10,
                  color: const Color(0x99000000),
                ),
                width: 280,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DeliveryCard extends StatelessWidget {
  const _DeliveryCard({required this.order});

  /// The selected order's fulfilment mode, expected pickup date and the
  /// buyer's note.
  final OrderDetail order;

  @override
  Widget build(BuildContext context) {
    final bool isDelivery = order.pickupType == PickupType.delivery;
    return Container(
      width: 368,
      height: 324,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.all(Radius.circular(24)),
        border: Border.all(color: const Color(0x12000000)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1A9E9E9E),
            offset: Offset(0, 2),
            blurRadius: 4,
          ),
          BoxShadow(
            color: Color(0x179E9E9E),
            offset: Offset(0, 7),
            blurRadius: 7,
          ),
          BoxShadow(
            color: Color(0x0D9E9E9E),
            offset: Offset(0, 16),
            blurRadius: 10,
          ),
          BoxShadow(
            color: Color(0x039E9E9E),
            offset: Offset(0, 29),
            blurRadius: 11,
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            left: 17,
            top: 17,
            child: Container(
              alignment: Alignment.center,
              width: 30,
              height: 30,
              decoration: const BoxDecoration(
                color: AppColors.orderTile,
                borderRadius: BorderRadius.all(Radius.circular(10)),
              ),
              child: const Image(
                image: AssetImage('assets/order/ic_tile_truck.png'),
                width: 16,
                height: 16,
              ),
            ),
          ),
          Positioned(
            left: 56,
            top: 19,
            child: _Label(
              AppStrings.trOf(context, 'Delivery Details'),
              AppTextStyles.orderCardTitle,
              width: 128,
            ),
          ),
          Positioned(
            left: 16,
            top: 64,
            child: Container(
              width: 330,
              height: 123,
              decoration: const BoxDecoration(
                color: AppColors.orderPale,
                borderRadius: BorderRadius.all(Radius.circular(18)),
              ),
              child: Stack(
                children: [
                  Positioned(
                    left: 16,
                    top: 13,
                    child: Container(
                      alignment: Alignment.center,
                      width: 38,
                      height: 38,
                      decoration: const BoxDecoration(
                        color: Color(0xFFFFF0C8),
                        borderRadius: BorderRadius.all(Radius.circular(10)),
                      ),
                      child: const Image(
                        image: AssetImage('assets/order/ic_box.png'),
                        width: 20,
                        height: 20,
                      ),
                    ),
                  ),
                  Positioned(
                    left: 63,
                    top: 5,
                    child: _Label(
                      AppStrings.trOf(
                        context,
                        isDelivery ? 'Home Delivery' : 'Buyer Pickup',
                      ),
                      AppTextStyles.orderSubTitle,
                      width: 140,
                    ),
                  ),
                  Positioned(
                    left: 63,
                    top: 26,
                    child: SizedBox(
                      width: 221,
                      height: 30,
                      child: Text(
                        AppStrings.trOf(
                          context,
                          isDelivery
                              ? 'Delivery partner will drop the order at\nyour delivery address'
                              : 'Buyer will pick up the order  from your\nlocation',
                        ),
                        style: AppTextStyles.orderSubText,
                      ),
                    ),
                  ),
                  Positioned(
                    left: 16,
                    top: 71,
                    child: Container(
                      alignment: Alignment.center,
                      width: 38,
                      height: 38,
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.all(Radius.circular(10)),
                      ),
                      child: const Image(
                        image: AssetImage('assets/order/ic_calendar.png'),
                        width: 20,
                        height: 20,
                      ),
                    ),
                  ),
                  Positioned(
                    left: 63,
                    top: 69,
                    child: _Label(
                      AppStrings.trOf(context, 'Expected Pickup Date'),
                      AppTextStyles.orderSubText,
                      width: 160,
                    ),
                  ),
                  Positioned(
                    left: 63,
                    top: 86,
                    child: _Label(
                      order.expectedPickupDate,
                      AppTextStyles.orderDate,
                      width: 100,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            left: 17,
            top: 204,
            child: Container(
              alignment: Alignment.center,
              width: 30,
              height: 30,
              decoration: const BoxDecoration(
                color: AppColors.orderTile,
                borderRadius: BorderRadius.all(Radius.circular(10)),
              ),
              child: const Image(
                image: AssetImage('assets/order/ic_tile_notes.png'),
                width: 16,
                height: 16,
              ),
            ),
          ),
          Positioned(
            left: 56,
            top: 205,
            child: _Label(
              AppStrings.trOf(context, 'Buyer Note'),
              AppTextStyles.orderCardTitle,
              width: 90,
            ),
          ),
          Positioned(
            left: 16,
            top: 243,
            child: Container(
              width: 330,
              height: 61,
              decoration: const BoxDecoration(
                color: AppColors.orderNoteBg,
                borderRadius: BorderRadius.all(Radius.circular(12)),
              ),
              child: Stack(
                children: [
                  Positioned(
                    left: 13,
                    top: 11,
                    child: Container(
                      alignment: Alignment.center,
                      width: 38,
                      height: 38,
                      decoration: const BoxDecoration(
                        color: AppColors.orderNoteTile,
                        borderRadius: BorderRadius.all(Radius.circular(10)),
                      ),
                      child: const Image(
                        image: AssetImage('assets/order/ic_notes.png'),
                        width: 21,
                        height: 21,
                      ),
                    ),
                  ),
                  Positioned(
                    left: 63,
                    top: 13,
                    child: SizedBox(
                      width: 256,
                      height: 34,
                      child: Text(
                        AppStrings.trOf(context, order.buyerNote),
                        style: AppTextStyles.orderNoteText,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SlideAccept extends StatefulWidget {
  const _SlideAccept({required this.label, required this.onAccept});

  /// Status-dependent slide label, e.g. "Slide to accept order".
  final String label;

  /// Runs the status transition for the current order status.
  final VoidCallback onAccept;

  @override
  State<_SlideAccept> createState() => _SlideAcceptState();
}

class _SlideAcceptState extends State<_SlideAccept>
    with SingleTickerProviderStateMixin {
  static const double _start = 4;
  static const double _end = 310;
  static const double _travel = _end - _start;
  static const double _threshold = _start + _travel * 0.3;

  late final AnimationController _controller;
  double _knobX = _start;

  @override
  void initState() {
    super.initState();
    _controller =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 220),
        )..addListener(() {
          setState(() {
            _knobX = _start + _travel * _controller.value;
          });
        });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDragUpdate(DragUpdateDetails details) {
    _controller.stop();
    setState(() {
      _knobX = (_knobX + details.delta.dx).clamp(_start, _end);
    });
  }

  void _onDragEnd(DragEndDetails details) {
    if (_knobX >= _threshold || details.velocity.pixelsPerSecond.dx > 300) {
      setState(() => _knobX = _end);
      widget.onAccept();
      return;
    }
    _controller.value = ((_knobX - _start) / _travel).clamp(0.0, 1.0);
    _controller.reverse();
  }

  @override
  Widget build(BuildContext context) {
    return HoverPress.slide(
      child: SlideDragDetector(
        onTap: widget.onAccept,
        onUpdate: _onDragUpdate,
        onEnd: _onDragEnd,
        child: Container(
          width: 364,
          height: 58,
          decoration: BoxDecoration(
            borderRadius: const BorderRadius.all(Radius.circular(28)),
            gradient: const LinearGradient(
              colors: [AppColors.orderSlideStart, AppColors.orderSlideEnd],
            ),
            border: Border.all(color: const Color(0x14000000)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x1A000000),
                offset: Offset(0, 10),
                blurRadius: 22,
              ),
              BoxShadow(
                color: Color(0x17000000),
                offset: Offset(0, 40),
                blurRadius: 40,
              ),
              BoxShadow(
                color: Color(0x0D000000),
                offset: Offset(0, 90),
                blurRadius: 54,
              ),
            ],
          ),
          child: Stack(
            children: [
              Positioned(
                left: _knobX,
                top: 4,
                child: Container(
                  alignment: Alignment.center,
                  width: 50,
                  height: 50,
                  decoration: const BoxDecoration(
                    color: AppColors.orderSlideLime,
                    shape: BoxShape.circle,
                  ),
                  child: const Image(
                    image: AssetImage('assets/order/ic_slide.png'),
                    width: 26,
                    height: 26,
                  ),
                ),
              ),
              Positioned(
                left: 112,
                top: 15,
                child: _Label(
                  AppStrings.trOf(context, widget.label),
                  AppTextStyles.orderSlideLabel,
                  width: 220,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
