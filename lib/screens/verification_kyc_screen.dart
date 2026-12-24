import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../data/kyc_document.dart';
import '../data/kyc_store.dart';
import '../data/seller_profile_store.dart';
import '../l10n/app_strings.dart';
import '../services/backend_service.dart';
import '../services/kyc_document_validator.dart';
import '../services/kyc_repository.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import 'kyc_document_viewer_screen.dart';

import '../widgets/app_notice.dart';

/// Verification KYC Screen (Profile → Verification (KYC)).
///
/// Document rows come from Supabase (`seller_verify_your_details`), the same
/// table Step 04 writes during signup. A document already on record is shown
/// as Under Review and cannot be uploaded again here; only a missing (or
/// rejected) slot offers an upload. New files go to the private Supabase
/// `kyc-documents` bucket through [SupabaseKycRepository].
///
/// Visuals follow the "Complete Your KYC" design (banner, progress card,
/// Required Documents list, pinned Submit for Verification button).
/// Logic, keys and repository calls are unchanged.
class VerificationKycScreen extends StatefulWidget {
  const VerificationKycScreen({super.key, this.repository});

  /// Injectable for widget tests; production uses Supabase as source of truth.
  final KycRepository? repository;

  static const double designWidth = 412;
  static const double designHeight = 917;
  static const double trimTop = 49;

  @override
  State<VerificationKycScreen> createState() => _VerificationKycScreenState();
}

// Shared design tokens for this screen.
const Color _kycInk = Color(0xFF111B14);
const Color _kycGreen = Color(0xFF205630);
const Color _kycMuted = Color(0xFF6E7A70);
const Color _kycBorder = Color(0xFFE5E8E0);
const Color _kycPillBg = Color(0xFFDFEFC8);
const Color _kycScreenBg = Color(0xFFFAFBF6);
const Color _kycTractorBrown = Color(0xFF8A6420);

// Info strip texts (as in the design).
const String _kycFormatsText = 'PDF, JPG, PNG';
const String _kycMaxSizeText = 'Max size: 5 MB per file';

const TextStyle _tsHeader = TextStyle(
  color: _kycGreen,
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
  color: Color(0xFFF0F7E9),
  fontSize: 11,
  height: 1.3,
);
const TextStyle _tsCardTitle = TextStyle(
  color: _kycInk,
  fontSize: 13.5,
  fontWeight: FontWeight.w700,
);
const TextStyle _tsSection = TextStyle(
  color: _kycInk,
  fontSize: 16,
  fontWeight: FontWeight.w800,
);
const TextStyle _tsRowTitle = TextStyle(
  color: _kycInk,
  fontSize: 13.5,
  fontWeight: FontWeight.w700,
  height: 1.2,
);
const TextStyle _tsRowSub = TextStyle(
  color: _kycMuted,
  fontSize: 11,
  height: 1.25,
);
const TextStyle _tsSmall = TextStyle(color: _kycMuted, fontSize: 11);

/// "PAN Card" as in the design. Falls back to the translated text when a
/// translation for the old 'Pan Card' key exists, so localisation still works.
String _panCardTitle(BuildContext context) {
  final String translated = AppStrings.trOf(context, 'Pan Card');
  return translated == 'Pan Card' ? 'PAN Card' : translated;
}

