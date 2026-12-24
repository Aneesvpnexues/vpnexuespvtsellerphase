import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'app_storage.dart';
import 'kyc_document.dart';
import 'seller_profile_store.dart';

/// Tracks the seller's KYC document states and derives store verification.
///
/// The store is considered verified only when all required KYC documents are
/// in [KycDocumentState.verified]. Until then, the app must not show a
/// "Verified Seller" status or a store-verified notification.
class KycStore extends ChangeNotifier {
  KycStore._();

  static final KycStore instance = KycStore._();

  static List<KycDocumentSlot> requiredSlotsFor(String? countryCode) =>
      KycDocumentSlotX.requiredForCountry(countryCode);

  /// Required slots for the current seller country (from login phone code).
  static List<KycDocumentSlot> get requiredSlots =>
      requiredSlotsFor(SellerProfileStore.instance.countryCode);

  final Map<KycDocumentSlot, KycDocumentInfo> _documents =
      <KycDocumentSlot, KycDocumentInfo>{};
  bool _loaded = false;
  KeyValueStore? _storage;

  bool get loaded => _loaded;

  Future<void> attachStorage(KeyValueStore storage) async {
    _storage = storage;
    final String? raw = storage.readString(StorageKeys.kycKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List) return;
      final Map<KycDocumentSlot, KycDocumentInfo> restored =
          <KycDocumentSlot, KycDocumentInfo>{};
      for (final Object? item in decoded) {
        if (item is! Map) continue;
        final Map<String, dynamic> map = Map<String, dynamic>.from(item);
        final String slotName = (map['slot'] ?? '').toString().trim();
        final KycDocumentSlot? slot = _slotFromName(slotName);
        if (slot == null) continue;
        final String stateName = (map['state'] ?? '').toString().trim();
        restored[slot] = KycDocumentInfo(
          id: (map['id'] ?? '').toString().trim().isEmpty
              ? null
              : (map['id'] ?? '').toString().trim(),
          slot: slot,
          state: KycDocumentState.values.firstWhere(
            (KycDocumentState s) => s.name == stateName,
            orElse: () => KycDocumentState.notSubmitted,
          ),
          filename: (map['filename'] ?? '').toString().trim().isEmpty
              ? null
              : (map['filename'] ?? '').toString().trim(),
          rejectionReason:
              (map['rejectionReason'] ?? '').toString().trim().isEmpty
              ? null
              : (map['rejectionReason'] ?? '').toString().trim(),
        );
      }
      if (restored.isNotEmpty) {
        _documents
          ..clear()
          ..addAll(restored);
        _loaded = true;
        notifyListeners();
      }
    } catch (_) {
      // Ignore corrupt local KYC cache.
    }
  }

  static KycDocumentSlot? _slotFromName(String name) {
    for (final KycDocumentSlot slot in KycDocumentSlot.values) {
      if (slot.name == name) return slot;
    }
    return null;
  }

  void _persist() {
    final KeyValueStore? storage = _storage;
    if (storage == null) return;
    final List<Map<String, dynamic>> payload = _documents.values
        .map(
          (KycDocumentInfo d) => <String, dynamic>{
            'id': d.id,
            'slot': d.slot.name,
            'state': d.state.name,
            'filename': d.filename,
            'rejectionReason': d.rejectionReason,
          },
        )
        .toList(growable: false);
    // Fire-and-forget; local cache only.
    storage.writeString(StorageKeys.kycKey, jsonEncode(payload));
  }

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
    _persist();
    notifyListeners();
  }

  /// Updates one document after an upload/re-upload.
  void upsertDocument(KycDocumentInfo document) {
    _documents[document.slot] = document;
    _loaded = true;
    _persist();
    notifyListeners();
  }

  /// Clears cached KYC state (e.g. on logout).
  void clear() {
    if (_documents.isEmpty && !_loaded) return;
    _documents.clear();
    _loaded = false;
    _persist();
    notifyListeners();
  }
}
