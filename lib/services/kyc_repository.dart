import 'package:flutter/foundation.dart';

import '../data/api_error.dart' as api_error;
import '../data/kyc_document.dart';
import '../data/seller_profile_store.dart';
import '../data/session_store.dart';
import '../data/supabase_kyc_storage.dart';
import '../data/supabase_product_api.dart';
import 'auth_flow.dart';
import 'backend_service.dart';
import 'edge_api.dart';

/// Contract used by KYC screens so widget tests can supply fake data.
abstract class KycRepository {
  /// Backend-confirmed documents for the signed-in seller.
  Future<List<KycDocumentInfo>> loadDocuments();

  /// Uploads or replaces one document and returns the server's new row.
  Future<KycDocumentInfo> uploadDocument({
    required KycDocumentSlot slot,
    required Uint8List bytes,
    required String filename,
    String? contentType,
  });

  /// Short-lived signed URL for an authenticated preview, when supported.
  Future<String?> viewUrl(String documentId);
}

/// Metadata written after a successful backend upload. Only the file name is
/// stored in Supabase — never document bytes, URLs or a full Aadhaar number.
abstract class KycMetadataSink {
  Future<void> saveDocumentName(KycDocumentSlot slot, String filename);
}

/// Maps one slot to the matching `saveVerifyDetails` filename argument.
Map<String, String> kycFilenamePayload(KycDocumentSlot slot, String filename) {
  final String safe = KycDocumentInfo.safeFilename(filename) ?? '';
  return switch (slot) {
    KycDocumentSlot.aadhaar => <String, String>{'aadhaarFileName': safe},
    KycDocumentSlot.pan => <String, String>{'panFileName': safe},
    KycDocumentSlot.business => <String, String>{'businessFileName': safe},
  };
}

class SupabaseKycMetadataSink implements KycMetadataSink {
  SupabaseKycMetadataSink({SupabaseProductApi? api})
    : _api = api ?? SupabaseProductApi();

  final SupabaseProductApi _api;

  @override
  Future<void> saveDocumentName(KycDocumentSlot slot, String filename) async {
    final Map<String, String> payload = kycFilenamePayload(slot, filename);
    await _api.saveVerifyDetails(
      aadhaarFileName: payload['aadhaarFileName'],
      panFileName: payload['panFileName'],
      businessFileName: payload['businessFileName'],
    );
  }
}

/// Supabase-backed repository used by Profile -> Verification (KYC).
///
/// Supabase is the single source of truth: Step 04 writes the file names and
/// `kyc_status='submitted'`, and this class uploads new documents to the
/// private `kyc-documents` bucket. A slot that is already on record is shown
/// as Under Review and can never be uploaded again here; only a rejected
/// document may be replaced.
class SupabaseKycRepository implements KycRepository {
  SupabaseKycRepository({
    SupabaseProductApi? api,
    SupabaseKycStorage? storage,
    SellerProfileStore? profileStore,
  }) : _api = api ?? SupabaseProductApi(),
       _storage = storage ?? SupabaseKycStorage(),
       _profile = profileStore ?? SellerProfileStore.instance;

  final SupabaseProductApi _api;
  final SupabaseKycStorage _storage;
  final SellerProfileStore _profile;

  /// The Firebase UID after OTP login. Before that, Step 04 may have written
  /// the row under the pre-OTP registration id — accept both so a seller
  /// restored from local storage still sees their documents. A debug test
  /// session also accepts the owner resolved from the matched seller profile,
  /// which is where an earlier genuine login stored the row.
  List<String> get _identityCandidates {
    final Set<String> ids = <String>{
      AuthFlow.instance.firebaseUid ?? '',
      SessionStore.instance.serverDataOwnerId,
      _profile.userId,
      _profile.registrationId,
    };
    return ids
        .map((String id) => id.trim())
        .where((String id) => id.isNotEmpty)
        .toList(growable: false);
  }

  String get _ownerId {
    final String resolved = SessionStore.instance.serverDataOwnerId;
    if (resolved.isNotEmpty) return resolved;
    for (final String id in _identityCandidates) {
      // Prefer the stable Firebase UID when both identities are available.
      if (id.length == 28) return id;
    }
    if (_identityCandidates.isNotEmpty) return _identityCandidates.first;
    throw ApiException(401, 'Please sign in again before uploading documents.');
  }

