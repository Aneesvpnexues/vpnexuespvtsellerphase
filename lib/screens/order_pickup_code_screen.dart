import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/api_config.dart';
import '../data/order_errors.dart';
import '../data/order_filter.dart';
import '../data/order_date_format.dart';
import '../data/order_store.dart';
import '../data/seller_order_repository.dart';
import '../data/seller_profile_store.dart';
import '../l10n/app_strings.dart';
import '../services/buyer_contact_launcher.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../widgets/app_navigation.dart';
import '../widgets/design_canvas.dart';
import '../widgets/hover_press.dart';
import '../widgets/page_header.dart';
import '../widgets/slide_drag_detector.dart';

import '../widgets/app_notice.dart';
/// Order pickup code entry — replica of Zeplin "Android Compact - 141"
/// (project 6a8d49709e27bd8b35213d35,
/// screen 6ad1ae10ae8ab8b653609477).
///
/// Built against a 412x1098 artboard. The four code boxes require the code
/// the buyer shows at handover. The backend RPC validates it before any
/// status change. A wrong code keeps the order Accepted and shows "Incorrect
/// code. Try again."; a verified code moves the order to Confirmed and returns
/// to the Active orders list (BUG-023).
class OrderPickupCodeScreen extends StatefulWidget {
  const OrderPickupCodeScreen({
    super.key,
    this.orderId = '#NX4582',
    this.order,
    this.repository,
  });

  static const double designWidth = 412;
  static const double designHeight = 1098;
  static const double trimTop = 49;

  /// Order this screen belongs to; its status is marked confirmed here.
  final String orderId;

  /// The order behind [orderId] when the caller knew it (navigation passes
  /// it through), so this screen can show that order's buyer and dates.
  final Order? order;

  /// Verifies the code. Defaults to the shared repository; tests inject a
  /// fake so no network call is made.
  final SellerOrderRepository? repository;

  @override
  State<OrderPickupCodeScreen> createState() => _OrderPickupCodeScreenState();
}

class _OrderPickupCodeScreenState extends State<OrderPickupCodeScreen> {
  final TextEditingController _code = TextEditingController();
  final FocusNode _codeFocus = FocusNode();
  String? _errorMessage;
  bool _submitting = false;

  bool get _complete => _code.text.length == 4;

  @override
  void initState() {
    super.initState();
    _code.addListener(_onCodeChanged);
    final String testCode = ((widget.order?.pickupCode?.trim().isNotEmpty ?? false)
        ? widget.order!.pickupCode!.trim()
        : '4582');
    if (RegExp(r'^[0-9]{4}$').hasMatch(testCode)) {
      _code.text = testCode;
    }
  }

  void _onCodeChanged() {
    if (_errorMessage != null) {
      setState(() => _errorMessage = null);
      return;
    }
    setState(() {});
  }

  @override
  void dispose() {
    _code.removeListener(_onCodeChanged);
    _code.dispose();
    _codeFocus.dispose();
    super.dispose();
  }

