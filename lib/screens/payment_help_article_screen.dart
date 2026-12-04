import 'package:flutter/material.dart';

import '../l10n/app_strings.dart';
import 'help_article_screen.dart';

/// Article "When will I get paid?" - Zeplin "Android Compact - 214".
class PayoutTimingHelpScreen extends StatelessWidget {
  const PayoutTimingHelpScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return HelpArticleScreen(
      header: AppStrings.trOf(context, 'Payments & wallet'),
      title: AppStrings.trOf(context, 'When will I get paid?'),
      intro: AppStrings.trOf(
        context,
        'Payouts are released after an order is delivered and the return '
            'window closes.',
      ),
      sections: <HelpArticleSection>[
        HelpArticleSection(
          title: AppStrings.trOf(context, 'Payout schedule'),
          body: AppStrings.trOf(
            context,
            'Delivered orders settle in 3 to 5 working days, excluding '
                'Sundays and bank holidays.',
          ),
        ),
        HelpArticleSection(
          title: AppStrings.trOf(context, 'Check your balance'),
          body: AppStrings.trOf(
            context,
            'Open Wallet & Transactions to see available and pending '
                'amounts.',
          ),
        ),
        HelpArticleSection(
          title: AppStrings.trOf(context, 'Payout on hold'),
          body: AppStrings.trOf(
            context,
            'A hold clears automatically once the order is completed or a '
                'dispute is resolved.',
          ),
        ),
      ],
    );
  }
}

/// Article "How do I withdraw money?" - Zeplin "Android Compact - 215".
class WithdrawMoneyHelpScreen extends StatelessWidget {
  const WithdrawMoneyHelpScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return HelpArticleScreen(
      header: AppStrings.trOf(context, 'Payments & wallet'),
      title: AppStrings.trOf(context, 'How do I withdraw money?'),
      intro: AppStrings.trOf(
        context,
        'Move your available balance to the bank account saved in your '
            'profile.',
      ),
      sections: <HelpArticleSection>[
        HelpArticleSection(
          title: AppStrings.trOf(context, 'Check the balance'),
          body: AppStrings.trOf(
            context,
            'Open Wallet & Transactions. Only the available balance can be '
                'withdrawn.',
          ),
        ),
        HelpArticleSection(
          title: AppStrings.trOf(context, 'Start a withdrawal'),
          body: AppStrings.trOf(
            context,
            'Tap Withdraw, enter the amount and choose your bank account.',
          ),
        ),
        HelpArticleSection(
          title: AppStrings.trOf(context, 'Confirm the transfer'),
          body: AppStrings.trOf(
            context,
            'Withdrawals usually reach your bank within 1 to 2 working '
                'days.',
          ),
        ),
      ],
    );
  }
}

/// Article "Why is my withdrawal pending?" - Zeplin "Android Compact - 216".
class WithdrawalPendingHelpScreen extends StatelessWidget {
  const WithdrawalPendingHelpScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return HelpArticleScreen(
      header: AppStrings.trOf(context, 'Payments & wallet'),
      title: AppStrings.trOf(context, 'Why is my withdrawal pending?'),
      intro: AppStrings.trOf(
        context,
        'A withdrawal can stay pending if your bank details are incomplete '
            'or the transfer is under review.',
      ),
      sections: <HelpArticleSection>[
        HelpArticleSection(
          title: AppStrings.trOf(context, 'Check your bank details'),
          body: AppStrings.trOf(
            context,
            'Open Bank Details and make sure the account number and IFSC '
                'are correct.',
          ),
        ),
        HelpArticleSection(
          title: AppStrings.trOf(context, 'Wait for the transfer'),
          body: AppStrings.trOf(
            context,
            'Bank transfers can take 1 to 2 working days after the request '
                'is approved.',
          ),
        ),
        HelpArticleSection(
          title: AppStrings.trOf(context, 'Still pending?'),
          body: AppStrings.trOf(
            context,
            'Contact support with the withdrawal date and amount so we can '
                'trace it.',
          ),
        ),
      ],
    );
  }
}