  @override
  Future<List<KycDocumentInfo>> loadDocuments() async {
    final List<String> ids = _identityCandidates;
    if (ids.isEmpty) return const <KycDocumentInfo>[];
    final Map<String, dynamic>? row = await _api.getVerificationForUsers(ids);
    if (row == null) return const <KycDocumentInfo>[];

    final List<KycDocumentInfo> documents = KycDocumentSlot.values
        .map(
          (KycDocumentSlot slot) =>
              KycDocumentInfo.fromVerificationRow(row, slot),
        )
        .where((KycDocumentInfo document) => document.isSubmitted)
        .toList(growable: false);

    // Legacy rows can carry a filename without a `*_storage_path`. Recover the
    // object from this owner's bucket folder so View still opens the file.
    final List<KycDocumentInfo> resolved = <KycDocumentInfo>[];
    for (final KycDocumentInfo document in documents) {
      if ((document.id ?? '').trim().isNotEmpty) {
        resolved.add(document);
        continue;
      }
      String? recovered;
      for (final String owner in ids) {
        recovered = await _storage.findObject(
          ownerId: owner,
          prefix: '${document.slot.name}_',
        );
        if (recovered != null && recovered.isNotEmpty) break;
      }
      resolved.add(
        recovered == null || recovered.isEmpty
            ? document
            : KycDocumentInfo(
                slot: document.slot,
                state: document.state,
                id: recovered,
                filename: document.filename,
                sizeBytes: document.sizeBytes,
                createdAt: document.createdAt,
                last4: document.last4,
                rejectionReason: document.rejectionReason,
              ),
      );
    }
    return resolved;
  }

  @override
  Future<KycDocumentInfo> uploadDocument({
    required KycDocumentSlot slot,
    required Uint8List bytes,
    required String filename,
    String? contentType,
  }) async {
    // Server-side guard, not just a hidden UI button: an already submitted
    // document must never be replaced while it is under review. Legacy rows
    // with no stored object (empty id) are the exception: there is nothing to
    // preserve, and re-uploading is the only way to make the document
    // viewable again (BUG-020).
    final List<KycDocumentInfo> existing = await loadDocuments();
    for (final KycDocumentInfo document in existing) {
      final bool hasStoredObject = (document.id ?? '').trim().isNotEmpty;
      if (document.slot == slot &&
          document.state != KycDocumentState.rejected &&
          hasStoredObject) {
        throw ApiException(
          409,
          'This document is already uploaded and under review. '
          'It cannot be uploaded again.',
        );
      }
    }

    final String path = await _storage.upload(
      ownerId: _ownerId,
      slot: slot,
      filename: filename,
      bytes: bytes,
      contentType: contentType,
    );
    final String safeName = KycDocumentInfo.safeFilename(filename) ?? filename;
    final Map<String, String> payload = kycFilenamePayload(slot, safeName);

    await _api.saveVerifyDetails(
      aadhaarFileName: payload['aadhaarFileName'],
      panFileName: payload['panFileName'],
      businessFileName: payload['businessFileName'],
      aadhaarStoragePath: slot == KycDocumentSlot.aadhaar ? path : null,
      panStoragePath: slot == KycDocumentSlot.pan ? path : null,
      businessStoragePath: slot == KycDocumentSlot.business ? path : null,
      kycStatus: 'submitted',
    );

    return KycDocumentInfo(
      slot: slot,
      state: KycDocumentState.pendingVerification,
      id: path,
      filename: safeName,
      sizeBytes: bytes.length,
      createdAt: DateTime.now().toUtc(),
    );
  }

