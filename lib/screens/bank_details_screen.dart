import 'package:flutter/material.dart';

import '../data/seller_profile_store.dart';
import '../data/supabase_product_api.dart';
import '../l10n/app_strings.dart';
import '../services/auth_flow.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../widgets/label_text.dart';
import 'add_bank_account_screen.dart';

import '../widgets/app_notice.dart';

/// Bank Details.
///
/// Shows the account(s) saved in Supabase (`seller_bank_details`): the
/// primary account in the card, extra accounts as tappable "Set primary"
/// rows, and a working "Add Bank Account" button in the green banner.
/// When there is no saved account (or signed out) the banner is the main
/// element, exactly as in the design. A signed-in seller never sees mock
/// account data: while the fetch runs the card shows a spinner, and a failed
/// fetch keeps whatever local accounts exist.
class BankDetailsScreen extends StatefulWidget {
  const BankDetailsScreen({super.key});

  static const double designWidth = 412;
  static const double designHeight = 917;
  static const double trimTop = 49;

  @override
  State<BankDetailsScreen> createState() => _BankDetailsScreenState();
}

// Design tokens for this screen (same scale as the KYC page).
const Color _bdInk = Color(0xFF111B14);
const Color _bdGreen = Color(0xFF1E5A30);
const Color _bdBrightGreen = Color(0xFF0B7A24);
const Color _bdMuted = Color(0xFF6E7A70);
const Color _bdScreenBg = Color(0xFFFAFBF6);
const Color _bdCardBorder = Color(0xFFEDEFE8);

const TextStyle _tsHeader = TextStyle(
  color: _bdInk,
  fontSize: 18,
  fontWeight: FontWeight.w700,
);
const TextStyle _tsBannerTitle = TextStyle(
  color: Colors.white,
  fontSize: 18,
  fontWeight: FontWeight.w700,
  height: 1.15,
);
const TextStyle _tsBannerSub = TextStyle(
  color: Color(0xFFE9F4E4),
  fontSize: 11,
  height: 1.3,
);
const TextStyle _tsAddBtn = TextStyle(
  color: Color(0xFF0F3D1F),
  fontSize: 13.5,
  fontWeight: FontWeight.w700,
);
const TextStyle _tsCardTitle = TextStyle(
  color: _bdInk,
  fontSize: 14.5,
  fontWeight: FontWeight.w800,
);
const TextStyle _tsUpiId = TextStyle(
  color: _bdInk,
  fontSize: 13.5,
  fontWeight: FontWeight.w700,
);
const TextStyle _tsUpiSub = TextStyle(
  color: _bdMuted,
  fontSize: 11,
);
const TextStyle _tsActive = TextStyle(
  color: _bdBrightGreen,
  fontSize: 12,
  fontWeight: FontWeight.w700,
);
const TextStyle _tsUpiNote = TextStyle(
  color: Color(0xFF0B6B22),
  fontSize: 11,
  fontWeight: FontWeight.w600,
);
const TextStyle _tsSection = TextStyle(
  color: _bdInk,
  fontSize: 14.5,
  fontWeight: FontWeight.w800,
);
const TextStyle _tsWithdraw = TextStyle(
  color: Color(0xFF2F3A33),
  fontSize: 11.5,
  height: 1.4,
);

class _BankDetailsScreenState extends State<BankDetailsScreen> {
  List<Map<String, dynamic>> _accounts = const [];
  int _activeIndex = 0;
  bool _loaded = false;
  bool _signedIn = false;

  @override
  void initState() {
    super.initState();
    final SellerProfileStore store = SellerProfileStore.instance;
    _accounts = List<Map<String, dynamic>>.from(store.bankAccounts);
    _activeIndex =
        _accounts.isEmpty ? 0 : store.activeBankIndex.clamp(0, _accounts.length - 1);
    _signedIn = _sessionIds().isNotEmpty;
    // Show local data immediately for signed-in users.
    _loaded = !_signedIn || _accounts.isNotEmpty;
    _loadBankAccounts();
  }

  static List<String> _sessionIds() => <String>{
    AuthFlow.instance.firebaseUid ?? '',
    SellerProfileStore.instance.userId,
  }.where((String id) => id.trim().isNotEmpty).toList();

