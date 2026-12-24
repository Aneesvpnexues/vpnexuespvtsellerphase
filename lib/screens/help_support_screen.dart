import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/app_strings.dart';
import '../theme/app_colors.dart';
import '../widgets/help_widgets.dart';
import '../widgets/hover_press.dart';
import '../widgets/page_header.dart';
import 'account_help_article_screen.dart';
import 'account_verification_help_screen.dart';
import 'orders_delivery_help_screen.dart';
import 'payment_help_article_screen.dart';
import 'payments_wallet_help_screen.dart';
import 'product_help_article_screen.dart';
import 'products_stock_help_screen.dart';
import 'report_problem_screen.dart';
import 'ticket_details_screen.dart';

import '../widgets/app_notice.dart';

/// Help & Support home screen.
///
/// Tabs: 0 = Topics, 1 = Questions, 2 = Tickets. The hero search field
/// filters all three lists in place.
class HelpSupportScreen extends StatefulWidget {
  const HelpSupportScreen({super.key});

  @override
  State<HelpSupportScreen> createState() => _HelpSupportScreenState();
}

class _HelpEntry {
  const _HelpEntry({
    required this.title,
    this.subtitle,
    this.icon,
    this.page,
    this.titleStyle,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Widget? page;
  final TextStyle? titleStyle;
}

class _HelpSupportScreenState extends State<HelpSupportScreen> {
  /// 0 = Topics, 1 = Questions, 2 = Tickets.
  int _tab = 0;

  late final TextEditingController _search;

  /// Support contact used by the hero's Call Us / WhatsApp buttons.
  static const String _phone = '+917810077636';

  static const Color _tabTrackBg = Color(0xFFE6F1DF);
  static const Color _tabSelectedText = Color(0xFF144225);
  static const Color _tabIdleText = Color(0xFF283E30);

  static const TextStyle _questionTitle = TextStyle(
    fontFamily: 'Inter',
    fontSize: 13,
    fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
  );

  static const TextStyle _tabSelected = TextStyle(
    fontFamily: 'Inter',
    fontSize: 13,
    fontWeight: FontWeight.w700,
    color: _tabSelectedText,
  );

  static const TextStyle _tabIdle = TextStyle(
    fontFamily: 'Inter',
    fontSize: 13,
    fontWeight: FontWeight.w500,
    color: _tabIdleText,
  );

  @override
  void initState() {
    super.initState();
    _search = TextEditingController();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  String _tr(String key) => AppStrings.trOf(context, key);

  void _selectTab(int tab) {
    if (_tab == tab) return;
    setState(() => _tab = tab);
  }

  void _open(_HelpEntry entry) {
    final Widget? page = entry.page;
    if (page == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => page),
    );
  }

  Future<void> _launch(String url) async {
    try {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {
      if (mounted) {
        AppNotice.show(context, _tr('Could not open this right now.'));
      }
    }
  }

  void _callSupport() => _launch('tel:$_phone');

  void _whatsappSupport() => _launch('https://wa.me/${_phone.substring(1)}');

  void _openReportProblem() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const ReportProblemScreen(),
      ),
    );
  }

  // ---------------------------------------------------------------- lists

  List<_HelpEntry> _topics() => <_HelpEntry>[
        _HelpEntry(
          title: _tr('Orders & Delivery'),
          subtitle: _tr('Track orders, delivery status'),
          icon: Icons.inventory_2_outlined,
          page: const OrdersDeliveryHelpScreen(),
        ),
        _HelpEntry(
          title: _tr('Products & Stock'),
          subtitle: _tr('Stock updates, product info'),
          icon: Icons.add_shopping_cart_outlined,
          page: const ProductsStockHelpScreen(),
        ),
        _HelpEntry(
          title: _tr('Payments & Wallet'),
          subtitle: _tr('Payments, refunds, wallet'),
          icon: Icons.account_balance_wallet_outlined,
          page: const PaymentsWalletHelpScreen(),
        ),
        _HelpEntry(
          title: _tr('Account & Verification'),
          subtitle: _tr('KYC, account issues'),
          icon: Icons.verified_user_outlined,
          page: const AccountVerificationHelpScreen(),
        ),
        _HelpEntry(
          title: _tr('Report a Problem'),
          subtitle: _tr('Tell us what went wrong'),
          icon: Icons.outlined_flag,
          page: const ReportProblemScreen(),
        ),
      ];

