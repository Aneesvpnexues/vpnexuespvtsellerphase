import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/wallet_store.dart';
import 'package:seller_app/screens/wallet_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    WalletStore.instance.reset();
    WalletStore.instance.period = WalletPeriod.month;
  });

  testWidgets(
    'Transactions opens the full-history bottom sheet without overflow',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const MaterialApp(home: WalletPage()));
      await tester.pump();

      expect(tester.takeException(), isNull);
      await tester.tap(
        find.byKey(const ValueKey<String>('wallet-transactions-button')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Full transaction history'), findsOneWidget);
      expect(find.text('No transactions yet'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    },
  );
}