  @override
  Future<String?> viewUrl(String documentId) async {
    final String id = documentId.trim();
    if (id.isEmpty) return null;
    // Secure path first (BUG-020 hardening, additive): the
    // `kyc-document-view` Edge Function authenticates the caller, checks the
    // document belongs to them, and signs with the service role. This never
    // makes viewing *worse* than before — it falls back to short-lived anon
    // signing on the same private bucket (migration 027/028 RLS) when the
    // secure function isn't deployed/reachable or no Firebase identity is
    // available. Genuine ownership / missing-document answers are surfaced.
    try {
      final String? secure = await EdgeApi.instance.kycDocumentView(id);
      if (secure != null && secure.isNotEmpty) return secure;
    } on api_error.ApiException catch (error) {
      // 403 not-owner / 404 document-not-found are real answers: don't mask
      // them with a fallback. Everything else falls back.
      final bool blocked =
          error.statusCode == 403 ||
          (error.statusCode == 404 &&
              error.message.toLowerCase().contains('document'));
      if (blocked) rethrow;
    }
    // Fallback: short-lived signed URL on the private bucket. Never public.
    return _storage.signedUrl(id);
  }
}

/// Spring Boot backed repository (kept for the legacy backend endpoints).
///
/// Only non-sensitive metadata is kept here; document bytes go straight to the
/// backend's private KYC bucket and are never cached on disk by this class.
class BackendKycRepository implements KycRepository {
  BackendKycRepository({AuthFlow? authFlow, KycMetadataSink? metadataSink})
    : _authFlow = authFlow ?? AuthFlow.instance,
      _metadataSink = metadataSink ?? SupabaseKycMetadataSink();

  final AuthFlow _authFlow;
  final KycMetadataSink _metadataSink;
  String? _sessionToken;

  Future<String> _token() async {
    final String? token = await _authFlow.getIdToken();
    if (token == null || token.isEmpty) {
      throw ApiException(401, 'Please sign in to view your KYC status.');
    }
    return token;
  }

  /// Silent session creation is only needed by mutations. Reads use the token
  /// directly so a profile visit cannot fail just because that extra POST is
  /// temporarily unavailable.
  Future<void> _ensureSession(String token) async {
    if (_sessionToken == token) return;
    await BackendService.openSession(token);
    _sessionToken = token;
  }

  @override
  Future<List<KycDocumentInfo>> loadDocuments() async {
    final String token = await _token();
    final List<Map<String, dynamic>> rows = await _documentRows(token);

    final Map<KycDocumentSlot, KycDocumentInfo> bySlot =
        <KycDocumentSlot, KycDocumentInfo>{};
    for (final Map<String, dynamic> row in rows) {
      try {
        final KycDocumentInfo document = KycDocumentInfo.fromBackendJson(row);
        bySlot[document.slot] = document;
      } on FormatException {
        // Ignore rows from an unknown docType instead of inventing a slot.
      }
    }
    return bySlot.values.toList(growable: false);
  }

  Future<List<Map<String, dynamic>>> _documentRows(String token) async {
    try {
      return await BackendService.getKycDocuments(token);
    } on ApiException catch (error) {
      if (error.statusCode != 404) rethrow;
      // Some deployed versions only expose the rows inside onboarding status.
      final Map<String, dynamic> status = await BackendService.onboardingStatus(
        token,
      );
      final Object? documents = status['documents'];
      if (documents is! List) return const <Map<String, dynamic>>[];
      return documents
          .whereType<Map>()
          .map((Map row) => Map<String, dynamic>.from(row))
          .toList(growable: false);
    }
  }

  @override
  Future<KycDocumentInfo> uploadDocument({
    required KycDocumentSlot slot,
    required Uint8List bytes,
    required String filename,
    String? contentType,
  }) async {
    final String token = await _token();
    await _ensureSession(token);
    final Map<String, dynamic> row = await BackendService.uploadKycDocument(
      token,
      docType: slot.apiValue,
      bytes: bytes,
      filename: filename,
      contentType: contentType,
    );
    final KycDocumentInfo document = KycDocumentInfo.fromBackendJson(
      <String, dynamic>{
        ...row,
        // Guarantee the slot even when an older backend returns an empty body.
        'docType': row['docType'] ?? slot.apiValue,
      },
    );

    // Best-effort metadata sync: the backend upload already succeeded, so a
    // missing Supabase session must not turn a real upload into a failure.
    try {
      await _metadataSink.saveDocumentName(slot, document.filename ?? filename);
    } catch (error) {
      debugPrint('[KycRepository] filename metadata save failed: $error');
    }
    return document;
  }

  @override
  Future<String?> viewUrl(String documentId) async {
    final String token = await _token();
    return BackendService.getKycDocumentViewUrl(token, documentId);
  }
}