  Future<void> _loadBankAccounts() async {
    final SellerProfileStore store = SellerProfileStore.instance;
    final List<String> ids = _sessionIds();
    if (ids.isEmpty) {
      final List<Map<String, dynamic>> localAccounts =
          List<Map<String, dynamic>>.from(store.bankAccounts);
      if (!mounted) return;
      setState(() {
        _accounts = localAccounts;
        _activeIndex = localAccounts.isEmpty
            ? 0
            : store.activeBankIndex.clamp(0, localAccounts.length - 1);
        _loaded = true;
      });
      return;
    }

    try {
      final List<Map<String, dynamic>> rows =
          await SupabaseProductApi().getBankDetailsForUsers(ids);
      final String? activeBankId =
          await SupabaseProductApi().getActiveBankAccountId(ids.first);
      if (!mounted) return;
      final List<Map<String, dynamic>> next = rows.isNotEmpty
          ? rows
          : List<Map<String, dynamic>>.from(store.bankAccounts);
      if (rows.isNotEmpty) {
        store.setBankAccounts(rows);
      }
      int activeIndex = store.activeBankIndex;
      if (activeBankId != null && activeBankId.trim().isNotEmpty) {
        final int found = next.indexWhere(
          (Map<String, dynamic> row) => row['id']?.toString() == activeBankId,
        );
        if (found >= 0) {
          activeIndex = found;
          store.setActiveBankIndex(found);
        }
      }
      setState(() {
        _accounts = next;
        _activeIndex =
            next.isEmpty ? 0 : activeIndex.clamp(0, next.length - 1);
        _loaded = true;
      });
    } catch (_) {
      final List<Map<String, dynamic>> localAccounts =
          List<Map<String, dynamic>>.from(store.bankAccounts);
      if (!mounted) return;
      setState(() {
        _accounts = localAccounts;
        _activeIndex = localAccounts.isEmpty
            ? 0
            : store.activeBankIndex.clamp(0, localAccounts.length - 1);
        _loaded = true;
      });
    }
  }

  Future<void> _addAccount() async {
    final bool? added = await Navigator.push<bool>(
      context,
      MaterialPageRoute<bool>(builder: (_) => const AddBankAccountScreen()),
    );
    if (added != true || !mounted) return;
    await _loadBankAccounts();
    if (!mounted) return;
    AppNotice.show(context, AppStrings.trOf(context, 'Bank account added successfully'),);
  }

  Future<void> _setPrimary(int index) async {
    if (index == _activeIndex) return;
    final SellerProfileStore store = SellerProfileStore.instance;
    store.setActiveBankIndex(index);
    if (mounted) setState(() => _activeIndex = index);

    final Map<String, dynamic> account = _accounts[index];
    final String id = (account['id'] ?? '').toString().trim();
    if (id.isEmpty || id.startsWith('local-')) return;
    try {
      await SupabaseProductApi().updateActiveBankAccountId(id);
    } catch (_) {
      // Local selection is kept; backend pointer can be retried later.
    }
  }

  Future<void> _deleteAccount(int index) async {
    if (index < 0 || index >= _accounts.length) return;
    final bool? confirm = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(AppStrings.trOf(ctx, 'Delete bank account?')),
        content: Text(AppStrings.trOf(ctx, 'This bank account will be removed.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(AppStrings.trOf(ctx, 'Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(AppStrings.trOf(ctx, 'Delete')),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    final Map<String, dynamic> account = _accounts[index];
    final String id = (account['id'] ?? '').toString().trim();
    try {
      if (id.isNotEmpty && !id.startsWith('local-')) {
        await SupabaseProductApi().deleteBankAccountById(id);
      }
    } catch (_) {
      if (!mounted) return;
      AppNotice.show(
        context,
        AppStrings.trOf(context, 'Could not delete bank account. Please try again.'),
      );
      return;
    }
    if (!mounted) return;
    final List<Map<String, dynamic>> next =
        List<Map<String, dynamic>>.from(_accounts)..removeAt(index);
    SellerProfileStore.instance.setBankAccounts(next);
    int nextActive = _activeIndex;
    if (index == _activeIndex) {
      nextActive = 0;
    } else if (index < _activeIndex) {
      nextActive = _activeIndex - 1;
    }
    if (next.isEmpty) nextActive = 0;
    SellerProfileStore.instance.setActiveBankIndex(nextActive);
    setState(() {
      _accounts = next;
      _activeIndex = nextActive.clamp(0, next.isEmpty ? 0 : next.length - 1);
    });
    AppNotice.show(context, AppStrings.trOf(context, 'Bank account deleted.'));
  }

  Future<void> _showAllAccountsSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => const _AllAccountsSheet(),
    );
    if (mounted) await _loadBankAccounts();
  }

