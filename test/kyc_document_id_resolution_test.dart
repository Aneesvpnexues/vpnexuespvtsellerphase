import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/kyc_document.dart';

KycDocumentInfo _aadhaar(Map<String, dynamic> row) =>
    KycDocumentInfo.fromVerificationRow(row, KycDocumentSlot.aadhaar);

void main() {
  group('KycDocumentInfo.fromVerificationRow id resolution (BUG-020)', () {
    test('id comes from aadhaar_storage_path for an uploaded Aadhaar', () {
      final KycDocumentInfo doc = _aadhaar(<String, dynamic>{
        'aadhaar_file_name': 'aadhaar.jpg',
        'aadhaar_storage_path': 'uid/aadhaar_1.jpg',
        'kyc_status': 'submitted',
      });
      expect(doc.isSubmitted, isTrue);
      expect(doc.id, 'uid/aadhaar_1.jpg');
      expect(doc.filename, 'aadhaar.jpg');
    });

    test('submitted doc without a storage path has null id (not fabricated)',
        () {
      final KycDocumentInfo doc = _aadhaar(<String, dynamic>{
        'aadhaar_file_name': 'aadhaar.jpg',
        'kyc_status': 'submitted',
      });
      expect(doc.isSubmitted, isTrue);
      expect(doc.id, isNull); // honest: nothing retrievable on record
    });

    test('a kyc-documents object URL recovers the retrievable object path',
        () {
      final KycDocumentInfo doc = _aadhaar(<String, dynamic>{
        'aadhaar_file_name': 'aadhaar.jpg',
        'aadhaar_card':
            'https://proj.supabase.co/storage/v1/object/public/'
            'kyc-documents/uid/aadhaar_1.jpg',
        'kyc_status': 'submitted',
      });
      expect(doc.id, 'uid/aadhaar_1.jpg');
    });

    test('dedicated *_storage_path wins over a URL in a name column', () {
      final KycDocumentInfo doc = _aadhaar(<String, dynamic>{
        'aadhaar_file_name': 'aadhaar.jpg',
        'aadhaar_card': 'https://x/kyc-documents/uid/OTHER.jpg',
        'aadhaar_storage_path': 'uid/aadhaar_1.jpg',
        'kyc_status': 'submitted',
      });
      expect(doc.id, 'uid/aadhaar_1.jpg');
    });

    test('a URL is never shown as the filename', () {
      final KycDocumentInfo doc = _aadhaar(<String, dynamic>{
        // no aadhaar_file_name; legacy URL only in aadhaar_card + storage path
        'aadhaar_card': 'https://x/kyc-documents/uid/aadhaar_1.jpg',
        'aadhaar_storage_path': 'uid/aadhaar_1.jpg',
        'kyc_status': 'submitted',
      });
      // submitted via storage path; filename is not a raw URL
      expect(doc.filename == null || !doc.filename!.contains('://'), isTrue);
    });

    test('kyc-documents object path stored directly is used as id', () {
      final KycDocumentInfo doc = _aadhaar(<String, dynamic>{
        'aadhaar_file_name': 'aadhaar.jpg',
        'aadhaar_storage_path': 'uid/aadhaar_1.jpg',
        'kyc_status': 'submitted',
      });
      // SupabaseKycStorage re-validates (rejects traversal) before signing.
      expect(doc.id, 'uid/aadhaar_1.jpg');
    });
  });
}
