import 'package:flutter/material.dart';

import '../l10n/app_strings.dart';
import 'help_article_screen.dart';

/// Article "How do I verify my account?" - Zeplin "Android Compact - 218".
class VerifyAccountHelpScreen extends StatelessWidget {
  const VerifyAccountHelpScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return HelpArticleScreen(
      header: AppStrings.trOf(context, 'Account & verification'),
      title: AppStrings.trOf(context, 'How do I verify my account?'),
      intro: AppStrings.trOf(
        context,
        'Verify your identity once to unlock payouts and build trust with '
            'buyers.',
      ),
      sections: <HelpArticleSection>[
        HelpArticleSection(
          title: AppStrings.trOf(context, 'Open Verification'),
          body: AppStrings.trOf(
            context,
            'Go to Profile, then tap Verification to start or continue your '
                'KYC.',
          ),
        ),
        HelpArticleSection(
          title: AppStrings.trOf(context, 'Upload your documents'),
          body: AppStrings.trOf(
            context,
            'Add a clear photo of your Aadhaar card and PAN card. Names '
                'must match your profile.',
          ),
        ),
        HelpArticleSection(
          title: AppStrings.trOf(context, 'Wait for review'),
          body: AppStrings.trOf(
            context,
            'Verification is usually completed within 24 to 48 hours.',
          ),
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
    return HelpArticleScreen(
      header: AppStrings.trOf(context, 'Account & verification'),
      title: AppStrings.trOf(context, 'Why was my verification rejected?'),
      intro: AppStrings.trOf(
        context,
        'A rejection usually means a document is unclear, expired or does '
            'not match your details.',
      ),
      sections: <HelpArticleSection>[
        HelpArticleSection(
          title: AppStrings.trOf(context, 'Check the reason'),
          body: AppStrings.trOf(
            context,
            'Open Verification to see which document needs attention.',
          ),
        ),
        HelpArticleSection(
          title: AppStrings.trOf(context, 'Upload it again'),
          body: AppStrings.trOf(
            context,
            'Use a well-lit photo, keep all corners visible and avoid '
                'glare or blur.',
          ),
        ),
        HelpArticleSection(
          title: AppStrings.trOf(context, 'Still rejected?'),
          body: AppStrings.trOf(
            context,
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
    return HelpArticleScreen(
      header: AppStrings.trOf(context, 'Account & verification'),
      title: AppStrings.trOf(context, 'How do I update my business details?'),
      intro: AppStrings.trOf(
        context,
        'Keep your business and farm details current so orders and payouts '
            'are not affected.',
      ),
      sections: <HelpArticleSection>[
        HelpArticleSection(
          title: AppStrings.trOf(context, 'Open Business & Farm'),
          body: AppStrings.trOf(
            context,
            'Go to Profile and tap Business & Farm to edit your details.',
          ),
        ),
        HelpArticleSection(
          title: AppStrings.trOf(context, 'Update the details'),
          body: AppStrings.trOf(
            context,
            'Change the business name, address or farm size and tap Save '
                'changes.',
          ),
        ),
        HelpArticleSection(
          title: AppStrings.trOf(context, 'Re-verification'),
          body: AppStrings.trOf(
            context,
            'Some changes need a fresh check. We will notify you if '
                'documents are required.',
          ),
        ),
      ],
    );
  }
}
