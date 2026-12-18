/// Shared, privacy-safe model for KYC documents shown in the seller app.
///
/// The Spring Boot seller API is the source of truth for review status. Its
/// `KycDocumentResponse` carries `docType`, `filename`, `status` and
/// `createdAt`; it deliberately carries no Aadhaar number. This model keeps
/// only an optional four-digit suffix when a backend explicitly supplies one.
enum KycDocumentSlot { aadhaar, pan, business, nic, tin }

extension KycDocumentSlotX on KycDocumentSlot {
  /// Value expected by `POST /api/onboarding/kyc/documents`.
  String get apiValue => switch (this) {
    KycDocumentSlot.aadhaar => 'AADHAAR',
    KycDocumentSlot.pan => 'PAN',
    KycDocumentSlot.business => 'BUSINESS_REGISTRATION',
    KycDocumentSlot.nic => 'NIC',
    KycDocumentSlot.tin => 'TIN',
  };

  static bool isValidNicNumber(String value) {
    final String v = value.trim().toUpperCase();
    return RegExp(r'^\d{9}[VX]$').hasMatch(v) || RegExp(r'^\d{12}$').hasMatch(v);
  }

  /// Sri Lanka TIN: commonly 9 digits, 9 digits + V/X, or 12 digits.
  static bool isValidSriLankaTin(String value) {
    final String v = value.trim().toUpperCase();
    return RegExp(r'^\d{9}[VX]?$').hasMatch(v) ||
        RegExp(r'^\d{12}$').hasMatch(v);
  }

  static KycDocumentSlot? fromApiValue(Object? value) {
    final String text = (value ?? '').toString().trim().toUpperCase();
    return switch (text) {
      'AADHAAR' || 'AADHAAR_CARD' => KycDocumentSlot.aadhaar,
      'PAN' || 'PAN_CARD' => KycDocumentSlot.pan,
      'BUSINESS_REGISTRATION' ||
      'BUSINESS' ||
      'FARM' ||
      'FARM_PROOF' => KycDocumentSlot.business,
      'NIC' || 'NATIONAL_ID' || 'NATIONAL_IDENTITY_CARD' => KycDocumentSlot.nic,
      'TIN' || 'TIN_CERTIFICATE' || 'TAXPAYER_IDENTIFICATION_NUMBER' => KycDocumentSlot.tin,
      _ => null,
    };
  }

  static List<KycDocumentSlot> requiredForCountry(String? countryCode) {
    final String code = (countryCode ?? '').trim().toUpperCase();
    if (code == 'LK' || code == 'SL') {
      return const <KycDocumentSlot>[
        KycDocumentSlot.nic,
        KycDocumentSlot.tin,
        KycDocumentSlot.business,
      ];
    }
    // Default: India (+91)
    return const <KycDocumentSlot>[
      KycDocumentSlot.aadhaar,
      KycDocumentSlot.pan,
      KycDocumentSlot.business,
    ];
  }
}

/// UI state derived from the backend's document status.
///
/// [uploaded] is only used when a document row exists but no trustworthy
/// review status was returned. It never claims verification.
enum KycDocumentState {
  notSubmitted,
  uploaded,
  pendingVerification,
  verified,
  rejected,
}

extension KycDocumentStateX on KycDocumentState {
  String get label => switch (this) {
    KycDocumentState.notSubmitted => 'Not Submitted',
    KycDocumentState.uploaded => 'Uploaded',
    KycDocumentState.pendingVerification => 'Under Review',
    KycDocumentState.verified => 'Verified',
    KycDocumentState.rejected => 'Rejected',
  };

  /// What the card's right-hand action button should offer.
  KycDocumentAction get primaryAction => switch (this) {
    KycDocumentState.notSubmitted => KycDocumentAction.upload,
    KycDocumentState.rejected => KycDocumentAction.reupload,
    _ => KycDocumentAction.view,
  };

  /// Backend `KycStatus` plus common aliases used by older metadata rows.
  static KycDocumentState fromStatus(Object? value) {
    final String text = (value ?? '').toString().trim().toUpperCase();
    return switch (text) {
      'UPLOADED' || 'UPLOAD' => KycDocumentState.uploaded,
      'PENDING' ||
      'SUBMITTED' ||
      'UNDER_REVIEW' ||
      'IN_REVIEW' ||
      'PROCESSING' => KycDocumentState.pendingVerification,
      'APPROVED' || 'VERIFIED' || 'SUCCESS' => KycDocumentState.verified,
      'REJECTED' ||
      'FAILED' ||
      'DECLINED' ||
      'DENIED' => KycDocumentState.rejected,
      _ => KycDocumentState.uploaded,
    };
  }
}

