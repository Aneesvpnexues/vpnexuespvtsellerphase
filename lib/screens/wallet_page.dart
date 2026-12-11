import 'package:flutter/material.dart';

import '../data/order_store.dart';
import '../data/seller_order_repository.dart';
import '../data/wallet_store.dart';
import '../l10n/app_strings.dart';
import '../services/geo_service.dart';
import '../data/currency.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../widgets/artboard.dart';
import '../widgets/hover_press.dart';
import '../widgets/page_header.dart';

/// "Wallet" ΓÇö replica of Zeplin "Android Compact - 156"
/// (project 6a8d49709e27bd8b35213d35, screen 6ad1af863fd5637f240caaa5).
///
/// Standalone artboard (412x917) with a back header, the balance card
/// (available balance + Withdraw/Transactions buttons), filter chips
/// (All / Credited / Withdrawn) that filter the transactions list, and
/// the transactions card. Opened from Profile / Business "Wallet &
/// Transactions". Figures come from [WalletStore] (Supabase
/// `seller_transactions`).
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
        child: ListenableBuilder(
          listenable: Listenable.merge([WalletStore.instance, OrderStore.instance]),
          builder: (context, _) {
            final WalletPeriod period = WalletStore.instance.period;
            return Artboard(
              designWidth: WalletPage.designWidth,
              designHeight: WalletPage.designHeight,
              child: Stack(
                children: [
                  Positioned(
                    left: 0,
                    top: 24,
                    child: PageHeader(
                      title: AppStrings.trOf(context, 'Wallet'),
                    ),
                  ),
                  Positioned(
                    left: 22,
                    top: 65,
                    child: _BalanceCard(
                      onTransactions: () => _showFullHistory(context, _filter),
                    ),
                  ),
                  Positioned(
                    left: 22,
                    top: 271,
                    width: 368,
                    child: Row(
                      children: [
                        Expanded(
                          child: _Chip(
                            label: AppStrings.trOf(context, 'All'),
                            selected: _filter == 0,
                            onTap: () => setState(() => _filter = 0),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _Chip(
                            label: AppStrings.trOf(context, 'Credited'),
                            selected: _filter == 1,
                            onTap: () => setState(() => _filter = 1),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _Chip(
                            label: AppStrings.trOf(context, 'Withdrawn'),
                            selected: _filter == 2,
                            onTap: () => setState(() => _filter = 2),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    left: 22,
                    top: 311,
                    width: 368,
                    child: Row(
                      children: [
                        Expanded(
                          child: _Chip(
                            label: AppStrings.trOf(context, 'Today'),
                            selected: period == WalletPeriod.today,
                            onTap: () => WalletStore.instance.period =
                                WalletPeriod.today,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _Chip(
                            label: AppStrings.trOf(context, 'Weekly'),
                            selected: period == WalletPeriod.week,
                            onTap: () =>
                                WalletStore.instance.period = WalletPeriod.week,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _Chip(
                            label: AppStrings.trOf(context, 'Monthly'),
                            selected: period == WalletPeriod.month,
                            onTap: () => WalletStore.instance.period =
                                WalletPeriod.month,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _Chip(
                            label: AppStrings.trOf(context, 'Yearly'),
                            selected: period == WalletPeriod.year,
                            onTap: () =>
                                WalletStore.instance.period = WalletPeriod.year,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    left: 22,
                    top: 356,
                    child: _TransactionsCard(filter: _filter, period: period),
                  ),
                ],
              ),
            );
          },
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

/// Balance card (Zeplin 156): x24..388, y121..305.5 (364x184.5), r24,
/// startΓåÆmidΓåÆend gradient with a #2C6933 decorative circle (design center
/// (345,146) r95) clipped at the card's top-right corner. Label/sub use
/// the muted #B6C5BC (not the lighter #E9F0EA of the 151 balance card);
/// buttons are 37px pills with f10 labels and a 14px north-east icon.
class _BalanceCard extends StatelessWidget {
  const _BalanceCard({required this.onTransactions});

  final VoidCallback onTransactions;

  static const _btnDark = TextStyle(
    fontSize: 10,
    fontWeight: FontWeight.w700,
    height: 1.0,
    color: AppColors.withdrawText,
  );
  static const _btnLight = TextStyle(
    fontSize: 10,
    fontWeight: FontWeight.w700,
    height: 1.0,
    color: AppColors.surface,
  );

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
        final double pending = store.pendingFromOrders;
        return Container(
          width: 368,
          height: 184.5,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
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
              BoxShadow(
                color: Color(0x0F000000),
                blurRadius: 10,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: Stack(
              children: [
                Positioned(
                  left: 226,
                  top: -70,
                  child: Container(
                    width: 190,
                    height: 190,
                    decoration: const BoxDecoration(
                      color: AppColors.walletCardDecor,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                Positioned(
                  left: 21,
                  top: 20,
                  child: Text(
                    AppStrings.trOf(context, 'Available balance'),
                    style: AppTextStyles.balanceLabel.copyWith(
                      color: AppColors.balanceSoft,
                    ),
                  ),
                ),
                Positioned(
                  left: 22,
                  top: 44,
                  child: Text(
                    formatCurrency(
                      balance,
                      countryCode: GeoService.instance.countryCode,
                    ),
                    style: AppTextStyles.balanceAmount,
                  ),
                ),
                if (pending > 0)
                  Positioned(
                    left: 21,
                    top: 95,
                    child: Text(
                      '${formatCurrency(pending, countryCode: GeoService.instance.countryCode)} more coming '
                      'from orders in prog.',
                      style: AppTextStyles.balanceSub.copyWith(
                        color: AppColors.balanceSoft,
                      ),
                    ),
                  ),
                Positioned(
                  left: 21,
                  top: 126,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            AppStrings.trOf(context, 'Withdrawals coming soon'),
                          ),
                          duration: const Duration(seconds: 2),
                        ),
                      );
                    },
                    child: Container(
                      width: 152,
                      height: 37,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppColors.limeAccent,
                        borderRadius: BorderRadius.circular(19),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.north_east,
                            size: 14,
                            color: AppColors.withdrawText,
                          ),
                          SizedBox(width: 6),
                          Text(
                            AppStrings.trOf(context, 'Withdraw'),
                            style: _btnDark,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 191,
                  top: 126,
                  child: GestureDetector(
                    key: const ValueKey<String>('wallet-transactions-button'),
                    behavior: HitTestBehavior.opaque,
                    onTap: onTransactions,
                    child: Container(
                      width: 151,
                      height: 37,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppColors.transactionsBtnSoft,
                        borderRadius: BorderRadius.circular(19),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.north_east,
                            size: 14,
                            color: AppColors.surface,
                          ),
                          SizedBox(width: 6),
                          Text(
                            AppStrings.trOf(context, 'Transactions'),
                            style: _btnLight,
                          ),
                        ],
                      ),
                    ),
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

/// Wallet filter chip. Width is supplied by its parent row so labels stay
/// aligned and fit on narrow translated layouts.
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
          child: Container(
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? AppColors.chipActive : AppColors.dashboardBg,
              borderRadius: BorderRadius.circular(18),
              boxShadow: [
                BoxShadow(
                  color: selected
                      ? const Color(0x4D000000)
                      : const Color(0x1A000000),
                  blurRadius: selected ? 13 : 16,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                style: selected
                    ? AppTextStyles.chipActiveLabel
                    : AppTextStyles.chipLabel.copyWith(
                        color: AppColors.tabUnselectedText,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Period-filtered transaction preview; the balance-card action opens the
/// complete all-time history in a scrollable sheet.
class _TransactionsCard extends StatelessWidget {
  const _TransactionsCard({required this.filter, required this.period});

  final int filter;
  final WalletPeriod period;

  static const List<String> _months = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  static String _formatDate(Object? raw) {
    final DateTime? date = DateTime.tryParse((raw ?? '').toString());
    if (date == null) return '';
    return '${date.day} ${_months[date.month - 1]} ${date.year}';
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
      title: (row['title'] ?? '').toString(),
      date: _formatDate(row['created_at']),
      amount: amountStr,
      credit: credit,
    );
  }

  static List<Map<String, dynamic>> _fallbackFromOrders(WalletPeriod period, int filter) {
    if (filter == 2) return const <Map<String, dynamic>>[];
    final DateTime now = DateTime.now();
    final List<Map<String, dynamic>> out = <Map<String, dynamic>>[];
    for (final Order order in OrderStore.instance.orders) {
      final OrderStatus status = OrderStore.instance.statusOf(order.orderId, fallback: order.status);
      if (status != OrderStatus.delivered) continue;
      final DateTime? when = order.deliveredAt ?? order.updatedAt ?? order.createdAt;
      if (when != null) {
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
        'title': 'Order ${order.orderId} completed',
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
        final List<Map<String, dynamic>> ledger = WalletStore.instance
            .transactionsIn(period, filter: filter);
        final List<Map<String, dynamic>> rows = ledger.isNotEmpty
            ? ledger
            : _fallbackFromOrders(period, filter);
        final List<_Txn> visible = rows
            .map(_txnFromRow)
            .toList(growable: false);
        return Container(
          width: 368,
          height: 290,
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
          decoration: const BoxDecoration(
            color: AppColors.cardWhite,
            borderRadius: BorderRadius.all(Radius.circular(24)),
            boxShadow: [
              BoxShadow(
                color: Color(0x0F000000),
                blurRadius: 10,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                AppStrings.trOf(context, 'Transactions'),
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  height: 1.0,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 14),
              Expanded(
                child: visible.isEmpty
                    ? Center(
                        child: Text(
                          AppStrings.trOf(context, 'No transactions yet'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            height: 1.3,
                            color: AppColors.listSubtitle,
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: EdgeInsets.zero,
                        itemCount: visible.length,
                        itemBuilder: (context, index) =>
                            _TxnRow(txn: visible[index]),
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

class _TransactionsHistorySheet extends StatelessWidget {
  const _TransactionsHistorySheet({required this.filter});

  final int filter;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([WalletStore.instance, OrderStore.instance]),
      builder: (context, _) {
        final List<Map<String, dynamic>> rows = WalletStore.instance
            .transactionsFor(filter);
        final List<Map<String, dynamic>> effectiveRows = rows.isNotEmpty
            ? rows
            : (() {
                if (filter == 2) return const <Map<String, dynamic>>[];
                final List<Map<String, dynamic>> out = <Map<String, dynamic>>[];
                for (final Order order in OrderStore.instance.orders) {
                  final OrderStatus status = OrderStore.instance.statusOf(order.orderId, fallback: order.status);
                  if (status != OrderStatus.delivered) continue;
                  final DateTime? when = order.deliveredAt ?? order.updatedAt ?? order.createdAt;
                  out.add(<String, dynamic>{
                    'type': 'credit',
                    'amount': order.items.isNotEmpty ? order.finalTotal : (order.totalAmount + order.deliveryCharges),
                    'title': 'Order ${order.orderId} completed',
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
              })();
        final List<_Txn> transactions = effectiveRows
            .map(_TransactionsCard._txnFromRow)
            .toList(growable: false);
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
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                AppStrings.trOf(context, 'Full transaction history'),
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.listSubtitle,
                ),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: transactions.isEmpty
                    ? Center(
                        child: Text(
                          AppStrings.trOf(context, 'No transactions yet'),
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.listSubtitle,
                          ),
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

/// Immutable transaction row data (Zeplin 156 list).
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

/// One transaction row: tile at card-rel x22, title/date at x67, amount
/// right-aligned at x343 (21px from the card edge).
class _TxnRow extends StatelessWidget {
  const _TxnRow({required this.txn});

  final _Txn txn;

  static const _title = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w700,
    height: 1.0,
    color: AppColors.textPrimary,
  );
  static const _date = TextStyle(
    fontSize: 10,
    fontWeight: FontWeight.w400,
    height: 1.0,
    color: AppColors.listSubtitle,
  );
  static const _amountCredit = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w700,
    height: 1.0,
    color: AppColors.walletCredit,
  );
  static const _amountDebit = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w700,
    height: 1.0,
    color: AppColors.textPrimary,
  );

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 58,
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: txn.tileColor,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(txn.icon, size: 16, color: txn.ink),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  txn.title,
                  style: _title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 5),
                Text(
                  txn.date,
                  style: _date,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            txn.amount,
            style: txn.credit ? _amountCredit : _amountDebit,
            maxLines: 1,
            softWrap: false,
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
    return const SizedBox(
      height: 1,
      child: ColoredBox(color: AppColors.listDivider),
    );
  }
}