  String _field(Map<String, dynamic>? row, String key, String fallback,
      {List<String> aliases = const <String>[]}) {
    if (row == null) return fallback;
    for (final String k in <String>[key, ...aliases]) {
      final String value = (row[k] ?? '').toString().trim();
      if (value.isNotEmpty) return value;
    }
    return fallback;
  }

  String _accountTail(Map<String, dynamic>? row, String fallback) {
    final String number = row == null
        ? ''
        : _field(row, 'account_number', '',
            aliases: const <String>['accountNumber']).replaceAll(' ', '');
    if (number.length < 4) return fallback;
    return number.substring(number.length - 4);
  }

  @override
  Widget build(BuildContext context) {
    // Signed-in seller: spinner card while the fetch runs, then real data.
    // Signed out / no saved account: the banner from the design only.
    final bool loading = !_loaded && _signedIn;
    final bool hasAccounts = _loaded && _accounts.isNotEmpty;
    final Map<String, dynamic>? active =
        hasAccounts ? _accounts[_activeIndex] : null;
    final List<int> otherIndexes = <int>[
      for (int i = 0; i < _accounts.length; i++)
        if (i != _activeIndex) i,
    ];

    final String bankName = _field(
      active,
      'bank_name',
      AppStrings.trOf(context, 'No bank account yet'),
    );
    final String tail = _accountTail(active, '----');
    final String holder = _field(
      active,
      'account_houlder_name',
      '-',
      aliases: const <String>[
        'account_holder_name',
        'holder_name',
        'accountHolderName',
      ],
    );
    final String ifsc = _field(
      active,
      'IFSC_code',
      '-',
      aliases: const <String>['ifsc_code', 'ifsc', 'IFSC'],
    );

    return Scaffold(
      backgroundColor: _bdScreenBg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(17, 14, 17, 24),
          children: [
            _BankHeader(title: AppStrings.trOf(context, 'Bank Details')),
            const SizedBox(height: 15),
            if (loading) ...[
              const Center(child: _BankCardLoading()),
              const SizedBox(height: 16),
            ],
            if (hasAccounts) ...[
              Center(
                child: _BankCard(
                  bankName: bankName,
                  accountTail: tail,
                  holderName: holder,
                  ifsc: ifsc,
                  onDelete: () => _deleteAccount(_activeIndex),
                ),
              ),
              const SizedBox(height: 12),
              for (final int index in otherIndexes) ...[
                Center(
                  child: _OtherAccountRow(
                    bankName: _field(
                      _accounts[index],
                      'bank_name',
                      AppStrings.trOf(context, 'Bank account'),
                    ),
                    accountTail: _accountTail(_accounts[index], '----'),
                    onTap: () => _setPrimary(index),
                    onDelete: () => _deleteAccount(index),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              const SizedBox(height: 8),
            ],
            _AddAccountBanner(
              hasAccounts: hasAccounts,
              onTap: _addAccount,
            ),
            const SizedBox(height: 15),
            _UpiDetailsCard(onTap: _showAllAccountsSheet),
            const SizedBox(height: 20),
            Padding(
              padding: const EdgeInsets.only(left: 2),
              child: Row(
                children: [
                  Text(
                    AppStrings.trOf(context, 'Withdrawal Information'),
                    style: _tsSection,
                  ),
                  const SizedBox(width: 14),
                  const _GlyphIcon(glyph: _BdGlyph.info, size: 16),
                ],
              ),
            ),
            const SizedBox(height: 12),
            const _WithdrawalCard(),
          ],
        ),
      ),
    );
  }
}

/// Header: white round back button + title (same as the KYC page).
class _BankHeader extends StatelessWidget {
  const _BankHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Material(
          color: Colors.white,
          shape: const CircleBorder(),
          elevation: 1.5,
          shadowColor: const Color(0x33000000),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () => Navigator.of(context).maybePop(),
            child: const SizedBox(
              width: 35,
              height: 35,
              child: Icon(Icons.arrow_back, size: 19, color: _bdInk),
            ),
          ),
        ),
        const SizedBox(width: 19),
        Expanded(child: Text(title, style: _tsHeader)),
      ],
    );
  }
}

/// Green gradient banner with the bank icon and the "Add Bank Account"
/// button. Tapping the button runs the existing add-account flow.
class _AddAccountBanner extends StatelessWidget {
  const _AddAccountBanner({required this.hasAccounts, required this.onTap});

