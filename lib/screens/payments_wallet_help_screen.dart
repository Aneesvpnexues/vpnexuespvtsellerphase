import 'package:flutter/material.dart';

import '../l10n/app_strings.dart';
import 'help_topic_screen.dart';
import 'payment_help_article_screen.dart';

/// Payments & wallet help topic - replica of Zeplin "Android Compact - 213".
class PaymentsWalletHelpScreen extends StatelessWidget {
  const PaymentsWalletHelpScreen({super.key});

  @override
  Widget build(BuildContext context) {
    String t(String s) => AppStrings.trOf(context, s);
    final List<HelpTopicArticle> articles = <HelpTopicArticle>[
      HelpTopicArticle(
        title: t('When will I get paid?'),
        subtitle: t('Payout timing and holds'),
        page: const PayoutTimingHelpScreen(),
      ),
      HelpTopicArticle(
        title: t('How do I withdraw money?'),
        subtitle: t('Move earnings to your bank'),
        page: const WithdrawMoneyHelpScreen(),
      ),
      HelpTopicArticle(
        title: t('Why is my withdrawal pending?'),
        subtitle: t('Fix payout delays'),
        page: const WithdrawalPendingHelpScreen(),
      ),
    ];

    return HelpTopicScreen(
      header: t('Payments & wallet'),
      heroTitle: t('Payment help'),
      heroSubtitle: t('Earnings, payouts and withdrawals.'),
      icon: 'assets/help/tile_payments.png',
      articles: articles,
    );
  }
}