class _VerificationKycScreenState extends State<VerificationKycScreen>
    with WidgetsBindingObserver {
  late final KycRepository _repository;

  final Map<KycDocumentSlot, KycDocumentInfo> _documents =
      <KycDocumentSlot, KycDocumentInfo>{};

  /// Only used for an immediate preview after a pick/upload. Never persisted
  /// and never treated as evidence of a verified document.
  final Map<KycDocumentSlot, Uint8List> _previewBytes =
      <KycDocumentSlot, Uint8List>{};

  static const Duration _loadTimeout = Duration(seconds: 12);

  bool _loading = true;
  bool _refreshing = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _repository = widget.repository ?? SupabaseKycRepository();
    _load(showLoading: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      // Review statuses can change outside the app. A resume refresh keeps
      // Verified / Rejected from going stale after an admin decision.
      _load(refreshing: true);
    }
  }

  Future<void> _load({
    bool showLoading = false,
    bool refreshing = false,
  }) async {
    if (!mounted) return;
    if (refreshing) {
      setState(() => _refreshing = true);
    }
    if (showLoading) {
      setState(() {
        _loading = true;
        _loadError = null;
        // Show last known statuses immediately (local cache / in-memory store).
        if (_documents.isEmpty && KycStore.instance.loaded) {
          for (final KycDocumentInfo doc in KycStore.instance.documents) {
            _documents[doc.slot] = doc;
          }
        }
      });
    }

    try {
      // Never leave the header spinner running if a request stalls.
      final List<KycDocumentInfo> documents = await _repository
          .loadDocuments()
          .timeout(_loadTimeout);
      if (!mounted) return;
      KycStore.instance.setDocuments(documents);
      setState(() {
        _documents
          ..clear()
          ..addEntries(
            documents.map(
              (KycDocumentInfo document) =>
                  MapEntry<KycDocumentSlot, KycDocumentInfo>(
                    document.slot,
                    document,
                  ),
            ),
          );
        _loadError = null;
      });
    } catch (error) {
      if (!mounted) return;
      // Fall back to locally cached/in-memory KYC status so uploads don't "disappear".
      final List<KycDocumentInfo> cached = KycStore.instance.documents;
      setState(() {
        if (_documents.isEmpty && cached.isNotEmpty) {
          for (final KycDocumentInfo doc in cached) {
            _documents[doc.slot] = doc;
          }
        }
        _loadError = _documents.isEmpty
            ? _messageOf(
                error,
                fallback:
                    'Could not load your KYC status. Tap the refresh icon to try again.',
              )
            : null;
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _refreshing = false;
        });
      }
    }
  }

  /// Open a document with the actions allowed for its current status.
  void _openDoc(KycDocumentSlot slot) {
    final String title;
    final String message;
    switch (slot) {
      case KycDocumentSlot.aadhaar:
        title = AppStrings.trOf(context, 'Aadhaar Card');
        message = 'View your Aadhaar document or replace it when needed.';
      case KycDocumentSlot.pan:
        title = _panCardTitle(context);
        message = 'View your PAN document or replace it when needed.';
      case KycDocumentSlot.business:
        final bool isLk = SellerProfileStore.instance.countryCode == 'LK';
        title = isLk
            ? 'BR (Business Registration)'
            : AppStrings.trOf(context, 'Farm Ownership Certificate');
        message = isLk
            ? 'View your BR document or replace it when needed.'
            : 'View your farm proof or replace it when needed.';
      case KycDocumentSlot.nic:
        title = AppStrings.trOf(context, 'NIC (National Identity Card)');
        message = 'View your NIC document or replace it when needed.';
      case KycDocumentSlot.tin:
        title = AppStrings.trOf(context, 'TIN Certificate');
        message = 'View your TIN certificate or replace it when needed.';
    }

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (BuildContext ctx) {
        return _DocSheet(
          slot: slot,
          title: title,
          message: message,
          document: _documents[slot],
          localBytes: _previewBytes[slot],
          repository: _repository,
          onUploaded: (KycDocumentInfo document, Uint8List bytes) {
            _onUploaded(slot, document, bytes);
          },
        );
      },
    );
  }

  void _onUploaded(
    KycDocumentSlot slot,
    KycDocumentInfo document,
    Uint8List bytes,
  ) {
    KycStore.instance.upsertDocument(document);
    setState(() {
      _documents[slot] = document;
      _previewBytes[slot] = bytes;
    });
    // The POST response is applied immediately; this silent refresh confirms
    // it and catches any concurrent review-status change.
    _load(showLoading: false);
  }

  /// Documents are sent for review the moment each one is uploaded, so there
  /// is no separate submit request. Once every slot is on record this button
  /// confirms that and refreshes the live status.
  void _onSubmitTap() {
    AppNotice.show(
      context,
      AppStrings.trOf(
        context,
        'Your documents are submitted and under review.',
      ),
    );
    _load(refreshing: true);
  }

  static String _messageOf(Object error, {required String fallback}) {
    if (error is ApiException && error.message.isNotEmpty) {
      return error.message;
    }
    return fallback;
  }

  @override
  Widget build(BuildContext context) {
    final slots = KycStore.requiredSlots;
    final completed = slots.where((slot) {
      final state = _documents[slot]?.state;
      return state == KycDocumentState.uploaded ||
          state == KycDocumentState.pendingVerification ||
          state == KycDocumentState.verified;
    }).length;
    final bool allDone = slots.isNotEmpty && completed == slots.length;
    return Scaffold(
      backgroundColor: _kycScreenBg,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(17, 14, 17, 12),
                children: [
                  _KycHeader(
                    title: AppStrings.trOf(context, 'Verification (KYC)'),
                  ),
                  const SizedBox(height: 15),
                  const _KycBanner(),
                  const SizedBox(height: 17),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: _kycBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                AppStrings.trOf(
                                  context,
                                  'Document Verification',
                                ),
                                style: _tsCardTitle,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '$completed / ${slots.length} '
                              '${AppStrings.trOf(context, 'Completed')}',
                              style: const TextStyle(
                                color: _kycGreen,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 9),
                        LinearProgressIndicator(
                          value: slots.isEmpty ? 0.0 : completed / slots.length,
                          minHeight: 9,
                          borderRadius: BorderRadius.circular(8),
                          backgroundColor: const Color(0xFFE6EBDD),
                          color: _kycGreen,
                        ),
                        if (completed < slots.length) ...[
                          const SizedBox(height: 8),
                          Text(
                            AppStrings.trOf(
                              context,
                              'Upload all required documents to proceed.',
                            ),
                            style: const TextStyle(
                              color: _kycMuted,
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 19),
                  _DocumentsCard(
                    documents: _documents,
                    onDocTap: _openDoc,
                    refreshing: _loading || _refreshing,
                    onRefresh: () => _load(refreshing: true),
                  ),
                  if (_loadError != null && !_loading)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        _loadError!,
                        style: const TextStyle(
                          color: AppColors.attentionRed,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  const SizedBox(height: 15),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEAF3DC),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 16,
                          height: 16,
                          alignment: Alignment.center,
                          decoration: const BoxDecoration(
                            color: Color(0xFF14796A),
                            shape: BoxShape.circle,
                          ),
                          child: const Text(
                            'i',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              height: 1.0,
                            ),
                          ),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text:
                                      '${AppStrings.trOf(context, 'Supported formats')}:',
                                  style: const TextStyle(
                                    color: Color(0xFF1E3A28),
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const TextSpan(
                                  text: ' $_kycFormatsText   •   ',
                                ),
                                TextSpan(
                                  text: AppStrings.trOf(
                                    context,
                                    _kycMaxSizeText,
                                  ),
                                ),
                              ],
                            ),
                            style: const TextStyle(
                              color: Color(0xFF3D4F43),
                              fontSize: 10.5,
                              height: 1.3,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
              ),
            ),
            // Pinned submit area (same position as the design).
            Padding(
              padding: const EdgeInsets.fromLTRB(17, 4, 17, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: double.infinity,
                    height: 44,
                    child: ElevatedButton.icon(
                      key: const ValueKey('kyc-submit'),
                      onPressed: allDone ? _onSubmitTap : null,
                      icon: const Icon(Icons.send_rounded, size: 18),
                      label: Text(
                        AppStrings.trOf(context, 'Submit for Verification'),
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _kycGreen,
                        foregroundColor: Colors.white,
                        disabledBackgroundColor: _kycGreen,
                        disabledForegroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(22),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 9),
                  Text(
                    AppStrings.trOf(
                      context,
                      allDone
                          ? 'All documents are uploaded and sent for review.'
                          : 'Enabled only after all required documents are uploaded.',
                    ),
                    style: _tsSmall,
                    textAlign: TextAlign.center,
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

/// Header: white round back button + green title (same as the design).
class _KycHeader extends StatelessWidget {
  const _KycHeader({required this.title});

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
              child: Icon(Icons.arrow_back, size: 19, color: _kycGreen),
            ),
          ),
        ),
        const SizedBox(width: 19),
        Expanded(
          child: Text(title, style: _tsHeader),
        ),
      ],
    );
  }
}

