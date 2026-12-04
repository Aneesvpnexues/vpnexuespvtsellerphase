import 'package:flutter/material.dart';

import '../l10n/app_strings.dart';
import 'help_topic_screen.dart';
import 'payment_help_article_screen.dart';

/// Payments & wallet help topic - replica of Zeplin "Android Compact - 213".
class PaymentsWalletHelpScreen extends StatelessWidget {
  const PaymentsWalletHelpScreen({super.key});

  static const List<HelpTopicArticle> _articles = <HelpTopicArticle>[
    HelpTopicArticle(
      title: 'When will I get paid?',
      subtitle: 'Payout timing and holds',
      page: PayoutTimingHelpScreen(),
    ),
    HelpTopicArticle(
      title: 'How do I withdraw money?',
      subtitle: 'Move earnings to your bank',
      page: WithdrawMoneyHelpScreen(),
    ),
    HelpTopicArticle(
      title: 'Why is my withdrawal pending?',
      subtitle: 'Fix payout delays',
      page: WithdrawalPendingHelpScreen(),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return HelpTopicScreen(
      header: AppStrings.trOf(context, 'Payments & wallet'),
      heroTitle: AppStrings.trOf(context, 'Payment help'),
      heroSubtitle: AppStrings.trOf(
        context,
        'Earnings, payouts and withdrawals.',
      ),
      icon: 'assets/help/tile_payments.png',
      articles: <HelpTopicArticle>[
        for (final HelpTopicArticle article in _articles)
          HelpTopicArticle(
            title: AppStrings.trOf(context, article.title),
            subtitle: AppStrings.trOf(context, article.subtitle),
            page: article.page,
          ),
      ],
    );
  }
}
