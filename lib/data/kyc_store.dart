import 'package:flutter/foundation.dart';

import 'kyc_document.dart';

/// Tracks the seller's KYC document states and derives store verification.
///
/// The store is considered verified only when all required KYC documents are
/// in [KycDocumentState.verified]. Until then, the app must not show a
/// "Verified Seller" status or a store-verified notification.
class KycStore extends ChangeNotifier {
  KycStore._();

  static final KycStore instance = KycStore._();

  static const List<KycDocumentSlot> requiredSlots = <KycDocumentSlot>[
    KycDocumentSlot.aadhaar,
    KycDocumentSlot.pan,
    KycDocumentSlot.business,
  ];

  final Map<KycDocumentSlot, KycDocumentInfo> _documents =
      <KycDocumentSlot, KycDocumentInfo>{};
  bool _loaded = false;

  bool get loaded => _loaded;

  KycDocumentInfo? documentFor(KycDocumentSlot slot) => _documents[slot];

  List<KycDocumentInfo> get documents =>
      List<KycDocumentInfo>.unmodifiable(_documents.values);

  /// True only when every required document has been verified.
  bool get isStoreVerified {
    if (!_loaded) return false;
    for (final KycDocumentSlot slot in requiredSlots) {
      final KycDocumentInfo? doc = _documents[slot];
      if (doc == null || doc.state != KycDocumentState.verified) {
        return false;
      }
    }
    return true;
  }

  /// Replaces the known KYC document states from a backend/repository load.
  void setDocuments(List<KycDocumentInfo> documents) {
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
    _loaded = true;
    notifyListeners();
  }

  /// Updates one document after an upload/re-upload.
  void upsertDocument(KycDocumentInfo document) {
    _documents[document.slot] = document;
    _loaded = true;
    notifyListeners();
  }

  /// Clears cached KYC state (e.g. on logout).
  void clear() {
    if (_documents.isEmpty && !_loaded) return;
    _documents.clear();
    _loaded = false;
    notifyListeners();
  }
}