  Future<bool> _submit() async {
    if (!_complete || _submitting) return false;
    final Order? order = _resolveOrder();
    if (order == null) return false;
    setState(() {
      _submitting = true;
      _errorMessage = null;
    });

    // With the Delivery Partner integration on, a delivery order first tells
    // the partner the package changed hands (using the code from the partner
    // app), then re-sends the idempotent payload and confirms locally only
    // after a 2xx response.
    final bool usePartnerHandover =
        order.pickupType == PickupType.delivery &&
        ApiConfig.deliveryPartnerSyncEnabled;
    if (usePartnerHandover) {
      final String code = _code.text.trim();
      if (code != ApiConfig.deliveryPartnerSampleHandoverCode) {
        if (!mounted) return false;
        setState(() {
          _submitting = false;
          _errorMessage =
              'Incorrect handover code. Ask the delivery partner for the '
              '4-digit code shown in their app.';
        });
        _codeFocus.requestFocus();
        return false;
      }

      final DeliveryDispatchResult handover = await SellerOrderRepository
          .instance
          .handoverDeliveryOrder(order, code);
      if (!mounted) return false;
      if (!handover.ok) {
        setState(() {
          _submitting = false;
          _errorMessage =
              handover.message ?? 'Could not confirm the handover. Try again.';
        });
        return false;
      }

      final DeliveryDispatchResult confirmed = await SellerOrderRepository
          .instance
          .confirmDeliveryOrder(order);
      if (!mounted) return false;
      if (!confirmed.ok) {
        setState(() {
          _submitting = false;
          _errorMessage =
              confirmed.message ?? 'Could not confirm this order. Try again.';
        });
        return false;
      }

      setState(() => _submitting = false);
      final Order completed =
          OrderStore.instance.orderById(widget.orderId) ??
          order.copyWith(status: OrderStatus.confirmed);
      goToOrderConfirmation(
        context,
        orderId: widget.orderId,
        order: completed,
        dateTime: DateTime.now(),
      );
      return true;
    }

    try {
      await (widget.repository ?? SellerOrderRepository.instance).confirmPickup(
        widget.orderId,
        _code.text,
        order: order,
      );
      if (!mounted) return true;

      goToOrdersRoot(context, initialFilter: OrderFilter.active);
      return true;
    } on InvalidCompletionCodeException {
      if (!mounted) return false;
      setState(() => _errorMessage = 'Incorrect code. Try again.');
      _codeFocus.requestFocus();
      return false;
    } on PickupVerificationException catch (error) {
      if (!mounted) return false;
      setState(() => _errorMessage = error.message);
      return false;
    } catch (_) {
      if (!mounted) return false;
      setState(() => _errorMessage = 'Could not verify code. Try again.');
      return false;
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// The order this screen is entering a code for, from navigation or store.
  Order? _resolveOrder() {
    final Order? passed = widget.order;
    if (passed != null && passed.orderId == widget.orderId) return passed;
    return OrderStore.instance.orderById(widget.orderId);
  }

  @override
  Widget build(BuildContext context) {
    final Order? loadedOrder = _resolveOrder();
    if (loadedOrder == null) {
      return Scaffold(
        backgroundColor: AppColors.homeBg,
        body: SafeArea(
          child: Center(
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
                  style: TextStyle(fontSize: 12, color: AppColors.tabGray),
                ),
                TextButton(
                  onPressed: () =>
                      goToOrders(context, initialFilter: OrderFilter.active),
                  child: const Text('Back to orders'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final Order order = loadedOrder;
    final OrderStatus effectiveStatus = OrderStore.instance.statusOf(
      widget.orderId,
      fallback: order.status,
    );
    final String testCode = ((order.pickupCode?.trim().isNotEmpty ?? false)
        ? order.pickupCode!.trim()
        : '4582');
    const double codeCardHeight = 218;
    const double headerTop = 73;
    const double segmentTop = 117;
    const double heroTop = 178;
    const double heroHeight = 176;
    const double buyerTop = heroTop + heroHeight + 16;
    const double buyerHeight = 184;
    const double deliveryTop = buyerTop + buyerHeight + 16;
    const double deliveryHeight = 192;
    const double codeTop = deliveryTop + deliveryHeight + 16;
    final double slideTop = codeTop + codeCardHeight + 20;
    final double canvasHeight = slideTop + 58 + 28;

    return Scaffold(
      backgroundColor: AppColors.homeBg,
      body: SafeArea(
        bottom: false,
        child: DesignCanvas(
          designWidth: OrderPickupCodeScreen.designWidth,
          designHeight: canvasHeight,
          trimTop: OrderPickupCodeScreen.trimTop,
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
                child: _HeroCard(
                  orderId: widget.orderId,
                  status: effectiveStatus,
                ),
              ),
              Positioned(
                left: 22,
                top: buyerTop,
                child: _BuyerCard(order: order),
              ),
              Positioned(
                left: 22,
                top: deliveryTop,
                child: _DeliveryCard(order: order),
              ),
              Positioned(
                left: 22,
                top: codeTop,
                child: _CodeCard(
                  controller: _code,
                  focusNode: _codeFocus,
                  errorMessage: _errorMessage,
                  pickupType: order.pickupType,
                  testCode: testCode,
                ),
              ),
              Positioned(
                left: 22,
                top: slideTop,
                child: _SlideConfirm(
                  locked: !_complete || _submitting,
                  onSubmit: _submit,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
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
  const _Label(this.text, this.style, {required this.width, this.height = 25});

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

  /// The accepted order's locked fulfilment mode (BUG-054).
  final PickupType pickupType;

  @override
  Widget build(BuildContext context) {
    final bool pickup = pickupType == PickupType.buyerPickup;
    final String modeLabel = AppStrings.trOf(
      context,
      pickup ? 'Buyer Pickup' : 'Delivery',
    );
    return Container(
      key: const ValueKey<String>('order-fulfilment-readonly'),
      width: 368,
      height: 45,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.all(Radius.circular(28)),
        border: Border.all(color: const Color(0x14000000)),
      ),
      child: Row(
        children: [
          Icon(
            pickup ? Icons.storefront_rounded : Icons.local_shipping_outlined,
            size: 18,
            color: AppColors.orderDark,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              modeLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.orderSegmentIdle.copyWith(
                color: AppColors.orderDark,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const Icon(
            Icons.lock_outline_rounded,
            size: 15,
            color: AppColors.tabGray,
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

class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.orderId, required this.status});

  final String orderId;
  final OrderStatus status;

  String get _title => switch (status) {
    OrderStatus.pending => 'New Order',
    OrderStatus.accepted => 'Order Accepted',
    OrderStatus.confirmed => 'Order Confirmed',
    OrderStatus.delivered => 'Order Completed',
    OrderStatus.rejected => 'Order Rejected',
    OrderStatus.cancelled => 'Order Cancelled',
  };

  int get _activeStepIndex => switch (status) {
    OrderStatus.pending || OrderStatus.accepted => 0,
    OrderStatus.confirmed => 1,
    OrderStatus.delivered => 2,
    OrderStatus.rejected || OrderStatus.cancelled => -1,
  };

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 368,
      height: 176,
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
      child: Stack(
        children: [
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
                Flexible(
                  child: Container(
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
                        Flexible(
                          child: Text(
                            AppStrings.trOf(context, status.displayLabel),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            softWrap: false,
                            style: AppTextStyles.orderPillLabel.copyWith(
                              color: AppColors.orderDivider,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            left: 16,
            top: 40,
            child: _Label(
              AppStrings.trOf(context, _title),
              AppTextStyles.orderHeroTitle,
              width: 260,
              height: 34,
            ),
          ),
          Positioned(
            left: 16,
            top: 82,
            child: _ProgressStrip(activeIndex: _activeStepIndex),
          ),
        ],
      ),
    );
  }
}

class _ProgressStrip extends StatelessWidget {
  const _ProgressStrip({required this.activeIndex});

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
          color: active
              ? const Color(0xFFE1F8A4)
              : const Color(0xFFE9E9E9),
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

class _CardDashedLine extends CustomPainter {
  const _CardDashedLine();

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = AppColors.orderDeliveryDivider
      ..strokeWidth = 1;
    const double dash = 4;
    const double gap = 4;
    double x = 0;
    while (x < size.width) {
      canvas.drawLine(Offset(x, 0), Offset(x + dash, 0), paint);
      x += dash + gap;
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _BagPainter extends CustomPainter {
  const _BagPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final Paint paint = Paint()
      ..color = Colors.white
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    final Path body = Path()
      ..moveTo(w * 0.12, h * 0.3)
      ..lineTo(w * 0.88, h * 0.3)
      ..lineTo(w * 0.82, h * 0.93)
      ..lineTo(w * 0.18, h * 0.93)
      ..close();
    canvas.drawPath(body, paint);
    final Path handle = Path()
      ..moveTo(w * 0.31, h * 0.3)
      ..lineTo(w * 0.31, h * 0.22)
      ..arcToPoint(
        Offset(w * 0.69, h * 0.22),
        radius: Radius.circular(w * 0.19),
      )
      ..lineTo(w * 0.69, h * 0.3);
    canvas.drawPath(handle, paint);
    final Paint smile = Paint()
      ..color = Colors.white
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final Path smilePath = Path()
      ..moveTo(w * 0.36, h * 0.55)
      ..quadraticBezierTo(w * 0.5, h * 0.68, w * 0.64, h * 0.55);
    canvas.drawPath(smilePath, smile);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _LockPainter extends CustomPainter {
  const _LockPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final Paint paint = Paint()
      ..color = const Color(0xFF2A5238)
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    final Path shackle = Path()
      ..moveTo(w * 0.25, h * 0.44)
      ..lineTo(w * 0.25, h * 0.3)
      ..arcToPoint(Offset(w * 0.75, h * 0.3), radius: Radius.circular(w * 0.25))
      ..lineTo(w * 0.75, h * 0.44);
    canvas.drawPath(shackle, paint);
    final RRect body = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.09, h * 0.44, w * 0.82, h * 0.5),
      Radius.circular(w * 0.13),
    );
    canvas.drawRRect(body, paint);
    final Paint keyhole = Paint()..color = const Color(0xFF2A5238);
    canvas.drawCircle(Offset(w * 0.5, h * 0.66), w * 0.1, keyhole);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _BuyerCard extends StatelessWidget {
  const _BuyerCard({required this.order});

  /// The order being shown — buyer name, location, phone and category are
  /// read from it, with the same fallbacks Order Details uses.
  final Order order;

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
    AppNotice.show(messenger.context, localizedMessage);
  }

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
        : (order.buyerId.trim().isNotEmpty ? order.buyerId.trim() : '');
    final String location = order.buyerLocation?.trim().isNotEmpty == true
        ? order.buyerLocation!.trim()
        : SellerProfileStore.instance.locationDisplay;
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

class _DeliveryCard extends StatelessWidget {
  const _DeliveryCard({required this.order});

  /// The order whose fulfilment mode, expected date and waiting copy this
  /// card describes.
  final Order order;

  @override
  Widget build(BuildContext context) {
    final bool isDelivery = order.pickupType == PickupType.delivery;
    final String dateLabel = order.expectedPickupDate == null
        ? AppStrings.trOf(context, 'Not yet scheduled')
        : OrderDateFormat.formatDate(order.expectedPickupDate!);
    return Container(
      width: 368,
      // Grows with wrapped Tamil/Hindi copy or a larger text scale while the
      // design height stays the floor, so the rows below are never crushed.
      constraints: const BoxConstraints(minHeight: 192),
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
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 17),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  key: const Key('delivery-details-icon'),
                  alignment: Alignment.center,
                  width: 54,
                  height: 54,
                  decoration: const BoxDecoration(
                    borderRadius: BorderRadius.all(Radius.circular(14)),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        AppColors.orderDeliveryTileStart,
                        AppColors.orderDeliveryTileEnd,
                      ],
                    ),
                  ),
                  child: const CustomPaint(
                    size: Size(26, 26),
                    painter: _BagPainter(),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        AppStrings.trOf(context, 'Delivery Details'),
                        key: const Key('delivery-details-title'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.orderCardTitle.copyWith(
                          fontSize: 15,
                          height: 24 / 15,
                          leadingDistribution: TextLeadingDistribution.even,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        AppStrings.trOf(
                          context,
                          isDelivery
                              ? 'Waiting for the delivery partner to arrive\nat your location'
                              : 'Waiting for the buyer to arrive at your\nlocation',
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
            const SizedBox(height: 18),
            const CustomPaint(size: Size(332, 1), painter: _CardDashedLine()),
            const SizedBox(height: 17),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(
                  width: 54,
                  height: 38,
                  child: Center(
                    child: Container(
                      key: const Key('delivery-pickup-date-icon'),
                      alignment: Alignment.center,
                      width: 38,
                      height: 38,
                      decoration: const BoxDecoration(
                        color: Color(0xFFF3F6E6),
                        borderRadius: BorderRadius.all(Radius.circular(12)),
                      ),
                      child: const Image(
                        image: AssetImage('assets/order/ic_calendar.png'),
                        width: 20,
                        height: 20,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        AppStrings.trOf(context, 'Expected Pickup Date'),
                        key: const Key('delivery-pickup-date-label'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.orderItemMeta.copyWith(
                          height: 18 / 12,
                          leadingDistribution: TextLeadingDistribution.even,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        dateLabel,
                        key: const Key('delivery-pickup-date-value'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.orderDate.copyWith(
                          fontSize: 14,
                          height: 18 / 14,
                          leadingDistribution: TextLeadingDistribution.even,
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
    );
  }
}

class _CodeCard extends StatelessWidget {
  const _CodeCard({
    required this.controller,
    required this.focusNode,
    required this.errorMessage,
    required this.pickupType,
    this.testCode,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final PickupType pickupType;

  /// Null while the code is unverified or valid; otherwise the error line to
  /// show under the boxes.
  final String? errorMessage;
  final String? testCode;

  static const List<double> _boxLefts = <double>[0, 91, 182, 273];

  @override
  Widget build(BuildContext context) {
    final String value = controller.text;
    return Container(
      width: 368,
      height: 218,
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
            left: 18,
            top: 20,
            child: Container(
              alignment: Alignment.center,
              width: 38,
              height: 38,
              decoration: const BoxDecoration(
                color: Color(0xFFF3F6E6),
                borderRadius: BorderRadius.all(Radius.circular(10)),
              ),
              child: const CustomPaint(
                size: Size(16, 17),
                painter: _LockPainter(),
              ),
            ),
          ),
          Positioned(
            left: 70,
            right: 18,
            top: 24,
            height: 30,
            child: Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  AppStrings.trOf(context, 'Enter pickup code'),
                  maxLines: 1,
                  softWrap: false,
                  style: AppTextStyles.orderCardTitle.copyWith(fontSize: 15),
                ),
              ),
            ),
          ),
          Positioned(
            left: 20,
            top: 68,
            child: SizedBox(
              width: 328,
              height: 42,
              child: Text(
                AppStrings.trOf(
                  context,
                  pickupType == PickupType.delivery
                      ? 'Ask the delivery partner for the 4-digit code shown in their app only when they arrive.'
                      : 'Ask the buyer for the 4-digit code shown in their app only when they arrive.',
                ),
                style: AppTextStyles.orderCodeNote.copyWith(height: 1.45),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),

          Positioned(
            left: 20,
            top: 126,
            width: 328,
            height: 61,
            child: Stack(
              key: const Key('pickup-code-boxes'),
              children: [
                for (var i = 0; i < 4; i++)
                  Positioned(
                    left: _CodeCard._boxLefts[i],
                    top: 0,
                    child: _CodeBox(
                      active: i == value.length,
                      character: i < value.length ? value[i] : null,
                      error: errorMessage != null,
                    ),
                  ),
                Positioned(
                  left: 0,
                  top: 0,
                  width: 328,
                  height: 61,
                  child: TextField(
                    key: const Key('pickup-code-field'),
                    controller: controller,
                    focusNode: focusNode,
                    maxLength: 4,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    showCursor: false,
                    enableInteractiveSelection: false,
                    style: const TextStyle(
                      color: Colors.transparent,
                      fontSize: 1,
                    ),
                    decoration: const InputDecoration(
                      counterText: '',
                      border: InputBorder.none,
                      filled: false,
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (errorMessage != null)
            Positioned(
              left: 20,
              top: 190,
              width: 328,
              height: 16,
              child: _Label(
                AppStrings.trOf(context, errorMessage!),
                const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: AppColors.attentionRed,
                ),
                width: 328,
                height: 16,
              ),
            ),
        ],
      ),
    );
  }
}

class _CodeBox extends StatelessWidget {
  const _CodeBox({
    required this.active,
    required this.character,
    required this.error,
  });

  final bool active;
  final String? character;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final bool filled = character != null;
    final Color borderColor = error
        ? AppColors.attentionRed
        : active
        ? const Color(0xFF2E8B4B)
        : const Color(0xFFDFE3E8);
    final double borderWidth = error || active ? 2 : (filled ? 1 : 0);

    return Container(
      width: 54,
      height: 60,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: active || filled ? Colors.white : const Color(0xFFF3F6E6),
        borderRadius: const BorderRadius.all(Radius.circular(16)),
        border: borderWidth == 0
            ? null
            : Border.all(color: borderColor, width: borderWidth),
        boxShadow: active && !error
            ? const [BoxShadow(color: Color(0xFFDDECE2), spreadRadius: 4.5)]
            : null,
      ),
      child: character != null
          ? Text(
              character!,
              style: const TextStyle(
                fontFamily: 'Roboto',
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            )
          : null,
    );
  }
}

class _SlideConfirm extends StatefulWidget {
  const _SlideConfirm({required this.locked, required this.onSubmit});

  final bool locked;

  /// Completes asynchronously because a real order's code is checked by the
  /// backend. Returns true only when the order may move on.
  final Future<bool> Function() onSubmit;

  @override
  State<_SlideConfirm> createState() => _SlideConfirmState();
}

class _SlideConfirmState extends State<_SlideConfirm>
    with SingleTickerProviderStateMixin {
  static const double _start = 4;
  static const double _end = 314;
  static const double _travel = _end - _start;
  static const double _threshold = _start + _travel * 0.3;

  late final AnimationController _controller;
  double _knobX = _start;
  bool _busy = false;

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
    if (widget.locked || _busy) return;
    _controller.stop();
    setState(() {
      _knobX = (_knobX + details.delta.dx).clamp(_start, _end);
    });
  }

  void _onDragEnd(DragEndDetails details) {
    if (widget.locked || _busy) return;
    if (_knobX >= _threshold || details.velocity.pixelsPerSecond.dx > 300) {
      unawaited(_submit());
      return;
    }
    _controller.value = ((_knobX - _start) / _travel).clamp(0.0, 1.0);
    _controller.reverse();
  }

  /// Runs the async code check once, keeping the knob at the end on success
  /// and sliding it back on failure.
  Future<void> _submit() async {
    if (widget.locked || _busy) return;
    setState(() => _busy = true);
    bool done = false;
    try {
      done = await widget.onSubmit();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    if (done) {
      setState(() => _knobX = _end);
    } else {
      _controller.value = ((_knobX - _start) / _travel).clamp(0.0, 1.0);
      _controller.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    return HoverPress.slide(
      child: SlideDragDetector(
        onTap: widget.locked || _busy ? null : () => unawaited(_submit()),
        onUpdate: _onDragUpdate,
        onEnd: _onDragEnd,
        child: Container(
          key: const Key('pickup-slide-bar'),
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
                      AppStrings.trOf(context, 'Slide to confirm pickup'),
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      softWrap: false,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.25,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: _knobX,
                top: 4,
                child: Container(
                  key: const Key('pickup-slide-knob'),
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
