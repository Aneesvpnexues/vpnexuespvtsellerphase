import 'package:flutter/material.dart';

import '../l10n/app_strings.dart';
import 'account_help_article_screen.dart';
import 'help_topic_screen.dart';

/// Account & verification help topic - replica of Zeplin
/// "Android Compact - 217".
class AccountVerificationHelpScreen extends StatelessWidget {
  const AccountVerificationHelpScreen({super.key});

  @override
  Widget build(BuildContext context) {
    String t(String s) => AppStrings.trOf(context, s);
    final List<HelpTopicArticle> articles = <HelpTopicArticle>[
      HelpTopicArticle(
        title: t('How do I verify my account?'),
        subtitle: t('Complete KYC in a few steps'),
        page: const VerifyAccountHelpScreen(),
      ),
      HelpTopicArticle(
        title: t('Why was my verification rejected?'),
        subtitle: t('Fix document issues'),
        page: const VerificationRejectedHelpScreen(),
      ),
      HelpTopicArticle(
        title: t('How do I update my business details?'),
        subtitle: t('Keep your profile current'),
        page: const UpdateBusinessDetailsHelpScreen(),
      ),
    ];

    return HelpTopicScreen(
      header: t('Account & verification'),
      heroTitle: t('Account help'),
      heroSubtitle: t('KYC, documents and business details.'),
      icon: 'assets/help/tile_account.png',
      articles: articles,
    );
  }
}
