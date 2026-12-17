import 'dart:async';

import 'package:flutter/material.dart';

import '../data/notification_store.dart';
import '../data/order_filter.dart';
import '../data/order_store.dart';
import '../l10n/app_strings.dart';
import '../widgets/app_navigation.dart';
import 'my_orders_screen.dart';

/// Shows the notifications derived from current app state. Opening the list
/// marks what was on screen as read, so the Home badge cannot stay stale.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(NotificationStore.instance.markAllRead());
    });
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[
        NotificationStore.instance,
        OrderStore.instance,
      ]),
      builder: (BuildContext context, _) {
        final List<AppNotification> items =
            NotificationStore.instance.notifications;
        return Scaffold(
          appBar: AppBar(
            title: Text(AppStrings.trOf(context, 'Notifications')),
            centerTitle: true,
            backgroundColor: const Color(0xFFE8F2E0),
            elevation: 0,
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: <Widget>[
              for (final AppNotification item in items)
                _NotificationCard(
                  key: ValueKey<String>(item.id),
                  title: _titleFor(context, item),
                  subtitle: _subtitleFor(context, item),
                  icon: switch (item.kind) {
                    NotificationKind.newOrders => Icons.shopping_bag_outlined,
                    NotificationKind.storeVerified => Icons.verified_user_outlined,
                    NotificationKind.lowStock => Icons.inventory_2_outlined,
                  },
                  onTap: () => _openNotification(context, item),
                ),
            ],
          ),
        );
      },
    );
  }

  String _titleFor(BuildContext context, AppNotification item) {
    switch (item.kind) {
      case NotificationKind.newOrders:
        return item.orderCount == 1
            ? AppStrings.trOf(context, '1 new order')
            : AppStrings.trOf(context, '${item.orderCount} new orders');
      case NotificationKind.storeVerified:
        return AppStrings.trOf(context, 'Your store is verified');
      case NotificationKind.lowStock:
        return item.orderCount == 1
            ? AppStrings.trOf(context, '1 product is running low')
            : AppStrings.trOf(
                context,
                '{count} products are running low',
              ).replaceAll('{count}', '${item.orderCount}');
    }
  }

  String _subtitleFor(BuildContext context, AppNotification item) {
    switch (item.kind) {
      case NotificationKind.newOrders:
        return AppStrings.trOf(
          context,
          'Review and accept to grow your business!',
        );
      case NotificationKind.storeVerified:
        return AppStrings.trOf(context, 'You can now accept orders.');
      case NotificationKind.lowStock:
        return AppStrings.trOf(
          context,
          'Restock soon to avoid going out of stock.',
        );
    }
  }

  /// Dispatches a tap using the selected notification's own order ids, or
  /// its status when no ids were attached. Both mark the entry as read.
  void _openNotification(BuildContext context, AppNotification item) {
    unawaited(NotificationStore.instance.markRead(item.readKey));
    switch (item.kind) {
      case NotificationKind.newOrders:
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            settings: const RouteSettings(name: AppRoutes.orders),
            builder: (_) => MyOrdersScreen(
              focusOrderIds: item.orderIds,
              focusStatus: OrderStatus.pending,
              initialFilter: OrderFilter.pending,
            ),
          ),
        );
      case NotificationKind.storeVerified:
        goToVerificationKyc(context);
      case NotificationKind.lowStock:
        goToProducts(context);
    }
  }
}

class _NotificationCard extends StatelessWidget {
  const _NotificationCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      color: const Color(0xFFE8F2E0),
      child: ListTile(
        onTap: onTap,
        leading: CircleAvatar(
          backgroundColor: const Color(0xFF0D3B20),
          child: Icon(icon, color: const Color(0xFFC6E96D)),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(subtitle, style: const TextStyle(fontSize: 12)),
        trailing: const Icon(Icons.chevron_right),
      ),
    );
  }
}
