import 'package:flutter/foundation.dart';

import 'supabase_product_api.dart';

/// Time period the Profile balance card / stats show data for.
enum WalletPeriod { today, week, month, year }

extension WalletPeriodLabel on WalletPeriod {
  /// Pill / stat-card label.
  String get chipLabel {
    switch (this) {
      case WalletPeriod.today:
        return 'Today';
      case WalletPeriod.week:
        return 'This week';
      case WalletPeriod.month:
        return 'This month';
      case WalletPeriod.year:
        return 'This year';
    }
  }
}

/// In-memory wallet ledger backed by Supabase `seller_transactions`.
///
/// All-time getters (withdrawal balance, total earned) never depend on
/// [period]; period-scoped getters (periodEarned, periodOrders) follow the
/// selected [WalletPeriod] ΓÇö same filter idea as [SalesStore].
class WalletStore extends ChangeNotifier {
  WalletStore();

  static final WalletStore instance = WalletStore();

  List<Map<String, dynamic>> _txns = const <Map<String, dynamic>>[];
  WalletPeriod _period = WalletPeriod.month;
  bool _loaded = false;
  bool _loading = false;

  List<Map<String, dynamic>> get txns => _txns;
  bool get loaded => _loaded;
  bool get loading => _loading;
  WalletPeriod get period => _period;

  set period(WalletPeriod value) {
    if (_period == value) return;
    _period = value;
    notifyListeners();
  }

