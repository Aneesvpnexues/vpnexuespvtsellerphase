import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:seller_app/data/kyc_document.dart';
import 'package:seller_app/screens/kyc_document_viewer_screen.dart';
import 'package:seller_app/services/kyc_repository.dart';

class _FakeKycRepository implements KycRepository {
  _FakeKycRepository(this.viewResult);

  final Future<String?> Function(String id) viewResult;

  @override
  Future<List<KycDocumentInfo>> loadDocuments() async =>
      const <KycDocumentInfo>[];

  @override
  Future<KycDocumentInfo> uploadDocument({
    required KycDocumentSlot slot,
    required Uint8List bytes,
    required String filename,
    String? contentType,
  }) async =>
      KycDocumentInfo(slot: slot, state: KycDocumentState.pendingVerification);

  @override
  Future<String?> viewUrl(String documentId) => viewResult(documentId);
}

// 1x1 transparent PNG.
final Uint8List kTinyPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8'
  'z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

Future<void> _pump(WidgetTester tester, KycDocumentViewerScreen screen) async {
  tester.view.physicalSize = const Size(412, 917);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: screen));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('missing document shows a clear error, not a blank screen',
      (WidgetTester tester) async {
    await _pump(
      tester,
      const KycDocumentViewerScreen(title: 'Aadhaar Card'),
    );

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('Close'), findsWidgets);
    expect(find.textContaining('missing from storage'), findsOneWidget);
  });

  testWidgets('shows loading then renders a local image securely',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: KycDocumentViewerScreen(
          title: 'Aadhaar Card',
          filename: 'aadhaar.png',
          localBytes: kTinyPng,
        ),
      ),
    );
    // Loading indicator present on first frame.
    expect(find.byType(CircularProgressIndicator), findsWidgets);
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsWidgets);
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
  });

  testWidgets('retrieves a signed URL and downloads bytes via repository',
      (WidgetTester tester) async {
    final http.Client httpClient = MockClient(
      (http.Request req) async => http.Response.bytes(kTinyPng, 200),
    );
    await _pump(
      tester,
      KycDocumentViewerScreen(
        title: 'Aadhaar Card',
        filename: 'aadhaar.png',
        documentId: 'uid/aadhaar_1.png',
        repository: _FakeKycRepository(
          (String id) async => 'https://proj.supabase.co/storage/v1/'
              'object/sign/kyc-documents/$id?token=t',
        ),
        httpClient: httpClient,
      ),
    );

    expect(find.byType(Image), findsWidgets);
    expect(find.text('Retry'), findsNothing);
  });

  testWidgets('inaccessible document (403) shows error + retry',
      (WidgetTester tester) async {
    await _pump(
      tester,
      KycDocumentViewerScreen(
        title: 'Aadhaar Card',
        documentId: 'uid/aadhaar_1.jpg',
        repository: _FakeKycRepository(
          (String id) async => 'https://proj.supabase.co/x?token=t',
        ),
        httpClient: MockClient(
          (http.Request req) async => http.Response('nope', 403),
        ),
      ),
    );

    expect(find.textContaining('permission'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('missing object (404) shows document-not-available + retry',
      (WidgetTester tester) async {
    await _pump(
      tester,
      KycDocumentViewerScreen(
        title: 'Aadhaar Card',
        documentId: 'uid/aadhaar_1.jpg',
        repository: _FakeKycRepository(
          (String id) async => 'https://proj.supabase.co/x?token=t',
        ),
        httpClient: MockClient(
          (http.Request req) async => http.Response('gone', 404),
        ),
      ),
    );

    expect(find.textContaining('missing from storage'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('repository returning null shows document-not-available',
      (WidgetTester tester) async {
    await _pump(
      tester,
      KycDocumentViewerScreen(
        title: 'Aadhaar Card',
        documentId: 'uid/aadhaar_1.jpg',
        repository: _FakeKycRepository((String id) async => null),
      ),
    );

    expect(find.textContaining('missing from storage'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('repository throwing shows an inaccessible error + retry',
      (WidgetTester tester) async {
    await _pump(
      tester,
      KycDocumentViewerScreen(
        title: 'Aadhaar Card',
        documentId: 'uid/aadhaar_1.jpg',
        repository: _FakeKycRepository(
          (String id) async => throw Exception('sign failed'),
        ),
      ),
    );

    expect(find.text('Retry'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('non-https signed URL is refused', (WidgetTester tester) async {
    await _pump(
      tester,
      KycDocumentViewerScreen(
        title: 'Aadhaar Card',
        documentId: 'uid/aadhaar_1.jpg',
        repository: _FakeKycRepository(
          (String id) async => 'http://insecure.example/x?token=t',
        ),
        httpClient: MockClient(
          (http.Request req) async => http.Response.bytes(kTinyPng, 200),
        ),
      ),
    );

    expect(find.textContaining('Could not open'), findsOneWidget);
  });
}