  final bool hasAccounts;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: Container(
        width: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomLeft,
            end: Alignment.topRight,
            colors: [Color(0xFF0E4A22), Color(0xFF0A8226)],
          ),
        ),
        child: Stack(
          children: [
            // Soft lighter arc in the top right, as in the design.
            Positioned.fill(
              child: CustomPaint(painter: _BannerArcPainter()),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(15, 14, 15, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 58,
                        height: 58,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(15),
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [Color(0xFFD6F58C), Color(0xFFBFE86A)],
                          ),
                        ),
                        child: const _GlyphIcon(
                          glyph: _BdGlyph.bank,
                          size: 34,
                          color: _bdGreen,
                        ),
                      ),
                      const SizedBox(width: 18),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              AppStrings.trOf(context, 'Bank Account'),
                              style: _tsBannerTitle,
                            ),
                            const SizedBox(height: 5),
                            Text(
                              AppStrings.trOf(
                                context,
                                'Add your bank account to receive payments securely.',
                              ),
                              style: _tsBannerSub,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Material(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(22),
                    child: InkWell(
                      key: const ValueKey('bank-add-account'),
                      borderRadius: BorderRadius.circular(22),
                      onTap: onTap,
                      child: SizedBox(
                        width: double.infinity,
                        height: 42,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const _GlyphIcon(
                              glyph: _BdGlyph.plus,
                              size: 13,
                              color: Color(0xFF0F3D1F),
                            ),
                            const SizedBox(width: 10),
                            Flexible(
                              child: Text(
                                AppStrings.trOf(
                                  context,
                                  hasAccounts
                                      ? 'Add another bank account'
                                      : 'Add Bank Account',
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: _tsAddBtn,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BannerArcPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final Paint p = Paint()..color = const Color(0x14FFFFFF);
    canvas.drawCircle(
      Offset(size.width * 0.98, size.height * 1.15),
      size.width * 0.62,
      p,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// UPI Details card: title + Active pill, UPI tile with id, chevron and the
/// "active and linked" note. Tapping opens the existing all-accounts sheet.
class _UpiDetailsCard extends StatelessWidget {
  const _UpiDetailsCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(15, 12, 15, 12),
          decoration: BoxDecoration(
            color: const Color(0xFFFCFCFA),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: _bdCardBorder),
            boxShadow: const [
              BoxShadow(
                color: Color(0x14000000),
                offset: Offset(0, 4),
                blurRadius: 12,
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(left: 2),
                      child: Text(
                        AppStrings.trOf(context, 'UPI Details'),
                        style: _tsCardTitle,
                      ),
                    ),
                  ),
                  const _ActiveChip(),
                ],
              ),
              const SizedBox(height: 7),
              Row(
                children: [
                  const _UpiTile(),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'anjith@upi',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _tsUpiId,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          AppStrings.trOf(context, 'Linked UPI ID'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _tsUpiSub,
                        ),
                      ],
                    ),
                  ),
                  const _GlyphIcon(
                    glyph: _BdGlyph.chevron,
                    size: 15,
                    color: _bdInk,
                  ),
                  const SizedBox(width: 4),
                ],
              ),
              const SizedBox(height: 7),
              const SizedBox(
                height: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: Color(0x14000000)),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const _GlyphIcon(glyph: _BdGlyph.shield, size: 18),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      AppStrings.trOf(
                        context,
                        'Your UPI is active and linked for receiving payments.',
                      ),
                      style: _tsUpiNote,
                    ),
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

class _ActiveChip extends StatelessWidget {
  const _ActiveChip();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 11),
      decoration: BoxDecoration(
        color: const Color(0xFFD9F4D6),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: const BoxDecoration(
              color: _bdBrightGreen,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 7),
          Text(AppStrings.trOf(context, 'Active'), style: _tsActive),
        ],
      ),
    );
  }
}

class _UpiTile extends StatelessWidget {
  const _UpiTile();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 56,
      height: 56,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFFEAF3DC),
        borderRadius: BorderRadius.circular(15),
      ),
      child: Image.asset(
        'assets/bank/ic_upi.png',
        width: 42,
        fit: BoxFit.contain,
        errorBuilder: (BuildContext c, Object e, StackTrace? s) => const Text(
          'UPI',
          style: TextStyle(
            color: _bdInk,
            fontSize: 15,
            fontWeight: FontWeight.w800,
            fontStyle: FontStyle.italic,
          ),
        ),
      ),
    );
  }
}

