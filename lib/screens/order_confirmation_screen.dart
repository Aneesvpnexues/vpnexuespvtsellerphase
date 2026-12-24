import 'package:flutter/material.dart';

import '../data/currency.dart';
import '../data/order_store.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../widgets/app_navigation.dart';
import '../widgets/design_canvas.dart';
import '../widgets/hover_press.dart';
import '../widgets/page_header.dart';

/// Order Details — completed confirmation state. Replica of Zeplin
/// "Android Compact - 259".
///
/// This is the final page of the buyer-pickup flow: the seller reaches it after
/// entering a 4-digit pickup code on the pickup-code state (154) — any code is
/// accepted for now, there is no backend yet. It shows the completed check, the
/// wallet credit and a simple "Back to orders" pill that returns to the My
/// Orders tab and keeps the order delivered.
///
/// The buyer name, item count and wallet credit come from [order] when the
/// navigation passes one. Without it the screen stays neutral — it shows
/// the passed [orderId] (if any) and never invents another order's buyer,
/// item count or amount (BUG-013).
///
/// Built against a 412x917 artboard, sharing the 154/165 header and segment
/// tabs. Geometry is measured from the design PNG at 2x.
class OrderConfirmationScreen extends StatelessWidget {
  const OrderConfirmationScreen({super.key, this.orderId = '', this.order});

  static const double designWidth = 412;
  static const double designHeight = 917;
  static const double trimTop = 49;

  /// Order that was completed; "Back to orders" marks it delivered.
  final String orderId;

  /// The completed order, when the flow had it — drives the caption,
  /// "· N items" reference and the wallet credit.
  final Order? order;

  /// Reference shown under the check: the order's own id when known.
  String get _referenceId =>
      order?.orderId.isNotEmpty == true ? order!.orderId : orderId;

  /// Number of product lines on the completed order, or null when the
  /// count is unknown (no order, or its lines were never loaded) — the
  /// reference then omits the count instead of guessing one.
  int? get _itemCount {
    final Order? completed = order;
    if (completed == null || completed.items.isEmpty) return null;
    return completed.itemCount;
  }

  /// Amount credited to the wallet, or null when no order was passed.
  ///
  /// Mirrors the repository guard: loaded lines price the order from
  /// [Order.finalTotal]; a bare backend row prices it from the stored
  /// totals, so the card never credits the delivery charge alone.
  double? get _walletAmount {
    final Order? completed = order;
    if (completed == null) return null;
    return completed.items.isNotEmpty
        ? completed.finalTotal
        : completed.totalAmount + completed.deliveryCharges;
  }

  String get _amountLabel {
    final double? amount = _walletAmount;
    return amount == null ? '\u2014' : formatAmount(amount);
  }

  /// Buyer that collected the order, or null when unknown.
  String? get _buyerLabel {
    final String? name = order?.buyerName?.trim();
    if (name != null && name.isNotEmpty) return name;
    final String buyerId = order?.buyerId.trim() ?? '';
    if (buyerId.isNotEmpty) return buyerId;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.homeBg,
      body: SafeArea(
        bottom: false,
        child: DesignCanvas(
          designWidth: designWidth,
          designHeight: designHeight,
          trimTop: trimTop,
          child: DefaultTextStyle(
            style: const TextStyle(fontFamily: 'Roboto'),
            child: Stack(
              children: [
                const Positioned(
                  left: 0,
                  top: 73,
                  child: PageHeader(title: 'Order Details'),
                ),
                Positioned(
                  left: 22,
                  top: 117,
                  child: _SegmentTabs(
                    pickupType: order?.pickupType ?? PickupType.buyerPickup,
                  ),
                ),
                const Positioned(left: 22, top: 201, child: _Divider()),
                const Positioned(left: 125, top: 203.5, child: _SuccessBadge()),
                const Positioned(
                  left: 0,
                  right: 0,
                  top: 380,
                  child: _OrderCompleted(),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  top: 420,
                  child: _CollectedCaption(buyer: _buyerLabel),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  top: 441,
                  child: _OrderReference(
                    orderId: _referenceId,
                    itemCount: _itemCount,
                  ),
                ),
                Positioned(
                  left: 22,
                  top: 477.5,
                  child: _WalletCard(amount: _amountLabel),
                ),
                Positioned(
                  left: 22,
                  top: 834,
                  child: _BackButton(orderId: _referenceId),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SegmentTabs extends StatelessWidget {
  const _SegmentTabs({required this.pickupType});

  /// The completed order's own fulfilment mode: which half is active.
  final PickupType pickupType;

  @override
  Widget build(BuildContext context) {
    final bool pickup = pickupType == PickupType.buyerPickup;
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
          Positioned(
            left: pickup ? 4 : 187,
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
                pickup ? 'Buyer Pickup' : 'Delivery',
                style: AppTextStyles.orderSegmentActiveOnDark,
              ),
            ),
          ),
          Positioned(
            left: pickup ? 238 : 44,
            top: 10,
            child: _Label(
              pickup ? 'Delivery' : 'Buyer Pickup',
              AppTextStyles.orderSegmentIdle,
              width: pickup ? 50 : 96,
            ),
          ),
        ],
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text, this.style, {required this.width});

  final String text;
  final TextStyle style;
  final double width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: 25,
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(text, style: style, maxLines: 1, softWrap: false),
      ),
    );
  }
}

/// The faint hairline that separates the segment tabs from the completed
/// state, spanning the design's content width.
class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) {
    return Container(width: 368, height: 1, color: const Color(0xFFEFF1E4));
  }
}