  List<_HelpEntry> _questions() => <_HelpEntry>[
        _HelpEntry(
          title: _tr('When will i get my money?'),
          page: const PayoutTimingHelpScreen(),
          titleStyle: _questionTitle,
        ),
        _HelpEntry(
          title: _tr('How do i update my stock?'),
          page: const UpdateStockHelpScreen(),
          titleStyle: _questionTitle,
        ),
        _HelpEntry(
          title: _tr('How do i accept a new order?'),
          page: const OrdersDeliveryHelpScreen(),
          titleStyle: _questionTitle,
        ),
        _HelpEntry(
          title: _tr('How do i get verified?'),
          page: const VerifyAccountHelpScreen(),
          titleStyle: _questionTitle,
        ),
      ];

  List<_HelpEntry> _tickets() => <_HelpEntry>[
        _HelpEntry(
          title: _tr('Payout delayed'),
          subtitle: _tr('#HS-2026, 3Mar'),
          icon: Icons.receipt_long_outlined,
          page: TicketDetailsScreen(
            title: _tr('Payout delayed'),
            subtitle: _tr('#HS-2026, 3Mar'),
          ),
        ),
      ];

  // --------------------------------------------------------------- search

  List<_HelpEntry> _results(String query) {
    final String q = query.trim().toLowerCase();
    if (q.isEmpty) return const <_HelpEntry>[];
    return <_HelpEntry>[
      ..._topics(),
      ..._questions(),
      ..._tickets(),
    ].where((_HelpEntry e) {
      final String title = e.title.toLowerCase();
      final String subtitle = e.subtitle?.toLowerCase() ?? '';
      return title.contains(q) || subtitle.contains(q);
    }).toList();
  }