/// Light green "Withdrawal Information" card with the wallet illustration.
class _WithdrawalCard extends StatelessWidget {
  const _WithdrawalCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(15, 12, 15, 12),
      decoration: BoxDecoration(
        color: const Color(0xFFE8F3DB),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          Container(
            width: 64,
            height: 54,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFEFF5C8), Color(0xFFE2F0CF)],
              ),
            ),
            child: const _GlyphIcon(glyph: _BdGlyph.wallet, size: 64),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text:
                        '${AppStrings.trOf(context, 'Your withdrawals will be transferred to your primary bank account within')} ',
                  ),
                  TextSpan(
                    text: AppStrings.trOf(context, '1 working day'),
                    style: const TextStyle(
                      color: Color(0xFF1E5A30),
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  TextSpan(
                    text:
                        ', ${AppStrings.trOf(context, 'subject to bank processing.')}',
                  ),
                ],
              ),
              style: _tsWithdraw,
            ),
          ),
        ],
      ),
    );
  }
}

/// Icons drawn to match the design (bank, plus, chevron, shield tick, info,
/// wallet). Painted in a fixed box and scaled to the requested size.
enum _BdGlyph { bank, plus, chevron, shield, info, wallet }

class _GlyphIcon extends StatelessWidget {
  const _GlyphIcon({
    required this.glyph,
    required this.size,
    this.color = _bdGreen,
  });

  final _BdGlyph glyph;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final double w = glyph == _BdGlyph.chevron ? size * 0.55 : size;
    return SizedBox(
      width: w,
      height: size,
      child: CustomPaint(painter: _BdGlyphPainter(glyph, color)),
    );
  }
}

class _BdGlyphPainter extends CustomPainter {
  _BdGlyphPainter(this.glyph, this.color);

