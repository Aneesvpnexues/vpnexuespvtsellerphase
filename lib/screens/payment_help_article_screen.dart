import 'package:flutter/material.dart';

import '../l10n/app_strings.dart';
import 'help_article_screen.dart';

/// Article "When will I get paid?" - Zeplin "Android Compact - 214".
class PayoutTimingHelpScreen extends StatelessWidget {
  const PayoutTimingHelpScreen({super.key});

  @override
  Widget build(BuildContext context) {
    String t(String s) => AppStrings.trOf(context, s);
    return HelpArticleScreen(
      header: t('Payments & wallet'),
      title: t('When will I get paid?'),
      intro: t(
        'Payouts are released after an order is delivered and the return '
        'window closes.',
      ),
      sections: <HelpArticleSection>[
        HelpArticleSection(
          title: t('Payout schedule'),
          body: t(
            'Delivered orders settle in 3 to 5 working days, excluding '
            'Sundays and bank holidays.',
          ),
        ),
        HelpArticleSection(
          title: t('Check your balance'),
          body: t(
            'Open Wallet & Transactions to see available and pending '
            'amounts.',
          ),
        ),
        HelpArticleSection(
          title: t('Payout on hold'),
          body: t(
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
    String t(String s) => AppStrings.trOf(context, s);
    return HelpArticleScreen(
      header: t('Payments & wallet'),
      title: t('How do I withdraw money?'),
      intro: t(
        'Move your available balance to the bank account saved in your '
        'profile.',
      ),
      sections: <HelpArticleSection>[
        HelpArticleSection(
          title: t('Check the balance'),
          body: t(
            'Open Wallet & Transactions. Only the available balance can be '
            'withdrawn.',
          ),
        ),
        HelpArticleSection(
          title: t('Start a withdrawal'),
          body: t(
            'Tap Withdraw, enter the amount and choose your bank account.',
          ),
        ),
        HelpArticleSection(
          title: t('Confirm the transfer'),
          body: t(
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
    String t(String s) => AppStrings.trOf(context, s);
    return HelpArticleScreen(
      header: t('Payments & wallet'),
      title: t('Why is my withdrawal pending?'),
      intro: t(
        'A withdrawal can stay pending if your bank details are incomplete '
        'or the transfer is under review.',
      ),
      sections: <HelpArticleSection>[
        HelpArticleSection(
          title: t('Check your bank details'),
          body: t(
            'Open Bank Details and make sure the account number and IFSC '
            'are correct.',
          ),
        ),
        HelpArticleSection(
          title: t('Wait for the transfer'),
          body: t(
            'Bank transfers can take 1 to 2 working days after the request '
            'is approved.',
          ),
        ),
        HelpArticleSection(
          title: t('Still pending?'),
          body: t(
            'Contact support with the withdrawal date and amount so we can '
            'trace it.',
          ),
        ),
      ],
    );
  }
}