  void _showAllTopicsSheet() {
    final List<_HelpEntry> allItems = <_HelpEntry>[
      ..._topics(),
      ..._questions(),
    ];
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (BuildContext sheetContext) {
        return SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.72,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 12, 8),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          _tr('All Help Topics & FAQs'),
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF121212),
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        icon: const Icon(Icons.close_rounded, size: 20),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: AppColors.listDivider),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemCount: allItems.length,
                    separatorBuilder: (_, _) => const Divider(
                      height: 1,
                      indent: 20,
                      endIndent: 20,
                      color: Color(0xFFF0F1EE),
                    ),
                    itemBuilder: (_, int index) {
                      final _HelpEntry item = allItems[index];
                      return _TopicRow(
                        entry: item,
                        onTap: item.page == null
                            ? null
                            : () {
                                Navigator.of(sheetContext).pop();
                                _open(item);
                              },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _entryCard(
    List<_HelpEntry> entries, {
    bool showTopicsHeader = false,
  }) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.all(Radius.circular(22)),
        border: Border.all(color: const Color(0x0D000000)),
        boxShadow: helpCardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (showTopicsHeader)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 14, 6),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      _tr('Browse Topics'),
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF121212),
                      ),
                    ),
                  ),
                  InkWell(
                    key: const Key('help-view-all'),
                    onTap: _showAllTopicsSheet,
                    borderRadius: const BorderRadius.all(Radius.circular(8)),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            _tr('View All'),
                            style: const TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF194B2B),
                            ),
                          ),
                          const SizedBox(width: 2),
                          const Icon(
                            Icons.chevron_right_rounded,
                            size: 16,
                            color: Color(0xFF194B2B),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Padding(
            padding: EdgeInsets.only(
              top: showTopicsHeader ? 2 : 8,
              bottom: 8,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (int i = 0; i < entries.length; i++) ...<Widget>[
                  if (i > 0)
                    const Divider(
                      height: 1,
                      thickness: 1,
                      indent: 18,
                      endIndent: 18,
                      color: Color(0xFFF0F1EE),
                    ),
                  _TopicRow(
                    entry: entries[i],
                    onTap: entries[i].page == null
                        ? null
                        : () => _open(entries[i]),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyResults() {
    return HelpCard(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            _tr('No results found'),
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: Colors.black,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _tr('Try another word, or tell us what went wrong.'),
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 12,
              fontWeight: FontWeight.w400,
              color: Color(0xB3000000),
            ),
          ),
          const SizedBox(height: 16),
          Material(
            color: AppColors.limeCard,
            borderRadius: const BorderRadius.all(Radius.circular(15)),
            child: InkWell(
              key: const Key('help-empty-report'),
              onTap: _openReportProblem,
              borderRadius: const BorderRadius.all(Radius.circular(15)),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 11,
                ),
                child: Text(
                  _tr('Report a Problem'),
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0D3B20),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final String query = _search.text;
    final bool searching = query.trim().isNotEmpty;
    final List<_HelpEntry> results = _results(query);

    return Scaffold(
      backgroundColor: AppColors.homeBg,
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: <Widget>[
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              sliver: SliverList(
                delegate: SliverChildListDelegate(<Widget>[
                  _TopHeader(title: _tr('Help & Support')),
                  const SizedBox(height: 18),
                  _buildHero(),
                  const SizedBox(height: 18),
                  _buildTabs(),
                  const SizedBox(height: 16),
                  if (searching) ...<Widget>[
                    if (results.isEmpty)
                      _emptyResults()
                    else ...<Widget>[
                      HelpSectionLabel(_tr('Results')),
                      const SizedBox(height: 8),
                      _entryCard(results),
                    ],
                  ] else
                    _entryCard(
                      switch (_tab) {
                        0 => _topics(),
                        1 => _questions(),
                        _ => _tickets(),
                      },
                      showTopicsHeader: _tab == 0,
                    ),
                  const SizedBox(height: 16),
                  _RaiseTicketBanner(
                    title: _tr('Need more help?'),
                    subtitle: _tr(
                      'Raise a support ticket and we\'ll get back to you soon.',
                    ),
                    ctaLabel: _tr('Raise a Ticket'),
                    onTap: _openReportProblem,
                  ),
                  const SizedBox(height: 8),
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHero() {
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        borderRadius: BorderRadius.all(Radius.circular(24)),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            Color(0xFF285F3C),
            Color(0xFF154527),
            Color(0xFF0E341D),
          ],
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Color(0x1C000000),
            offset: Offset(0, 10),
            blurRadius: 24,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.all(Radius.circular(24)),
        child: Stack(
          children: <Widget>[
            Positioned.fill(
              child: CustomPaint(
                painter: const _HeroDecorPainter(),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          _tr('Help center'),
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFFD7E4DA),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      _OnlineBadge(label: _tr('Support Online')),
                    ],
                  ),
                  const SizedBox(height: 8),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      _tr('How can we help?'),
                      maxLines: 1,
                      softWrap: false,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.2,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _tr('Search answers or get in touch\nwith our support team.'),
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 13,
                      height: 1.38,
                      fontWeight: FontWeight.w400,
                      color: Color(0xFFE3EDE5),
                    ),
                  ),
                  const SizedBox(height: 16),
                  _SearchField(
                    controller: _search,
                    hintText: _tr('Search for help...'),
                    onChanged: (_) => setState(() {}),
                    onClear: () {
                      _search.clear();
                      setState(() {});
                    },
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: _HeroContactButton(
                          title: _tr('Call Us'),
                          subtitle: _tr('Mon – Sat, 9AM – 6PM'),
                          primary: true,
                          icon: const Icon(
                            Icons.phone_in_talk_outlined,
                            size: 16,
                            color: Color(0xFF0D391E),
                          ),
                          onTap: _callSupport,
                        ),
                      ),
                      Container(
                        width: 1,
                        height: 34,
                        margin: const EdgeInsets.symmetric(horizontal: 10),
                        color: const Color(0x38FFFFFF),
                      ),
                      Expanded(
                        child: _HeroContactButton(
                          title: _tr('WhatsApp'),
                          subtitle: _tr('Quick Support'),
                          primary: false,
                          icon: const _WhatsAppIcon(
                            size: 17,
                            color: Colors.white,
                          ),
                          onTap: _whatsappSupport,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTabs() {
    return Container(
      width: double.infinity,
      height: 48,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: _tabTrackBg,
        borderRadius: const BorderRadius.all(Radius.circular(24)),
        border: Border.all(color: const Color(0x10000000)),
      ),
      child: Row(
        children: <Widget>[
          _tabButton(0, 'help-tab-topics', _tr('Topics')),
          if (_tab == 2) const _TabDivider(),
          _tabButton(1, 'help-tab-questions', _tr('Questions')),
          if (_tab == 0) const _TabDivider(),
          _tabButton(2, 'help-tab-tickets', _tr('Tickets')),
        ],
      ),
    );
  }

  Widget _tabButton(int index, String key, String label) {
    final bool selected = _tab == index;
    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: Key(key),
          onTap: () => _selectTab(index),
          borderRadius: const BorderRadius.all(Radius.circular(20)),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? Colors.white : Colors.transparent,
              borderRadius: const BorderRadius.all(Radius.circular(20)),
              boxShadow: selected
                  ? const <BoxShadow>[
                      BoxShadow(
                        color: Color(0x14000000),
                        offset: Offset(0, 2),
                        blurRadius: 8,
                      ),
                    ]
                  : null,
            ),
            child: Text(
              label,
              style: selected ? _tabSelected : _tabIdle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Top header
// ---------------------------------------------------------------------------

class _TopHeader extends StatelessWidget {
  const _TopHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Semantics(
          button: true,
          label: 'Back',
          child: GestureDetector(
            key: PageHeader.backKey,
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.of(context).maybePop(),
            child: HoverPress.icon(
              child: Container(
                width: BackCircleButton.size,
                height: BackCircleButton.size,
                decoration: const BoxDecoration(
                  color: AppColors.surface,
                  shape: BoxShape.circle,
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: Color(0x33000000),
                      blurRadius: 2,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.arrow_back,
                  size: 19,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Hero parts
// ---------------------------------------------------------------------------

class _OnlineBadge extends StatelessWidget {
  const _OnlineBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xFF215535),
        borderRadius: const BorderRadius.all(Radius.circular(20)),
        border: Border.all(color: const Color(0x668CC28E)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 8,
            height: 8,
            decoration: const BoxDecoration(
              color: Color(0xFFCDE972),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Color(0xFFF2F7F3),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroDecorPainter extends CustomPainter {
  const _HeroDecorPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final Paint glowPaint = Paint()
      ..shader = const RadialGradient(
        center: Alignment(0.75, -0.55),
        radius: 0.9,
        colors: <Color>[
          Color(0x454BA165),
          Color(0x183CA35A),
          Color(0x003CA35A),
        ],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, glowPaint);

    final Path arcPath = Path()
      ..moveTo(size.width * 0.56, size.height * 0.52)
      ..quadraticBezierTo(
        size.width * 0.78,
        size.height * 0.42,
        size.width * 1.05,
        size.height * 0.44,
      )
      ..lineTo(size.width * 1.05, size.height * 0.58)
      ..quadraticBezierTo(
        size.width * 0.80,
        size.height * 0.50,
        size.width * 0.56,
        size.height * 0.52,
      )
      ..close();

    final Paint arcPaint = Paint()
      ..color = const Color(0x3D62B36C)
      ..style = PaintingStyle.fill;
    canvas.drawPath(arcPath, arcPaint);
  }

  @override
  bool shouldRepaint(_HeroDecorPainter oldDelegate) => false;
}

class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.hintText,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final String hintText;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  static const TextStyle _textStyle = TextStyle(
    fontFamily: 'Inter',
    fontSize: 13,
    fontWeight: FontWeight.w400,
    color: Colors.white,
  );

  static const TextStyle _hintStyle = TextStyle(
    fontFamily: 'Inter',
    fontSize: 12,
    fontWeight: FontWeight.w400,
    color: Color(0xFFDCE7DF),
  );

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: const Color(0x47FFFFFF),
        borderRadius: const BorderRadius.all(Radius.circular(24)),
        border: Border.all(color: const Color(0x3DFFFFFF)),
      ),
      child: Row(
        children: <Widget>[
          const Icon(
            Icons.search_rounded,
            size: 20,
            color: Color(0xFFD8E4DB),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              key: const Key('help-search-field'),
              controller: controller,
              onChanged: onChanged,
              textInputAction: TextInputAction.search,
              cursorColor: const Color(0xFFCDE972),
              style: _textStyle,
              decoration: InputDecoration.collapsed(
                hintText: hintText,
                hintStyle: _hintStyle,
              ),
            ),
          ),
          if (controller.text.isNotEmpty)
            Semantics(
              button: true,
              label: 'Clear search',
              child: GestureDetector(
                key: const Key('help-search-clear'),
                behavior: HitTestBehavior.opaque,
                onTap: onClear,
                child: const Padding(
                  padding: EdgeInsets.only(left: 8),
                  child: Icon(Icons.close, size: 16, color: Colors.white70),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _HeroContactButton extends StatelessWidget {
  const _HeroContactButton({
    required this.title,
    required this.subtitle,
    required this.primary,
    required this.icon,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool primary;
  final Widget icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: primary ? const Color(0xFFCDE972) : const Color(0xFF215535),
      borderRadius: const BorderRadius.all(Radius.circular(16)),
      child: InkWell(
        onTap: onTap,
        borderRadius: const BorderRadius.all(Radius.circular(16)),
        child: Container(
          height: 58,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            borderRadius: const BorderRadius.all(Radius.circular(16)),
            border: primary
                ? null
                : Border.all(color: const Color(0x5584B88E)),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    icon,
                    const SizedBox(width: 6),
                    Text(
                      title,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: primary
                            ? const Color(0xFF0D391E)
                            : Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  subtitle,
                  maxLines: 1,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 12,
                    fontWeight: primary ? FontWeight.w500 : FontWeight.w400,
                    color: primary
                        ? const Color(0xFF1B4A2B)
                        : const Color(0xFFD5E4D9),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TabDivider extends StatelessWidget {
  const _TabDivider();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 18,
      color: const Color(0x22000000),
    );
  }
}

// ---------------------------------------------------------------------------
// Topic / Question / Ticket row
// ---------------------------------------------------------------------------

class _TopicRow extends StatelessWidget {
  const _TopicRow({
    required this.entry,
    this.onTap,
  });

  final _HelpEntry entry;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final Widget content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          if (entry.icon != null) ...<Widget>[
            Container(
              width: 42,
              height: 42,
              decoration: const BoxDecoration(
                color: Color(0xFFEAF4E3),
                borderRadius: BorderRadius.all(Radius.circular(12)),
              ),
              child: Icon(
                entry.icon,
                size: 20,
                color: const Color(0xFF1F5A33),
              ),
            ),
            const SizedBox(width: 14),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  entry.title,
                  style: entry.titleStyle ??
                      const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (entry.subtitle != null) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    entry.subtitle!,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 12,
                      fontWeight: FontWeight.w400,
                      color: AppColors.textMuted,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          const Icon(
            Icons.chevron_right_rounded,
            size: 19,
            color: Color(0xFF6B736E),
          ),
        ],
      ),
    );

    if (onTap == null) return content;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: const BorderRadius.all(Radius.circular(12)),
        child: content,
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Bottom "Need more help? / Raise a Ticket ->" banner
// ---------------------------------------------------------------------------

class _RaiseTicketBanner extends StatelessWidget {
  const _RaiseTicketBanner({
    required this.title,
    required this.subtitle,
    required this.ctaLabel,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final String ctaLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFFEAF3E2),
      borderRadius: const BorderRadius.all(Radius.circular(20)),
      child: InkWell(
        key: const Key('help-raise-ticket'),
        onTap: onTap,
        borderRadius: const BorderRadius.all(Radius.circular(20)),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: const BorderRadius.all(Radius.circular(20)),
            border: Border.all(color: const Color(0xFFD9E8CD)),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 40,
                height: 40,
                decoration: const BoxDecoration(
                  color: Color(0xFFD8EAD0),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.description_outlined,
                  size: 20,
                  color: Color(0xFF235B35),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF123620),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 12,
                        fontWeight: FontWeight.w400,
                        color: Color(0xFF425849),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    ctaLabel,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF144225),
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Icon(
                    Icons.arrow_forward_rounded,
                    size: 15,
                    color: Color(0xFF144225),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WhatsAppIcon extends StatelessWidget {
  const _WhatsAppIcon({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(size, size),
      painter: _WhatsAppIconPainter(color: color),
    );
  }
}

class _WhatsAppIconPainter extends CustomPainter {
  const _WhatsAppIconPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final double s = size.width / 24.0;
    final Paint strokePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8 * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Outer WhatsApp speech bubble with bottom-left tail.
    final Path bubble = Path()
      ..moveTo(4.0 * s, 20.0 * s)
      ..lineTo(5.2 * s, 15.8 * s)
      ..arcToPoint(
        Offset(8.2 * s, 18.8 * s),
        radius: Radius.circular(8.8 * s),
        clockwise: true,
        largeArc: true,
      )
      ..close();
    canvas.drawPath(bubble, strokePaint);

    // Inner phone handset.
    final Paint fillPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final Path handset = Path()
      ..moveTo(9.4 * s, 7.8 * s)
      ..quadraticBezierTo(8.5 * s, 7.8 * s, 8.1 * s, 8.8 * s)
      ..quadraticBezierTo(7.7 * s, 10.2 * s, 9.6 * s, 12.6 * s)
      ..quadraticBezierTo(11.6 * s, 15.0 * s, 14.3 * s, 15.7 * s)
      ..quadraticBezierTo(15.6 * s, 16.0 * s, 16.2 * s, 14.9 * s)
      ..lineTo(16.4 * s, 14.2 * s)
      ..quadraticBezierTo(16.5 * s, 13.8 * s, 16.1 * s, 13.6 * s)
      ..lineTo(14.5 * s, 12.8 * s)
      ..quadraticBezierTo(14.1 * s, 12.6 * s, 13.8 * s, 13.0 * s)
      ..lineTo(13.3 * s, 13.6 * s)
      ..quadraticBezierTo(12.2 * s, 13.1 * s, 11.4 * s, 12.2 * s)
      ..quadraticBezierTo(10.6 * s, 11.3 * s, 10.4 * s, 10.5 * s)
      ..lineTo(10.9 * s, 9.9 * s)
      ..quadraticBezierTo(11.2 * s, 9.6 * s, 11.0 * s, 9.2 * s)
      ..lineTo(10.3 * s, 8.0 * s)
      ..quadraticBezierTo(10.1 * s, 7.8 * s, 9.4 * s, 7.8 * s)
      ..close();
    canvas.drawPath(handset, fillPaint);
  }

  @override
  bool shouldRepaint(_WhatsAppIconPainter oldDelegate) =>
      oldDelegate.color != color;
}
