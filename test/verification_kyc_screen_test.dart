import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/kyc_document.dart';
import 'package:seller_app/screens/kyc_document_viewer_screen.dart';
import 'package:seller_app/screens/verification_kyc_screen.dart';
import 'package:seller_app/services/kyc_repository.dart';

class FakeKycRepository implements KycRepository {
  FakeKycRepository(this.documents);

  final List<KycDocumentInfo> documents;
  int loadCount = 0;
  int uploadCount = 0;

  @override
  Future<List<KycDocumentInfo>> loadDocuments() async {
    loadCount++;
    return documents;
  }

  @override
  Future<KycDocumentInfo> uploadDocument({
    required KycDocumentSlot slot,
    required Uint8List bytes,
    required String filename,
    String? contentType,
  }) async {
    uploadCount++;
    return KycDocumentInfo(
      slot: slot,
      state: KycDocumentState.pendingVerification,
      id: 'new-doc',
      filename: filename,
    );
  }

  @override
  Future<String?> viewUrl(String documentId) async => null;
}

KycDocumentInfo _document(
  KycDocumentSlot slot,
  KycDocumentState state, {
  String? last4,
  String? reason,
}) {
  return KycDocumentInfo(
    slot: slot,
    state: state,
    id: '${slot.name}-1',
    filename: '${slot.name}.jpg',
    last4: last4,
    rejectionReason: reason,
  );
}

Future<FakeKycRepository> pumpScreen(
  WidgetTester tester, {
  required List<KycDocumentInfo> documents,
}) async {
  tester.view.physicalSize = const Size(412, 917);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final FakeKycRepository repository = FakeKycRepository(documents);
  await tester.pumpWidget(
    MaterialApp(home: VerificationKycScreen(repository: repository)),
  );
  await tester.pumpAndSettle();
  return repository;
}

