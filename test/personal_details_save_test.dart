import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/seller_profile_store.dart';
import 'package:seller_app/screens/personal_details_screen.dart';

void main() {
  setUp(() {
    SellerProfileStore.instance.reset();
    SellerProfileStore.instance.save(
      name: 'Ravi Kumar',
      mobile: '+91 98765 43210',
      email: 'ravi@example.com',
      sellerType: SellerType.farmer,
    );
  });

  testWidgets(
    'tapping Save multiple times while saving only saves once and pops once',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(412 * 3, 917 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      int saveCalls = 0;
      final Completer<String> completer = Completer<String>();

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (BuildContext context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => PersonalDetailsScreen(
                          profileSaver: ({
                            required String name,
                            required String mobile,
                            required String sellerType,
                            required String businessName,
                            required String businessLocation,
                            required String businessAddress,
                            String? avatarUrl,
                          }) {
                            saveCalls++;
                            return completer.future;
                          },
                        ),
                      ),
                    );
                  },
                  child: const Text('open personal'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open personal'));
      await tester.pumpAndSettle();
      expect(find.byType(PersonalDetailsScreen), findsOneWidget);

      final Finder saveBtn = find.byKey(const ValueKey('save-personal-details'));
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pump();
      await tester.tap(saveBtn);
      await tester.pump();
      await tester.tap(saveBtn);
      await tester.pump();

      expect(saveCalls, 1);

      completer.complete('saved-id');
      await tester.pumpAndSettle();

      // Returned cleanly to the previous route without popping the root route.
      expect(find.byType(PersonalDetailsScreen), findsNothing);
      expect(find.text('open personal'), findsOneWidget);

      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
    },
  );
}