class _KycBanner extends StatelessWidget {
  const _KycBanner();

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: KycStore.instance,
      builder: (context, _) {
        final states = KycStore.requiredSlots.map(
          (slot) => KycStore.instance.documentFor(slot)?.state,
        );
        final bool verified = KycStore.instance.isStoreVerified;
        final bool rejected = states.contains(KycDocumentState.rejected);
        final bool pending = states.contains(KycDocumentState.pendingVerification) ||
            states.contains(KycDocumentState.uploaded);
        final (title, subtitle) = switch ((verified, rejected, pending)) {
          (true, _, _) => ('Verified Seller', 'Buyers see a green tick on your profile.'),
          (_, true, _) => ('Action Required', 'Re-upload rejected documents to continue verification.'),
          (_, _, true) => ('Verification in Review', 'Your documents are being reviewed.'),
          _ => ('Complete Your KYC', 'Verify your identity to build trust with buyers.'),
        };
        return ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: ColoredBox(
            color: _kycGreen,
            child: Stack(
              children: [
                // Light green curved swoosh at the bottom right.
                Positioned.fill(
                  child: CustomPaint(painter: _SwooshPainter()),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(15, 13, 15, 13),
                  child: Row(
                    children: [
                      const _ShieldBadge(),
                      const SizedBox(width: 20),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              AppStrings.trOf(context, title),
                              style: _tsBannerTitle,
                            ),
                            const SizedBox(height: 6),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 180),
                              child: Text(
                                AppStrings.trOf(context, subtitle),
                                style: _tsBannerSub,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Lime shield tile with a dark green shield + check inside (banner icon).
class _ShieldBadge extends StatelessWidget {
  const _ShieldBadge();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 60,
      height: 64,
      child: ClipPath(
        clipper: _ShieldClipper(),
        child: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFDAF394), Color(0xFFA9DD45)],
            ),
          ),
          alignment: Alignment.center,
          child: Stack(
            alignment: Alignment.center,
            children: const [
              Icon(Icons.shield, size: 36, color: Color(0xFF2B6B3A)),
              Padding(
                padding: EdgeInsets.only(bottom: 2),
                child: Icon(Icons.check, size: 20, color: Color(0xFFB8E554)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShieldClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    final double w = size.width;
    final double h = size.height;
    final Path p = Path()
      ..moveTo(w * 0.5, 0)
      ..cubicTo(w * 0.62, h * 0.06, w * 0.80, h * 0.10, w * 0.93, h * 0.10)
      ..cubicTo(w * 0.98, h * 0.10, w, h * 0.12, w, h * 0.17)
      ..lineTo(w, h * 0.55)
      ..cubicTo(w, h * 0.78, w * 0.75, h * 0.92, w * 0.5, h)
      ..cubicTo(w * 0.25, h * 0.92, 0, h * 0.78, 0, h * 0.55)
      ..lineTo(0, h * 0.17)
      ..cubicTo(0, h * 0.12, w * 0.02, h * 0.10, w * 0.07, h * 0.10)
      ..cubicTo(w * 0.20, h * 0.10, w * 0.38, h * 0.06, w * 0.5, 0)
      ..close();
    return p;
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

class _SwooshPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final Path path = Path()
      ..moveTo(w * 0.657, h * 0.95)
      ..quadraticBezierTo(w * 0.82, h * 0.60, w, h * 0.54)
      ..lineTo(w, h)
      ..lineTo(w * 0.80, h)
      ..close();
    canvas.drawPath(path, Paint()..color = const Color(0xFF4A7F3E));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Outline glyphs drawn to match the design (ID card, document, tractor,
/// upload). Drawn in a 24x24 box and scaled to the requested size.
enum _KycGlyph { idCard, document, tractor, upload }

class _KycGlyphIcon extends StatelessWidget {
  const _KycGlyphIcon({
    required this.glyph,
    required this.color,
    this.size = 28,
    this.strokeWidth = 1.8,
  });

  final _KycGlyph glyph;
  final Color color;
  final double size;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _GlyphPainter(glyph, color, strokeWidth),
      ),
    );
  }
}

class _GlyphPainter extends CustomPainter {
  _GlyphPainter(this.glyph, this.color, this.strokeWidth);

  final _KycGlyph glyph;
  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final double s = size.width / 24.0;
    canvas.scale(s, s);
    final Paint p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    switch (glyph) {
      case _KycGlyph.idCard:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(3, 4.5, 21, 19.5),
            const Radius.circular(2.6),
          ),
          p,
        );
        canvas.drawCircle(const Offset(8.4, 10.2), 1.9, p);
        final Path shoulders = Path()
          ..moveTo(5.4, 16)
          ..quadraticBezierTo(5.4, 13.2, 8.4, 13.2)
          ..quadraticBezierTo(11.4, 13.2, 11.4, 16);
        canvas.drawPath(shoulders, p);
        canvas.drawLine(const Offset(14.2, 9.6), const Offset(18.2, 9.6), p);
        canvas.drawLine(const Offset(14.2, 12.4), const Offset(18.2, 12.4), p);
        canvas.drawLine(const Offset(14.2, 15.2), const Offset(17, 15.2), p);
      case _KycGlyph.document:
        final Path doc = Path()
          ..moveTo(7, 3)
          ..lineTo(14, 3)
          ..lineTo(19, 8)
          ..lineTo(19, 19.5)
          ..quadraticBezierTo(19, 21, 17.5, 21)
          ..lineTo(7, 21)
          ..quadraticBezierTo(5.5, 21, 5.5, 19.5)
          ..lineTo(5.5, 4.5)
          ..quadraticBezierTo(5.5, 3, 7, 3);
        canvas.drawPath(doc, p);
        canvas.drawPath(
          Path()
            ..moveTo(14, 3)
            ..lineTo(14, 8)
            ..lineTo(19, 8),
          p,
        );
        canvas.drawLine(const Offset(8.8, 12.4), const Offset(15.8, 12.4), p);
        canvas.drawLine(const Offset(8.8, 15.4), const Offset(15.8, 15.4), p);
        canvas.drawLine(const Offset(8.8, 18.2), const Offset(13, 18.2), p);
      case _KycGlyph.tractor:
        // Big rear wheel + hub.
        canvas.drawCircle(const Offset(7.2, 16.6), 4.1, p);
        canvas.drawCircle(const Offset(7.2, 16.6), 1.3, p);
        // Small front wheel + hub.
        canvas.drawCircle(const Offset(19.2, 18.2), 2.4, p);
        canvas.drawCircle(const Offset(19.2, 18.2), 0.7, p);
        // Cabin.
        canvas.drawPath(
          Path()
            ..moveTo(3.6, 12.6)
            ..lineTo(3.6, 5)
            ..lineTo(9.8, 5)
            ..lineTo(11.2, 9.6),
          p,
        );
        // Hood.
        canvas.drawPath(
          Path()
            ..moveTo(10.2, 9.6)
            ..lineTo(20.6, 9.6)
            ..lineTo(20.6, 15.8),
          p,
        );
        // Chassis between the wheels and the exhaust pipe.
        canvas.drawLine(const Offset(11.2, 16.6), const Offset(16.8, 16.6), p);
        canvas.drawLine(const Offset(17, 9.6), const Offset(17, 5.6), p);
      case _KycGlyph.upload:
        canvas.drawLine(const Offset(12, 15), const Offset(12, 4.8), p);
        canvas.drawPath(
          Path()
            ..moveTo(7.6, 9)
            ..lineTo(12, 4.6)
            ..lineTo(16.4, 9),
          p,
        );
        canvas.drawPath(
          Path()
            ..moveTo(4.6, 14)
            ..lineTo(4.6, 19.4)
            ..lineTo(19.4, 19.4)
            ..lineTo(19.4, 14),
          p,
        );
    }
  }

  @override
  bool shouldRepaint(covariant _GlyphPainter old) =>
      old.glyph != glyph || old.color != color || old.strokeWidth != strokeWidth;
}

/// Documents card. Every row shows the backend status plus its allowed action.
///
/// The "Required Documents" heading (with the refresh icon) sits above the
/// card, as in the design. Rows use a real flex layout: the tile, text column
/// and action pill always share the same baseline and the status never runs
/// underneath the pill. The card wraps its content so there is no empty white
/// band below the last row.
class _DocumentsCard extends StatelessWidget {
  const _DocumentsCard({
    required this.documents,
    required this.onDocTap,
    required this.refreshing,
    required this.onRefresh,
  });

  final Map<KycDocumentSlot, KycDocumentInfo> documents;
  final ValueChanged<KycDocumentSlot> onDocTap;
  final bool refreshing;
  final VoidCallback onRefresh;

  KycDocumentInfo? _doc(KycDocumentSlot slot) => documents[slot];

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    AppStrings.trOf(context, 'Required Documents'),
                    style: _tsSection,
                  ),
                ),
                SizedBox(
                  width: 26,
                  height: 26,
                  child: refreshing
                      ? const Center(
                          child: SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      : IconButton(
                          key: const ValueKey('kyc-refresh'),
                          onPressed: onRefresh,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          icon: const Icon(
                            Icons.refresh,
                            size: 18,
                            color: AppColors.darkGreen,
                          ),
                          tooltip: AppStrings.trOf(
                            context,
                            'Refresh KYC status',
                          ),
                        ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 13),
          Container(
            key: const ValueKey('kyc-documents-card'),
            width: double.infinity,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: const BorderRadius.all(Radius.circular(20)),
              border: Border.all(color: _kycBorder),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(13, 2, 11, 2),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (int i = 0; i < KycStore.requiredSlots.length; i++) ...[
                    _rowForSlot(context, KycStore.requiredSlots[i]),
                    if (i != KycStore.requiredSlots.length - 1)
                      const _RowDivider(),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _rowForSlot(BuildContext context, KycDocumentSlot slot) {
    switch (slot) {
      case KycDocumentSlot.aadhaar:
        return _row(
          slot: slot,
          title: AppStrings.trOf(context, 'Aadhaar Card'),
          glyph: _KycGlyph.idCard,
          subtitle: AppStrings.trOf(context, 'Upload your identity proof'),
          key: const ValueKey('kyc-doc-aadhaar'),
        );
      case KycDocumentSlot.pan:
        return _row(
          slot: slot,
          title: _panCardTitle(context),
          glyph: _KycGlyph.document,
          subtitle: AppStrings.trOf(context, 'Upload your PAN document'),
          key: const ValueKey('kyc-doc-pan'),
        );
      case KycDocumentSlot.business:
        final bool isLk = SellerProfileStore.instance.countryCode == 'LK';
        return _row(
          slot: slot,
          title: isLk
              ? 'BR (Business Registration)'
              : AppStrings.trOf(context, 'Farm Ownership Certificate'),
          glyph: _KycGlyph.tractor,
          subtitle: isLk
              ? 'Upload your BR certificate (if available)'
              : AppStrings.trOf(context, 'Proof of farm ownership or cultivation'),
          tileColor: AppColors.kycAmberTile,
          glyphColor: _kycTractorBrown,
          key: const ValueKey('kyc-doc-farm'),
        );
      case KycDocumentSlot.nic:
        return _row(
          slot: slot,
          title: AppStrings.trOf(context, 'NIC (National Identity Card)'),
          glyph: _KycGlyph.idCard,
          subtitle: AppStrings.trOf(context, 'Upload your identity proof'),
          key: const ValueKey('kyc-doc-nic'),
        );
      case KycDocumentSlot.tin:
        return _row(
          slot: slot,
          title: AppStrings.trOf(context, 'TIN Certificate'),
          glyph: _KycGlyph.document,
          subtitle: AppStrings.trOf(context, 'Upload your TIN certificate'),
          key: const ValueKey('kyc-doc-tin'),
        );
    }
  }

  Widget _row({
    required KycDocumentSlot slot,
    required String title,
    required _KycGlyph glyph,
    required String subtitle,
    required Key key,
    Color tileColor = AppColors.orderTile,
    Color glyphColor = _kycGreen,
  }) {
    return Material(
      key: key,
      color: Colors.transparent,
      child: InkWell(
        onTap: () => onDocTap(slot),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _DocTile(glyph: glyph, color: tileColor, glyphColor: glyphColor),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: _tsRowTitle,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: _tsRowSub,
                    ),
                    const SizedBox(height: 6),
                    _StatusLine(document: _doc(slot)),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              _ActionPill(document: _doc(slot), onTap: () => onDocTap(slot)),
            ],
          ),
        ),
      ),
    );
  }
}

class _DocTile extends StatelessWidget {
  const _DocTile({
    required this.glyph,
    this.color = AppColors.orderTile,
    this.glyphColor = _kycGreen,
  });

  final _KycGlyph glyph;
  final Color color;
  final Color glyphColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 50,
      height: 50,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color,
        borderRadius: const BorderRadius.all(Radius.circular(15)),
      ),
      child: _KycGlyphIcon(glyph: glyph, color: glyphColor, size: 29),
    );
  }
}