void main() {
  testWidgets('empty slots show Not Submitted and Upload only', (tester) async {
    await pumpScreen(tester, documents: const <KycDocumentInfo>[]);

    expect(find.text('Not Submitted'), findsNWidgets(3));
    expect(find.text('Upload'), findsNWidgets(3));
    expect(find.text('View'), findsNothing);
    expect(find.text('4821'), findsNothing);
  });

  testWidgets('documents card gives rows room instead of crowding them', (
    tester,
  ) async {
    await pumpScreen(tester, documents: const <KycDocumentInfo>[]);

    final Size cardSize = tester
        .renderObject<RenderBox>(
          find.byKey(const ValueKey('kyc-documents-card')),
        )
        .size;
    expect(cardSize.width, 362);
    expect(cardSize.height, greaterThan(180));
    expect(cardSize.height, lessThan(300));

    for (final ValueKey<String> key in <ValueKey<String>>[
      const ValueKey('kyc-doc-aadhaar'),
      const ValueKey('kyc-doc-pan'),
      const ValueKey('kyc-doc-farm'),
    ]) {
      final Size rowSize = tester.renderObject<RenderBox>(find.byKey(key)).size;
      expect(rowSize.height, greaterThanOrEqualTo(44));
    }
  });

  testWidgets('refresh reloads status from the card header', (tester) async {
    final FakeKycRepository repository = await pumpScreen(
      tester,
      documents: const <KycDocumentInfo>[],
    );
    final int before = repository.loadCount;

    await tester.tap(find.byKey(const ValueKey('kyc-refresh')));
    await tester.pumpAndSettle();

    expect(repository.loadCount, before + 1);
    expect(find.byKey(const ValueKey('kyc-refresh')), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
  });

  testWidgets('backend statuses drive labels and actions', (tester) async {
    await pumpScreen(
      tester,
      documents: [
        _document(
          KycDocumentSlot.aadhaar,
          KycDocumentState.pendingVerification,
        ),
        _document(KycDocumentSlot.pan, KycDocumentState.verified),
        _document(
          KycDocumentSlot.business,
          KycDocumentState.rejected,
          reason: 'Blurry photo',
        ),
      ],
    );

    expect(find.text('Under Review'), findsOneWidget);
    expect(find.text('Verified'), findsWidgets);
    expect(find.text('Rejected'), findsOneWidget);
    expect(find.text('Re-upload'), findsOneWidget);
    expect(find.text('Upload'), findsNothing);
    expect(find.textContaining('View'), findsNWidgets(2));
  });

  testWidgets('an uploaded-only status is not reported as verified', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      documents: [
        _document(KycDocumentSlot.aadhaar, KycDocumentState.uploaded),
        _document(KycDocumentSlot.pan, KycDocumentState.uploaded),
        _document(KycDocumentSlot.business, KycDocumentState.uploaded),
      ],
    );

    expect(find.text('Uploaded'), findsNWidgets(3));
    expect(find.text('Verified'), findsNothing);
    expect(find.text('Upload'), findsNothing);
  });

  testWidgets('a backend last4 is shown masked, never as a full number', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      documents: [
        _document(
          KycDocumentSlot.aadhaar,
          KycDocumentState.verified,
          last4: '4821',
        ),
      ],
    );

    expect(find.textContaining('•••••• 4821'), findsOneWidget);
    expect(find.text('4821'), findsNothing);
  });

  testWidgets('View Document opens the secure in-app viewer (BUG-020)',
      (tester) async {
    await pumpScreen(
      tester,
      documents: [
        _document(KycDocumentSlot.aadhaar, KycDocumentState.pendingVerification),
      ],
    );

    await tester.tap(find.byKey(const ValueKey('kyc-doc-aadhaar')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('View Document'));
    await tester.pumpAndSettle();

    expect(find.byType(KycDocumentViewerScreen), findsOneWidget);
    expect(find.text('Aadhaar Card'), findsWidgets);
    // No external app launch; no silent no-op.
    expect(find.text('Could not open the document.'), findsNothing);
  });

  testWidgets(
      'View Document on an uploaded doc without a retrievable id says so',
      (tester) async {
    await pumpScreen(
      tester,
      documents: const [
        KycDocumentInfo(
          slot: KycDocumentSlot.aadhaar,
          state: KycDocumentState.pendingVerification,
          filename: 'aadhaar.jpg',
          // id (storage path) intentionally null
        ),
      ],
    );

    await tester.tap(find.byKey(const ValueKey('kyc-doc-aadhaar')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('View Document'));
    await tester.pumpAndSettle();

    expect(find.byType(KycDocumentViewerScreen), findsNothing);
    expect(find.textContaining('not available'), findsWidgets);
  });

  testWidgets('legacy doc without a stored file offers re-upload recovery', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      documents: const [
        KycDocumentInfo(
          slot: KycDocumentSlot.aadhaar,
          state: KycDocumentState.pendingVerification,
          filename: 'aadhaar.jpg',
          // No storage path: the file was never uploaded.
        ),
      ],
    );

    await tester.tap(find.byKey(const ValueKey('kyc-doc-aadhaar')));
    await tester.pumpAndSettle();

    expect(find.text('View Document'), findsOneWidget);
    expect(find.text('Re-upload Document'), findsOneWidget);
  });

  testWidgets('pending document does not upload again when opened', (
    tester,
  ) async {
    final FakeKycRepository repository = await pumpScreen(
      tester,
      documents: [
        _document(
          KycDocumentSlot.aadhaar,
          KycDocumentState.pendingVerification,
        ),
      ],
    );

    await tester.tap(find.byKey(const ValueKey('kyc-doc-aadhaar')));
    await tester.pumpAndSettle();

    expect(repository.uploadCount, 0);
    expect(find.text('Under Review'), findsWidgets);
    expect(find.text('View Document'), findsOneWidget);
    expect(find.text('Replace Document'), findsNothing);
    expect(find.text('Re-upload Document'), findsNothing);
    expect(find.text('Edit'), findsNothing);
  });

  testWidgets('empty sheet has one attach action instead of edit plus upload', (
    tester,
  ) async {
    await pumpScreen(tester, documents: const <KycDocumentInfo>[]);

    await tester.tap(find.byKey(const ValueKey('kyc-doc-aadhaar')));
    await tester.pumpAndSettle();

    expect(find.text('Attach Document'), findsOneWidget);
    expect(find.text('Edit'), findsNothing);
    expect(find.text('Re-upload Document'), findsNothing);
  });

  testWidgets('rejected document shows reason and re-upload option', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      documents: [
        _document(
          KycDocumentSlot.aadhaar,
          KycDocumentState.rejected,
          reason: 'Blurry photo',
        ),
      ],
    );

    await tester.tap(find.byKey(const ValueKey('kyc-doc-aadhaar')));
    await tester.pumpAndSettle();

    expect(find.text('Blurry photo'), findsOneWidget);
    expect(find.text('Rejected'), findsWidgets);
    expect(find.text('Re-upload Document'), findsOneWidget);
    expect(find.text('Edit'), findsNothing);
  });

  testWidgets('status survives leaving and reopening the screen', (
    tester,
  ) async {
    final List<KycDocumentInfo> saved = <KycDocumentInfo>[
      _document(KycDocumentSlot.aadhaar, KycDocumentState.verified),
      _document(KycDocumentSlot.pan, KycDocumentState.verified),
      _document(KycDocumentSlot.business, KycDocumentState.verified),
    ];

    await pumpScreen(tester, documents: saved);
    expect(find.text('Verified'), findsNWidgets(3));

    await tester.pumpWidget(const SizedBox.shrink());
    await pumpScreen(tester, documents: saved);

    expect(find.text('Verified'), findsNWidgets(3));
    expect(find.text('Upload'), findsNothing);
  });
}