enum KycDocumentAction { upload, view, reupload }

extension KycDocumentActionX on KycDocumentAction {
  String get label => switch (this) {
    KycDocumentAction.upload => 'Upload',
    KycDocumentAction.view => 'View',
    KycDocumentAction.reupload => 'Re-upload',
  };
}

/// One server-confirmed KYC document.
class KycDocumentInfo {
  const KycDocumentInfo({
    required this.slot,
    required this.state,
    this.id,
    this.filename,
    this.sizeBytes,
    this.createdAt,
    this.last4,
    this.rejectionReason,
  });

  final KycDocumentSlot slot;
  final KycDocumentState state;
  final String? id;
  final String? filename;
  final int? sizeBytes;
  final DateTime? createdAt;

  /// Only four digits are ever kept. A full Aadhaar number is ignored.
  final String? last4;
  final String? rejectionReason;

  bool get isSubmitted => state != KycDocumentState.notSubmitted;

  /// A display string that never reveals more than four digits.
  String get maskedDisplay => last4 == null ? '••••••••' : '•••••• $last4';

  factory KycDocumentInfo.fromBackendJson(Map<String, dynamic> json) {
    final KycDocumentSlot? slot = KycDocumentSlotX.fromApiValue(
      json['docType'] ?? json['slot'],
    );
    if (slot == null) {
      throw const FormatException('Unknown KYC document type.');
    }

    final String? filename = safeFilename(
      (json['filename'] ?? json['originalFilename'] ?? json['fileName'] ?? '')
          .toString(),
    );
    final String? reason = _displayText(
      json['rejectionReason'] ?? json['rejectReason'] ?? json['reason'],
    );

    return KycDocumentInfo(
      slot: slot,
      state: KycDocumentStateX.fromStatus(json['status'] ?? json['kycStatus']),
      id: _nonEmpty(json['id'] ?? json['documentId']),
      filename: filename,
      sizeBytes: _intOf(json['sizeBytes']),
      createdAt: DateTime.tryParse((json['createdAt'] ?? '').toString()),
      last4: _fourDigitsOnly(
        json['maskedAadhaar'] ?? json['aadhaarLast4'] ?? json['last4'],
      ),
      rejectionReason: reason,
    );
  }

