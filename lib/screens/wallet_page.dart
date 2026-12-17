import 'package:flutter/material.dart';

import '../data/order_store.dart';
import '../data/seller_order_repository.dart';
import '../data/wallet_store.dart';
import '../l10n/app_strings.dart';
import '../services/geo_service.dart';
import '../data/currency.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../widgets/hover_press.dart';
import '../widgets/page_header.dart';

import '../widgets/app_notice.dart';
/// Wallet page: balance card, period totals, filters and transactions.
/// Opened from Profile / Business "Wallet & Transactions". Figures come from
/// [WalletStore] (Supabase `seller_transactions`).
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.dashboardBg,
      body: SafeArea(
        bottom: false,
        // ✅ FIX: Added top padding to push the header and content down
        child: Padding(
          padding: const EdgeInsets.only(top: 24), 
          child: ListenableBuilder(
            listenable: Listenable.merge([WalletStore.instance, OrderStore.instance]),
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
                  const PageHeader(title: 'Wallet'),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                    child: _BalanceCard(
                      onTransactions: () => _showFullHistory(context, _filter),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                    child: _PeriodSummary(period: period),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                    child: Container(
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        color: AppColors.cardWhite,
                        borderRadius: BorderRadius.circular(22),
                      ),
                      child: Row(
                        spacing: 4,
                        children: [
                          for (final (int, String) f in const [
                            (0, 'All'),
                            (1, 'Credited'),
                            (2, 'Withdrawn'),
                          ])
                            Expanded(
                              child: _Chip(
                                label: AppStrings.trOf(context, f.$2),
                                selected: _filter == f.$1,
                                onTap: () => setState(() => _filter = f.$1),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(
                    height: 60,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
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
                    padding: const EdgeInsets.symmetric(horizontal: 20),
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

/// Balance card: gradient, decorative circles, balance, pending-orders pill
/// and the Withdraw / Transactions actions.
class _BalanceCard extends StatelessWidget {
  const _BalanceCard({required this.onTransactions});

  final VoidCallback onTransactions;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([WalletStore.instance, GeoService.instance, OrderStore.instance]),
      builder: (context, _) {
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
        final String code = GeoService.instance.countryCode ?? '';
        return Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                AppColors.balanceCardStart,
                AppColors.balanceCardMid,
                AppColors.balanceCardEnd,
              ],
            ),
            boxShadow: const [
              BoxShadow(color: Color(0x33103A22), blurRadius: 24, offset: Offset(0, 12)),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: Stack(
              children: [
                const Positioned(right: -60, top: -70, child: _Circle(200, AppColors.walletCardDecor)),
                const Positioned(right: 40, bottom: -90, child: _Circle(140, Color(0x1AFFFFFF))),
                Padding(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        spacing: 8,
                        children: [
                          const Icon(Icons.account_balance_wallet_outlined, size: 18, color: AppColors.balanceSoft),
                          Flexible(
                            child: Text(
                              AppStrings.trOf(context, 'Available balance (all-time)'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.balanceLabel.copyWith(color: AppColors.balanceSoft),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          formatCurrency(balance, countryCode: code),
                          style: AppTextStyles.balanceAmount,
                        ),
                      ),
                      if (pending > 0) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(
                            color: const Color(0x26FFFFFF),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            '${formatCurrency(pending, countryCode: code)} more coming '
                            'from orders in prog.',
                            style: AppTextStyles.balanceSub.copyWith(color: AppColors.balanceSoft),
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),
                      Row(
                        spacing: 12,
                        children: [
                          Expanded(
                            child: _CardButton(
                              icon: Icons.north_east,
                              label: AppStrings.trOf(context, 'Withdraw'),
                              background: AppColors.limeAccent,
                              foreground: AppColors.withdrawText,
                              onTap: () {
                                AppNotice.show(
                                  context,
                                  AppStrings.trOf(context, 'Withdrawals coming soon'),
                                  type: AppNoticeType.info,
                                  duration: const Duration(seconds: 2),
                                );
                              },
                            ),
                          ),
                          Expanded(
                            child: _CardButton(
                              key: const ValueKey<String>('wallet-transactions-button'),
                              icon: Icons.receipt_long_rounded,
                              label: AppStrings.trOf(context, 'Transactions'),
                              background: AppColors.transactionsBtnSoft,
                              foreground: AppColors.surface,
                              onTap: onTransactions,
                            ),
                          ),
                        ],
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

class _CardButton extends StatelessWidget {
  const _CardButton({
    super.key,
    required this.icon,
    required this.label,
    required this.background,
    required this.foreground,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color background;
  final Color foreground;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: HoverPress.button(
        child: Container(
          height: 48,
          decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(24)),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 8,
            children: [
              Icon(icon, size: 18, color: foreground),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: foreground),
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

/// Credited / withdrawn totals for the selected period.
class _PeriodSummary extends StatelessWidget {
  const _PeriodSummary({required this.period});

  final WalletPeriod period;

  static double _sum(List<Map<String, dynamic>> rows) {
    double total = 0;
    for (final Map<String, dynamic> row in rows) {
      final Object? v = row['amount'];
      total += v is num ? v.toDouble() : double.tryParse((v ?? '').toString()) ?? 0;
    }
    return total;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([WalletStore.instance, OrderStore.instance, GeoService.instance]),
      builder: (context, _) {
        final List<Map<String, dynamic>> credited =
            WalletStore.instance.transactionsIn(period, filter: 1);
        final double credit = _sum(
          credited.isNotEmpty ? credited : _TransactionsCard._fallbackFromOrders(period, 1),
        );
        final double debit = _sum(WalletStore.instance.transactionsIn(period, filter: 2));
        final String code = GeoService.instance.countryCode ?? '';
        Widget tile(IconData icon, Color tile, Color ink, String label, double v) => Expanded(
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.cardWhite,
              borderRadius: BorderRadius.circular(20),
              boxShadow: const [BoxShadow(color: Color(0x0F000000), blurRadius: 10, offset: Offset(0, 4))],
            ),
            child: Row(
              spacing: 10,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(color: tile, borderRadius: BorderRadius.circular(12)),
                  child: Icon(icon, size: 18, color: ink),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: const TextStyle(fontSize: 11, color: AppColors.listSubtitle)),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          formatCurrency(v, countryCode: code),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
        return Row(
          spacing: 12,
          children: [
            tile(Icons.south_west, AppColors.listIconTile, AppColors.walletCredit,
                AppStrings.trOf(context, 'Credited'), credit),
            tile(Icons.north_east, AppColors.logoutTile, AppColors.logoutInk,
                AppStrings.trOf(context, 'Withdrawn'), debit),
          ],
        );
      },
    );
  }
}

/// Wallet filter chip; width comes from its parent so labels stay aligned.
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
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected
                  ? AppColors.chipActive
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(20),
              boxShadow: selected
                  ? const [BoxShadow(color: Color(0x33000000), blurRadius: 10, offset: Offset(0, 3))]
                  : null,
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                style: selected
                    ? AppTextStyles.chipActiveLabel
                    : AppTextStyles.chipLabel.copyWith(color: AppColors.tabUnselectedText),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Period-filtered transaction list; the balance-card Transactions button
/// opens the complete all-time history in a scrollable sheet.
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

  static String _displayTitle(Map<String, dynamic> row) {
    final String raw = (row['title'] ?? '').toString().trim();
    final String orderId = (row['order_id'] ?? '').toString().trim();
    if (orderId.isNotEmpty) {
      return 'Order $orderId';
    }
    final RegExpMatch? match =
        RegExp(r'^(Order\s+.+?)\s+completed$', caseSensitive: false)
            .firstMatch(raw);
    if (match != null) return match.group(1)!.trim();
    return raw;
  }

  static _Txn _txnFromRow(Map<String, dynamic> row) {
    final bool credit = (row['type'] ?? '').toString() == 'credit';
    final double amount = row['amount'] is num
        ? (row['amount'] as num).toDouble()
        : double.tryParse((row['amount'] ?? '').toString()) ?? 0;
    final String amountStr = '${credit ? '+' : '-'}${formatCurrency(amount)}';
    return _Txn(
      icon: credit ? Icons.south_west : Icons.north_east,
      tileColor: credit ? AppColors.listIconTile : AppColors.logoutTile,
      ink: credit ? AppColors.walletCredit : AppColors.logoutInk,
      title: _displayTitle(row),
      date: _formatDate(row['created_at']),
      amount: amountStr,
      credit: credit,
    );
  }

  /// Delivered orders as credits when the ledger is empty. A null [period]
  /// returns all-time rows (used by the history sheet).
  static List<Map<String, dynamic>> _fallbackFromOrders(WalletPeriod? period, int filter) {
    if (filter == 2) return const <Map<String, dynamic>>[];
    final DateTime now = DateTime.now();
    final List<Map<String, dynamic>> out = <Map<String, dynamic>>[];
    for (final Order order in OrderStore.instance.orders) {
      final OrderStatus status = OrderStore.instance.statusOf(order.orderId, fallback: order.status);
      if (status != OrderStatus.delivered) continue;
      final DateTime? when = order.deliveredAt ?? order.updatedAt ?? order.createdAt;
      if (when != null && period != null) {
        final DateTime local = when.toLocal();
        final bool inPeriod = switch (period) {
          WalletPeriod.today => !local.isBefore(DateTime(now.year, now.month, now.day)),
          WalletPeriod.week => !local.isBefore(DateTime(now.year, now.month, now.day - (now.weekday - 1))),
          WalletPeriod.month => local.year == now.year && local.month == now.month,
          WalletPeriod.year => local.year == now.year,
        };
        if (!inPeriod) continue;
      }
      out.add(<String, dynamic>{
        'type': 'credit',
        'amount': order.items.isNotEmpty ? order.finalTotal : (order.totalAmount + order.deliveryCharges),
        'title': 'Order ${order.orderId}',
        'order_id': order.orderId,
        'created_at': when?.toUtc().toIso8601String(),
      });
    }
    out.sort((a, b) {
      final DateTime da = DateTime.tryParse((a['created_at'] ?? '').toString()) ?? DateTime.fromMillisecondsSinceEpoch(0);
      final DateTime db = DateTime.tryParse((b['created_at'] ?? '').toString()) ?? DateTime.fromMillisecondsSinceEpoch(0);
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
        final List<_Txn> visible = rows.map(_txnFromRow).toList(growable: false);
        return Container(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
          decoration: const BoxDecoration(
            color: AppColors.cardWhite,
            borderRadius: BorderRadius.all(Radius.circular(24)),
            boxShadow: [BoxShadow(color: Color(0x0F000000), blurRadius: 10, offset: Offset(0, 4))],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      AppStrings.trOf(context, 'Transactions'),
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              if (visible.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 36),
                  child: Center(
                    child: Column(
                      spacing: 10,
                      children: [
                        const Icon(Icons.receipt_long_outlined, size: 40, color: AppColors.listSubtitle),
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
        final List<Map<String, dynamic>> rows = WalletStore.instance.transactionsFor(filter);
        final List<Map<String, dynamic>> effectiveRows =
            rows.isNotEmpty ? rows : _TransactionsCard._fallbackFromOrders(null, filter);
        final List<_Txn> transactions =
            effectiveRows.map(_TransactionsCard._txnFromRow).toList(growable: false);
        return Padding(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 12),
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
                AppStrings.trOf(context, 'Transactions'),
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                AppStrings.trOf(context, 'Full transaction history'),
                style: const TextStyle(fontSize: 13, color: AppColors.listSubtitle),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: transactions.isEmpty
                    ? Center(
                        child: Text(
                          AppStrings.trOf(context, 'No transactions yet'),
                          style: const TextStyle(fontSize: 13, color: AppColors.listSubtitle),
                        ),
                      )
                    : ListView.separated(
                        itemCount: transactions.length,
                        itemBuilder: (context, index) => _TxnRow(txn: transactions[index]),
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
    required this.date,
    required this.amount,
    required this.credit,
  });

  final IconData icon;
  final Color tileColor;
  final Color ink;
  final String title;
  final String date;
  final String amount;
  final bool credit;
}

class _TxnRow extends StatelessWidget {
  const _TxnRow({required this.txn});

  final _Txn txn;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 64),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: txn.tileColor,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(txn.icon, size: 19, color: txn.ink),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  txn.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  txn.date,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: AppColors.listSubtitle),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            txn.amount,
            maxLines: 1,
            softWrap: false,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: txn.credit ? AppColors.walletCredit : AppColors.textPrimary,
            ),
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
    return const SizedBox(height: 1, child: ColoredBox(color: AppColors.listDivider));
  }
}