import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/screens/bank_detaile.dart';

void main() {
  testWidgets('bank details aligns the CTA and header wash with the artboard', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(412, 917));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(const MaterialApp(home: BankDetaileScreen()));
    await tester.pumpAndSettle();

    final Size button = tester
        .renderObject<RenderBox>(find.byKey(const Key('bank-continue')))
        .size;
    expect(button.width, 364);

    final Size backdrop = tester
        .renderObject<RenderBox>(find.byKey(const Key('bank-backdrop')))
        .size;
    expect(backdrop.height, closeTo(BankDetaileScreen.backdropBottom, 0.01));
  });
}
