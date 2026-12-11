import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/currency.dart';
import '../data/order_date_format.dart';
import '../data/order_filter.dart';
import '../data/order_store.dart';
import '../data/seller_order_repository.dart';
import '../l10n/app_strings.dart';
import '../services/buyer_contact_launcher.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../widgets/app_navigation.dart';
import '../widgets/design_canvas.dart';
import '../widgets/hover_press.dart';
import '../widgets/order_item_image.dart';
import '../widgets/page_header.dart';
import '../widgets/slide_drag_detector.dart';

/// Order Details — Zeplin "Android Compact - 135"
/// (project 6a8d49709e27bd8b35213d35,
/// screen 6ad1ae16aa9fda71b12bf121).
///
/// Built against a 412-wide artboard with balanced 22px horizontal margins and
/// consistent 16px vertical card spacing. Slide-to-accept hands over to
/// [OrderPickupCodeScreen]; "Reject order" asks for confirmation and returns
/// to the Closed tab in My Orders.
///
/// Every section renders the [Order] that [orderId] resolves to — buyer,
/// product lines, quantities, prices and totals are all read from that one
/// object, which is the same object My Orders listed, so opening a different
/// row always shows *that* order's own summary (BUG-015).
class OrderDetailsScreen extends StatelessWidget {
  const OrderDetailsScreen({
    super.key,
    this.orderId = '#NX4582',
    this.initialStatus = OrderStatus.pending,
  });

  static const double designWidth = 412;
  static const double designHeight = 1600;
  static const double trimTop = 49;

  /// Order this page shows; also the key the local status store tracks.
  final String orderId;

  /// Status the order was opened with — kept optional for callers that seed
  /// an initial status before the store emits updates.
  final OrderStatus initialStatus;

  Future<void> _confirmReject(BuildContext context) async {
    final bool? reject = await showDialog<bool>(
      context: context,
      barrierColor: const Color(0x66000000),
      builder: (BuildContext dialogContext) => const _RejectConfirmDialog(),
    );
    if (reject != true || !context.mounted) return;

    await SellerOrderRepository.instance.updateStatus(
      orderId,
      OrderStatus.rejected,
    );
    if (!context.mounted) return;
    goToOrdersRoot(context, initialFilter: OrderFilter.closed);
  }