  final _BdGlyph glyph;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    switch (glyph) {
      case _BdGlyph.bank:
        _bank(canvas, size);
      case _BdGlyph.plus:
        _plus(canvas, size);
      case _BdGlyph.chevron:
        _chevron(canvas, size);
      case _BdGlyph.shield:
        _shield(canvas, size);
      case _BdGlyph.info:
        _info(canvas, size);
      case _BdGlyph.wallet:
        _wallet(canvas, size);
    }
  }

  void _bank(Canvas canvas, Size size) {
    final double s = size.width / 36.0;
    canvas.scale(s, s);
    final Paint fill = Paint()..color = color;
    // Roof.
    canvas.drawPath(
      Path()
        ..moveTo(2, 11.5)
        ..lineTo(18, 3)
        ..lineTo(34, 11.5)
        ..close(),
      fill,
    );
    canvas.drawCircle(
      const Offset(18, 8.4),
      1.4,
      Paint()..color = const Color(0xFFCDF07F),
    );
    // Top beam.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(4, 13, 32, 15.6),
        const Radius.circular(1),
      ),
      fill,
    );
    // Columns.
    for (final double x in <double>[7, 15.5, 24]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(x, 17, x + 5, 28.5),
          const Radius.circular(1),
        ),
        fill,
      );
    }
    // Base.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(3, 30.5, 33, 33.2),
        const Radius.circular(1),
      ),
      fill,
    );
  }

  void _plus(Canvas canvas, Size size) {
    final Paint p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.19
      ..strokeCap = StrokeCap.butt;
    final double c = size.width / 2;
    canvas.drawLine(Offset(c, 0.5), Offset(c, size.height - 0.5), p);
    canvas.drawLine(Offset(0.5, c), Offset(size.width - 0.5, c), p);
  }

  void _chevron(Canvas canvas, Size size) {
    final Paint p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(
      Path()
        ..moveTo(1.4, 1.4)
        ..lineTo(size.width - 1.4, size.height / 2)
        ..lineTo(1.4, size.height - 1.4),
      p,
    );
  }

  void _shield(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final Path shield = Path()
      ..moveTo(w * 0.5, 0)
      ..cubicTo(w * 0.65, h * 0.1, w * 0.82, h * 0.14, w, h * 0.14)
      ..lineTo(w, h * 0.5)
      ..cubicTo(w, h * 0.78, w * 0.72, h * 0.92, w * 0.5, h)
      ..cubicTo(w * 0.28, h * 0.92, 0, h * 0.78, 0, h * 0.5)
      ..lineTo(0, h * 0.14)
      ..cubicTo(w * 0.18, h * 0.14, w * 0.35, h * 0.1, w * 0.5, 0)
      ..close();
    canvas.drawPath(shield, Paint()..color = const Color(0xFF1E6B35));
    canvas.drawPath(
      Path()
        ..moveTo(w * 0.27, h * 0.5)
        ..lineTo(w * 0.44, h * 0.66)
        ..lineTo(w * 0.74, h * 0.36),
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.13
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  void _info(Canvas canvas, Size size) {
    final double s = size.width;
    final Paint ring = Paint()
      ..color = _bdInk
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.1;
    canvas.drawCircle(Offset(s / 2, s / 2), s * 0.45, ring);
    final Paint fill = Paint()..color = _bdInk;
    canvas.drawCircle(Offset(s / 2, s * 0.3), s * 0.06, fill);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(s * 0.45, s * 0.43, s * 0.55, s * 0.74),
        Radius.circular(s * 0.04),
      ),
      fill,
    );
  }

  void _wallet(Canvas canvas, Size size) {
    final double s = size.width / 68.0;
    canvas.scale(s, s);
    canvas.save();
    canvas.rotate(-0.12);
    canvas.translate(2, 6);
    // Cream note peeking out of the wallet.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(20, 8, 40, 20),
        const Radius.circular(3),
      ),
      Paint()..color = const Color(0xFFF4EFC9),
    );
    // Wallet body.
    final RRect body = RRect.fromRectAndRadius(
      const Rect.fromLTRB(11, 15, 46, 46),
      const Radius.circular(5),
    );
    canvas.drawRRect(
      body,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF3A8F4B), Color(0xFF1E6B35)],
        ).createShader(const Rect.fromLTRB(11, 15, 46, 46)),
    );
    // Top flap highlight.
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        const Rect.fromLTRB(11, 15, 46, 20),
        topLeft: const Radius.circular(5),
        topRight: const Radius.circular(5),
      ),
      Paint()..color = const Color(0x33FFFFFF),
    );
    // Clasp.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(38, 27, 47, 36),
        const Radius.circular(3),
      ),
      Paint()..color = const Color(0xFF2B7A3E),
    );
    canvas.drawCircle(
      const Offset(42.5, 31.5),
      1.4,
      Paint()..color = const Color(0xFFE9F4E4),
    );
    canvas.restore();
    // Coin with rupee sign.
    canvas.drawCircle(
      const Offset(50, 42),
      9,
      Paint()..color = const Color(0xFFF5A623),
    );
    canvas.drawCircle(
      const Offset(50, 42),
      9,
      Paint()
        ..color = const Color(0xFFFFC857)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );
    final TextPainter tp = TextPainter(
      text: const TextSpan(
        text: '₹',
        style: TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(50 - tp.width / 2, 42 - tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant _BdGlyphPainter old) =>
      old.glyph != glyph || old.color != color;
}

/// Same footprint and gradient as [_BankCard] shown while a signed-in
/// seller's accounts are still loading — fake account data must not flash
/// in its place.
class _BankCardLoading extends StatelessWidget {
  const _BankCardLoading();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 362,
      height: 173,
      decoration: const BoxDecoration(
        borderRadius: BorderRadius.all(Radius.circular(24)),
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [AppColors.orderCardDark, AppColors.bankCardEnd],
        ),
      ),
      child: const Center(
        child: SizedBox(
          width: 28,
          height: 28,
          child: CircularProgressIndicator(
            strokeWidth: 2.5,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}

class _BankCard extends StatelessWidget {
  const _BankCard({
    required this.bankName,
    required this.accountTail,
    required this.holderName,
    required this.ifsc,
    this.onDelete,
  });

  final String bankName;
  final String accountTail;
  final String holderName;
  final String ifsc;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 362,
      height: 173,
      decoration: const BoxDecoration(
        borderRadius: BorderRadius.all(Radius.circular(24)),
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [AppColors.orderCardDark, AppColors.bankCardEnd],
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
          BoxShadow(
            color: Color(0x0D000000),
            offset: Offset(0, 60),
            blurRadius: 36,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.all(Radius.circular(24)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 17, 16, 14),
          // Laid out instead of absolutely positioned so a long bank name or
          // a wrapped large-font label can never collide with the primary
          // pill or the account holder / IFSC rows.
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      bankName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.bankName,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const _PrimaryPill(),
                  if (onDelete != null) ...[
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: onDelete,
                      behavior: HitTestBehavior.opaque,
                      child: Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(Icons.delete_outline, size: 16, color: Colors.white),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  const _CardDots(),
                  const Spacer(),
                  Flexible(
                    child: Text(
                      accountTail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: AppTextStyles.bankNumber,
                    ),
                  ),
                ],
              ),
              const Spacer(),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          AppStrings.trOf(context, 'Account holder'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.bankLabel,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          holderName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.bankValue,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          AppStrings.trOf(context, 'IFSC'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.bankLabel,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          ifsc,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.bankValue,
                        ),
                      ],
                    ),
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

class _PrimaryPill extends StatelessWidget {
  const _PrimaryPill();

  @override
  Widget build(BuildContext context) {
    final bool isTa = Localizations.localeOf(context).languageCode == 'ta';
    if (isTa) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: const BoxDecoration(
          color: AppColors.orderDark,
          borderRadius: BorderRadius.all(Radius.circular(14)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: const BoxDecoration(
                color: AppColors.limeLight,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              AppStrings.trOf(context, 'Primary'),
              style: AppTextStyles.profilePillText,
            ),
          ],
        ),
      );
    }
    return Container(
      width: 68,
      height: 21,
      decoration: const BoxDecoration(
        color: AppColors.orderDark,
        borderRadius: BorderRadius.all(Radius.circular(14)),
      ),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 11,
            top: 7,
            child: Container(
              width: 6,
              height: 6,
              decoration: const BoxDecoration(
                color: AppColors.limeLight,
                shape: BoxShape.circle,
              ),
            ),
          ),
          Positioned(
            left: 22,
            top: -2,
            child: LabelText(
              AppStrings.trOf(context, 'Primary'),
              AppTextStyles.profilePillText,
              width: 48,
              height: 20,
            ),
          ),
        ],
      ),
    );
  }
}