/// Pale-lime outer rings with a dark-green disc and a lime check mark.
class _SuccessBadge extends StatelessWidget {
  const _SuccessBadge();

  static const double _size = 154;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: _size,
      height: _size,
      child: Stack(
        children: const [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Color(0xFFEDF6D1),
                shape: BoxShape.circle,
              ),
            ),
          ),
          Positioned(
            left: 13,
            top: 13,
            child: SizedBox(
              width: 128,
              height: 128,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Color(0xFFE3F1CC),
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
          Positioned(
            left: 26,
            top: 26,
            child: SizedBox(
              width: 102,
              height: 102,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColors.orderDark,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
          Positioned.fill(child: CustomPaint(painter: _CheckPainter())),
        ],
      ),
    );
  }
}

class _CheckPainter extends CustomPainter {
  const _CheckPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = AppColors.orderDivider
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    final Path path = Path()
      ..moveTo(61.5, 77.5)
      ..lineTo(71, 88)
      ..lineTo(93.5, 65.5);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _OrderCompleted extends StatelessWidget {
  const _OrderCompleted();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Text(
        'Order completed',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 26,
          fontWeight: FontWeight.w700,
          height: 34 / 26,
          leadingDistribution: TextLeadingDistribution.even,
          color: AppColors.textPrimary,
        ),
      ),
    );
  }
}

class _CollectedCaption extends StatelessWidget {
  const _CollectedCaption({required this.buyer});

  /// Buyer credited with collecting the order; null stays neutral.
  final String? buyer;

  @override
  Widget build(BuildContext context) {
    final String? name = buyer;
    return Center(
      child: Text(
        name == null || name.isEmpty
            ? 'Order collected.'
            : '$name collected the order.',
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w400,
          height: 18 / 14,
          leadingDistribution: TextLeadingDistribution.even,
          color: Color(0xFF7F8078),
        ),
      ),
    );
  }
}

class _OrderReference extends StatelessWidget {
  const _OrderReference({required this.orderId, required this.itemCount});

  /// Order number; empty when the caller never identified the order.
  final String orderId;

  /// Product lines it carried; null when the count is unknown.
  final int? itemCount;

  @override
  Widget build(BuildContext context) {
    if (orderId.isEmpty && itemCount == null) {
      return const SizedBox.shrink();
    }
    final String itemsLabel = itemCount == 1 ? 'item' : 'items';
    return Center(
      child: RichText(
        textAlign: TextAlign.center,
        text: TextSpan(
          style: const TextStyle(
            fontFamily: 'Roboto',
            fontSize: 13,
            fontWeight: FontWeight.w400,
            height: 18 / 13,
            color: Color(0xFF7F8078),
          ),
          children: [
            if (orderId.isNotEmpty) ...<TextSpan>[
              const TextSpan(text: 'Order '),
              TextSpan(
                text: orderId,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.2,
                  color: AppColors.orderIdGreen,
                ),
              ),
            ],
            if (itemCount != null)
              TextSpan(
                text: orderId.isEmpty
                    ? '$itemCount $itemsLabel'
                    : ' \u00B7 $itemCount $itemsLabel',
              ),
          ],
        ),
      ),
    );
  }
}

class _WalletCard extends StatelessWidget {
  const _WalletCard({required this.amount});

  /// Credited amount, already formatted (`₹2,840`).
  final String amount;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 362,
      height: 76,
      decoration: const BoxDecoration(
        borderRadius: BorderRadius.all(Radius.circular(20)),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0B341B), Color(0xFF1E6A38)],
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            left: 16,
            top: 16,
            child: Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                color: AppColors.orderDivider,
                borderRadius: BorderRadius.all(Radius.circular(12)),
              ),
              child: const CustomPaint(
                size: Size(22, 18),
                painter: _WalletIconPainter(),
              ),
            ),
          ),
          const Positioned(
            left: 76,
            top: 15,
            child: Text(
              'Added to your wallet',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                height: 15 / 12,
                leadingDistribution: TextLeadingDistribution.even,
                color: Color(0xFF8FA89A),
              ),
            ),
          ),
          Positioned(
            left: 76,
            top: 34,
            child: Text(
              amount,
              style: const TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w700,
                height: 30 / 26,
                leadingDistribution: TextLeadingDistribution.even,
                color: AppColors.orderDivider,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WalletIconPainter extends CustomPainter {
  const _WalletIconPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = AppColors.orderDark
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(1, 1, size.width - 2, size.height - 2),
        const Radius.circular(4),
      ),
      paint,
    );
    canvas.drawLine(
      Offset(size.width - 6.5, size.height * 0.3),
      Offset(size.width - 6.5, size.height * 0.7),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _BackButton extends StatelessWidget {
  const _BackButton({required this.orderId});

  final String orderId;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      // The order is complete and collected at this point: mark it delivered
      // locally on the way back to the list. An empty id stamps nothing —
      // goToOrdersRoot then only navigates.
      onTap: () => goToOrdersRoot(
        context,
        completedOrderId: orderId.isEmpty ? null : orderId,
      ),
      child: HoverPress.button(
        child: Container(
          width: 368,
          height: 58,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            color: AppColors.orderDark,
            borderRadius: BorderRadius.all(Radius.circular(29)),
          ),
          child: const Text(
            'Back to orders',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.2,
              color: AppColors.orderDivider,
            ),
          ),
        ),
      ),
    );
  }
}
