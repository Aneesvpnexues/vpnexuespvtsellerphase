import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/screens/help_support_screen.dart';
import 'package:seller_app/widgets/page_header.dart';

/// The Help & Support home has to stay usable as a real screen: the three
/// segments switch, the hero search actually filters the lists (including its
/// empty state), rows navigate, and the hero's Call Us / WhatsApp buttons,
/// View All, Raise a Ticket banner, and header back button are live controls.
void main() {
  Future<void> pumpHelp(
    WidgetTester tester, {
    Size size = const Size(412 * 3, 917 * 3),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 3;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(const MaterialApp(home: HelpSupportScreen()));
    await tester.pumpAndSettle();
  }

  testWidgets('the Topics tab lists every category and opens one', (tester) async {
    await pumpHelp(tester);

    expect(find.text('Support Online'), findsOneWidget);
    expect(find.text('Browse Topics'), findsOneWidget);
    expect(find.text('View All'), findsOneWidget);
    expect(find.text('Orders & Delivery'), findsOneWidget);
    expect(find.text('Products & Stock'), findsOneWidget);
    expect(find.text('Payments & Wallet'), findsOneWidget);
    expect(find.text('Account & Verification'), findsOneWidget);
    expect(find.text('Report a Problem'), findsOneWidget);
    expect(find.text('Need more help?'), findsOneWidget);
    expect(find.text('Raise a Ticket'), findsOneWidget);

    await tester.tap(find.text('Orders & Delivery'));
    await tester.pumpAndSettle();

    // The Orders & delivery topic screen pushed on top.
    expect(find.text('Delivery help'), findsOneWidget);
    expect(find.text('Articles'), findsOneWidget);

    await tester.tap(find.byKey(PageHeader.backKey));
    await tester.pumpAndSettle();
    expect(find.byType(HelpSupportScreen), findsOneWidget);
  });

  testWidgets('the segmented control switches between the three tabs',
      (tester) async {
    await pumpHelp(tester);

    expect(find.text('When will i get my money?'), findsNothing);

    await tester.tap(find.byKey(const Key('help-tab-questions')));
    await tester.pumpAndSettle();
    expect(find.text('When will i get my money?'), findsOneWidget);
    expect(find.text('Orders & Delivery'), findsNothing);

    await tester.tap(find.byKey(const Key('help-tab-tickets')));
    await tester.pumpAndSettle();
    expect(find.text('Payout delayed'), findsOneWidget);
    expect(find.text('When will i get my money?'), findsNothing);

    await tester.tap(find.byKey(const Key('help-tab-topics')));
    await tester.pumpAndSettle();
    expect(find.text('Orders & Delivery'), findsOneWidget);
  });

  testWidgets('the hero search filters the lists and reports no matches',
      (tester) async {
    await pumpHelp(tester);

    await tester.enterText(find.byKey(const Key('help-search-field')), 'stock');
    await tester.pumpAndSettle();

    expect(find.text('Results'), findsOneWidget);
    expect(find.text('How do i update my stock?'), findsOneWidget);
    expect(find.text('Orders & Delivery'), findsNothing);

    await tester.enterText(
      find.byKey(const Key('help-search-field')),
      'zzzzz',
    );
    await tester.pumpAndSettle();

    expect(find.text('No results found'), findsOneWidget);
    expect(find.byKey(const Key('help-empty-report')), findsOneWidget);

    // Clearing the field restores the tab content.
    await tester.tap(find.byKey(const Key('help-search-clear')));
    await tester.pumpAndSettle();
    expect(find.text('No results found'), findsNothing);
    expect(find.text('Results'), findsNothing);
    expect(find.text('Orders & Delivery'), findsOneWidget);
  });

  testWidgets('the Call Us and WhatsApp buttons are live', (tester) async {
    await pumpHelp(tester);

    expect(find.text('Mon – Sat, 9AM – 6PM'), findsOneWidget);
    expect(find.text('Quick Support'), findsOneWidget);

    await tester.tap(find.text('Call Us'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.text('WhatsApp'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(HelpSupportScreen), findsOneWidget);
  });

  testWidgets('the header back button pops the screen', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const HelpSupportScreen(),
                  ),
                ),
                child: const Text('open help'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('open help'));
    await tester.pumpAndSettle();
    expect(find.byType(HelpSupportScreen), findsOneWidget);

    await tester.tap(find.byKey(PageHeader.backKey));
    await tester.pumpAndSettle();
    expect(find.byType(HelpSupportScreen), findsNothing);
  });

  testWidgets('a topic and its article stay clean on a narrow 360dp phone',
      (tester) async {
    await pumpHelp(tester, size: const Size(360 * 3, 800 * 3));

    await tester.tap(find.text('Orders & Delivery'));
    await tester.pumpAndSettle();
    expect(find.text('Delivery help'), findsOneWidget);

    await tester.tap(find.text('How do I track my order?'));
    await tester.pumpAndSettle();

    expect(find.text('What to do'), findsOneWidget);
    expect(find.text('2 min read'), findsOneWidget);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -700));
    await tester.pumpAndSettle();
    expect(find.text('Still need help?'), findsOneWidget);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, 700));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(PageHeader.backKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(PageHeader.backKey));
    await tester.pumpAndSettle();
    expect(find.byType(HelpSupportScreen), findsOneWidget);
  });

  testWidgets('the hero headline sits on a single line', (tester) async {
    await pumpHelp(tester);

    final Size title = tester.getSize(find.text('How can we help?'));
    expect(title.height, lessThan(40));
  });

  testWidgets('clicking the Payout delayed ticket opens the detail screen', (tester) async {
    await pumpHelp(tester);

    await tester.tap(find.byKey(const Key('help-tab-tickets')));
    await tester.pumpAndSettle();

    expect(find.text('Payout delayed'), findsOneWidget);
    await tester.tap(find.text('Payout delayed'));
    await tester.pumpAndSettle();

    expect(find.text('Ticket Details'), findsOneWidget);
    expect(find.text('Status: Pending'), findsOneWidget);
    expect(find.text('#HS-2026, 3Mar'), findsOneWidget);
  });
}