  /// Bottom slide action for the order's current status.
  ///
  /// pending   -> marks accepted and opens the pickup code (OTP) screen
  /// accepted  -> opens the pickup code screen, the OTP there confirms it
  /// confirmed -> marks delivered and opens the completed state
  Future<void> _onSlide(
    BuildContext context,
    OrderStatus status,
    Order order,
  ) async {
    switch (status) {
      case OrderStatus.pending:
        unawaited(
          SellerOrderRepository.instance.updateStatus(
            orderId,
            OrderStatus.accepted,
            order: order,
          ),
        );
        goToOrderPickupCode(context, orderId: orderId, order: order);
        return;
      case OrderStatus.accepted:
        goToOrderPickupCode(context, orderId: orderId, order: order);
        return;
      case OrderStatus.confirmed:
        try {
          await SellerOrderRepository.instance.markDelivered(
            orderId,
            order: order,
          );
        } catch (error) {
          if (!context.mounted) return;
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(error.toString())));
          return;
        }
        if (!context.mounted) return;
        final Order completed =
            OrderStore.instance.orderById(orderId) ??
            order.copyWith(status: OrderStatus.delivered);
        goToOrderConfirmation(context, orderId: orderId, order: completed);
        return;
      case OrderStatus.delivered:
      case OrderStatus.rejected:
      case OrderStatus.cancelled:
        return;
    }
  }

  /// Slide label for [status]; null hides the bar because the order is
  /// already finished (delivered, rejected or cancelled).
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
    // Rebuild straight from the local status store so the page (hero,
    // progress strip, actions) reflects the move immediately.
    return AnimatedBuilder(
      animation: OrderStore.instance,
      builder: (BuildContext context, _) {
        final Order? order = OrderStore.instance.orderById(orderId);
        if (order == null) return const _OrderNotFound();

        final OrderStatus status = OrderStore.instance.statusOf(
          orderId,
          fallback: order.status,
        );
        final bool isReadOnlyTestOrder =
            SellerOrderRepository.isReadOnlyTestOrderSession;
        final String? slideLabel = isReadOnlyTestOrder
            ? null
            : _slideLabelFor(status);
        final bool canReject =
            !isReadOnlyTestOrder &&
            (status == OrderStatus.pending || status == OrderStatus.accepted);

        // Delivered orders show the moment the status changed, not the
        // original order date (BUG-002); My Orders renders the exact same
        // timestamp through the same shared helper (BUG-019).
        final DateTime? heroDate = OrderStore.instance.displayTimestampFor(
          order,
          status: status,
        );

        const double headerTop = 73;
        const double segmentTop = 117;
        const double heroTop = 178;
        const double heroHeight = 214;
        const double buyerTop = heroTop + heroHeight + 16;
        const double buyerHeight = 184;
        const double itemsTop = buyerTop + buyerHeight + 16;
        final double itemsHeight = _ItemsCard.heightFor(order.itemCount);
        final double summaryTop = itemsTop + itemsHeight + 16;
        const double summaryHeight = 222;
        final double deliveryTop = summaryTop + summaryHeight + 16;
        const double deliveryHeight = 338;
        final double actionsTop = deliveryTop + deliveryHeight + 20;
        final double slideTop = canReject ? actionsTop + 48 + 16 : actionsTop;

        double canvasHeight = deliveryTop + deliveryHeight + 28;
        if (isReadOnlyTestOrder) {
          canvasHeight = actionsTop + _ReadOnlyTestNotice.height + 28;
        } else if (slideLabel != null) {
          canvasHeight = slideTop + 58 + 28;
        } else if (canReject) {
          canvasHeight = actionsTop + 48 + 28;
        }

        return Scaffold(
          backgroundColor: AppColors.homeBg,
          body: SafeArea(
            bottom: false,
            child: DesignCanvas(
              scrollKey: const ValueKey<String>('order-details-scroll'),
              designWidth: designWidth,
              designHeight: canvasHeight,
              trimTop: trimTop,
              child: Stack(
                children: [
                  Positioned(
                    left: 0,
                    top: headerTop,
                    child: PageHeader(
                      title: AppStrings.trOf(context, 'Order Details'),
                    ),
                  ),
                  Positioned(
                    left: 22,
                    top: segmentTop,
                    child: _SegmentTabs(pickupType: order.pickupType),
                  ),
                  Positioned(
                    left: 22,
                    top: heroTop,
                    child: _OrderHero(
                      orderId: orderId,
                      status: status,
                      date: heroDate,
                    ),
                  ),
                  Positioned(
                    left: 22,
                    top: buyerTop,
                    child: _BuyerCard(order: order),
                  ),
                  Positioned(
                    left: 22,
                    top: itemsTop,
                    child: _ItemsCard(order: order),
                  ),
                  Positioned(
                    left: 22,
                    top: summaryTop,
                    child: _SummaryCard(order: order),
                  ),
                  Positioned(
                    left: 22,
                    top: deliveryTop,
                    child: _DeliveryCard(order: order),
                  ),
                  if (canReject)
                    Positioned(
                      left: 22,
                      top: actionsTop,
                      width: 368,
                      height: 48,
                      child: _RejectButton(
                        onTap: () => unawaited(_confirmReject(context)),
                      ),
                    ),
                  if (isReadOnlyTestOrder)
                    Positioned(
                      left: 22,
                      top: actionsTop,
                      width: 368,
                      height: _ReadOnlyTestNotice.height,
                      child: const _ReadOnlyTestNotice(),
                    ),
                  if (slideLabel != null)
                    Positioned(
                      left: 22,
                      top: slideTop,
                      child: _SlideAccept(
                        label: slideLabel,
                        onAccept: () => unawaited(_onSlide(context, status, order)),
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

/// A test session without the dedicated data-write flag cannot change existing
/// backend orders. The notice replaces the normal order actions instead of
/// leaving controls that appear tappable but have no authorised effect.
class _ReadOnlyTestNotice extends StatelessWidget {
  const _ReadOnlyTestNotice();

  static const double height = 48;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label:
          'Development test mode. These existing orders are available for viewing only.',
      child: Container(
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: AppColors.attentionAmberBg,
          borderRadius: const BorderRadius.all(Radius.circular(14)),
          border: Border.all(color: const Color(0x667B5B0D)),
        ),
        child: const Row(
          children: <Widget>[
            Icon(
              Icons.visibility_outlined,
              size: 18,
              color: AppColors.attentionAmber,
            ),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'Development mode: existing orders are view only.',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.2,
                  fontWeight: FontWeight.w600,
                  color: AppColors.attentionAmber,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OrderNotFound extends StatelessWidget {
  const _OrderNotFound();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.homeBg,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.error_outline,
                  size: 42,
                  color: AppColors.tabGray,
                ),
                const SizedBox(height: 12),
                const Text(
                  'Order not found',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'This order is not available for this seller.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14, color: AppColors.tabGray),
                ),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: () => goToOrders(context),
                  child: const Text('Back to orders'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Destructive "Reject order" action below the content cards.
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
              const SizedBox(width: 8),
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

/// Small helper that places a text inside a Zeplin text box so the glyphs sit
/// at the expected vertical offset without clipping or wrapping.
class _Label extends StatelessWidget {
  const _Label(
    this.text,
    this.style, {
    super.key,
    required this.width,
    this.height = 25,
    this.alignment = Alignment.centerLeft,
  });

  final String text;
  final TextStyle style;
  final double width;
  final double height;
  final Alignment alignment;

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
        alignment: alignment,
        child: Text(
          text,
          style: effective,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          softWrap: false,
        ),
      ),
    );
  }
}

class _SegmentTabs extends StatelessWidget {
  const _SegmentTabs({required this.pickupType});

  /// The order's own fulfilment mode: which half of the toggle is active.
  final PickupType pickupType;

  @override
  Widget build(BuildContext context) {
    final bool pickup = pickupType == PickupType.buyerPickup;
    return Container(
      width: 368,
      height: 45,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.all(Radius.circular(28)),
        border: Border.all(color: const Color(0x14000000)),
      ),
      child: Row(
        children: [
          _SegmentHalf(
            label: AppStrings.trOf(context, 'Buyer Pickup'),
            selected: pickup,
          ),
          const SizedBox(width: 6),
          _SegmentHalf(
            label: AppStrings.trOf(context, 'Delivery'),
            selected: !pickup,
          ),
        ],
      ),
    );
  }
}

class _SegmentHalf extends StatelessWidget {
  const _SegmentHalf({required this.label, required this.selected});

  final String label;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        height: 37,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? AppColors.orderDark : Colors.transparent,
          borderRadius: const BorderRadius.all(Radius.circular(23)),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: selected
              ? AppTextStyles.orderSegmentActive
              : AppTextStyles.orderSegmentIdle,
        ),
      ),
    );
  }
}

/// Hero copy per order status — derived from the status so the headline
/// never contradicts the list the order came from.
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

String _statusPillLabel(OrderStatus status) => status.displayLabel;

/// Progress strip step that is highlighted for [status]: 0 Active while the
/// order waits, 1 Pickup once it is confirmed, 2 Completed when delivered.
/// -1 highlights nothing (rejected/cancelled).
int _activeStepIndex(OrderStatus status) => switch (status) {
  OrderStatus.pending || OrderStatus.accepted => 0,
  OrderStatus.confirmed => 1,
  OrderStatus.delivered => 2,
  OrderStatus.rejected || OrderStatus.cancelled => -1,
};

class _OrderHero extends StatelessWidget {
  const _OrderHero({required this.orderId, required this.status, this.date});

  final String orderId;
  final OrderStatus status;

  /// When the order was placed or completed; falls back to blank when unknown.
  final DateTime? date;

  @override
  Widget build(BuildContext context) {
    final String dateLabel = date == null
        ? ''
        : OrderDateFormat.formatDateTime(date!);
    return Container(
      width: 368,
      height: 214,
      decoration: const BoxDecoration(
        borderRadius: BorderRadius.all(Radius.circular(22)),
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [Color(0xFFC9EA73), Color(0xFFC8EAA5)],
        ),
        boxShadow: [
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
              left: 244,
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
              right: 16,
              top: 14,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Text(
                      AppStrings.trOf(context, 'ORDER $orderId'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      softWrap: false,
                      style: AppTextStyles.orderId.copyWith(
                        height: 16 / 10,
                        leadingDistribution: TextLeadingDistribution.even,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  _StatusPill(label: _statusPillLabel(status)),
                ],
              ),
            ),
            Positioned(
              left: 16,
              top: 38,
              child: _Label(
                AppStrings.trOf(context, _heroTitle(status)),
                AppTextStyles.orderHeroTitle,
                width: 260,
                height: 34,
              ),
            ),
            Positioned(
              left: 16,
              top: 74,
              child: _Label(
                AppStrings.trOf(context, _heroCaption(status)),
                AppTextStyles.orderHeroCaption,
                width: 280,
                height: 14,
              ),
            ),
            Positioned(
              left: 16,
              top: 96,
              child: _Label(
                dateLabel,
                AppTextStyles.orderHeroMeta,
                key: const Key('order-hero-date'),
                width: 230,
                height: 14,
              ),
            ),
            Positioned(
              left: 16,
              top: 120,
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
      height: 22,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: const BoxDecoration(
        color: AppColors.orderDark,
        borderRadius: BorderRadius.all(Radius.circular(11)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const _Dot(size: 5, color: AppColors.orderDivider),
          const SizedBox(width: 5),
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
    _Step('Pickup', _StepIcon.download, 150),
    _Step('Completed', _StepIcon.flag, 262),
  ];

  static const List<double> centers = [56, 168, 280];

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 336,
      height: 79,
      decoration: const BoxDecoration(
        color: AppColors.orderMint,
        borderRadius: BorderRadius.all(Radius.circular(24)),
      ),
      child: Stack(
        children: [
          const Positioned(
            left: 74,
            top: 34,
            child: CustomPaint(size: Size(188, 1), painter: _DashedLine()),
          ),
          for (int i = 0; i < steps.length; i++)
            Positioned(
              left: steps[i].left,
              top: 16,
              child: _StepCircle(step: steps[i], active: i == activeIndex),
            ),
          for (int i = 0; i < steps.length; i++)
            Positioned(
              left: centers[i] - 34,
              top: 55,
              child: SizedBox(
                width: 68,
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
          painter: _BoltPainter(
            color: active ? AppColors.orderLime : const Color(0xFFABABAB),
          ),
        );
      case _StepIcon.download:
        icon = active
            ? const CustomPaint(
                size: Size(16, 16),
                painter: _DownloadPainter(color: AppColors.orderLime),
              )
            : Image.asset(
                'assets/order/ic_step_download.png',
                width: 18,
                height: 18,
              );
      case _StepIcon.flag:
        icon = Image.asset(
          'assets/order/ic_step_flag.png',
          width: 16,
          height: 16,
          color: active ? AppColors.orderLime : null,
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

class _DownloadPainter extends CustomPainter {
  const _DownloadPainter({required this.color});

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
    canvas.drawLine(
      Offset(w * 0.5, h * 0.12),
      Offset(w * 0.5, h * 0.52),
      paint,
    );
    final Path chevron = Path()
      ..moveTo(w * 0.24, h * 0.3)
      ..lineTo(w * 0.5, h * 0.54)
      ..lineTo(w * 0.76, h * 0.3);
    canvas.drawPath(chevron, paint);
    canvas.drawLine(
      Offset(w * 0.16, h * 0.84),
      Offset(w * 0.84, h * 0.84),
      paint,
    );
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

  /// The order being shown — the buyer block reads its name, location,
  /// phone and category straight from here.
  final Order order;

  /// Empty fields (an order with no buyer record yet) say so explicitly
  /// instead of showing another order's contact details.
  static String _value(BuildContext context, String value) {
    final String trimmed = value.trim();
    return trimmed.isEmpty
        ? AppStrings.trOf(context, 'Not available')
        : trimmed;
  }

  void _showError(
    ScaffoldMessengerState messenger,
    String rawMessage,
    String localizedMessage,
  ) {
    BuyerContactLauncher.lastError.value = rawMessage;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(localizedMessage)));
  }

  /// Opens the dialer ([call]) or the SMS composer with the selected order's
  /// validated number. `tel:`/`sms:` always hand off to an external app, so a
  /// call is never placed silently.
  Future<void> _contact(BuildContext context, {required bool call}) async {
    BuyerContactLauncher.clearError();
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final String unavailableText = AppStrings.trOf(
      context,
      'Buyer phone number is unavailable.',
    );
    final String? phone = BuyerContactLauncher.normalizePhone(order.buyerPhone);
    if (phone == null) {
      _showError(
        messenger,
        'Buyer phone number is unavailable.',
        unavailableText,
      );
      return;
    }

    final Uri uri = call
        ? Uri(scheme: 'tel', path: phone)
        : Uri(scheme: 'sms', path: phone);
    final String failureMessage = call
        ? 'Could not open the phone app.'
        : 'Could not open the messaging app.';
    final String localizedFailure = AppStrings.trOf(context, failureMessage);
    try {
      final bool launched = await BuyerContactLauncher.open(uri);
      if (!launched) _showError(messenger, failureMessage, localizedFailure);
    } on PlatformException {
      _showError(messenger, failureMessage, localizedFailure);
    } on MissingPluginException {
      _showError(messenger, failureMessage, localizedFailure);
    } catch (_) {
      _showError(messenger, failureMessage, localizedFailure);
    }
  }

  @override
  Widget build(BuildContext context) {
    final String name = order.buyerName?.trim().isNotEmpty == true
        ? order.buyerName!.trim()
        : order.buyerId.trim();
    final String location = (order.buyerLocation ?? '').trim();
    final String phone = (order.buyerPhone ?? '').trim();
    final String buyerType = order.buyerType?.trim().isNotEmpty == true
        ? order.buyerType!.trim()
        : 'Retailer';

    return Container(
      width: 368,
      height: 184,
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
            left: 18,
            top: 15,
            child: _Label(
              AppStrings.trOf(context, 'BUYER DETAILS'),
              AppTextStyles.orderSectionLabel,
              width: 160,
              height: 15,
            ),
          ),
          Positioned(
            left: 18,
            top: 42,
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
            left: 96,
            right: 18,
            top: 42,
            height: 26,
            child: Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        _value(context, name),
                        maxLines: 1,
                        style: AppTextStyles.orderStoreName,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  constraints: const BoxConstraints(minHeight: 20),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
                  decoration: const BoxDecoration(
                    color: AppColors.orderLime,
                    borderRadius: BorderRadius.all(Radius.circular(10)),
                  ),
                  child: Text(
                    AppStrings.trOf(context, buyerType),
                    maxLines: 1,
                    softWrap: false,
                    style: AppTextStyles.orderBuyerType,
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            left: 96,
            right: 18,
            top: 74,
            height: 14,
            child: Row(
              children: [
                const SizedBox(
                  width: 12,
                  height: 12,
                  child: Center(
                    child: Image(
                      image: AssetImage('assets/order/ic_location.png'),
                      width: 9,
                      height: 9,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    _value(context, location),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.orderMuted,
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            left: 96,
            right: 18,
            top: 93,
            height: 14,
            child: Row(
              children: [
                const SizedBox(
                  width: 12,
                  height: 12,
                  child: Center(
                    child: Image(
                      image: AssetImage('assets/order/ic_phone_sm.png'),
                      width: 9,
                      height: 12,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    _value(context, phone),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.orderMuted,
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            left: 18,
            top: 126,
            child: GestureDetector(
              key: const Key('buyer-call-button'),
              behavior: HitTestBehavior.opaque,
              onTap: () => unawaited(_contact(context, call: true)),
              child: Container(
                width: 162,
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: AppColors.orderLime,
                  borderRadius: const BorderRadius.all(Radius.circular(28)),
                  border: Border.all(color: const Color(0x14000000)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Image(
                      image: AssetImage('assets/order/ic_phone.png'),
                      width: 11,
                      height: 13,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        AppStrings.trOf(context, 'Call'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.orderCallLabel,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: 188,
            top: 126,
            child: GestureDetector(
              key: const Key('buyer-message-button'),
              behavior: HitTestBehavior.opaque,
              onTap: () => unawaited(_contact(context, call: false)),
              child: Container(
                width: 162,
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: AppColors.orderSecondary,
                  borderRadius: const BorderRadius.all(Radius.circular(28)),
                  border: Border.all(color: const Color(0x14000000)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Image(
                      image: AssetImage('assets/order/ic_message.png'),
                      width: 14,
                      height: 14,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        AppStrings.trOf(context, 'Message'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.12,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Order Items — exactly one row per line of the order.
class _ItemsCard extends StatelessWidget {
  const _ItemsCard({required this.order});

  /// The order whose lines this card draws.
  final Order order;

  /// Card height for [itemCount] rows: header ends at y=58, each 58px row is
  /// spaced by 8px, and 16px padding sits below the final row.
  static double heightFor(int itemCount) =>
      itemCount <= 0 ? 132.0 : 58.0 + 58.0 * itemCount + 8.0 * (itemCount - 1) + 16.0;

  @override
  Widget build(BuildContext context) {
    final List<OrderItem> items = order.items;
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
            left: 16,
            top: 16,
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
              width: 200,
              height: 24,
            ),
          ),
          if (items.isEmpty)
            Positioned(
              left: 16,
              top: 58,
              child: SizedBox(
                width: 336,
                height: 58,
                child: Center(
                  child: Text(
                    AppStrings.trOf(
                      context,
                      'No items were added to this order.',
                    ),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
            )
          else
            for (int i = 0; i < items.length; i++)
              Positioned(
                left: 16,
                top: 58 + i * 66.0,
                child: _ItemRow(item: items[i]),
              ),
        ],
      ),
    );
  }
}

/// One product line: photo, name, quantity, rate and line total — all read
/// from the [OrderItem] so the row shows what was actually ordered.
class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.item});

  final OrderItem item;

  @override
  Widget build(BuildContext context) {
    final String name = item.productName.isEmpty ? 'Item' : item.productName;
    final String rate = item.rate <= 0
        ? ''
        : '${formatAmount(item.rate)}/${item.unit}';
    return Container(
      width: 336,
      height: 58,
      padding: const EdgeInsets.fromLTRB(5, 4.5, 12, 4.5),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.all(Radius.circular(14)),
        border: Border.all(color: const Color(0x12000000)),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: const BorderRadius.all(Radius.circular(10)),
            child: OrderItemImage(
              imageUrl: item.displayImageUrl,
              width: 49,
              height: 49,
              thumbWidth: 160,
              fallback: const ColoredBox(
                color: Color(0xFFE6EFE1),
                child: Center(
                  child: Icon(
                    Icons.eco_outlined,
                    size: 20,
                    color: Color(0xFF6E8C5D),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.orderItemName,
                ),
                const SizedBox(height: 3),
                Text(
                  item.quantityLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.orderItemMeta,
                ),
              ],
            ),
          ),
          if (rate.isNotEmpty) ...[
            const SizedBox(width: 8),
            Text(
              rate,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.orderItemMeta,
            ),
          ],
          const SizedBox(width: 12),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 44),
            child: Text(
              formatAmount(item.lineTotal),
              textAlign: TextAlign.right,
              maxLines: 1,
              style: AppTextStyles.orderItemPrice,
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.order});

  /// The order whose line totals, delivery charges and final amount this
  /// card sums up — the same numbers My Orders printed for this row.
  final Order order;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 368,
      height: 222,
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
              left: 16,
              top: 16,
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
                width: 200,
                height: 24,
              ),
            ),
            // Both bands run from x=16 to x=352 (336px wide, symmetric 16px
            // card padding). Labels start 16px inside left (x=32) and amounts
            // end 16px inside right (x=336).
            Positioned(
              left: 16,
              top: 60,
              child: Container(
                key: const Key('order-summary-items-band'),
                width: 336,
                height: 74,
                decoration: const BoxDecoration(
                  color: AppColors.orderPale,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
                ),
              ),
            ),
            Positioned(
              left: 32,
              top: 73,
              child: _Label(
                AppStrings.trOf(context, 'Items Total'),
                AppTextStyles.orderRowLabel,
                width: 150,
                height: 20,
              ),
            ),
            Positioned(
              left: 196,
              top: 73,
              child: _Label(
                formatAmount(order.subtotal),
                AppTextStyles.orderRowValue,
                key: const Key('order-summary-items-amount'),
                width: 140,
                height: 20,
                alignment: Alignment.centerRight,
              ),
            ),
            Positioned(
              left: 32,
              top: 103,
              child: _Label(
                AppStrings.trOf(context, 'Delivery Charges'),
                AppTextStyles.orderRowLabel,
                width: 160,
                height: 20,
              ),
            ),
            Positioned(
              left: 236,
              top: 103,
              child: _Label(
                formatAmount(order.deliveryCharges),
                AppTextStyles.orderRowValue,
                key: const Key('order-summary-delivery-amount'),
                width: 100,
                height: 20,
                alignment: Alignment.centerRight,
              ),
            ),
            Positioned(
              left: 16,
              top: 134,
              child: Container(
                key: const Key('order-summary-total-band'),
                width: 336,
                height: 50,
                decoration: const BoxDecoration(
                  color: AppColors.orderBand,
                  borderRadius: BorderRadius.vertical(
                    bottom: Radius.circular(14),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 32,
              top: 147,
              child: _Label(
                AppStrings.trOf(context, 'Total Amount'),
                AppTextStyles.orderTotalLabel,
                width: 150,
                height: 24,
              ),
            ),
            Positioned(
              left: 196,
              top: 147,
              child: _Label(
                formatAmount(order.finalTotal),
                AppTextStyles.orderTotalValue,
                key: const Key('order-summary-total-amount'),
                width: 140,
                height: 24,
                alignment: Alignment.centerRight,
              ),
            ),
            Positioned(
              left: 20,
              top: 194,
              child: _Label(
                AppStrings.trOf(
                  context,
                  'Prices shown are at time of purchase',
                ),
                AppTextStyles.orderRowLabel.copyWith(
                  fontSize: 10,
                  color: const Color(0x99000000),
                ),
                width: 328,
                height: 16,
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

  /// The order's fulfilment mode, expected pickup date and buyer note —
  /// this card describes the order it is given, nothing else.
  final Order order;

  @override
  Widget build(BuildContext context) {
    final bool isDelivery = order.pickupType == PickupType.delivery;
    final String dateLabel = order.expectedPickupDate == null
        ? '—'
        : OrderDateFormat.formatDate(order.expectedPickupDate!);
    final String note = (order.buyerNote?.isNotEmpty ?? false)
        ? order.buyerNote!
        : 'No note was added to this order.';
    return Container(
      width: 368,
      height: 338,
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
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(
                  width: 54,
                  height: 30,
                  child: Center(
                    child: Container(
                      key: const Key('delivery-details-icon'),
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
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    AppStrings.trOf(context, 'Delivery Details'),
                    key: const Key('delivery-details-title'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.orderCardTitle.copyWith(
                      height: 24 / 16,
                      leadingDistribution: TextLeadingDistribution.even,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              width: 336,
              height: 134,
              decoration: const BoxDecoration(
                color: AppColors.orderPale,
                borderRadius: BorderRadius.all(Radius.circular(18)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Container(
                          key: const Key('delivery-mode-icon'),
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
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                AppStrings.trOf(
                                  context,
                                  isDelivery ? 'Home Delivery' : 'Buyer Pickup',
                                ),
                                key: const Key('delivery-mode-title'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.orderSubTitle.copyWith(
                                  height: 20 / 16,
                                  leadingDistribution:
                                      TextLeadingDistribution.even,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                AppStrings.trOf(
                                  context,
                                  isDelivery
                                      ? 'Delivery partner will drop the order at\nyour delivery address'
                                      : 'Buyer will pick up the order from your\nlocation',
                                ),
                                key: const Key('delivery-details-description'),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.orderSubText,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Container(
                          key: const Key('delivery-pickup-date-icon'),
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
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                AppStrings.trOf(
                                  context,
                                  'Expected Pickup Date',
                                ),
                                key: const Key('delivery-pickup-date-label'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.orderSubText.copyWith(
                                  height: 16 / 12,
                                  leadingDistribution:
                                      TextLeadingDistribution.even,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                dateLabel,
                                key: const Key('delivery-pickup-date-value'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.orderDate.copyWith(
                                  height: 18 / 12,
                                  leadingDistribution:
                                      TextLeadingDistribution.even,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(
                  width: 54,
                  height: 30,
                  child: Center(
                    child: Container(
                      key: const Key('buyer-note-icon'),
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
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    AppStrings.trOf(context, 'Buyer Note'),
                    key: const Key('buyer-note-title'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.orderCardTitle.copyWith(
                      height: 24 / 16,
                      leadingDistribution: TextLeadingDistribution.even,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              width: 336,
              height: 68,
              decoration: const BoxDecoration(
                color: AppColors.orderNoteBg,
                borderRadius: BorderRadius.all(Radius.circular(12)),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 15, 14, 15),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Container(
                      key: const Key('buyer-note-panel-icon'),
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
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        note,
                        key: const Key('buyer-note-text'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.orderNoteText,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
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
  static const double _end = 314;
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
  void didUpdateWidget(covariant _SlideAccept oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.label != widget.label) {
      _controller.stop();
      _knobX = _start;
    }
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
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _knobX = _start);
      });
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
          key: const Key('order-slide-action'),
          width: 368,
          height: 58,
          decoration: BoxDecoration(
            borderRadius: const BorderRadius.all(Radius.circular(29)),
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
              Positioned.fill(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 64),
                  child: Center(
                    child: Text(
                      AppStrings.trOf(context, widget.label),
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.orderSlideLabel,
                    ),
                  ),
                ),
              ),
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
            ],
          ),
        ),
      ),
    );
  }
}
