import 'package:flutter/material.dart';

import '../data/kyc_store.dart';
import '../data/order_store.dart';
import '../data/seller_order_repository.dart';
import '../data/product_store.dart';
import '../data/review_store.dart';
import '../data/seller_profile_store.dart';
import '../data/wallet_store.dart';
import '../data/currency.dart';
import '../l10n/app_strings.dart';
import '../services/geo_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import 'app_navigation.dart';
import 'artboard.dart';
import 'bottom_nav_bar.dart';
import 'hover_press.dart';
import 'page_header.dart';
import 'seller_avatar.dart';

/// Shared chrome for the seller Profile screens — Zeplin "Android Compact -
/// 151" (Account tab), "Android Compact - 152" (Business tab) and
/// "Android Compact - 153" (App tab), project 6a8d49709e27bd8b35213d35.
///
/// Renders the back-button/Profile header, balance card, seller summary,
/// stats row, Account/Business/App tab bar, [listCard] below the tabs, and
/// the shared [BottomNavBar] pinned to the viewport bottom (outside the
/// artboard, exactly as My Products hosts it, so the bar always spans the
/// full screen width instead of inheriting the artboard's letterbox inset).
/// Built against a
/// 412x924 artboard (the Zeplin 412x980 frame minus the 56px top-padding
/// trim above the header); on other viewports the [Artboard] scales by width
/// — matching the dashboard/other profile screens — and scrolls vertically
/// when the device is too short to show the whole frame, instead of shrinking
/// every card and button to fit the height.
///
/// Tab taps call [onAccountTab]/[onBusinessTab]/[onAppTab]. Row taps are
/// left to the list card content. Balance-card figures come from
/// [WalletStore] (Supabase `seller_transactions`).
double _periodEarnings(WalletPeriod period) {
  final double walletEarned = WalletStore.instance.earnedIn(period);
  final double orderEarned = OrderStore.instance.deliveredSalesForPeriod(period);
  // Use the richer source for this period so wallet-credited orders and
  // locally delivered orders are both reflected consistently.
  return orderEarned >= walletEarned ? orderEarned : walletEarned;
}

class ProfileShell extends StatefulWidget {
  const ProfileShell({
    super.key,
    required this.selectedTab,
    required this.listCard,
    this.onAccountTab,
    this.onBusinessTab,
    this.onAppTab,
    this.onPersonalDetails,
    this.onBusinessFarm,
    this.onVerification,
    this.onBankDetails,
    this.onWallet,
    this.onReviews,
  });

  static const double designWidth = 412;
  static const double designHeight = 924;

  /// 0 = Account, 1 = Business, 2 = App.
  final int selectedTab;
  final Widget listCard;
  final VoidCallback? onAccountTab;
  final VoidCallback? onBusinessTab;
  final VoidCallback? onAppTab;
  final VoidCallback? onPersonalDetails;
  final VoidCallback? onBusinessFarm;
  final VoidCallback? onVerification;
  final VoidCallback? onBankDetails;
  final VoidCallback? onWallet;
  final VoidCallback? onReviews;

  @override
  State<ProfileShell> createState() => _ProfileShellState();
}

