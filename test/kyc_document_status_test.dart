import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/kyc_document.dart';
import 'package:seller_app/services/kyc_repository.dart';

KycDocumentInfo _doc(String status, {Object? slot = 'AADHAAR'}) {
  return KycDocumentInfo.fromBackendJson(<String, dynamic>{
    'id': 'doc-1',
    'docType': slot,
    'filename': 'aadhaar.jpg',
    'status': status,
    'createdAt': '2026-11-30T10:00:00Z',
  });
}

void main() {
  test('maps Spring Boot KYC statuses to UI states', () {
    expect(_doc('UPLOADED').state, KycDocumentState.uploaded);
    expect(_doc('PENDING').state, KycDocumentState.pendingVerification);
    expect(_doc('APPROVED').state, KycDocumentState.verified);
    expect(_doc('REJECTED').state, KycDocumentState.rejected);
  });

  test('unknown or missing status never claims verified', () {
    expect(_doc('').state, KycDocumentState.uploaded);
    expect(_doc('SOMETHING_NEW').state, KycDocumentState.uploaded);
    expect(_doc('SOMETHING_NEW').state, isNot(KycDocumentState.verified));
  });

  test('action follows state and Upload is only for an empty slot', () {
    expect(
      KycDocumentState.notSubmitted.primaryAction,
      KycDocumentAction.upload,
    );
    expect(
      KycDocumentState.pendingVerification.primaryAction,
      KycDocumentAction.view,
    );
    expect(KycDocumentState.verified.primaryAction, KycDocumentAction.view);
    expect(KycDocumentState.rejected.primaryAction, KycDocumentAction.reupload);
  });

  test('keeps only four digits from a masked backend value', () {
    final KycDocumentInfo masked = KycDocumentInfo.fromBackendJson(
      <String, dynamic>{
        'docType': 'AADHAAR',
        'status': 'APPROVED',
        'maskedAadhaar': '•••• 4821',
      },
    );
    expect(masked.last4, '4821');
    expect(masked.maskedDisplay, '•••••• 4821');

    final KycDocumentInfo full = KycDocumentInfo.fromBackendJson(
      <String, dynamic>{
        'docType': 'AADHAAR',
        'status': 'APPROVED',
        'maskedAadhaar': '123456789012',
      },
    );
    expect(full.last4, isNull);
  });

  test('masks long digit runs in backend filenames and reasons', () {
    final KycDocumentInfo document = KycDocumentInfo.fromBackendJson(
      <String, dynamic>{
        'docType': 'AADHAAR',
        'status': 'REJECTED',
        'filename': 'aadhaar 123456789012.jpg',
        'rejectionReason': 'Unreadable 123456789012',
      },
    );
    expect(document.filename, 'aadhaar ••••••.jpg');
    expect(document.rejectionReason, 'Unreadable ••••••');
  });

  test('only a sanitized filename is prepared for Supabase', () {
    expect(
      kycFilenamePayload(KycDocumentSlot.aadhaar, 'aadhaar 123456789012.jpg'),
      <String, String>{'aadhaarFileName': 'aadhaar ••••••.jpg'},
    );
    expect(kycFilenamePayload(KycDocumentSlot.pan, 'pan.jpg'), <String, String>{
      'panFileName': 'pan.jpg',
    });
    expect(
      kycFilenamePayload(KycDocumentSlot.business, 'farm.jpg'),
      <String, String>{'businessFileName': 'farm.jpg'},
    );
  });

  test('maps backend docType names to app slots', () {
    expect(KycDocumentSlotX.fromApiValue('AADHAAR'), KycDocumentSlot.aadhaar);
    expect(KycDocumentSlotX.fromApiValue('PAN'), KycDocumentSlot.pan);
    expect(
      KycDocumentSlotX.fromApiValue('BUSINESS_REGISTRATION'),
      KycDocumentSlot.business,
    );
    expect(KycDocumentSlotX.fromApiValue('UNKNOWN'), isNull);
  });

  test('fromVerificationRow shows signup-submitted docs as under review', () {
    final KycDocumentInfo aadhaar = KycDocumentInfo.fromVerificationRow(
      <String, dynamic>{
        'aadhaar_file_name': 'aadhaar.jpg',
        'aadhaar_storage_path': 'uid/aadhaar_1.jpg',
        'kyc_status': 'submitted',
      },
      KycDocumentSlot.aadhaar,
    );
    expect(aadhaar.state, KycDocumentState.pendingVerification);
    expect(aadhaar.filename, 'aadhaar.jpg');
    expect(aadhaar.id, 'uid/aadhaar_1.jpg');

    final KycDocumentInfo missing = KycDocumentInfo.fromVerificationRow(
      const <String, dynamic>{'kyc_status': 'submitted'},
      KycDocumentSlot.pan,
    );
    expect(missing.state, KycDocumentState.notSubmitted);
  });

  test('fromVerificationRow keeps rejected docs replaceable in UI state', () {
    final KycDocumentInfo doc = KycDocumentInfo.fromVerificationRow(
      <String, dynamic>{
        'pan_file_name': 'pan.pdf',
        'kyc_status': 'rejected',
      },
      KycDocumentSlot.pan,
    );
    expect(doc.state, KycDocumentState.rejected);
    expect(doc.isSubmitted, isTrue);
  });
}