({Color background, Color foreground}) _palette(KycDocumentState? state) {
  return switch (state) {
    KycDocumentState.pendingVerification => (
      background: AppColors.kycAmberTile,
      foreground: AppColors.kycAmberText,
    ),
    KycDocumentState.verified => (
      background: AppColors.verifiedBg,
      foreground: AppColors.kycVerifiedText,
    ),
    KycDocumentState.rejected => (
      background: AppColors.attentionRedBg,
      foreground: AppColors.attentionRed,
    ),
    KycDocumentState.uploaded => (
      background: AppColors.orderTile,
      foreground: AppColors.darkGreen,
    ),
    _ => (background: AppColors.orderTile, foreground: AppColors.darkGreen),
  };
}

/// Status text, with a masked suffix only when the backend supplied last4.
class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.document});

  final KycDocumentInfo? document;

  @override
  Widget build(BuildContext context) {
    final KycDocumentState state =
        document?.state ?? KycDocumentState.notSubmitted;
    final bool missing = state == KycDocumentState.notSubmitted;
    final String status = AppStrings.trOf(
      context,
      missing ? 'Not Uploaded' : state.label,
    );
    final String suffix = document?.last4 == null
        ? ''
        : ' · ${document!.maskedDisplay}';
    final ({Color background, Color foreground}) palette = _palette(
      document?.state,
    );

    final Color foreground = missing
        ? const Color(0xFFB8700A)
        : palette.foreground;
    final Color iconColor = missing
        ? const Color(0xFFE08A00)
        : palette.foreground;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: missing ? const Color(0xFFFFEFC8) : palette.background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(missing ? Icons.error : Icons.circle, size: 12, color: iconColor),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              '$status$suffix',
              style: AppTextStyles.profileMenuSub.copyWith(
                color: foreground,
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                height: 1.2,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Action pill: Upload exists only when no document is on record.
class _ActionPill extends StatelessWidget {
  const _ActionPill({required this.document, required this.onTap});

  final KycDocumentInfo? document;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final KycDocumentState state =
        document?.state ?? KycDocumentState.notSubmitted;
    final KycDocumentAction action = state.primaryAction;
    final String label = AppStrings.trOf(context, action.label);
    final ({Color background, Color foreground}) palette = _palette(
      document?.state,
    );

    final bool missing = state == KycDocumentState.notSubmitted;
    return Material(
      color: missing ? _kycPillBg : palette.background,
      borderRadius: BorderRadius.circular(24),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Container(
          constraints: const BoxConstraints(minHeight: 37, maxWidth: 100),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              missing
                  ? _KycGlyphIcon(
                      glyph: _KycGlyph.upload,
                      color: palette.foreground,
                      size: 18,
                      strokeWidth: 2.4,
                    )
                  : Icon(
                      Icons.description_outlined,
                      size: 17,
                      color: palette.foreground,
                    ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  style: AppTextStyles.kycPillText.copyWith(
                    color: palette.foreground,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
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

class _RowDivider extends StatelessWidget {
  const _RowDivider();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: 2, vertical: 0),
      child: SizedBox(
        height: 1,
        child: DecoratedBox(
          decoration: BoxDecoration(color: Color(0x14000000)),
        ),
      ),
    );
  }
}

/// Document detail/preview/replace bottom sheet.
class _DocSheet extends StatefulWidget {
  const _DocSheet({
    required this.slot,
    required this.title,
    required this.message,
    required this.document,
    required this.repository,
    required this.onUploaded,
    this.localBytes,
  });

  final KycDocumentSlot slot;
  final String title;
  final String message;
  final KycDocumentInfo? document;
  final Uint8List? localBytes;
  final KycRepository repository;
  final void Function(KycDocumentInfo document, Uint8List bytes) onUploaded;

  @override
  State<_DocSheet> createState() => _DocSheetState();
}

class _DocSheetState extends State<_DocSheet> {
  bool _saving = false;
  bool _viewing = false;
  Uint8List? _remotePreviewBytes;
  bool _loadingPreview = false;

  KycDocumentInfo? get _document => widget.document;
  bool get _isEmpty =>
      _document == null || _document!.state == KycDocumentState.notSubmitted;
  bool get _isRejected => _document?.state == KycDocumentState.rejected;

  bool get _hasLocalPreview {
    final Uint8List? bytes = widget.localBytes;
    return bytes != null && bytes.isNotEmpty;
  }

  bool get _hasRemotePreview {
    final Uint8List? bytes = _remotePreviewBytes;
    return bytes != null && bytes.isNotEmpty;
  }

  /// A document row exists but has no retrievable Storage object (legacy rows
  /// saved only a file name). It can never be viewed, so offer a re-upload
  /// instead of leaving the seller with a dead-end "not available" message.
  bool get _needsReupload =>
      !_isEmpty &&
      !_isRejected &&
      !_hasLocalPreview &&
      !_hasRemotePreview &&
      (_document?.id ?? '').trim().isEmpty;

  @override
  void initState() {
    super.initState();
    _loadRemotePreview();
  }

  Future<void> _loadRemotePreview() async {
    final Uint8List? local = widget.localBytes;
    if (local != null && local.isNotEmpty) return;
    final KycDocumentInfo? document = _document;
    final String? id = document?.id?.trim();
    if (document == null || id == null || id.isEmpty) return;
    if (_nameIsPdf(document.filename)) return;

    setState(() => _loadingPreview = true);
    try {
      final String? signedUrl = await widget.repository.viewUrl(id);
      if (!mounted) return;
      if (signedUrl == null || signedUrl.isEmpty) {
        setState(() => _loadingPreview = false);
        return;
      }
      final Uri uri = Uri.parse(signedUrl);
      if (uri.scheme.toLowerCase() != 'https') {
        setState(() => _loadingPreview = false);
        return;
      }
      final http.Response response = await http
          .get(
            uri,
            headers: const <String, String>{'Accept': 'image/*,*/*;q=0.8'},
          )
          .timeout(const Duration(seconds: 20));
      if (!mounted) return;
      if (response.statusCode < 200 || response.statusCode >= 300) {
        setState(() => _loadingPreview = false);
        return;
      }
      final Uint8List bytes = response.bodyBytes;
      if (bytes.isEmpty || _isPdfBytes(bytes)) {
        setState(() => _loadingPreview = false);
        return;
      }
      setState(() {
        _remotePreviewBytes = bytes;
        _loadingPreview = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingPreview = false);
    }
  }

  void _showMessage(String message) {
    if (!mounted || !context.mounted) return;
    AppNotice.show(context, message);
  }

  Future<bool> _confirmReplace() async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(AppStrings.trOf(ctx, 'Replace document?')),
        content: Text(
          AppStrings.trOf(
            ctx,
            'The new file replaces the current one and will be sent for verification again.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(AppStrings.trOf(ctx, 'Cancel')),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(AppStrings.trOf(ctx, 'Continue')),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  /// One action: pick, validate and upload/replace in a single step.
  Future<void> _attach({required bool replacing}) async {
    if (_saving || _viewing) return;
    // Allow replace for under-review docs (seller may need to fix a broken/missing file).
    // Only verified/approved docs stay locked.
    if (_document?.state == KycDocumentState.verified) {
      _showMessage(
        AppStrings.trOf(
          context,
          'This document is already verified and cannot be uploaded again.',
        ),
      );
      return;
    }
    if (replacing && !_isEmpty && !_isRejected) {
      if (!await _confirmReplace()) return;
    }
    if (!mounted || !context.mounted) return;

    setState(() => _saving = true);
    try {
      // Same formats as Step 04: a seller who picked a PDF during signup must
      // be able to pick the same kind of file here for a missing slot.
      final List<PlatformFile> pickedFiles = await FilePicker.pickFiles(
        dialogTitle: AppStrings.trOf(context, 'Select document'),
        type: FileType.custom,
        allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png', 'webp', 'heic'],
      );
      if (pickedFiles.isEmpty || !mounted || !context.mounted) return;
      final PlatformFile picked = pickedFiles.first;

      final Uint8List bytes = await picked.readAsBytes();
      if (!mounted || !context.mounted) return;
      if (bytes.isEmpty) {
        _showMessage(
          AppStrings.trOf(
            context,
            'Could not read that document. Try another file.',
          ),
        );
        return;
      }
      final String mimeType = _mimeFromName(picked.name);

      final KycDocumentIssue? issue = await KycDocumentValidator.check(
        bytes,
        mimeType: mimeType,
        filename: picked.name,
      );
      if (!mounted || !context.mounted) return;
      if (issue != null) {
        _showMessage(
          AppStrings.trOf(context, KycDocumentValidator.messageFor(issue)),
        );
        return;
      }

      final KycDocumentInfo document = await widget.repository.uploadDocument(
        slot: widget.slot,
        bytes: bytes,
        filename: picked.name,
        contentType: mimeType,
      );
      if (!mounted || !context.mounted) return;
      widget.onUploaded(document, bytes);
      Navigator.pop(context);
    } on ApiException catch (error) {
      if (!mounted || !context.mounted) return;
      _showMessage(error.message);
    } catch (error) {
      debugPrint('[KYC] upload failed: $error');
      if (!mounted || !context.mounted) return;
      final String detail = error.toString().trim();
      _showMessage(
        detail.isEmpty
            ? AppStrings.trOf(context, 'Unable to upload document. Please try again.')
            : 'Unable to upload document. $detail',
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  static String _mimeFromName(String name) {
    final String ext = name.split('.').last.toLowerCase();
    return switch (ext) {
      'png' => 'image/png',
      'webp' => 'image/webp',
      'heic' || 'heif' => 'image/heic',
      'pdf' => 'application/pdf',
      _ => 'image/jpeg',
    };
  }

  /// Opens the uploaded document in the secure in-app viewer
  /// ([KycDocumentViewerScreen]). Supports PDF and image documents; retrieval
  /// (short-lived signed URL + download) happens inside the viewer, which
  /// shows its own loading indicator and recoverable error states. Previously
  /// this launched an external app on a malformed URL, so nothing opened
  /// (BUG-020). Other slots share this path and are unaffected.
  Future<void> _view() async {
    final KycDocumentInfo? document = _document;
    if (_viewing) return;
    final String? documentId = document?.id?.trim();
    final Uint8List? localBytes = widget.localBytes;
    final bool hasLocal = localBytes != null && localBytes.isNotEmpty;

    // No retrievable document on record (no storage object) and no local
    // preview. If the document was already submitted/reviewed, don't ask to
    // re-upload; the file may still be processing or the URL unavailable.
    if ((documentId == null || documentId.isEmpty) && !hasLocal) {
      final KycDocumentState state =
          document?.state ?? KycDocumentState.notSubmitted;
      final bool wasSubmitted = state == KycDocumentState.pendingVerification ||
          state == KycDocumentState.uploaded ||
          state == KycDocumentState.verified;
      _showMessage(
        AppStrings.trOf(
          context,
          wasSubmitted
              ? 'Document is being processed. Please try again shortly.'
              : 'This document is not available. Please re-upload it.',
        ),
      );
      return;
    }
    if (!mounted || !context.mounted) return;

    setState(() => _viewing = true);
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (BuildContext _) => KycDocumentViewerScreen(
            title: widget.title,
            filename: document?.filename,
            documentId: (documentId == null || documentId.isEmpty)
                ? null
                : documentId,
            localBytes: hasLocal ? localBytes : null,
            repository: widget.repository,
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _viewing = false);
    }
  }

  Widget _buildImage() {
    final Uint8List? imageBytes = widget.localBytes ?? _remotePreviewBytes;
    if (imageBytes != null && imageBytes.isNotEmpty) {
      // PDFs cannot be rendered by Image.memory; show a PDF fallback with action.
      if (_isPdfBytes(imageBytes) || _nameIsPdf(_document?.filename)) {
        return _previewFallback();
      }
      return ClipRRect(
        borderRadius: BorderRadius.circular(16),
        // BoxFit.contain keeps the WHOLE document visible, never cropped.
        child: Image.memory(
          imageBytes,
          fit: BoxFit.contain,
          width: double.infinity,
          height: _previewHeight,
          gaplessPlayback: true,
          errorBuilder: (BuildContext context, Object error, StackTrace? st) =>
              _previewFallback(),
        ),
      );
    }
    if (_loadingPreview) {
      return const SizedBox(
        height: 120,
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    return _previewFallback();
  }

  static const double _previewHeight = 280;

  Widget _previewFallback() {
    if (_isEmpty) {
      return Text(
        AppStrings.trOf(context, 'No image uploaded yet'),
        style: AppTextStyles.profileMenuSub,
        textAlign: TextAlign.center,
      );
    }

    final String name = (_document?.filename ?? '').trim();
    final bool isPdf = _nameIsPdf(name);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isPdf ? Icons.picture_as_pdf : Icons.description_outlined,
            size: 42,
            color: AppColors.darkGreen,
          ),
          const SizedBox(height: 8),
          Text(
            name.isNotEmpty
                ? name
                : AppStrings.trOf(context, 'Uploaded document'),
            style: AppTextStyles.profileMenuSub.copyWith(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w600,
            ),
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 6),
          Text(
            AppStrings.trOf(
              context,
              isPdf
                  ? 'Preview is not available here. Open the PDF to view it.'
                  : 'Preview could not be loaded. You can still open the document.',
            ),
            style: AppTextStyles.profileMenuSub,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _viewing ? null : _view,
            icon: Icon(isPdf ? Icons.open_in_new : Icons.visibility_outlined, size: 18),
            label: Text(AppStrings.trOf(context, isPdf ? 'Open PDF' : 'Open Document')),
          ),
        ],
      ),
    );
  }

  static bool _nameIsPdf(String? name) =>
      (name ?? '').trim().toLowerCase().endsWith('.pdf');

  static bool _isPdfBytes(Uint8List bytes) {
    return bytes.length >= 4 &&
        bytes[0] == 0x25 && // %
        bytes[1] == 0x50 && // P
        bytes[2] == 0x44 && // D
        bytes[3] == 0x46; // F
  }

  String _messageForState() {
    final bool hasImage = !_isEmpty;
    final String docName = switch (widget.slot) {
      KycDocumentSlot.aadhaar => 'Aadhaar',
      KycDocumentSlot.pan => 'PAN',
      KycDocumentSlot.business => 'Farm Ownership Certificate',
      KycDocumentSlot.nic => 'NIC',
      KycDocumentSlot.tin => 'TIN',
    };

    if (!hasImage) {
      return 'Upload your $docName image below.';
    }
    return 'Your $docName image is shown below. Tap Edit to update it.';
  }

  Widget _buildStatusBanner() {
    final KycDocumentState state =
        _document?.state ?? KycDocumentState.notSubmitted;
    final ({Color background, Color foreground}) palette = _palette(state);
    final String details =
        _document?.rejectionReason ??
        _document?.filename ??
        AppStrings.trOf(context, 'Nothing submitted yet');

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: palette.background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            state == KycDocumentState.rejected
                ? Icons.error_outline
                : state == KycDocumentState.verified
                ? Icons.check_circle_outline
                : Icons.schedule,
            size: 16,
            color: palette.foreground,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppStrings.trOf(context, state.label),
                  style: AppTextStyles.kycPillText.copyWith(
                    color: palette.foreground,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  details,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.profileMenuSub.copyWith(
                    color: palette.foreground,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          if (_document?.last4 != null)
            Text(
              _document!.maskedDisplay,
              style: AppTextStyles.profileMenuSub.copyWith(
                color: palette.foreground,
              ),
            ),
        ],
      ),
    );
  }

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
            AppStrings.trOf(context, widget.title),
            style: AppTextStyles.title.copyWith(fontSize: 17),
          ),
          const SizedBox(height: 8),
          Text(
            AppStrings.trOf(context, _messageForState()),
            style: AppTextStyles.body.copyWith(
              color: AppColors.textSecondary,
              fontSize: 12.5,
            ),
          ),
          const SizedBox(height: 12),
          _buildStatusBanner(),
          const SizedBox(height: 12),
          // Tapping the preview opens the whole document full screen.
          GestureDetector(
            key: const ValueKey('kyc-preview-open'),
            behavior: HitTestBehavior.opaque,
            onTap: _isEmpty || _saving || _viewing ? null : _view,
            child: Container(
              width: double.infinity,
              height: _previewHeight,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.fieldFill,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.fieldBorder),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  _buildImage(),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _saving || _viewing
                  ? null
                  : _isEmpty || _isRejected
                  ? () => _attach(replacing: false)
                  : _view,
              style: ElevatedButton.styleFrom(
                backgroundColor: _isRejected
                    ? AppColors.attentionRed
                    : AppColors.darkGreen,
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: _saving || _viewing
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Text(
                      AppStrings.trOf(
                        context,
                        _isEmpty
                            ? 'Attach Document'
                            : _isRejected
                            ? 'Re-upload Document'
                            : 'View Document',
                      ),
                      maxLines: 1,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 14),
                    ),
            ),
          ),
          // Allow replace for under-review docs too (e.g. missing/broken storage file).
          // Verified docs remain view-only.
          if (_isRejected || _needsReupload || _document?.state == KycDocumentState.pendingVerification) ...[
            const SizedBox(height: 4),
            SizedBox(
              width: double.infinity,
              child: TextButton(
                onPressed: _saving || _viewing
                    ? null
                    : () => _attach(replacing: true),
                child: Text(
                  AppStrings.trOf(
                    context,
                    _isRejected
                        ? 'Replace Document'
                        : _document?.state == KycDocumentState.pendingVerification
                            ? 'Replace Document'
                            : 'Re-upload Document',
                  ),
                  style: const TextStyle(fontSize: 13),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}