/// Four white dots used to mask the middle digits of the account number.
class _CardDots extends StatelessWidget {
  const _CardDots();

  static const double _dot = 10.032;
  static const double _gap = 21.031 - _dot;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 4 * _dot + 3 * _gap,
      height: _dot,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (int i = 0; i < 4; i++)
            Container(
              width: _dot,
              height: _dot,
              margin: EdgeInsets.only(right: i == 3 ? 0 : _gap),
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
              ),
            ),
        ],
      ),
    );
  }
}

/// A secondary bank account row shown when the seller has more than one
/// account. Tapping it makes it the primary (card) account.
class _OtherAccountRow extends StatelessWidget {
  const _OtherAccountRow({
    required this.bankName,
    required this.accountTail,
    required this.onTap,
    this.onDelete,
  });

  final String bankName;
  final String accountTail;
  final VoidCallback onTap;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: 362,
        height: 56,
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.all(Radius.circular(16)),
          boxShadow: [
            BoxShadow(
              color: Color(0x14000000),
              offset: Offset(0, 2),
              blurRadius: 6,
            ),
          ],
        ),
        child: Stack(
          children: [
            Positioned(
              left: 16,
              top: 8,
              child: SizedBox(
                width: 210,
                child: Text(
                  bankName,
                  style: AppTextStyles.profileMenuTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            Positioned(
              left: 16,
              top: 31,
              child: SizedBox(
                width: 140,
                child: Text(
                  '•••• $accountTail',
                  style: AppTextStyles.profileMenuSub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            Positioned(
              right: 44,
              top: 17,
              child: Container(
                width: 86,
                height: 22,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: AppColors.orderTile,
                  borderRadius: BorderRadius.all(Radius.circular(14)),
                  border: Border.fromBorderSide(
                    BorderSide(color: Color(0x12000000)),
                  ),
                ),
                child: Text(
                  AppStrings.trOf(context, 'Set primary'),
                  style: AppTextStyles.kycPillText,
                ),
              ),
            ),
            if (onDelete != null)
              Positioned(
                right: 10,
                top: 16,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onDelete,
                  child: const SizedBox(
                    width: 28,
                    height: 28,
                    child: Icon(Icons.delete_outline, size: 20, color: Color(0xFFB24A4A)),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Bottom sheet opened by tapping the UPI card: shows every saved bank
/// account with full details, lets the seller pick the primary account and
/// add more accounts.
class _AllAccountsSheet extends StatefulWidget {
  const _AllAccountsSheet();

  @override
  State<_AllAccountsSheet> createState() => _AllAccountsSheetState();
}

class _AllAccountsSheetState extends State<_AllAccountsSheet> {
  List<Map<String, dynamic>> _accounts = const [];
  int _activeIndex = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final List<String> ids = <String>{
        AuthFlow.instance.firebaseUid ?? '',
        SellerProfileStore.instance.userId,
      }.where((String id) => id.trim().isNotEmpty).toList();

      if (ids.isEmpty) {
        // Signed out — mirror the design mock shown on the screen.
        setState(() {
          _accounts = <Map<String, dynamic>>[
            <String, dynamic>{
              'bank_name': 'State Bank of India',
              'account_number': '3421',
              'account_houlder_name': 'Ramesh Kumar',
              'IFSC_code': 'SBINOOO1234',
            },
          ];
          _activeIndex = 0;
          _loading = false;
        });
        return;
      }

      final SellerProfileStore store = SellerProfileStore.instance;
      List<Map<String, dynamic>> rows =
          List<Map<String, dynamic>>.from(store.bankAccounts);
      try {
        final List<Map<String, dynamic>> remote =
            await SupabaseProductApi().getBankDetailsForUsers(ids);
        if (remote.isNotEmpty) {
          rows = remote;
          store.setBankAccounts(remote);
        }
      } catch (_) {
        // Keep local rows when backend is unavailable.
      }
      if (!mounted) return;

      setState(() {
        _accounts = rows;
        _activeIndex = rows.isEmpty
            ? 0
            : store.activeBankIndex.clamp(0, rows.length - 1);
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _setPrimary(int index) async {
    if (index == _activeIndex) return;
    final SellerProfileStore store = SellerProfileStore.instance;
    store.setActiveBankIndex(index);
    if (mounted) setState(() => _activeIndex = index);
    final Map<String, dynamic> account = _accounts[index];
    final String id = (account['id'] ?? '').toString().trim();
    if (id.isEmpty || id.startsWith('local-')) return;
    try {
      await SupabaseProductApi().updateActiveBankAccountId(id);
    } catch (_) {
      // Local selection is kept; backend pointer can be retried later.
    }
  }

  Future<void> _addAccount() async {
    final bool? added = await Navigator.push<bool>(
      context,
      MaterialPageRoute<bool>(builder: (_) => const AddBankAccountScreen()),
    );
    if (added == true && mounted) await _load();
  }

  String _field(Map<String, dynamic> row, String key) =>
      (row[key] ?? '').toString().trim();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 24,
        right: 24,
        top: 12,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0x33000000),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            AppStrings.trOf(context, 'All bank accounts'),
            style: AppTextStyles.title,
          ),
          const SizedBox(height: 4),
          Text(
            AppStrings.trOf(context, 'Your saved bank details'),
            style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 16),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_accounts.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                AppStrings.trOf(context, 'No bank account yet'),
                style: AppTextStyles.body.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            )
          else
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: _accounts.length,
                itemBuilder: (BuildContext context, int index) =>
                    _accountTile(index),
              ),
            ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 53,
            child: ElevatedButton.icon(
              onPressed: _loading ? null : _addAccount,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.darkGreen,
                foregroundColor: Colors.white,
                disabledBackgroundColor: AppColors.orderTile,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(26),
                ),
              ),
              icon: const Icon(Icons.add, size: 18),
              label: Text(AppStrings.trOf(context, 'Add bank account')),
            ),
          ),
        ],
      ),
    );
  }

  Widget _accountTile(int index) {
    final Map<String, dynamic> row = _accounts[index];
    final bool primary = index == _activeIndex;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _setPrimary(index),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.profileCardBg,
          borderRadius: const BorderRadius.all(Radius.circular(16)),
          border: Border.all(
            color: primary ? AppColors.pillBorder : const Color(0x14000000),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _field(row, 'bank_name').isEmpty
                        ? AppStrings.trOf(context, 'Bank account')
                        : _field(row, 'bank_name'),
                    style: AppTextStyles.profileMenuTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (primary)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: const BoxDecoration(
                      color: AppColors.chipBg,
                      borderRadius: BorderRadius.all(Radius.circular(12)),
                    ),
                    child: Text(
                      AppStrings.trOf(context, 'Primary'),
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppColors.iconDark,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            _detailRow(
              AppStrings.trOf(context, 'Account number'),
              _field(row, 'account_number'),
            ),
            _detailRow(
              AppStrings.trOf(context, 'Account holder'),
              _field(row, 'account_houlder_name'),
            ),
            _detailRow(
              AppStrings.trOf(context, 'IFSC'),
              _field(row, 'IFSC_code'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(label, style: AppTextStyles.orderRowLabel),
          ),
          Expanded(
            child: Text(
              value.isEmpty ? '-' : value,
              style: AppTextStyles.orderRowValue,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}