class _ProfileShellState extends State<ProfileShell> {
  @override
  void initState() {
    super.initState();
    // Refresh wallet/orders so Profile totals stay current without visiting Orders.
    if (!WalletStore.instance.loaded && !WalletStore.instance.loading) {
      WalletStore.instance.refresh();
    }
    if (!OrderStore.instance.isLoading) {
      SellerOrderRepository.instance.refresh(OrderStore.instance);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.dashboardBg,
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            // Content stays inside the scaled artboard...
            Positioned.fill(
              child: Artboard(
                designWidth: ProfileShell.designWidth,
                designHeight:
                    Localizations.localeOf(context).languageCode == 'ta'
                    ? 1050
                    : 1020,
                // Scale with the viewport width like the other screens;
                // a short viewport scrolls instead of zooming the whole UI out.
                scrollable: true,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: -2,
                      top: 25,
                      child: PageHeader(
                        title: AppStrings.trOf(context, 'Profile'),
                        onBack: () => goToHome(context),
                      ),
                    ),
                    const Positioned(left: 17, top: 65, child: _BalanceCard()),
                    Positioned(
                      left: 17,
                      top: Localizations.localeOf(context).languageCode == 'ta'
                          ? 346
                          : 336,
                      child: _SellerCard(
                        onPersonalDetails: widget.onPersonalDetails,
                      ),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      top: Localizations.localeOf(context).languageCode == 'ta'
                          ? 458
                          : 427,
                      child: const _StatsRow(),
                    ),
                    Positioned(
                      left: 17,
                      top: Localizations.localeOf(context).languageCode == 'ta'
                          ? 533
                          : 502,
                      child: _TabBar(
                        selectedTab: widget.selectedTab,
                        onAccountTab: widget.onAccountTab,
                        onBusinessTab: widget.onBusinessTab,
                        onAppTab: widget.onAppTab,
                      ),
                    ),
                    Positioned(
                      left: 17,
                      top: Localizations.localeOf(context).languageCode == 'ta'
                          ? 591
                          : 560,
                      child: widget.listCard,
                    ),
                  ],
                ),
              ),
            ),
            // ...while the pinned nav sits outside it, matching My Products:
            // full viewport width, default bar height, no letterbox inset.
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: PinnedBottomNav(
                selectedIndex: 3,
                onHomeTap: () => goToHome(context),
                onProductsTap: () => goToProducts(context),
                onAddTap: () => goToAddProduct(context),
                onOrdersTap: () => goToOrders(context),
                onProfileTap: () => goToProfile(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Balance card animation helpers
// ---------------------------------------------------------------------------

/// Fade + slide-up entrance with a delay. Layout size is unchanged.
class _FadeSlideIn extends StatefulWidget {
  const _FadeSlideIn({required this.child, this.delayMs = 0});

  final Widget child;
  final int delayMs;

  @override
  State<_FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<_FadeSlideIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 500),
  );
  late final Animation<double> _curve = CurvedAnimation(
    parent: _c,
    curve: Curves.easeOutCubic,
  );

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(Duration(milliseconds: widget.delayMs), () {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _curve,
      child: widget.child,
      builder: (context, child) => Opacity(
        opacity: _curve.value,
        child: Transform.translate(
          offset: Offset(0, 12 * (1 - _curve.value)),
          child: child,
        ),
      ),
    );
  }
}

/// Counts the price up from 0 (and from the old value when it changes).
class _AnimatedAmount extends StatelessWidget {
  const _AnimatedAmount({required this.value, required this.countryCode});

  final double value;
  final String? countryCode;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: value),
      duration: const Duration(milliseconds: 1200),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => Text(
        formatCurrency(v, countryCode: countryCode),
        style: AppTextStyles.balanceAmount,
      ),
    );
  }
}

/// Same 364x60 chart line, now drawn in + glowing + pulsing tip dot.
class _AnimatedChartLine extends StatefulWidget {
  const _AnimatedChartLine({required this.period, required this.hasData});

  final WalletPeriod period;
  final bool hasData;

  @override
  State<_AnimatedChartLine> createState() => _AnimatedChartLineState();
}