  /// Builds the row shown on Profile -> Verification (KYC) from the signup
  /// table `seller_verify_your_details`.
  ///
  /// Step 04 already saved the file names with `kyc_status='submitted'`. Any
  /// document on record is therefore "Under Review" (never editable again)
  /// unless a reviewer explicitly marked it Verified or Rejected. Missing
  /// slots are [KycDocumentState.notSubmitted] so the page can offer Upload.
  factory KycDocumentInfo.fromVerificationRow(
    Map<String, dynamic> row,
    KycDocumentSlot slot,
  ) {
    final List<String> nameKeys = switch (slot) {
      KycDocumentSlot.aadhaar => const <String>[
        'aadhaar_file_name',
        'aadhaar_card',
      ],
      KycDocumentSlot.pan => const <String>['pan_file_name', 'pan_card'],
      KycDocumentSlot.business => const <String>[
        'business_file_name',
        'business_registration',
      ],
      KycDocumentSlot.nic => const <String>[
        'nic_file_name',
        'nic_card',
        'aadhaar_file_name',
        'aadhaar_card',
      ],
      KycDocumentSlot.tin => const <String>[
        'tin_file_name',
        'tin_card',
        'pan_file_name',
        'pan_card',
      ],
    };
    final List<String> pathKeys = switch (slot) {
      KycDocumentSlot.aadhaar => const <String>['aadhaar_storage_path'],
      KycDocumentSlot.pan => const <String>['pan_storage_path'],
      KycDocumentSlot.business => const <String>['business_storage_path'],
      KycDocumentSlot.nic => const <String>['nic_storage_path', 'aadhaar_storage_path'],
      KycDocumentSlot.tin => const <String>['tin_storage_path', 'pan_storage_path'],
    };

    String? filename;
    for (final String key in nameKeys) {
      final String raw = (row[key] ?? '').toString().trim();
      // A URL (e.g. a legacy `aadhaar_card` link) is a document location, not
      // a human-readable filename; never surface it as the display name.
      if (raw.isEmpty || _looksLikeUrl(raw)) continue;
      final String? value = safeFilename(raw);
      if (value != null && value.isNotEmpty) {
        filename = value;
        break;
      }
    }
    if (filename == null) {
      final bool hasDoc = pathKeys.any(
            (String k) => (row[k] ?? '').toString().trim().isNotEmpty,
          ) ||
          nameKeys.any((String k) {
            final String v = (row[k] ?? '').toString().trim();
            return v.startsWith('https://') || v.startsWith('http://');
          });
      if (!hasDoc) {
        return KycDocumentInfo(
          slot: slot,
          state: KycDocumentState.notSubmitted,
        );
      }
      filename = switch (slot) {
        KycDocumentSlot.aadhaar => 'Aadhaar',
        KycDocumentSlot.pan => 'PAN',
        KycDocumentSlot.business => 'Business document',
        KycDocumentSlot.nic => 'NIC',
        KycDocumentSlot.tin => 'TIN',
      };
    }

    String? storagePath;
    for (final String key in pathKeys) {
      final String value = (row[key] ?? '').toString().trim();
      if (value.isNotEmpty && !_looksLikeUrl(value)) {
        storagePath = value;
        break;
      }
      // Legacy rows can keep a kyc-documents object URL in a name column;
      // recover the retrievable object path from it instead of giving up.
      final String? extracted = _extractKycObjectPath(value);
      if (extracted != null) {
        storagePath = extracted;
        break;
      }
    }
    // Fallback: older rows stored a kyc-documents object URL in the
    // document column rather than a dedicated `*_storage_path`.
    // Also supports direct Cloudinary/https URLs stored as the document URL.
    if (storagePath == null) {
      final List<String> fallbackKeys = switch (slot) {
        KycDocumentSlot.aadhaar => const <String>['aadhaar_card'],
        KycDocumentSlot.pan => const <String>['pan_card'],
        KycDocumentSlot.business => const <String>['business_registration'],
        KycDocumentSlot.nic => const <String>['nic_card', 'aadhaar_card'],
        KycDocumentSlot.tin => const <String>['tin_card', 'pan_card'],
      };
      for (final String key in fallbackKeys) {
        final String raw = (row[key] ?? '').toString().trim();
        final String? extracted = _extractKycObjectPath(raw);
        if (extracted != null) {
          storagePath = extracted;
          break;
        }
        if (raw.startsWith('https://') || raw.startsWith('http://')) {
          storagePath = raw;
          break;
        }
      }
    }

    KycDocumentState state = KycDocumentStateX.fromStatus(row['kyc_status']);
    // A file that is on record but not yet reviewed must never look editable.
    if (state == KycDocumentState.uploaded) {
      state = KycDocumentState.pendingVerification;
    }

    return KycDocumentInfo(
      slot: slot,
      state: state,
      id: storagePath,
      filename: filename,
      createdAt: DateTime.tryParse((row['updated_at'] ?? '').toString()),
      rejectionReason: _displayText(
        row['rejection_reason'] ?? row['kyc_rejection_reason'],
      ),
    );
  }

  static String? _nonEmpty(Object? value) {
    final String text = (value ?? '').toString().trim();
    return text.isEmpty ? null : text;
  }

  /// Whether [value] is a URL / absolute path rather than a bare filename or
  /// Storage object key.
  static bool _looksLikeUrl(String value) {
    final String v = value.trim().toLowerCase();
    return v.contains('://') || v.startsWith('/') || v.startsWith('www.');
  }

  /// Extracts a `kyc-documents` Storage object path from an absolute object
  /// URL. Returns null for non-kyc-documents URLs, bare filenames and
  /// anything with traversal / empty segments.
  static String? _extractKycObjectPath(String value) {
    final String v = value.trim();
    if (v.isEmpty) return null;
    const String marker = 'kyc-documents/';
    final int idx = v.indexOf(marker);
    if (idx < 0) return null;
    String path = v.substring(idx + marker.length);
    final int q = path.indexOf('?');
    if (q >= 0) path = path.substring(0, q);
    final int f = path.indexOf('#');
    if (f >= 0) path = path.substring(0, f);
    if (path.isEmpty) return null;
    final List<String> segments = path.split('/');
    for (final String segment in segments) {
      if (segment.isEmpty || segment == '.' || segment == '..') return null;
    }
    return segments.map(Uri.decodeComponent).join('/');
  }

  /// Filenames and rejection notes sometimes contain an Aadhaar number typed
  /// by the seller. Mask any long digit run before it reaches the UI or the
  /// metadata store.
  static String? safeFilename(Object? value) {
    final String? text = _nonEmpty(value);
    return text?.replaceAll(RegExp(r'\d{6,}'), '••••••');
  }

  static String? _displayText(Object? value) => safeFilename(value);

  static int? _intOf(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse((value ?? '').toString().trim());
  }

  /// Accepts `4821`, `•••• 4821` or similar. Rejects full Aadhaar numbers.
  static String? _fourDigitsOnly(Object? value) {
    final String digits = (value ?? '').toString().replaceAll(
      RegExp(r'\D'),
      '',
    );
    return digits.length == 4 ? digits : null;
  }
}