  /// Fetches this seller's transactions from Supabase.
  ///
  /// Never throws ΓÇö on failure keeps whatever was already loaded so the
  /// Profile screen stays usable offline.
  Future<void> refresh() async {
    if (_loading) return;
    _loading = true;
    try {
      final List<Map<String, dynamic>> rows =
          await SupabaseProductApi().fetchTransactions();
      _txns = rows;
      _loaded = true;
    } catch (_) {
      // Keep previous data; Profile shows zeros until a later refresh works.
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// Clears the ledger on logout so the next seller never sees stale rows.
  void reset() {
    if (_txns.isEmpty && !_loaded) return;
    _txns = const <Map<String, dynamic>>[];
    _loaded = false;
    _loading = false;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // All-time (never period-scoped)
  // ---------------------------------------------------------------------------

  /// If we have data for the current period, show it. Otherwise,
  /// automatically fall back to the first period that has data.
  WalletPeriod get bestPeriod {
    if (earnedIn(_period) > 0) return _period;
    for (final period in WalletPeriod.values) {
      if (earnedIn(period) > 0) return period;
    }
    return _period;
  }

  /// Money currently withdrawable: lifetime credits ΓêÆ lifetime withdrawals.
  double get withdrawalBalance {
    double balance = 0;
    for (final Map<String, dynamic> txn in _txns) {
      final double amount = _amount(txn);
      balance += _isCredit(txn) ? amount : -amount;
    }
    return balance < 0 ? 0 : balance;
  }

  /// Lifetime earnings from credited orders.
  double get totalEarned {
    double sum = 0;
    for (final Map<String, dynamic> txn in _txns) {
      if (_isCredit(txn)) sum += _amount(txn);
    }
    return sum;
  }

  // ---------------------------------------------------------------------------
  // Period-scoped (follows [period])
  // ---------------------------------------------------------------------------

  double get periodEarned => earnedIn(_period);

  /// Number of credited orders inside the selected period.
  int get periodOrders => ordersIn(_period);

  /// Credited earnings for [period], independent of the selected [period].
  double earnedIn(WalletPeriod period) {
    double sum = 0;
    for (final Map<String, dynamic> txn in _txnsIn(period)) {
      if (_isCredit(txn)) sum += _amount(txn);
    }
    return sum;
  }

  /// Credited earnings inside an exact local-time window.
  ///
  /// Unlike [earnedIn], this accepts an explicit range so the dashboard can
  /// compare the selected period with its immediately preceding period.
  double earnedBetween(DateTime startInclusive, DateTime endExclusive) {
    double sum = 0;
    for (final Map<String, dynamic> txn in _txns) {
      if (!_isCredit(txn)) continue;
      final DateTime createdAt = _createdAt(txn).toLocal();
      if (createdAt.isBefore(startInclusive) ||
          !createdAt.isBefore(endExclusive)) {
        continue;
      }
      sum += _amount(txn);
    }
    return sum;
  }

  /// Number of credited orders for [period], independent of [period].
  int ordersIn(WalletPeriod period) => _txnsIn(period).where(_isCredit).length;

  // ---------------------------------------------------------------------------
  // Transactions list (WalletPage filters)
  // ---------------------------------------------------------------------------

  /// [filter]: 0 = all, 1 = credits, 2 = withdrawals. Newest first
  /// (server already orders by created_at desc).
  List<Map<String, dynamic>> transactionsFor(int filter) {
    switch (filter) {
      case 1:
        return _txns.where(_isCredit).toList(growable: false);
      case 2:
        return _txns.where((Map<String, dynamic> t) => !_isCredit(t)).toList(
          growable: false,
        );
      default:
        return _txns;
    }
  }

  /// Period-scoped transaction list for the Wallet page's time filter.
  ///
  /// [filter]: 0 = all, 1 = credits, 2 = withdrawals. Newest first, matching
  /// the ledger's server ordering.
  List<Map<String, dynamic>> transactionsIn(
    WalletPeriod period, {
    int filter = 0,
  }) {
    final Iterable<Map<String, dynamic>> rows = _txnsIn(period);
    switch (filter) {
      case 1:
        return rows.where(_isCredit).toList(growable: false);
      case 2:
        return rows
            .where((Map<String, dynamic> t) => !_isCredit(t))
            .toList(growable: false);
      default:
        return rows.toList(growable: false);
    }
  }

  /// Amount still expected from orders not yet credited to the ledger.
  /// The ledger only receives settled credits, so nothing is pending until
  /// an in-progress-order source exists. Callers hide the line at 0.
  double get pendingFromOrders => 0;

  List<Map<String, dynamic>> _txnsIn(WalletPeriod period) {
    final DateTime now = DateTime.now();
    switch (period) {
      case WalletPeriod.today:
        final DateTime dayStart = DateTime(now.year, now.month, now.day);
        return _txns
            .where(
              (Map<String, dynamic> t) =>
                  !_createdAt(t).toLocal().isBefore(dayStart),
            )
            .toList(growable: false);
      case WalletPeriod.week:
        final DateTime weekStart = DateTime(
          now.year,
          now.month,
          now.day - (now.weekday - 1),
        );
        return _txns
            .where(
              (Map<String, dynamic> t) =>
                  !_createdAt(t).toLocal().isBefore(weekStart),
            )
            .toList(growable: false);
      case WalletPeriod.month:
        return _txns
            .where((Map<String, dynamic> t) {
              final DateTime local = _createdAt(t).toLocal();
              return local.year == now.year && local.month == now.month;
            })
            .toList(growable: false);
      case WalletPeriod.year:
        return _txns
            .where(
              (Map<String, dynamic> t) => _createdAt(t).toLocal().year == now.year,
            )
            .toList(growable: false);
    }
  }

  static bool _isCredit(Map<String, dynamic> txn) =>
      (txn['type'] ?? '').toString().trim() == 'credit';

  static double _amount(Map<String, dynamic> txn) {
    final Object? raw = txn['amount'];
    if (raw is num) return raw.toDouble();
    return double.tryParse(raw?.toString() ?? '') ?? 0;
  }

  static DateTime _createdAt(Map<String, dynamic> txn) {
    final String raw = (txn['created_at'] ?? '').toString();
    return DateTime.tryParse(raw) ?? DateTime.fromMillisecondsSinceEpoch(0);
  }
}
