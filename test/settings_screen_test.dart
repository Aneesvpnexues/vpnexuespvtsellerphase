import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/notification_preferences_store.dart';
import 'package:seller_app/screens/settings_screen.dart';
import 'package:seller_app/theme/app_colors.dart';

import 'support/fake_key_value_store.dart';

const Key stockAlertsToggle = Key('settings-stock-alerts-toggle');

/// The visual state of a switch, read from its track colour. The outer
/// rounded Container is the track; the inner circular one is the thumb.
bool _isOn(WidgetTester tester, Key key) {
  final Container track = tester.widget<Container>(
    find.descendant(
      of: find.byKey(key),
      matching: find.byWidgetPredicate(
        (Widget widget) =>
            widget is Container &&
            widget.decoration is BoxDecoration &&
            (widget.decoration! as BoxDecoration).borderRadius != null,
      ),
    ),
  );
  return (track.decoration! as BoxDecoration).color ==
      AppColors.businessToggle;
}

Future<void> _pumpSettings(WidgetTester tester) async {
  await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    // BUG-020 repro: enable Stock alerts, leave Settings, come back.
    NotificationPreferencesStore.instance
        .attachStorage(FakeKeyValueStore());
  });

  testWidgets('stock alerts starts off on a fresh install',
      (tester) async {
    await _pumpSettings(tester);

    expect(find.text('Stock alerts'), findsOneWidget);
    expect(_isOn(tester, stockAlertsToggle), isFalse);
  });

  testWidgets('stock alerts stays on when Settings is reopened',
      (tester) async {
    tester.view.physicalSize = const Size(412, 917);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await _pumpSettings(tester);

    await tester.tap(find.byKey(stockAlertsToggle));
    await tester.pumpAndSettle();
    expect(_isOn(tester, stockAlertsToggle), isTrue);

    // Leave Settings entirely so a fresh screen instance is created on the
    // way back, just like the bug report's navigate-back / reopen steps.
    final NavigatorState navigator = Navigator.of(
      tester.element(find.byType(SettingsScreen)),
    );
    navigator.pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(
          body: Center(child: Text('Somewhere else')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Somewhere else'), findsOneWidget);

    navigator.push<void>(
      MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
    );
    await tester.pumpAndSettle();

    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(_isOn(tester, stockAlertsToggle), isTrue);
  });
}
