import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/app_strings.dart';
import '../theme/app_colors.dart';
import '../widgets/design_canvas.dart';
import '../widgets/label_text.dart';

enum _AboutTab { services, farms, contact }

class AboutVpnexuesScreen extends StatefulWidget {
  const AboutVpnexuesScreen({super.key});

  static const double designWidth = 412;
  static const double designHeight = 1040;
  static const double farmsHeight = 1200;
  static const double trimTop = 49;

  @override
  State<AboutVpnexuesScreen> createState() => _AboutVpnexuesScreenState();
}

class _AboutVpnexuesScreenState extends State<AboutVpnexuesScreen> {
  _AboutTab _tab = _AboutTab.services;

  double get _designHeight => _tab == _AboutTab.farms
      ? AboutVpnexuesScreen.farmsHeight
      : AboutVpnexuesScreen.designHeight;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.homeBg,
      body: SafeArea(
        bottom: false,
        child: DesignCanvas(
          designWidth: AboutVpnexuesScreen.designWidth,
          designHeight: _designHeight,
          trimTop: AboutVpnexuesScreen.trimTop,
          child: Stack(
            children: <Widget>[
              const Positioned(left: 22, top: 73, child: _BackCircle()),
              Positioned(
                left: 68,
                top: 73,
                child: LabelText(
                  AppStrings.trOf(context, 'About VP NEXUES'),
                  const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.2,
                    color: Colors.black,
                  ),
                  width: 165,
                ),
              ),
              Positioned(
                left: 22,
                right: 22,
                top: 121,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const _HeroCard(),
                    const SizedBox(height: 12),
                    const Padding(
                      padding: EdgeInsets.only(left: 5.5),
                      child: _StatsRow(),
                    ),
                    const SizedBox(height: 13),
                    _SegmentedTabs(
                      selected: _tab,
                      onChanged: (_AboutTab tab) => setState(() => _tab = tab),
                    ),
                    const SizedBox(height: 11),
                    switch (_tab) {
                      _AboutTab.services => const _ServicesPanel(),
                      _AboutTab.farms => const _FarmsPanel(),
                      _AboutTab.contact => const _ContactPanel(),
                    },
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BackCircle extends StatelessWidget {
  const _BackCircle();

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).maybePop(),
      child: Container(
        width: 25,
        height: 25,
        decoration: const BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(color: Color(0x1A000000), blurRadius: 1),
            BoxShadow(
              color: Color(0x17000000),
              offset: Offset(0, 1),
              blurRadius: 1,
            ),
          ],
        ),
        child: Center(
          child: Image.asset('assets/order/ic_back.png', width: 15, height: 15),
        ),
      ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 363,
      decoration: const BoxDecoration(
        borderRadius: BorderRadius.all(Radius.circular(24)),
        gradient: RadialGradient(
          center: Alignment(0.7, -0.88),
          radius: 1,
          colors: <Color>[
            Color(0xFF2E8A4C),
            Color(0xFF0E3F21),
            Color(0xFF0B341B),
          ],
          stops: <double>[0, 0.45, 1],
        ),
        boxShadow: [
          BoxShadow(
            color: Color(0x1A000000),
            offset: Offset(0, 7),
            blurRadius: 15,
          ),
          BoxShadow(
            color: Color(0x17000000),
            offset: Offset(0, 27),
            blurRadius: 27,
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(17, 16, 17, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12.5, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFF254F26),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF8FB448), width: 0.8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const Icon(
                    Icons.calendar_today_outlined,
                    size: 10,
                    color: Color(0xFFB7E96D),
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      AppStrings.trOf(context, 'Since 2022, Premium Organic'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.1,
                        color: Color(0xFFB7E96D),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              AppStrings.trOf(context, 'Rooted in Tamil Nadu.'),
              softWrap: true,
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 26,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.2,
                height: 30 / 26,
                leadingDistribution: TextLeadingDistribution.even,
                color: Colors.white,
              ),
            ),
            Text(
              AppStrings.trOf(context, 'Connected to the world.'),
              softWrap: true,
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 26,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.2,
                height: 30 / 26,
                leadingDistribution: TextLeadingDistribution.even,
                color: AppColors.limeAccent,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              AppStrings.trOf(context, "We connect TamilNadu's finest organic farmers with businesses\nand consumers worldwide."),
              softWrap: true,
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 10,
                fontWeight: FontWeight.w400,
                letterSpacing: 0.15,
                height: 16.5 / 10,
                leadingDistribution: TextLeadingDistribution.even,
                color: Color(0xFF73A6A7),
              ),
            ),
            const SizedBox(height: 14),
            Stack(
              children: <Widget>[
                ClipRRect(
                  borderRadius: const BorderRadius.all(Radius.circular(16)),
                  child: Image.asset(
                    'assets/business/about_hero.png',
                    width: double.infinity,
                    height: 157.5,
                    fit: BoxFit.cover,
                  ),
                ),
                Positioned(
                  left: 11.5,
                  right: 11.5,
                  bottom: 11.5,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                      decoration: BoxDecoration(
                        color: const Color(0xFF3A5233),
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(color: const Color(0xFF9CBB5A), width: 0.8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          const Icon(Icons.place_outlined, size: 9, color: Color(0xFFCDEB6B)),
                          const SizedBox(width: 3),
                          Flexible(
                            child: Text(
                              AppStrings.trOf(context, 'Tamil Nadu, India'),
                              softWrap: true,
                              style: const TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 8,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.1,
                                height: 1.2,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StatsRow extends StatelessWidget {
  const _StatsRow();

  @override
  Widget build(BuildContext context) {
    final bool isTa = Localizations.localeOf(context).languageCode == 'ta';
    final cards = <Widget>[
      _StatCard(width: 98.5, value: '2022', label: AppStrings.trOf(context, 'Founded')),
      _StatCard(width: 123.5, value: '3', label: AppStrings.trOf(context, 'Core services')),
      _StatCard(width: 102.5, value: AppStrings.trOf(context, 'Global'), label: AppStrings.trOf(context, 'Rating')),
    ];
    if (isTa) {
      return Wrap(spacing: 12, runSpacing: 12, children: cards);
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        cards[0],
        const SizedBox(width: 16.5),
        cards[1],
        const SizedBox(width: 16.5),
        cards[2],
      ],
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.width,
    required this.value,
    required this.label,
  });

  final double width;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final bool isTa = Localizations.localeOf(context).languageCode == 'ta';
    return Container(
      width: width,
      constraints: const BoxConstraints(minHeight: 55.5),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.all(Radius.circular(18)),
        boxShadow: [
          BoxShadow(
            color: Color(0x0F000000),
            offset: Offset(0, 4),
            blurRadius: 10,
          ),
        ],
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              textAlign: TextAlign.center,
              maxLines: 1,
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 14,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.1,
                height: 1.1,
                color: Color(0xFF0D3B20),
              ),
            ),
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              textAlign: TextAlign.center,
              maxLines: isTa ? 2 : 1,
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 9.5,
                fontWeight: FontWeight.w400,
                letterSpacing: 0.1,
                height: 1.1,
                color: Color(0xFF5E5E5E),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SegmentedTabs extends StatelessWidget {
  const _SegmentedTabs({required this.selected, required this.onChanged});

  final _AboutTab selected;
  final ValueChanged<_AboutTab> onChanged;

  static const List<_AboutTab> _tabs = <_AboutTab>[
    _AboutTab.services,
    _AboutTab.farms,
    _AboutTab.contact,
  ];

  static String _label(BuildContext context, _AboutTab tab) => switch (tab) {
    _AboutTab.services => AppStrings.trOf(context, 'Services'),
    _AboutTab.farms => AppStrings.trOf(context, 'Our farms'),
    _AboutTab.contact => AppStrings.trOf(context, 'Contact'),
  };
  static const double _segment = 362 / 3;
  static const double _pillWidth = 111;
  static const double _pillInset = 2.5;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 362,
      height: 52,
      child: Stack(
        children: <Widget>[
          Container(
            decoration: BoxDecoration(
              color: const Color(0xFFE1ECCF),
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: const Color(0xFFD7E1C6), width: 0.8),
            ),
          ),
          AnimatedPositioned(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            left: selected.index * _segment + _pillInset,
            top: 4,
            width: _pillWidth,
            height: 44,
            child: Container(
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.all(Radius.circular(22)),
                boxShadow: [
                  BoxShadow(
                    color: Color(0x26000000),
                    offset: Offset(0, 4),
                    blurRadius: 9,
                  ),
                ],
              ),
            ),
          ),
          Row(
            children: <Widget>[
              for (final _AboutTab tab in _tabs)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onChanged(tab),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                      child: Center(
                        child: Text(
                          _label(context, tab),
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.1,
                            height: 1.2,
                            color: selected == tab
                                ? const Color(0xFF144326)
                                : const Color(0xFF6B7B6F),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ServicesPanel extends StatelessWidget {
  const _ServicesPanel();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFFFEFEFE),
        borderRadius: BorderRadius.all(Radius.circular(20)),
        boxShadow: [
          BoxShadow(
            color: Color(0x12000000),
            offset: Offset(0, 5),
            blurRadius: 12,
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(18, 19, 17.5, 20.5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _ServiceRow(
            icon: Icons.language,
            title: AppStrings.trOf(context, '100% Organic Products'),
            body: AppStrings.trOf(context, 'Serving both businesses and consumers with reliable organic.'),
            tag: AppStrings.trOf(context, '100% Pure'),
          ),
          const SizedBox(height: 13.5),
          const _Divider(left: 21),
          const SizedBox(height: 13.5),
          _ServiceRow(
            icon: Icons.eco_outlined,
            title: AppStrings.trOf(context, 'Import & Export'),
            body: AppStrings.trOf(context, 'Full-scale import and export operations for organic vegetables, fruits, spices, grains.'),
            tag: AppStrings.trOf(context, 'Global'),
          ),
          const SizedBox(height: 13.5),
          const _Divider(left: 21),
          const SizedBox(height: 14),
          _ServiceRow(
            icon: Icons.storefront_outlined,
            title: AppStrings.trOf(context, 'B2B & B2C Supply'),
            body: AppStrings.trOf(context, 'Serving both businesses and consumers with reliable organic.'),
            tag: AppStrings.trOf(context, 'Bulk & Retail'),
          ),
        ],
      ),
    );
  }
}

class _ServiceRow extends StatelessWidget {
  const _ServiceRow({
    required this.icon,
    required this.title,
    required this.body,
    required this.tag,
  });

  final IconData icon;
  final String title;
  final String body;
  final String tag;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Container(
          width: 34,
          height: 34,
          decoration: const BoxDecoration(
            color: AppColors.listIconTile,
            borderRadius: BorderRadius.all(Radius.circular(12)),
          ),
          child: Icon(icon, size: 18, color: AppColors.iconDark),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                        height: 15 / 12,
                        color: Colors.black,
                      ),
                    ),
                  ),
                  Container(
                    height: 17,
                    padding: const EdgeInsets.symmetric(horizontal: 11.5),
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: AppColors.listIconTile,
                      borderRadius: BorderRadius.all(Radius.circular(8.5)),
                    ),
                    child: Text(
                      tag,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 8,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0,
                        height: 1,
                        color: Color(0xFF2E6B34),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                body,
                softWrap: true,
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 10,
                  fontWeight: FontWeight.w400,
                  letterSpacing: 0.12,
                  height: 12 / 10,
                  color: Color(0xFF8A8A8A),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ContactPanel extends StatelessWidget {
  const _ContactPanel();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFFFEFEFE),
        borderRadius: BorderRadius.all(Radius.circular(20)),
        boxShadow: [
          BoxShadow(
            color: Color(0x12000000),
            offset: Offset(0, 5),
            blurRadius: 12,
          ),
        ],
      ),
      padding: const EdgeInsets.only(left: 20, top: 19),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _ContactRow(
            icon: Icons.phone_outlined,
            label: AppStrings.trOf(context, 'PHONE'),
            value: '+91 78100 77636',
            action: AppStrings.trOf(context, 'Call'),
            actionIcon: Icons.phone_outlined,
            onPressed: () => _launch('tel:+917810077636'),
          ),
          const _Divider(left: 20),
          const SizedBox(height: 11),
          _ContactRow(
            icon: Icons.language,
            label: AppStrings.trOf(context, 'WEBSITE'),
            value: 'www.vpnexues.com',
            action: AppStrings.trOf(context, 'Visit'),
            actionIcon: Icons.open_in_new,
            onPressed: () => _launch('https://www.vpnexues.com'),
          ),
          const _Divider(left: 20),
          const SizedBox(height: 11),
          _ContactRow(
            icon: Icons.place_outlined,
            label: AppStrings.trOf(context, 'LOCATION'),
            value: AppStrings.trOf(context, 'Bengaluru, India'),
            action: AppStrings.trOf(context, 'HQ'),
            actionIcon: Icons.place_outlined,
            onPressed: () => _launch(
              'https://www.google.com/maps/search/?api=1&query=1st+Main+Road,+Lakshmipathi+Layout,+Lingarajapuram,+Bengaluru,+Karnataka+560084',
            ),
          ),
          const _Divider(left: 20),
          const SizedBox(height: 12),
          _ContactRow(
            icon: Icons.mail_outline,
            label: AppStrings.trOf(context, 'MAIL'),
            value: 'Support@vpnexues.com',
            action: AppStrings.trOf(context, 'Email'),
            actionIcon: Icons.mail_outlined,
            onPressed: () {
              Clipboard.setData(
                const ClipboardData(text: 'Support@vpnexues.com'),
              );
              _launch('mailto:Support@vpnexues.com');
            },
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  static Future<void> _launch(String url) async {
    final Uri uri = Uri.parse(url);
    try {
      // canLaunchUrl is unreliable on Android 11+ (package-visibility), so
      // attempt the launch directly and only report genuine failures.
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      // No app available to handle the scheme — nothing else to try.
    }
  }
}

class _ContactRow extends StatelessWidget {
  const _ContactRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.action,
    required this.actionIcon,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final String value;
  final String action;
  final IconData actionIcon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 45,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 34,
            height: 34,
            decoration: const BoxDecoration(
              color: AppColors.listIconTile,
              borderRadius: BorderRadius.all(Radius.circular(12)),
            ),
            child: Icon(icon, size: 18, color: AppColors.iconDark),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    label,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 9.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1.5,
                      height: 12 / 9.5,
                      color: Color(0xFFA1A1A1),
                    ),
                  ),
                  const SizedBox(height: 2.5),
                  Text(
                    value,
                    maxLines: 1,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0,
                      height: 1.2,
                      color: Color(0xFF0D0D0D),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          Padding(
            padding: const EdgeInsets.only(top: 4.5),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onPressed,
              child: Container(
                height: 22.5,
                padding: const EdgeInsets.symmetric(horizontal: 13),
                decoration: const BoxDecoration(
                  color: AppColors.listIconTile,
                  borderRadius: BorderRadius.all(Radius.circular(11.25)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      action,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.1,
                        color: Color(0xFF2E6B34),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(actionIcon, size: 10, color: const Color(0xFF2E6B34)),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 15),
        ],
      ),
    );
  }
}

class _FarmsPanel extends StatelessWidget {
  const _FarmsPanel();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFFFEFEFE),
        borderRadius: BorderRadius.all(Radius.circular(20)),
        boxShadow: [
          BoxShadow(
            color: Color(0x12000000),
            offset: Offset(0, 5),
            blurRadius: 12,
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(18, 13, 17, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            AppStrings.trOf(context, 'FARM TO TABLE'),
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.8,
              height: 14 / 10,
              color: Color(0xFF708074),
            ),
          ),
          const SizedBox(height: 7),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                AppStrings.trOf(context, 'From our Farms.'),
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 23,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.2,
                  height: 26.5 / 23,
                  leadingDistribution: TextLeadingDistribution.even,
                  color: Colors.black,
                ),
              ),
              Text(
                AppStrings.trOf(context, 'to your Table.'),
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 23,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.2,
                  height: 26.5 / 23,
                  leadingDistribution: TextLeadingDistribution.even,
                  color: Color(0xFF1E7A37),
                ),
              ),
            ],
          ),
          const SizedBox(height: 13.5),
          SizedBox(
            width: 326,
            height: 166,
            child: ClipRRect(
              borderRadius: const BorderRadius.all(Radius.circular(16)),
              child: FlutterMap(
                options: const MapOptions(
                  initialCenter: LatLng(11.1271, 78.6569),
                  initialZoom: 7,
                  interactionOptions: InteractionOptions(
                    flags: InteractiveFlag.none,
                  ),
                ),
                children: [
                  TileLayer(
                    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'com.seller_app.seller',
                  ),
                  const MarkerLayer(
                    markers: [
                      Marker(
                        point: LatLng(11.1271, 78.6569),
                        width: 40,
                        height: 40,
                        child: Icon(
                          Icons.location_pin,
                          size: 36,
                          color: Color(0xFF1E7A37),
                        ),
                      ),
                    ],
                  ),
                  const RichAttributionWidget(
                    attributions: [
                      TextSourceAttribution('OpenStreetMap contributors'),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            AppStrings.trOf(context, 'We follow sustainable farming practices to grow nutritious,\nchemical-free produce. Our produce is carefully harvested.\nto ensure maximum natural goodness.'),
            softWrap: true,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 10,
              fontWeight: FontWeight.w400,
              letterSpacing: 0.1,
              height: 19.5 / 10,
              leadingDistribution: TextLeadingDistribution.even,
              color: Color(0xFF8A8A8A),
            ),
          ),
          const SizedBox(height: 11),
          Container(
            padding: const EdgeInsets.all(13),
            decoration: const BoxDecoration(
              borderRadius: BorderRadius.all(Radius.circular(20)),
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: <Color>[Color(0xFF0B341B), Color(0xFF2B8146)],
              ),
              boxShadow: [
                BoxShadow(
                  color: Color(0x33000000),
                  offset: Offset(0, 6),
                  blurRadius: 12,
                ),
              ],
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  width: 36,
                  height: 36,
                  decoration: const BoxDecoration(
                    color: AppColors.limeLight,
                    borderRadius: BorderRadius.all(Radius.circular(12)),
                  ),
                  child: const Icon(
                    Icons.eco_outlined,
                    size: 20,
                    color: AppColors.iconDark,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: <InlineSpan>[
                        TextSpan(
                          text: AppStrings.trOf(context, 'Freshness you can trust,'),
                          style: const TextStyle(color: Colors.white),
                        ),
                        TextSpan(
                          text: ' ${AppStrings.trOf(context, 'quality you')}',
                          style: const TextStyle(color: AppColors.limeLight),
                        ),
                        TextSpan(
                          text: ' ${AppStrings.trOf(context, 'can rely on.')}',
                          style: const TextStyle(color: AppColors.limeLight),
                        ),
                      ],
                    ),
                    softWrap: true,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0,
                      height: 18 / 13,
                      leadingDistribution: TextLeadingDistribution.even,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider({required this.left});

  final double left;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 1,
      margin: EdgeInsets.only(left: left),
      color: const Color(0xFFECECEC),
    );
  }
}
