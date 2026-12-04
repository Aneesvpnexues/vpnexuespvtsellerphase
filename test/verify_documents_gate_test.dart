import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/seller_profile_store.dart';
import 'package:seller_app/screens/verify_detaile.dart';
import 'package:seller_app/widgets/continue_button.dart';

/// A structurally complete PDF passes [KycDocumentValidator] without needing
/// a real image codec in the test environment.
Uint8List _pdfBytes() => Uint8List.fromList(
      utf8.encode('%PDF-1.4\n1 0 obj\n<<>>\nendobj\ntrailer\n<<>>\n%%EOF'),
    );

PickedDocument _document(String name) => PickedDocument(
      name: name,
      bytes: _pdfBytes(),
      mimeType: 'application/pdf',
    );

Future<void> pumpVerifyScreen(
  WidgetTester tester, {
  DocumentPicker? documentPicker,
}) async {
  tester.view.physicalSize = const Size(412, 873);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MaterialApp(
      home: VerifyDetaileScreen(documentPicker: documentPicker),
    ),
  );
  await tester.pumpAndSettle();
}

bool _continueEnabled(WidgetTester tester) =>
    tester.widget<ContinueButton>(find.byType(ContinueButton)).enabled;

Future<void> _pick(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

void main() {
  setUp(SellerProfileStore.instance.resetCompletionFlags);
  tearDown(SellerProfileStore.instance.resetCompletionFlags);

  testWidgets('Aadhaar and PAN unlock Continue without a GST document', (
    tester,
  ) async {
    final List<PickedDocument> picks = <PickedDocument>[
      _document('aadhaar-card.pdf'),
      _document('pan-card.pdf'),
    ];
    int nextPick = 0;
    Future<PickedDocument?> picker() async =>
        nextPick < picks.length ? picks[nextPick++] : null;

    await pumpVerifyScreen(tester, documentPicker: picker);
    expect(_continueEnabled(tester), isFalse);

    await _pick(tester, 'verify-doc-aadhaar');
    expect(_continueEnabled(tester), isFalse);

    await _pick(tester, 'verify-doc-pan');
    expect(_continueEnabled(tester), isTrue);

    // No GST document was picked, and the optional card stays empty.
    expect(find.text('gst-certificate.pdf'), findsNothing);
    expect(find.text('FSSAI / Udyam / GST (if available)'), findsOneWidget);
  });

  testWidgets('GST alone does not unlock Continue', (tester) async {
    Future<PickedDocument?> picker() async => _document('gst-certificate.pdf');

    await pumpVerifyScreen(tester, documentPicker: picker);
    await _pick(tester, 'verify-doc-business');

    expect(find.text('gst-certificate.pdf'), findsOneWidget);
    expect(_continueEnabled(tester), isFalse);
  });

  testWidgets('blocked Continue asks only for Aadhaar and PAN', (tester) async {
    await pumpVerifyScreen(tester);

    await tester.tap(find.byKey(const Key('verify-continue')));
    await tester.pumpAndSettle();

    expect(
      find.text('Upload Aadhaar and PAN documents to continue.'),
      findsOneWidget,
    );
    expect(_continueEnabled(tester), isFalse);
  });
}
