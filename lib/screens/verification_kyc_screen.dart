import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../data/kyc_document.dart';
import '../data/kyc_store.dart';
import '../l10n/app_strings.dart';
import '../services/backend_service.dart';
import '../services/kyc_document_validator.dart';
import '../services/kyc_repository.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../widgets/design_canvas.dart';
import '../widgets/label_text.dart';
import '../widgets/page_header.dart';
import 'kyc_document_viewer_screen.dart';

import '../widgets/app_notice.dart';
/// Verification KYC Screen (Profile → Verification (KYC)).
///
/// Document rows come from Supabase (`seller_verify_your_details`), the same
/// table Step 04 writes during signup. A document already on record is shown
/// as Under Review and cannot be uploaded again here; only a missing (or
/// rejected) slot offers an upload. New files go to the private Supabase
/// `kyc-documents` bucket through [SupabaseKycRepository].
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
                    'Could not load your KYC status. Click the refresh icon to try again.',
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
        title = 'Aadhaar Card';
        message = 'View your Aadhaar document or replace it when needed.';
      case KycDocumentSlot.pan:
        title = 'Pan Card';
        message = 'View your PAN document or replace it when needed.';
      case KycDocumentSlot.business:
        title = 'Farm Ownership Certificate';
        message = 'View your farm proof or replace it when needed.';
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

  static String _messageOf(Object error, {required String fallback}) {
    if (error is ApiException && error.message.isNotEmpty) {
      return error.message;
    }
    return fallback;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.homeBg,
      body: SafeArea(
        bottom: false,
        child: DesignCanvas(
          designWidth: VerificationKycScreen.designWidth,
          designHeight: VerificationKycScreen.designHeight,
          trimTop: VerificationKycScreen.trimTop,
          child: Stack(
            children: [
              Positioned(
                left: 0,
                top: 73,
                child: PageHeader(
                  title: AppStrings.trOf(context, 'Verification (KYC)'),
                ),
              ),

              const Positioned(left: 22, top: 132, child: _KycBanner()),

              Positioned(
                left: 22,
                right: 22,
                top: 235,
                child: Center(
                  child: SizedBox(
                    width: 362,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _DocumentsCard(
                          documents: _documents,
                          onDocTap: _openDoc,
                          refreshing: _loading || _refreshing,
                          onRefresh: () => _load(refreshing: true),
                        ),
                        if (_loadError != null && !_loading)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.info_outline,
                                  size: 14,
                                  color: AppColors.attentionRed,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    _loadError!,
                                    maxLines: 2,
                                    style: AppTextStyles.profileMenuSub
                                        .copyWith(
                                          color: AppColors.attentionRed,
                                          fontSize: 10,
                                        ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(
                            AppStrings.trOf(
                              context,
                              'Your documents are encrypted and only used\nto verify your identity',
                            ),
                            style: AppTextStyles.kycFooter,
                            textAlign: TextAlign.center,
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
      ),
    );
  }
}

/// KYC banner - reflects actual verification state.
class _KycBanner extends StatelessWidget {
  const _KycBanner();

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: KycStore.instance,
      builder: (BuildContext context, _) {
        final bool verified = KycStore.instance.isStoreVerified;
        final bool hasRejected = KycStore.requiredSlots.any(
          (KycDocumentSlot slot) =>
              KycStore.instance.documentFor(slot)?.state ==
              KycDocumentState.rejected,
        );
        final bool hasPending = KycStore.requiredSlots.any((
          KycDocumentSlot slot,
        ) {
          final KycDocumentState? state = KycStore.instance
              .documentFor(slot)
              ?.state;
          return state == KycDocumentState.pendingVerification ||
              state == KycDocumentState.uploaded;
        });

        final String title;
        final String subtitle;
        final Color bg;
        final Color blob;
        final Color titleColor;
        final Color subtitleColor;
        if (verified) {
          title = 'Verified Seller';
          subtitle = 'Buyer see a green tick on your profile';
          bg = AppColors.kycBanner;
          blob = AppColors.kycBlob;
          titleColor = Colors.white;
          subtitleColor = Colors.white.withValues(alpha: 0.9);
        } else if (hasRejected) {
          title = 'Action Required';
          subtitle = 'Re-upload rejected documents to continue verification';
          bg = const Color(0xFFFFF1F0);
          blob = const Color(0xFFFFDAD6);
          titleColor = AppColors.textPrimary;
          subtitleColor = AppColors.textSecondary;
        } else if (hasPending) {
          title = 'Verification in Review';
          subtitle = 'Your documents are being reviewed';
          bg = const Color(0xFFFFF8E6);
          blob = const Color(0xFFFFECC2);
          titleColor = AppColors.textPrimary;
          subtitleColor = AppColors.textSecondary;
        } else {
          title = 'Verification Pending';
          subtitle = 'Submit all required documents for verification';
          bg = const Color(0xFFFFF8E6);
          blob = const Color(0xFFFFECC2);
          titleColor = AppColors.textPrimary;
          subtitleColor = AppColors.textSecondary;
        }

        return Container(
          width: 362,
          height: 86,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: const BorderRadius.all(Radius.circular(22)),
          ),
          child: Stack(
            children: [
              Positioned(
                left: 211,
                top: 0,
                child: Container(
                  width: 151,
                  height: 86,
                  decoration: BoxDecoration(
                    color: blob,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              Positioned(
                left: 16,
                top: 16,
                child: Container(
                  width: 54,
                  height: 54,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: AppColors.orderDivider,
                    borderRadius: BorderRadius.all(Radius.circular(14)),
                  ),
                  child: const Image(
                    image: AssetImage('assets/kyc/ic_shield.png'),
                    width: 29,
                    height: 29,
                  ),
                ),
              ),
              Positioned(
                left: 92,
                top: 22,
                child: LabelText(
                  AppStrings.trOf(context, title),
                  AppTextStyles.kycBannerTitle.copyWith(color: titleColor),
                  width: 190,
                ),
              ),
              Positioned(
                left: 92,
                top: 50,
                child: LabelText(
                  AppStrings.trOf(context, subtitle),
                  AppTextStyles.kycBannerSub.copyWith(color: subtitleColor),
                  width: 210,
                  height: 13,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _CardTitle extends StatelessWidget {
  const _CardTitle();

  @override
  Widget build(BuildContext context) {
    return LabelText(
      AppStrings.trOf(context, 'Documents'),
      AppTextStyles.orderCardTitle,
      height: 22,
    );
  }
}

/// Documents card. Every row shows the backend status plus its allowed action.
///
/// Rows use a real flex layout instead of hand-placed offsets: the tile, text
/// column and action pill always share the same baseline and the status never
/// runs underneath the pill. The card wraps its content so there is no empty
/// white band below the last row.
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
      child: Container(
        key: const ValueKey('kyc-documents-card'),
        width: double.infinity,
        decoration: BoxDecoration(
          color: AppColors.profileCardBg,
          borderRadius: const BorderRadius.all(Radius.circular(20)),
          border: Border.all(color: const Color(0x14000000)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 14, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(child: _CardTitle()),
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
              const SizedBox(height: 6),
              _row(
                slot: KycDocumentSlot.aadhaar,
                title: AppStrings.trOf(context, 'Aadhaar Card'),
                icon: 'assets/kyc/ic_credit_card.png',
                key: const ValueKey('kyc-doc-aadhaar'),
              ),
              const _RowDivider(),
              _row(
                slot: KycDocumentSlot.pan,
                title: AppStrings.trOf(context, 'Pan Card'),
                icon: 'assets/kyc/ic_sim_card.png',
                key: const ValueKey('kyc-doc-pan'),
              ),
              const _RowDivider(),
              _row(
                slot: KycDocumentSlot.business,
                title: AppStrings.trOf(context, 'Farm Ownership Certificate'),
                icon: 'assets/kyc/ic_id_card.png',
                iconColor: AppColors.kycAmberTile,
                twoLineTitle: true,
                key: const ValueKey('kyc-doc-farm'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row({
    required KycDocumentSlot slot,
    required String title,
    required String icon,
    required Key key,
    Color iconColor = AppColors.orderTile,
    bool twoLineTitle = false,
  }) {
    return Material(
      key: key,
      color: Colors.transparent,
      child: InkWell(
        onTap: () => onDocTap(slot),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _DocTile(icon: icon, color: iconColor),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: twoLineTitle
                          ? AppTextStyles.kycDocTitleTwoLines
                          : AppTextStyles.profileMenuTitle,
                      maxLines: twoLineTitle ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 5),
                    _StatusLine(document: _doc(slot)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _ActionPill(document: _doc(slot), onTap: () => onDocTap(slot)),
            ],
          ),
        ),
      ),
    );
  }
}

class _DocTile extends StatelessWidget {
  const _DocTile({required this.icon, this.color = AppColors.orderTile});

  final String icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      height: 36,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color,
        borderRadius: const BorderRadius.all(Radius.circular(11)),
      ),
      child: Image(image: AssetImage(icon), width: 16, height: 16),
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
    final String status = AppStrings.trOf(context, state.label);
    final String suffix = document?.last4 == null
        ? ''
        : ' · ${document!.maskedDisplay}';
    final ({Color background, Color foreground}) palette = _palette(
      document?.state,
    );

    return Text(
      '$status$suffix',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: AppTextStyles.profileMenuSub.copyWith(
        color: palette.foreground,
        fontSize: 11,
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

    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 26,
        constraints: const BoxConstraints(minWidth: 74, maxWidth: 112),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: palette.background,
          borderRadius: const BorderRadius.all(Radius.circular(13)),
          border: Border.all(color: const Color(0x12000000)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(
                color: palette.foreground,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.kycPillText.copyWith(
                  color: palette.foreground,
                  fontSize: 11,
                ),
              ),
            ),
          ],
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
      padding: EdgeInsets.symmetric(horizontal: 2, vertical: 7),
      child: SizedBox(
        height: 1,
        child: DecoratedBox(
          decoration: BoxDecoration(color: Color(0x12000000)),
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
    } catch (_) {
      if (!mounted || !context.mounted) return;
      _showMessage(
        AppStrings.trOf(
          context,
          'Unable to upload document. Please try again.',
        ),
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
        child: Image.memory(
          imageBytes,
          fit: BoxFit.contain,
          width: double.infinity,
          height: 220,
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
            style: AppTextStyles.title,
          ),
          const SizedBox(height: 8),
          Text(
            AppStrings.trOf(context, _messageForState()),
            style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 12),
          _buildStatusBanner(),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            height: 220,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.fieldFill,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.fieldBorder),
            ),
            child: _buildImage(),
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
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
