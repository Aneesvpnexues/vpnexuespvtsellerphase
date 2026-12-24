import 'package:flutter/material.dart';

import '../l10n/app_strings.dart';
import 'help_article_screen.dart';

/// Article "How do I verify my account?" - Zeplin "Android Compact - 218".
class VerifyAccountHelpScreen extends StatelessWidget {
  const VerifyAccountHelpScreen({super.key});

  @override
  Widget build(BuildContext context) {
    String t(String s) => AppStrings.trOf(context, s);
    return HelpArticleScreen(
      header: t('Account & verification'),
      title: t('How do I verify my account?'),
      intro: t(
        'Verify your identity once to unlock payouts and build trust with '
        'buyers.',
      ),
      sections: <HelpArticleSection>[
        HelpArticleSection(
          title: t('Open Verification'),
          body: t(
            'Go to Profile, then tap Verification to start or continue your '
            'KYC.',
          ),
        ),
        HelpArticleSection(
          title: t('Upload your documents'),
          body: t(
            'Add a clear photo of your Aadhaar card and PAN card. Names '
            'must match your profile.',
          ),
        ),
        HelpArticleSection(
          title: t('Wait for review'),
          body: t('Verification is usually completed within 24 to 48 hours.'),
        ),
      ],
    );
  }
}

/// Article "Why was my verification rejected?" - Zeplin "Android Compact - 219".
class VerificationRejectedHelpScreen extends StatelessWidget {
  const VerificationRejectedHelpScreen({super.key});

  @override
  Widget build(BuildContext context) {
    String t(String s) => AppStrings.trOf(context, s);
    return HelpArticleScreen(
      header: t('Account & verification'),
      title: t('Why was my verification rejected?'),
      intro: t(
        'A rejection usually means a document is unclear, expired or does '
        'not match your details.',
      ),
      sections: <HelpArticleSection>[
        HelpArticleSection(
          title: t('Check the reason'),
          body: t('Open Verification to see which document needs attention.'),
        ),
        HelpArticleSection(
          title: t('Upload it again'),
          body: t(
            'Use a well-lit photo, keep all corners visible and avoid '
            'glare or blur.',
          ),
        ),
        HelpArticleSection(
          title: t('Still rejected?'),
          body: t(
            'Contact support with your registered phone number so we can '
            'review it.',
          ),
        ),
      ],
    );
  }
}

/// Article "How do I update my business details?" - Zeplin
/// "Android Compact - 220".
class UpdateBusinessDetailsHelpScreen extends StatelessWidget {
  const UpdateBusinessDetailsHelpScreen({super.key});

  @override
  Widget build(BuildContext context) {
    String t(String s) => AppStrings.trOf(context, s);
    return HelpArticleScreen(
      header: t('Account & verification'),
      title: t('How do I update my business details?'),
      intro: t(
        'Keep your business and farm details current so orders and payouts '
        'are not affected.',
      ),
      sections: <HelpArticleSection>[
        HelpArticleSection(
          title: t('Open Business & Farm'),
          body: t(
            'Go to Profile and tap Business & Farm to edit your details.',
          ),
        ),
        HelpArticleSection(
          title: t('Update the details'),
          body: t(
            'Change the business name, address or farm size and tap Save '
            'changes.',
          ),
        ),
        HelpArticleSection(
          title: t('Re-verification'),
          body: t(
            'Some changes need a fresh check. We will notify you if '
            'documents are required.',
          ),
        ),
      ],
    );
  }
}
