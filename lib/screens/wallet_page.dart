import 'package:flutter/material.dart';

import '../data/order_store.dart';
import '../data/seller_order_repository.dart';
import '../data/wallet_store.dart';
import '../l10n/app_strings.dart';
import '../services/geo_service.dart';
import '../data/currency.dart';
import '../theme/app_colors.dart';
import '../widgets/hover_press.dart';

import '../widgets/app_notice.dart';

// Design tokens for the Wallet page.
const Color _wInk = Color(0xFF111B14);
const Color _wGreen = Color(0xFF1E6B33);
const Color _wGreenDark = Color(0xFF0F5A2A);
const Color _wScreenBg = Color(0xFFFAFBF6);
const Color _wCardBg = Color(0xFFFDFDFB);
const Color _wCardBorder = Color(0xFFE8EBE3);
const Color _wGrey = Color(0xFF59655C);
const Color _wIconTile = Color(0xFFE3F2D1);
const Color _wPillGreenBg = Color(0xFFE1F4D1);
const Color _wPillGreyBg = Color(0xFFEAEAEC);
const Color _wChipOn = Color(0xFF124B23);
const Color _wChipOffBg = Color(0xFFF4F5EF);
const Color _wDivider = Color(0xFFE8EBE4);

/// Wallet page: balance card, available / pending summary, filters and
/// transactions. Opened from Profile / Business "Wallet & Transactions".
/// Figures come from [WalletStore] (Supabase `seller_transactions`).
class WalletPage extends StatefulWidget {
  const WalletPage({super.key});

  static const double designWidth = 412;
  static const double designHeight = 917;

  @override
  State<WalletPage> createState() => _WalletPageState();
}

class _WalletPageState extends State<WalletPage> {
  /// 0 = All, 1 = Credited, 2 = Withdrawn.
  int _filter = 0;

  @override
  void initState() {
    super.initState();
    // Always re-pull the ledger when the wallet opens.
    WalletStore.instance.refresh();
    // Also refresh orders so delivered-sales fallback has data when ledger is empty.
    SellerOrderRepository.instance.refresh(OrderStore.instance);
  }

