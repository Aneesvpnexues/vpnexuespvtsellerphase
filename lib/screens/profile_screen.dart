import 'package:flutter/material.dart';

import '../data/order_filter.dart';
import '../data/order_store.dart';
import '../data/review_store.dart';
import '../data/seller_profile_store.dart';
import '../l10n/app_strings.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../widgets/app_navigation.dart';
import '../widgets/profile_shell.dart';
import 'bank_details_screen.dart';
import 'business_farm_screen.dart';
import 'personal_details_screen.dart';
import 'profile_app.dart';
import 'review_ratings_page.dart';
import 'verification_kyc_screen.dart';

/// "Profile / Account" — replica of Zeplin "Android Compact - 151"
/// (project 6a8d49709e27bd8b35213d35, screen 6ad1af89ff6549074e8e516b).
///
/// Owns the Account/Business/App tab state so [ProfileShell] stays mounted
/// while only the list-card section slides between tabs. [ProfileBusinessScreen]
/// and [ProfileAppScreen] are entry points into tab 1 and tab 2 of this page.
/// Personal Details opens [PersonalDetailsScreen], Business & Farm opens
/// [BusinessFarmScreen], Verification (KYC) opens [VerificationKycScreen] and
/// Bank Details opens [BankDetailsScreen].
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, this.initialTab = 0});

  /// 0 = Account, 1 = Business, 2 = App.
  final int initialTab;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  /// The Account card is the tallest section; keeping a fixed pager height
  /// prevents the page below the tabs from jumping size during the slide.
  /// Slightly generous so Tamil/Hindi labels can wrap to two lines.
  static const double _sectionHeight = 330;
  static const double _sectionWidth = 378;

  late final PageController _pageController;

  int _selectedTab = 0;

  @override
  void initState() {
    super.initState();
    _selectedTab = widget.initialTab;
    _pageController = PageController(initialPage: _selectedTab);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _switchTab(int tab) {
    if (tab == _selectedTab) return;
    setState(() => _selectedTab = tab);
    _pageController.animateToPage(
      tab,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  void _onPageChanged(int page) {
    if (_selectedTab != page) setState(() => _selectedTab = page);
  }

  @override
  Widget build(BuildContext context) {
    return ProfileShell(
      selectedTab: _selectedTab,
      onAccountTab: () => _switchTab(0),
      onBusinessTab: () => _switchTab(1),
      onAppTab: () => _switchTab(2),
      onPersonalDetails: () => Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const PersonalDetailsScreen())),
      listCard: SizedBox(
        width: _sectionWidth,
        height: _sectionHeight,
        child: PageView.builder(
          controller: _pageController,
          onPageChanged: _onPageChanged,
          itemCount: 3,
          physics: const BouncingScrollPhysics(),
          itemBuilder: (context, index) => SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            child: Align(
              alignment: Alignment.topLeft,
              child: _sectionFor(context, index),
            ),
          ),
        ),
      ),
    );
  }

  Widget _sectionFor(BuildContext context, int tab) {
    switch (tab) {
      case 0:
        return ProfileListCard(
          rows: [
            ProfileListRow(
              icon: Icons.person_outline,
              title: AppStrings.trOf(context, 'Personal Details'),
              subtitle: AppStrings.trOf(context, 'Name, phone, email'),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const PersonalDetailsScreen(),
                ),
              ),
            ),
            ProfileListRow(
              icon: Icons.eco_outlined,
              title: AppStrings.trOf(context, 'Business & Farm'),
              subtitle: AppStrings.trOf(
                context,
                'Farm details, location, pickup & delivery',
              ),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const BusinessFarmScreen()),
              ),
            ),
            ProfileListRow(
              icon: Icons.verified_user_outlined,
              title: AppStrings.trOf(context, 'Verification (KYC)'),
              subtitle: AppStrings.trOf(
                context,
                SellerProfileStore.instance.countryCode == 'LK'
                    ? 'NIC, TIN, farm proof'
                    : 'Aadhaar, PAN, farm proof',
              ),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const VerificationKycScreen(),
                ),
              ),
            ),
            ProfileListRow(
              icon: Icons.account_balance_outlined,
              title: AppStrings.trOf(context, 'Bank Details'),
              subtitle: _bankSubtitle(context),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const BankDetailsScreen()),
              ),
            ),
          ],
        );
      case 1:
        final ReviewStore reviews = ReviewStore.instance;
        return ProfileListCard(
          rows: [
            ProfileListRow(
              icon: Icons.account_balance_wallet_outlined,
              title: AppStrings.trOf(context, 'Wallet & Transactions'),
              subtitle: AppStrings.trOf(context, 'Balance, withdrawals'),
              onTap: () => goToWallet(context),
            ),
            ProfileListRow(
              icon: Icons.check_circle_outline,
              title: AppStrings.trOf(context, 'Completed Orders'),
              subtitle: AppStrings.trOf(
                context,
                '${OrderStore.instance.dashboardCounts.complete} '
                '${OrderStore.instance.dashboardCounts.complete == 1 ? 'order completed' : 'orders completed'}',
              ),
              onTap: () => goToOrders(context, initialFilter: OrderFilter.completed),
            ),
            ProfileListRow(
              icon: Icons.star_outline,
              title: AppStrings.trOf(context, 'Reviews & Ratings'),
              subtitle: AppStrings.trOf(
                context,
                '${reviews.reviewCount} '
                '${reviews.reviewCount == 1 ? 'review' : 'Reviews'}',
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    reviews.averageRating.toStringAsFixed(1),
                    style: AppTextStyles.listTitle,
                  ),
                  const SizedBox(width: 2),
                  const Icon(Icons.star, size: 12, color: AppColors.ratingStar),
                ],
              ),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const ReviewRatingsPage()),
              ),
            ),
          ],
        );
      default:
        return const ProfileAppListCard();
    }
  }

  /// "Bank •••• 1234" for the active account, or a neutral label when the
  /// seller has not saved one yet — the old hardcoded 'SBI •••• 3421' made
  /// every seller look like they had an SBI account in the database.
  String _bankSubtitle(BuildContext context) {
    final Map<String, dynamic>? account =
        SellerProfileStore.instance.activeBankAccount;
    final String bank = (account?['bank_name'] ?? '').toString().trim();
    if (bank.isEmpty) {
      return AppStrings.trOf(context, 'No bank account yet');
    }
    final String number = (account?['account_number'] ?? '')
        .toString()
        .replaceAll(' ', '');
    if (number.length < 4) return bank;
    return '$bank •••• ${number.substring(number.length - 4)}';
  }
}