class _AnimatedChartLineState extends State<_AnimatedChartLine>
    with TickerProviderStateMixin {
  late final AnimationController _draw = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );
  late final Animation<double> _drawCurve = CurvedAnimation(
    parent: _draw,
    curve: Curves.easeInOutCubic,
  );

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(const Duration(milliseconds: 350), () async {
      if (!mounted) return;
      await _draw.forward();
      if (mounted) _pulse.repeat();
    });
  }

  @override
  void didUpdateWidget(covariant _AnimatedChartLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.period != widget.period || oldWidget.hasData != widget.hasData) {
      _pulse.stop();
      _pulse.reset();
      _draw
        ..stop()
        ..reset();
      _draw.forward().then((_) {
        if (mounted) _pulse.repeat();
      });
    }
  }

  @override
  void dispose() {
    _draw.dispose();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([_drawCurve, _pulse]),
      builder: (context, _) => CustomPaint(
        size: const Size(364, 60),
        painter: _ChartLinePainter(
          progress: _drawCurve.value,
          pulse: _pulse.value,
          period: widget.period,
          hasData: widget.hasData,
        ),
      ),
    );
  }
}

class _BalanceCard extends StatelessWidget {
  const _BalanceCard();

  Future<void> _showPeriodPicker(BuildContext context) async {
    final WalletPeriod? picked = await showModalBottomSheet<WalletPeriod>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          decoration: const BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
          ),
          padding: const EdgeInsets.fromLTRB(21, 20, 21, 34),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                AppStrings.trOf(context, 'Select time period'),
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 14),
              for (final WalletPeriod p in WalletPeriod.values)
                _WalletPeriodOption(
                  period: p,
                  selected: WalletStore.instance.period == p,
                  onTap: () => Navigator.of(ctx).pop(p),
                ),
            ],
          ),
        );
      },
    );
    if (picked != null) {
      WalletStore.instance.period = picked;
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isTa = Localizations.localeOf(context).languageCode == 'ta';
    final bool isMl = Localizations.localeOf(context).languageCode == 'ml';
    return ListenableBuilder(
      listenable: Listenable.merge([
        WalletStore.instance,
        ProductStore.instance,
        OrderStore.instance,
        GeoService.instance,
      ]),
      builder: (context, _) {
        final WalletStore store = WalletStore.instance;
        final double dy = isTa ? 18 : 0;

        final double periodEarned = _periodEarnings(store.period);
        final int orderCount = OrderStore.instance
            .dashboardCountsForPeriod(store.period)
            .complete;

        return Container(
          width: 378,
          height: isTa ? 268 : 250,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                AppColors.balanceCardStart,
                AppColors.balanceCardMid,
                Color(0xFF2A7D44),
              ],
            ),
          ),
          child: Stack(
            children: [
              // Label + period pill
              Positioned(
                left: 24,
                right: 24,
                top: 20,
                child: _FadeSlideIn(
                  child: isTa
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                AppStrings.trOf(context, 'Withdrawal balance'),
                                style: AppTextStyles.balanceLabel,
                              ),
                            ),
                            const SizedBox(width: 10),
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => _showPeriodPicker(context),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: AppColors.monthPillBorder,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const _Dot(
                                      color: AppColors.limeAccent,
                                      size: 7,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      AppStrings.trOf(
                                        context,
                                        store.period.chipLabel,
                                      ),
                                      style: AppTextStyles.monthPill,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        )
                      : Row(
                          children: [
                            Expanded(
                              child: Text(
                                AppStrings.trOf(context, 'Withdrawal balance'),
                                style: AppTextStyles.balanceLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 10),
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => _showPeriodPicker(context),
                              child: Container(
                                height: 28,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: AppColors.monthPillBorder,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const _Dot(
                                      color: AppColors.limeAccent,
                                      size: 7,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      AppStrings.trOf(
                                        context,
                                        store.period.chipLabel,
                                      ),
                                      style: AppTextStyles.monthPill,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
              ),

              // Price (counts up) - same period earnings as summary/stats.
              Positioned(
                left: 22,
                top: 52 + dy,
                child: _AnimatedAmount(
                  value: periodEarned,
                  countryCode: GeoService.instance.countryCode,
                ),
              ),

              // Sub text (selected-period earnings)
              Positioned(
                left: 24,
                top: 110 + dy,
                child: _FadeSlideIn(
                  delayMs: 250,
                  child: Text(
                    AppStrings.trOf(
                      context,
                      orderCount == 1
                          ? '{amount} earned from {count} order'
                          : '{amount} earned from {count} orders',
                    )
                        .replaceAll(
                          '{amount}',
                          formatCurrency(
                            periodEarned,
                            countryCode: GeoService.instance.countryCode,
                          ),
                        )
                        .replaceAll('{count}', '$orderCount'),
                    style: AppTextStyles.balanceSub,
                  ),
                ),
              ),

              // Chart line (draws in, glows, pulsing tip)
              Positioned(
                left: 0,
                top: 125 + dy,
                child: _AnimatedChartLine(
                  period: store.period,
                  hasData: periodEarned > 0,
                ),
              ),

              // Withdraw button
              Positioned(
                left: 21,
                top: 190 + dy,
                child: _FadeSlideIn(
                  delayMs: 500,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => goToWallet(context),
                    child: Container(
                      width: isMl ? 160 : 152,
                      height: isMl ? 44 : 37,
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: BoxDecoration(
                        color: AppColors.limeAccent,
                        borderRadius: BorderRadius.circular(19),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            Icons.north_east,
                            size: 14,
                            color: AppColors.withdrawText,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.center,
                              child: Text(
                                AppStrings.trOf(context, 'Withdraw'),
                                style: AppTextStyles.withdrawBtn,
                                textAlign: TextAlign.center,
                                maxLines: 1,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              // Transactions button
              Positioned(
                left: isMl ? 194 : 191,
                top: 190 + dy,
                child: _FadeSlideIn(
                  delayMs: 650,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => goToWallet(context),
                    child: Container(
                      width: isMl ? 160 : 151,
                      height: isMl ? 44 : 37,
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: BoxDecoration(
                        color: AppColors.transactionsBtn,
                        borderRadius: BorderRadius.circular(19),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            Icons.north_east,
                            size: 14,
                            color: AppColors.surface,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.center,
                              child: Text(
                                AppStrings.trOf(context, 'Transactions'),
                                style: AppTextStyles.transactionsBtn,
                                textAlign: TextAlign.center,
                                maxLines: 1,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// One row in the Profile balance-card period bottom sheet.
class _WalletPeriodOption extends StatelessWidget {
  const _WalletPeriodOption({
    required this.period,
    required this.selected,
    required this.onTap,
  });

  final WalletPeriod period;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                AppStrings.trOf(context, period.chipLabel),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            if (selected)
              const Icon(
                Icons.check_circle,
                size: 20,
                color: AppColors.primary,
              ),
          ],
        ),
      ),
    );
  }
}

class _ChartLinePainter extends CustomPainter {
  const _ChartLinePainter({
    required this.progress,
    required this.pulse,
    required this.period,
    required this.hasData,
  });

  final double progress; // 0..1 line draw
  final double pulse; // 0..1 repeating tip pulse
  final WalletPeriod period;
  final bool hasData;

  @override
  void paint(Canvas canvas, Size size) {
    // When there are no earnings for the selected period, keep the chart flat
    // (no fake upward trend). Otherwise show a period-shaped trend.
    final Path path;
    if (!hasData) {
      final double y = size.height * 0.82;
      path = Path()
        ..moveTo(22, y)
        ..lineTo(size.width * 0.93, y);
    } else {
      path = switch (period) {
        WalletPeriod.today => Path()
          ..moveTo(22, size.height * 0.78)
          ..cubicTo(size.width * 0.18, size.height * 0.70, size.width * 0.28, size.height * 0.55, size.width * 0.40, size.height * 0.50)
          ..cubicTo(size.width * 0.52, size.height * 0.45, size.width * 0.58, size.height * 0.60, size.width * 0.68, size.height * 0.34)
          ..cubicTo(size.width * 0.78, size.height * 0.18, size.width * 0.84, size.height * 0.26, size.width * 0.93, size.height * 0.14),
        WalletPeriod.week => Path()
          ..moveTo(22, size.height * 0.72)
          ..cubicTo(size.width * 0.18, size.height * 0.55, size.width * 0.28, size.height * 0.62, size.width * 0.40, size.height * 0.58)
          ..cubicTo(size.width * 0.52, size.height * 0.54, size.width * 0.55, size.height * 0.22, size.width * 0.68, size.height * 0.24)
          ..cubicTo(size.width * 0.78, size.height * 0.26, size.width * 0.82, size.height * 0.38, size.width * 0.93, size.height * 0.10),
        WalletPeriod.month => Path()
          ..moveTo(22, size.height * 0.68)
          ..cubicTo(size.width * 0.16, size.height * 0.40, size.width * 0.26, size.height * 0.74, size.width * 0.40, size.height * 0.46)
          ..cubicTo(size.width * 0.52, size.height * 0.24, size.width * 0.60, size.height * 0.52, size.width * 0.72, size.height * 0.30)
          ..cubicTo(size.width * 0.82, size.height * 0.16, size.width * 0.86, size.height * 0.20, size.width * 0.93, size.height * 0.12),
        WalletPeriod.year => Path()
          ..moveTo(22, size.height * 0.76)
          ..cubicTo(size.width * 0.18, size.height * 0.62, size.width * 0.26, size.height * 0.66, size.width * 0.36, size.height * 0.44)
          ..cubicTo(size.width * 0.48, size.height * 0.20, size.width * 0.58, size.height * 0.42, size.width * 0.68, size.height * 0.28)
          ..cubicTo(size.width * 0.80, size.height * 0.14, size.width * 0.86, size.height * 0.22, size.width * 0.93, size.height * 0.08),
      };
    }

    final metric = path.computeMetrics().first;
    final double drawnLen = metric.length * progress;
    final Path drawn = metric.extractPath(0, drawnLen);

    // Soft glow under the line.
    canvas.drawPath(
      drawn,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8
        ..strokeCap = StrokeCap.round
        ..color = AppColors.limeAccent.withAlpha(60)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );

    // Main line (same width/color as before).
    canvas.drawPath(
      drawn,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.5
        ..strokeCap = StrokeCap.round
        ..color = AppColors.limeAccent,
    );

    // Tip dot + pulsing ring.
    if (progress > 0) {
      final tangent = metric.getTangentForOffset(drawnLen);
      if (tangent != null) {
        final Offset tip = tangent.position;
        if (progress >= 1) {
          canvas.drawCircle(
            tip,
            5 + 9 * pulse,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2
              ..color = AppColors.limeAccent.withAlpha(
                (150 * (1 - pulse)).round(),
              ),
          );
        }
        canvas.drawCircle(tip, 5, Paint()..color = AppColors.limeAccent);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ChartLinePainter old) =>
      old.progress != progress ||
      old.pulse != pulse ||
      old.period != period ||
      old.hasData != hasData;
}

class _SellerCard extends StatelessWidget {
  const _SellerCard({this.onPersonalDetails});

  final VoidCallback? onPersonalDetails;

  ({Color bg, Color fg}) _sellerTypeStyle(SellerType type) {
    switch (type) {
      case SellerType.farmer:
        return (bg: const Color(0xFF78350F), fg: const Color(0xFFFCD34D));
      case SellerType.trader:
        return (bg: const Color(0xFF1E3A5F), fg: const Color(0xFF93C5FD));
      case SellerType.fpo:
        return (bg: const Color(0xFF4C1D95), fg: const Color(0xFFDDD6FE));
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isTa = Localizations.localeOf(context).languageCode == 'ta';
    return GestureDetector(
      onTap: onPersonalDetails,
      child: AnimatedBuilder(
        animation: Listenable.merge(<Listenable>[
          SellerProfileStore.instance,
          KycStore.instance,
        ]),
        builder: (context, _) {
          final SellerProfileStore store = SellerProfileStore.instance;
          final bool isVerified = KycStore.instance.isStoreVerified;
          final ({Color bg, Color fg}) typeStyle = _sellerTypeStyle(
            store.sellerType,
          );
          final String location = store.locationDisplay;

          Widget badge(String label, Color bg, Color fg) {
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _Dot(color: fg, size: 6),
                  const SizedBox(width: 4),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        label,
                        maxLines: 1,
                        style: AppTextStyles.verifiedBadge.copyWith(
                          color: fg == AppColors.sellerVerifiedText ? null : fg,
                          height: 1.2,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          }

          if (isTa) {
            return Container(
              width: 378,
              padding: const EdgeInsets.fromLTRB(22, 14, 16, 12),
              decoration: BoxDecoration(
                color: AppColors.cardWhite,
                borderRadius: BorderRadius.circular(24),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x0F000000),
                    blurRadius: 10,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SellerAvatar(
                    initials: store.initials,
                    avatarUrl: store.avatarUrl,
                    size: 48,
                    backgroundColor: AppColors.avatarGreen,
                    initialsStyle: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.surface,
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          store.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.sellerName,
                        ),
                        if (location.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            location,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.sellerSub,
                          ),
                        ],
                        if (isVerified) ...[
                          const SizedBox(height: 8),
                          badge(
                            AppStrings.trOf(context, 'Verified Seller'),
                            AppColors.sellerVerifiedBg,
                            AppColors.sellerVerifiedText,
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Align(
                      alignment: Alignment.topRight,
                      child: badge(
                        AppStrings.trOf(context, store.sellerType.label),
                        typeStyle.bg,
                        typeStyle.fg,
                      ),
                    ),
                  ),
                ],
              ),
            );
          }

          return Container(
            width: 378,
            height: 78,
            decoration: BoxDecoration(
              color: AppColors.cardWhite,
              borderRadius: BorderRadius.circular(24),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x0F000000),
                  blurRadius: 10,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: Stack(
              children: [
                Positioned(
                  left: 22,
                  top: 15,
                  child: SellerAvatar(
                    initials: store.initials,
                    avatarUrl: store.avatarUrl,
                    size: 48,
                    backgroundColor: AppColors.avatarGreen,
                    initialsStyle: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.surface,
                    ),
                  ),
                ),
                Positioned(
                  left: 81,
                  top: location.isEmpty ? 28 : 20,
                  right: 150,
                  child: Text(
                    store.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.sellerName,
                  ),
                ),
                if (location.isNotEmpty)
                  Positioned(
                    left: 81,
                    top: 44,
                    right: 150,
                    child: Text(
                      location,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.sellerSub,
                    ),
                  ),
                Positioned(
                  right: 17,
                  top: 0,
                  bottom: 0,
                  left: 230,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (isVerified) ...[
                        Container(
                          height: 24,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          decoration: BoxDecoration(
                            color: AppColors.sellerVerifiedBg,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _Dot(
                                color: AppColors.sellerVerifiedText,
                                size: 6,
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    AppStrings.trOf(context, 'Verified Seller'),
                                    style: AppTextStyles.verifiedBadge.copyWith(
                                      height: 1.2,
                                    ),
                                    maxLines: 1,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                      ],
                      Container(
                        height: 24,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        decoration: BoxDecoration(
                          color: typeStyle.bg,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _Dot(color: typeStyle.fg, size: 6),
                            const SizedBox(width: 4),
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  AppStrings.trOf(
                                    context,
                                    store.sellerType.label,
                                  ),
                                  style: AppTextStyles.verifiedBadge.copyWith(
                                    color: typeStyle.fg,
                                    height: 1.2,
                                  ),
                                  maxLines: 1,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _StatsRow extends StatelessWidget {
  const _StatsRow();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        WalletStore.instance,
        ProductStore.instance,
        ReviewStore.instance,
        OrderStore.instance,
        GeoService.instance,
      ]),
      builder: (context, _) {
        final WalletStore store = WalletStore.instance;
        final double earned = _periodEarnings(store.period);

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(
                child: _StatCard(
                  key: const Key('profile-orders-stat'),
                  value: '${OrderStore.instance.dashboardCountsForPeriod(store.period).total}',
                  label: AppStrings.trOf(context, 'Orders'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _StatCard(
                  value: formatCurrency(
                    earned,
                    countryCode: GeoService.instance.countryCode,
                  ),
                  label: AppStrings.trOf(context, store.period.chipLabel),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _StatCard(
                  value:
                      '${ReviewStore.instance.averageRating.toStringAsFixed(1)} \u2605',
                  label: AppStrings.trOf(context, 'Rating'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    super.key,
    this.width,
    required this.value,
    required this.label,
  });

  final double? width;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.statBorder),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: AppTextStyles.statValue,
              maxLines: 1,
            ),
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              style: AppTextStyles.statLabel,
              maxLines: 1,
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}

class _TabBar extends StatelessWidget {
  const _TabBar({
    required this.selectedTab,
    this.onAccountTab,
    this.onBusinessTab,
    this.onAppTab,
  });

  final int selectedTab;
  final VoidCallback? onAccountTab;
  final VoidCallback? onBusinessTab;
  final VoidCallback? onAppTab;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 378,
      height: 44,
      decoration: BoxDecoration(
        color: AppColors.tabTrack,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.tabTrackBorder),
      ),
      child: Stack(
        children: [
          AnimatedAlign(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            alignment: selectedTab == 0
                ? Alignment.centerLeft
                : selectedTab == 1
                ? Alignment.center
                : Alignment.centerRight,
            child: Container(
              width: 116,
              height: 40,
              margin: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(20),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x14000000),
                    blurRadius: 6,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
            ),
          ),
          Row(
            children: [
              _TabLabel(
                label: AppStrings.trOf(context, 'Account'),
                selected: selectedTab == 0,
                onTap: onAccountTab,
              ),
              _TabLabel(
                label: AppStrings.trOf(context, 'Business'),
                selected: selectedTab == 1,
                onTap: onBusinessTab,
              ),
              _TabLabel(
                label: AppStrings.trOf(context, 'App'),
                selected: selectedTab == 2,
                onTap: onAppTab,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TabLabel extends StatelessWidget {
  const _TabLabel({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: HoverPress.chip(
          enabled: onTap != null,
          child: Center(
            child: Text(
              label,
              style: AppTextStyles.tabLabel.copyWith(
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected
                    ? AppColors.tabSelectedText
                    : AppColors.tabUnselectedText,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

/// White rounded card holding [rows] for the Profile tab panels (Zeplin
/// 151/152 list card: x 24..388, radius 20, soft shadow).
class ProfileListCard extends StatelessWidget {
  const ProfileListCard({super.key, required this.rows});

  final List<ProfileListRow> rows;

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    for (var i = 0; i < rows.length; i++) {
      if (i > 0) {
        children.add(
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Divider(
              height: 1,
              thickness: 1,
              color: AppColors.listDivider,
            ),
          ),
        );
      }
      children.add(rows[i]);
    }
    return Container(
      width: 378,
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0F000000),
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(children: children),
    );
  }
}

/// One tappable row inside [ProfileListCard]: tinted icon tile, title,
/// subtitle, optional trailing widget, chevron.
class ProfileListRow extends StatelessWidget {
  const ProfileListRow({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 63),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              const SizedBox(width: 16),
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.listIconTile,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, size: 20, color: AppColors.listIconInk),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AppTextStyles.listTitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: AppTextStyles.listSubtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 8), trailing!],
              const SizedBox(width: 12),
              const Icon(
                Icons.chevron_right,
                size: 22,
                color: AppColors.chevronGray,
              ),
              const SizedBox(width: 14),
            ],
          ),
        ),
      ),
    );
  }
}