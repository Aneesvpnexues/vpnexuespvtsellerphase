import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/seller_profile_store.dart';
import 'package:seller_app/screens/verify_detaile.dart';

/// BUG-015: Profile completion stays at 60% after upload.
///
/// The Verify screen's "Profile Completion" card is the only place the
/// percentage is shown. Before this fix it was computed once from the store,
/// without listening to it, and never counted the documents uploaded on the
/// screen itself — so a new seller saw 60% before and after uploading.

Uint8List _pdfBytes() => Uint8List.fromList(
      utf8.encode('%PDF-1.4\n1 0 obj\n<<>>\nendobj\ntrailer\n<<>>\n%%EOF'),
    );

PickedDocument _document(String name) => PickedDocument(
      name: name,
      bytes: _pdfBytes(),
      mimeType: 'application/pdf',
    );

Future<void> _pumpVerifyScreen(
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

Future<void> _pick(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

String _percentText(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('profile-completion-percent'))).data!;

double _barWidth(WidgetTester tester) =>
    tester.getSize(find.byKey(const Key('profile-completion-bar-fill'))).width;

void _resetFlags() {
  final SellerProfileStore store = SellerProfileStore.instance;
  store.setLocationComplete(false);
  store.setSellerTypeComplete(false);
  store.setCompletion(
    profileComplete: false,
    bankComplete: false,
    verificationComplete: false,
    personalComplete: false,
  );
}

/// New seller right before the Verify step: Location, Seller Type and
/// Business are done (3 of 5 -> 60%), Verify and Bank are pending.
void _seedPreVerifyOnboarding() {
  final SellerProfileStore store = SellerProfileStore.instance;
  store.setLocationComplete(true);
  store.setSellerTypeComplete(true);
  store.setCompletion(
    profileComplete: true,
    bankComplete: false,
    verificationComplete: false,
    personalComplete: true,
  );
}

void main() {
  setUp(() {
    _resetFlags();
    _seedPreVerifyOnboarding();
  });
  tearDown(_resetFlags);

  testWidgets('a new seller in onboarding starts with 60% on Verify', (
    tester,
  ) async {
    await _pumpVerifyScreen(tester);

    expect(_percentText(tester), '60%');
    expect(_barWidth(tester), closeTo(338 * 0.60, 0.001));
  });

  testWidgets('the card follows the store when a section becomes complete', (
    tester,
  ) async {
    await _pumpVerifyScreen(tester);
    expect(_percentText(tester), '60%');

    // Same write _onContinue performs once the server confirms the documents.
    final SellerProfileStore store = SellerProfileStore.instance;
    store.setCompletion(
      profileComplete: store.profileComplete,
      bankComplete: store.bankComplete,
      verificationComplete: true,
      personalComplete: store.personalComplete,
    );
    await tester.pumpAndSettle();

    expect(_percentText(tester), '80%');
    expect(_barWidth(tester), closeTo(338 * 0.80, 0.001));
  });

  testWidgets('uploading Aadhaar and PAN raises completion to 80%', (
    tester,
  ) async {
    final List<PickedDocument> picks = <PickedDocument>[
      _document('aadhaar-card.pdf'),
      _document('pan-card.pdf'),
    ];
    int nextPick = 0;
    Future<PickedDocument?> picker() async =>
        nextPick < picks.length ? picks[nextPick++] : null;

    await _pumpVerifyScreen(tester, documentPicker: picker);
    expect(_percentText(tester), '60%');

    // One mandatory document is not enough to complete the Verify section.
    await _pick(tester, 'verify-doc-aadhaar');
    expect(_percentText(tester), '60%');

    await _pick(tester, 'verify-doc-pan');
    expect(_percentText(tester), '80%');
    expect(_barWidth(tester), closeTo(338 * 0.80, 0.001));
  });

  testWidgets('all five sections complete shows 100%', (tester) async {
    final SellerProfileStore store = SellerProfileStore.instance;
    store.setCompletion(
      profileComplete: true,
      bankComplete: true,
      verificationComplete: true,
      personalComplete: true,
    );

    await _pumpVerifyScreen(tester);

    expect(_percentText(tester), '100%');
    expect(_barWidth(tester), closeTo(338, 0.001));
  });
}
