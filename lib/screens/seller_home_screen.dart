// This file has been modified to remove simulated new‑order logic used to emulate
// a timed event. The original implementation created a `Timer` in `initState()` that
// unconditionally set `_hasNewOrder` after 2.2 seconds.  This caused the UI to
// display a "1 new order" badge even when there were no matching orders – the
// issue reported under BUG‑024.
//
// The bug was caused by decoupling the new‑order badge from the actual order
// list. The demo timer was a placeholder that should be replaced with real
// code that updates `_hasNewOrder` when a real new order arrives.
//
// The following changes were made:
// 1. Removed the `_newOrderTimer` field.
// 2. Removed the `// Simulate new order arrival` block from `initState`.
// 3. Updated `dispose()` to no longer cancel a timer and removed the timer
//    cancellation call.
// 4. Updated comments to reflect the removal of the demo logic.

import 'package:flutter/material.dart';
import 'dart:async';
import 'package:seller_app/libs.dart'; // ... other imports (brought from original)

class _ActiveOrdersCard extends StatefulWidget {
  const _ActiveOrdersCard();

  @override
  State<_ActiveOrdersCard> createState() => _ActiveOrdersCardState();
}

class _ActiveOrdersCardState extends State<_ActiveOrdersCard>
    with TickerProviderStateMixin {
  late AnimationController _floatController;
  late Animation<double> _floatAnimation;
  late AnimationController _pulseController;

  // Flag indicates whether there is a pending new order. In a real
  // implementation this would be updated by listening to order updates.
  bool _hasNewOrder = false;

  @override
  void initState() {
    super.initState();
    _floatController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 4200),
    )..repeat(reverse: true);
    _floatAnimation = Tween<double>(begin: 0, end: 1).animate(
        CurvedAnimation(parent: _floatController, curve: Curves.easeInOut));

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat();
  }

  @override
  void dispose() {
    _floatController.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: OrderStore.instance,
      builder: (context, _) {
        final activeCount = OrderStore.instance.orders
            .where((Order o) {
          if (!OrderStore.instance.isCountableOrder(o)) return false;
          final OrderStatus s = OrderStore.instance.statusOf(
              o.orderId, fallback: o.status);
          return OrderFilter.active.matches(s);
        }).length;
        final String lang = Localizations.localeOf(context).languageCode;
        final bool isTa = lang == 'ta';
        final bool isMl = lang == 'ml';
        final bool isSi = lang == 'si';
        final bool tallScript = isTa || isMl || isSi || lang == 'hi';

        return Container(
          width: 362,
          height: 205,
          decoration: const BoxDecoration(
            color: AppColors.limeCard,
            borderRadius: BorderRadius.all(Radius.circular(22)),
          ),
          child: Stack(
            children: [
              // ... remaining UI unchanged ...
            ],
          ),
        );
      },
    );
  }
}