  Widget _buildHeader(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(19, 0, 20, 0),
      child: Row(
        children: [
          Material(
            color: Colors.white,
            shape: const CircleBorder(),
            elevation: 2,
            shadowColor: const Color(0x33000000),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => Navigator.of(context).maybePop(),
              child: const SizedBox(
                width: 35,
                height: 35,
                child: Icon(Icons.arrow_back, size: 19, color: _wInk),
              ),
            ),
          ),
          const SizedBox(width: 19),
          Expanded(
            child: Text(
              AppStrings.trOf(context, 'Wallet'),
              style: const TextStyle(
                color: _wInk,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Container(
              width: 18,
              height: 18,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFFD3DCD0), width: 1.3),
              ),
              child: const Icon(
                Icons.currency_rupee_rounded,
                size: 11,
                color: Color(0xFFD3DCD0),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _wScreenBg,
      body: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.only(top: 14),
          child: ListenableBuilder(
            listenable:
                Listenable.merge([WalletStore.instance, OrderStore.instance]),
            builder: (context, _) {
              final WalletPeriod period = WalletStore.instance.period;
              const List<(String, WalletPeriod)> periods = [
                ('Today', WalletPeriod.today),
                ('Weekly', WalletPeriod.week),
                ('Monthly', WalletPeriod.month),
                ('Yearly', WalletPeriod.year),
              ];
              return ListView(
                padding: const EdgeInsets.only(bottom: 32),
                children: [
                  _buildHeader(context),
                  const SizedBox(height: 19),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 20),
                    child: _BalanceCard(),
                  ),
                  const SizedBox(height: 19),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 20),
                    child: _BalanceSummary(),
                  ),

                  // TRANSACTION HISTORY HEADING + VIEW ALL
                  Padding(
                    padding: const EdgeInsets.fromLTRB(17, 18, 19, 0),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            AppStrings.trOf(context, 'Transaction History'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: _wInk,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        GestureDetector(
                          key: const ValueKey<String>(
                              'wallet-transactions-button'),
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _showFullHistory(context, _filter),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                AppStrings.trOf(context, 'View all'),
                                style: const TextStyle(
                                  color: _wGreen,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 8),
                              const Icon(
                                Icons.arrow_forward_ios_rounded,
                                size: 12,
                                color: _wGreen,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  // FILTER CHIPS
                  Padding(
                    padding: const EdgeInsets.fromLTRB(26, 22, 24, 0),
                    child: Row(
                      spacing: 11,
                      children: [
                        for (final (int, String, int) f in const [
                          (0, 'All', 101),
                          (1, 'Credited', 112),
                          (2, 'Withdrawn', 125),
                        ])
                          Expanded(
                            flex: f.$3,
                            child: _FilterChip(
                              label: AppStrings.trOf(context, f.$2),
                              selected: _filter == f.$1,
                              onTap: () => setState(() => _filter = f.$1),
                            ),
                          ),
                      ],
                    ),
                  ),

                  // PERIOD CHIPS
                  SizedBox(
                    height: 52,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(26, 10, 20, 10),
                      children: [
                        for (final (String, WalletPeriod) p in periods)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: _Chip(
                              label: AppStrings.trOf(context, p.$1),
                              selected: period == p.$2,
                              onTap: () => WalletStore.instance.period = p.$2,
                            ),
                          ),
                      ],
                    ),
                  ),

                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                    child: _TransactionsCard(
                      filter: _filter,
                      period: period,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  void _showFullHistory(BuildContext context, int filter) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => FractionallySizedBox(
        heightFactor: 0.88,
        child: Container(
          decoration: const BoxDecoration(
            color: AppColors.cardWhite,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SafeArea(
            top: false,
            child: _TransactionsHistorySheet(filter: filter),
          ),
        ),
      ),
    );
  }
}

/// Available balance and pending (orders in progress) figures, shared by the
/// balance card and the summary panel.
(double, double) _walletFigures() {
  final WalletStore store = WalletStore.instance;
  final bool hasLedger = store.txns.isNotEmpty;
  final double balance = hasLedger
      ? store.withdrawalBalance
      : OrderStore.instance.deliveredSalesForPeriod(null);
  final double pending = OrderStore.instance.orders.fold<double>(0.0, (
    double sum,
    Order order,
  ) {
    final OrderStatus status =
        OrderStore.instance.statusOf(order.orderId, fallback: order.status);
    final bool isPending = status == OrderStatus.pending ||
        status == OrderStatus.accepted ||
        status == OrderStatus.confirmed;
    return isPending ? sum + order.totalAmount : sum;
  });
  return (balance, pending);
}

/// Balance card: gradient, decorative arc, balance and the Withdraw action.
class _BalanceCard extends StatelessWidget {
  const _BalanceCard();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(
          [WalletStore.instance, GeoService.instance, OrderStore.instance]),
      builder: (context, _) {
        final (double balance, double _) = _walletFigures();
        final String code = GeoService.instance.countryCode ?? '';
        return Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0xFF3A7548),
                Color(0xFF236238),
                Color(0xFF0E4D22),
              ],
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x22103A22),
                blurRadius: 16,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: Stack(
              children: [
                // Large soft circle: its lower edge forms the curve in the
                // top-right of the design.
                const Positioned(
                  right: -124,
                  top: -308,
                  child: _Circle(400, Color(0x1FFFFFFF)),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(left: 3),
                        child: Text(
                          AppStrings.trOf(context, 'Available Balance'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFFD3E8C2),
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Padding(
                        padding: const EdgeInsets.only(left: 3),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            formatCurrency(balance, countryCode: code),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 26,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.5,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 28),
                      _WithdrawButton(
                        onTap: () {
                          AppNotice.show(
                            context,
                            AppStrings.trOf(
                                context, 'Withdrawals coming soon'),
                            type: AppNoticeType.info,
                            duration: const Duration(seconds: 2),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Circle extends StatelessWidget {
  const _Circle(this.size, this.color);

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      );
}

/// White pill "Withdraw" button inside the balance card.
class _WithdrawButton extends StatelessWidget {
  const _WithdrawButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: HoverPress.button(
        child: Container(
          height: 45,
          width: double.infinity,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(23),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.north_east, size: 17, color: _wGreenDark),
              const SizedBox(width: 12),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    AppStrings.trOf(context, 'Withdraw'),
                    maxLines: 1,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: _wGreenDark,
                    ),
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

/// Panel under the balance card: available and pending balance side by side.
class _BalanceSummary extends StatelessWidget {
  const _BalanceSummary();

  Widget _stat(
    BuildContext context, {
    required Widget badge,
    required double badgeGap,
    required String amount,
    required String label,
  }) {
    return Row(
      children: [
        badge,
        SizedBox(width: badgeGap),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  amount,
                  maxLines: 1,
                  style: const TextStyle(
                    color: _wInk,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  label,
                  maxLines: 1,
                  style: const TextStyle(color: _wGrey, fontSize: 11.5),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(
          [WalletStore.instance, OrderStore.instance, GeoService.instance]),
      builder: (context, _) {
        final (double balance, double pending) = _walletFigures();
        final String code = GeoService.instance.countryCode ?? '';
        return Container(
          height: 76,
          decoration: BoxDecoration(
            color: const Color(0xFFF0F5EA),
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: const Color(0xFFE3E8DC), width: 1.2),
          ),
          child: Row(
            children: [
              Expanded(
                flex: 195,
                child: Padding(
                  padding: const EdgeInsets.only(left: 30, right: 8),
                  child: _stat(
                    context,
                    badge: Container(
                      width: 20,
                      height: 20,
                      decoration: const BoxDecoration(
                        color: _wGreen,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.check,
                          size: 13, color: Colors.white),
                    ),
                    badgeGap: 14,
                    amount: formatCurrency(balance, countryCode: code),
                    label: AppStrings.trOf(context, 'Available Balance'),
                  ),
                ),
              ),
              Container(
                width: 1.5,
                height: 45,
                color: const Color(0xFFDDE3D6),
              ),
              Expanded(
                flex: 176,
                child: Padding(
                  padding: const EdgeInsets.only(left: 29, right: 10),
                  child: _stat(
                    context,
                    badge: Container(
                      width: 32,
                      height: 32,
                      decoration: const BoxDecoration(
                        color: Color(0xFFFFF1D1),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.schedule,
                        size: 22,
                        color: Color(0xFFD97706),
                      ),
                    ),
                    badgeGap: 10,
                    amount: formatCurrency(pending, countryCode: code),
                    label: AppStrings.trOf(context, 'Pending Balance'),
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

/// All / Credited / Withdrawn filter pill.
class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: HoverPress.chip(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            height: 37,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? _wChipOn : _wChipOffBg,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: selected ? _wChipOn : const Color(0xFFE6E9E1),
                width: 1.2,
              ),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? Colors.white : const Color(0xFF3C4A40),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Period chip (Today / Weekly / Monthly / Yearly).
class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: HoverPress.chip(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            height: 30,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? const Color(0xFFDFEFC8) : Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected ? const Color(0xFFDFEFC8) : _wCardBorder,
                width: 1.2,
              ),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? _wGreen : const Color(0xFF3C4A40),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Period-filtered transaction list; the "View All" link opens the complete
/// all-time history in a scrollable sheet.
class _TransactionsCard extends StatelessWidget {
  const _TransactionsCard({
    required this.filter,
    required this.period,
  });

  final int filter;
  final WalletPeriod period;

  static const List<String> _months = <String>[
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  static String _formatDate(Object? raw) {
    final DateTime? date = DateTime.tryParse((raw ?? '').toString());
    if (date == null) return '';
    return '${date.day} ${_months[date.month - 1]} ${date.year}';
  }

  /// The order id of a ledger row: the `order_id` column, or the id embedded
  /// in an "Order <id> completed" title.
  static String _orderIdOf(Map<String, dynamic> row) {
    final String id = (row['order_id'] ?? '').toString().trim();
    if (id.isNotEmpty) return id;
    final String raw = (row['title'] ?? '').toString().trim();
    final RegExpMatch? match =
        RegExp(r'^Order\s+(.+?)\s+completed$', caseSensitive: false)
            .firstMatch(raw);
    return match?.group(1)?.trim() ?? '';
  }

  static _Txn _txnFromRow(Map<String, dynamic> row) {
    final bool credit = (row['type'] ?? '').toString() == 'credit';
    final double amount = row['amount'] is num
        ? (row['amount'] as num).toDouble()
        : double.tryParse((row['amount'] ?? '').toString()) ?? 0;
    final String amountStr =
        '${credit ? '+' : '-'} ${formatCurrency(amount)}';

    final String orderId = _orderIdOf(row);
    final String rawTitle = (row['title'] ?? '').toString().trim();
    final String title = orderId.isNotEmpty
        ? 'Order Payment'
        : (rawTitle.isNotEmpty
            ? rawTitle
            : (credit ? 'Order Payment' : 'Withdrawal'));

    final String date = _formatDate(row['created_at']);
    String ref = '';
    if (orderId.isNotEmpty) {
      ref = '#$orderId';
    } else {
      final String r = (row['reference'] ?? row['ref'] ?? '').toString().trim();
      if (r.isNotEmpty) ref = 'Ref: $r';
    }
    final String subtitle =
        ref.isEmpty ? date : (date.isEmpty ? ref : '$date • $ref');

    return _Txn(
      icon: credit ? Icons.arrow_downward : Icons.north_east,
      tileColor: _wIconTile,
      ink: _wGreen,
      title: title,
      subtitle: subtitle,
      amount: amountStr,
      credit: credit,
      status: credit ? 'Credited' : 'Processed',
    );
  }

  /// Delivered orders as credits when the ledger is empty. A null [period]
  /// returns all-time rows (used by the history sheet).
  static List<Map<String, dynamic>> _fallbackFromOrders(
      WalletPeriod? period, int filter) {
    if (filter == 2) return const <Map<String, dynamic>>[];
    final DateTime now = DateTime.now();
    final List<Map<String, dynamic>> out = <Map<String, dynamic>>[];
    for (final Order order in OrderStore.instance.orders) {
      final OrderStatus status =
          OrderStore.instance.statusOf(order.orderId, fallback: order.status);
      if (status != OrderStatus.delivered) continue;
      final DateTime? when =
          order.deliveredAt ?? order.updatedAt ?? order.createdAt;
      if (when != null && period != null) {
        final DateTime local = when.toLocal();
        final bool inPeriod = switch (period) {
          WalletPeriod.today =>
            !local.isBefore(DateTime(now.year, now.month, now.day)),
          WalletPeriod.week => !local.isBefore(
              DateTime(now.year, now.month, now.day - (now.weekday - 1))),
          WalletPeriod.month =>
            local.year == now.year && local.month == now.month,
          WalletPeriod.year => local.year == now.year,
        };
        if (!inPeriod) continue;
      }
      out.add(<String, dynamic>{
        'type': 'credit',
        'amount': order.items.isNotEmpty
            ? order.finalTotal
            : (order.totalAmount + order.deliveryCharges),
        'title': 'Order ${order.orderId}',
        'order_id': order.orderId,
        'created_at': when?.toUtc().toIso8601String(),
      });
    }
    out.sort((a, b) {
      final DateTime da = DateTime.tryParse((a['created_at'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0);
      final DateTime db = DateTime.tryParse((b['created_at'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0);
      return db.compareTo(da);
    });
    return out;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([WalletStore.instance, OrderStore.instance]),
      builder: (context, _) {
        final List<Map<String, dynamic>> ledger =
            WalletStore.instance.transactionsIn(period, filter: filter);
        final List<Map<String, dynamic>> rows =
            ledger.isNotEmpty ? ledger : _fallbackFromOrders(period, filter);
        final List<_Txn> visible =
            rows.map(_txnFromRow).toList(growable: false);
        return Container(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
          decoration: BoxDecoration(
            color: _wCardBg,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: _wCardBorder, width: 1.2),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (visible.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 36),
                  child: Center(
                    child: Column(
                      spacing: 10,
                      children: [
                        const Icon(Icons.receipt_long_outlined,
                            size: 40, color: AppColors.listSubtitle),
                        Text(
                          AppStrings.trOf(context, 'No transactions yet'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: AppColors.listSubtitle,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                for (int i = 0; i < visible.length; i++) ...[
                  if (i > 0) const _Divider(),
                  _TxnRow(txn: visible[i]),
                ],
            ],
          ),
        );
      },
    );
  }
}

class _TransactionsHistorySheet extends StatelessWidget {
  const _TransactionsHistorySheet({required this.filter});

  final int filter;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([WalletStore.instance, OrderStore.instance]),
      builder: (context, _) {
        final List<Map<String, dynamic>> rows =
            WalletStore.instance.transactionsFor(filter);
        final List<Map<String, dynamic>> effectiveRows = rows.isNotEmpty
            ? rows
            : _TransactionsCard._fallbackFromOrders(null, filter);
        final List<_Txn> transactions = effectiveRows
            .map(_TransactionsCard._txnFromRow)
            .toList(growable: false);
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.listDivider,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                AppStrings.trOf(context, 'Transaction History'),
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: _wInk,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                AppStrings.trOf(context, 'Full transaction history'),
                style: const TextStyle(fontSize: 12, color: _wGrey),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: transactions.isEmpty
                    ? Center(
                        child: Text(
                          AppStrings.trOf(context, 'No transactions yet'),
                          style: const TextStyle(
                              fontSize: 13, color: AppColors.listSubtitle),
                        ),
                      )
                    : ListView.separated(
                        itemCount: transactions.length,
                        itemBuilder: (context, index) =>
                            _TxnRow(txn: transactions[index]),
                        separatorBuilder: (context, index) => const _Divider(),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Immutable transaction row data.
class _Txn {
  const _Txn({
    required this.icon,
    required this.tileColor,
    required this.ink,
    required this.title,
    required this.subtitle,
    required this.amount,
    required this.credit,
    required this.status,
  });

  final IconData icon;
  final Color tileColor;
  final Color ink;
  final String title;
  final String subtitle;
  final String amount;
  final bool credit;
  final String status;
}

class _TxnRow extends StatelessWidget {
  const _TxnRow({required this.txn});

  final _Txn txn;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: txn.tileColor,
              shape: BoxShape.circle,
            ),
            child: Icon(txn.icon, size: 20, color: txn.ink),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppStrings.trOf(context, txn.title),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: _wInk,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  txn.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11.5, color: _wGrey),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                txn.amount,
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: txn.credit ? const Color(0xFF2A7A3C) : _wInk,
                ),
              ),
              const SizedBox(height: 6),
              Container(
                height: 21,
                padding: const EdgeInsets.symmetric(horizontal: 13),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: txn.credit ? _wPillGreenBg : _wPillGreyBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  AppStrings.trOf(context, txn.status),
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: txn.credit ? _wGreen : const Color(0xFF3C4540),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) {
    return const SizedBox(height: 1.2, child: ColoredBox(color: _wDivider));
  }
}