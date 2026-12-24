# BUG-010 Buyer Details Call Button Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Close BUG-010 and BUG-011 by proving the Buyer Details Call/Message actions hand off to the dialer and SMS composer on the shipped APK, removing the unused static card that can produce the reported dead tap, and making any launch failure visible.

**Architecture:** Keep the existing `GestureDetector` -> `BuyerContactLauncher.open` path in `OrderDetailsScreen` and `OrderPickupCodeScreen`. Add permanent phone-viewport and failure-path regression tests, delete the unused static `OrderBuyerCard`, then rebuild the demo release APK and verify the `tel:`/`sms:` hand-off on a physical phone. No new dependencies and no layout changes.

**Tech Stack:** Flutter/Dart, `url_launcher`, Android intents, Flutter widget tests, `adb`/`aapt`.

**Spec:** BUG-010 and BUG-011 in `C:\VP NEXEUS\Dec 11 - SellerAPK_Bugreport.pdf`; current source `lib/screens/order_details_screen.dart`, `lib/services/buyer_contact_launcher.dart`, and `test/order_details_buyer_test.dart`.

## Root Cause

The evidence points to the report being raised against a pre-fix demo build, not the current source.

- The BUG-010 screenshot on page 10 shows demo order `#NX4582` with the fixed date `12 Mar 2024, 10:30 AM` and the clipped heading `Order Accepte`. Those values come from `OrderDetail.samples` on the old sample-data Order Details screen. Current `HEAD` (`8545434`) renders the selected `Order` through `OrderDateFormat.formatDateTime`; it does not carry that hardcoded sample timestamp.
- The exact pre-fix state that matches the screenshot is commit `cf88a02` (26 November 2026):
  - `OrderDetail.samples` contains `#NX4582` with `date: '12 Mar 2024, 10:30 AM'`.
  - `_BuyerCard(order: detail)` renders Call and Message as plain `Container`s inside a `Stack`; there is no `GestureDetector`, `InkWell`, or callback around either pill.
  - Tapping a painted pill cannot run code, so the button does nothing on that APK.
- Commit `955b505` (30 November 2026, "Show real order details and let sellers contact buyers") replaced that card with the wired `_BuyerCard`, added `buyer-call-button` / `buyer-message-button` keys, and introduced `BuyerContactLauncher`. The old static card also survives in `lib/widgets/order_buyer_card.dart` as dead code with both pills labelled `Call`.
- The current code already fixes the interaction:
  - `lib/screens/order_details_screen.dart:1305` and `:1343` wrap the full `162x40` pills in `GestureDetector`s keyed `buyer-call-button` / `buyer-message-button`.
  - Both call `_contact(context, call: ...)` (`:1093`), which validates `order.buyerPhone` with `BuyerContactLauncher.normalizePhone` and calls `BuyerContactLauncher.open` (`lib/services/buyer_contact_launcher.dart:38`).
  - `lib/screens/order_pickup_code_screen.dart:1099` and `:1137` have the same wiring.
  - `test/order_details_buyer_test.dart:108` opens `tel:+919003122448` and `sms:+919003122448` successfully.
  - The December 10 release APK already contains both button keys.
- BUG-008, BUG-009, and BUG-013 on the same report show the same old hardcoded sample data (`Order Accepte`, `12 Mar 2024, 10:30 AM`, `Akash Stores collected the order`), confirming the APK under test predates the live-order screen.

The remaining work is therefore release integrity, not a new tap handler:

1. Delete the leftover static card so a stale merge cannot reintroduce a dead button.
2. Lock the current wiring with tests at a real phone viewport, including the failure path.
3. Rebuild the demo APK from `HEAD` and prove the hand-off on a physical phone.

If the new build still shows no action, the remaining suspect is the platform hand-off (no dialer/SMS handler, or the default dialer not accepting `ACTION_VIEW` for `tel:`). Task 3 captures the exact logcat and SnackBar evidence before any further code change.

## Global Constraints

- `tel:` and `sms:` only hand off to an external app. Never place a call or send a message automatically.
- Use only the selected order's `buyerPhone`; never substitute another buyer, a profile number, or a demo number.
- Validate with `BuyerContactLauncher.normalizePhone`: optional leading `+` and 7-15 digits after stripping spaces, brackets, dashes, and dots.
- Keep the Android `<queries>` entries for `tel`, `sms`, `mailto`, `http`, `https`, and `geo` in `android/app/src/main/AndroidManifest.xml`.
- Do not add packages or change the 412-wide `DesignCanvas` layout.
- English test expectations are used because the test app runs with the default language; user-facing failures still go through `AppStrings.trOf`.
- Demo APK build define: `APP_DEMO_BUILD=true`; demo login OTP: `123123`.
- Work from the repository root. Do not commit unrelated working-tree changes (`lib/data/supabase_kyc_storage.dart`, `lib/screens/product_details_screen.dart`, `lib/screens/verify_detaile.dart`, `test/my_products_status_test.dart`).
- Remove the scratch test `test/tmp_bug010_repro_test.dart` after its viewport case is folded into the permanent test.

## Review Focus

1. Tap near the edge of the visible Call/Message pill at a `360x800` logical viewport - the external app must open, proving the whole pill is hit-testable inside the scaled canvas.
2. Missing or malformed `buyerPhone` - the seller sees `Buyer phone number is unavailable.` and no external app opens.
3. Launcher returns `false`, throws `PlatformException`, or throws `MissingPluginException` - the seller sees `Could not open the phone app.` / `Could not open the messaging app.` and the app stays usable.
4. Switch orders, or open an unknown id - the number belongs to the selected order; an unknown order shows `Order not found` and no buyer buttons.
5. Stale build provenance - the new APK shows the selected order's live buyer name, phone, and date, never the hardcoded `#NX4582` / `12 Mar 2024, 10:30 AM` / `Akash Stores` sample.

---

### Task 1: Lock the wired buyer-contact behavior with tests

**Files:**
- Modify: `test/order_details_buyer_test.dart`
- Delete: `test/tmp_bug010_repro_test.dart` (scratch reproduction; fold its viewport case into the permanent test)

**Interfaces:**
- Consumes: `OrderDetailsScreen(orderId:)`, `BuyerContactLauncher.debugLauncher`, `Key('buyer-call-button')`, `Key('buyer-message-button')`.
- Produces: no production API changes; all tests should pass against current `HEAD`.

- [ ] **Step 1: Update the stale unknown-order test**

Replace the three `Not available` expectations with the current not-found state:

```dart
testWidgets('an unknown order shows the not-found state', (
  WidgetTester tester,
) async {
  await pumpDetails(tester, '#ON7999');

  expect(find.text('Order not found'), findsOneWidget);
  expect(
    find.text('This order is not available for this seller.'),
    findsOneWidget,
  );
  expect(find.text('Not available'), findsNothing);
  expect(find.byKey(const Key('buyer-call-button')), findsNothing);
  expect(find.byKey(const Key('buyer-message-button')), findsNothing);
});
```

- [ ] **Step 2: Add the phone-viewport edge-tap test**

Use `physicalSize = Size(1080, 2400)` and `devicePixelRatio = 3` (360x800 logical), which is the viewport that reproduced the real device scale. Tap `4` logical pixels inside the top-left of the Call pill and `4` inside the bottom-right of the Message pill:

```dart
testWidgets('Call and Message hit the full pill at a phone viewport', (
  WidgetTester tester,
) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final List<Uri> launched = <Uri>[];
  BuyerContactLauncher.debugLauncher = (Uri uri) async {
    launched.add(uri);
    return true;
  };

  await tester.pumpWidget(
    const MaterialApp(home: OrderDetailsScreen(orderId: '#ON7001')),
  );
  await tester.pumpAndSettle();

  final Finder call = find.byKey(const Key('buyer-call-button'));
  await tester.ensureVisible(call);
  await tester.pumpAndSettle();
  final Rect callRect = tester.getRect(call);
  await tester.tapAt(callRect.topLeft + const Offset(4, 4));
  await tester.pumpAndSettle();

  final Finder message = find.byKey(const Key('buyer-message-button'));
  await tester.ensureVisible(message);
  await tester.pumpAndSettle();
  final Rect messageRect = tester.getRect(message);
  await tester.tapAt(messageRect.bottomRight - const Offset(4, 4));
  await tester.pumpAndSettle();

  expect(
    launched.map((Uri uri) => uri.toString()),
    <String>['tel:+919003122448', 'sms:+919003122448'],
  );
});
```

- [ ] **Step 3: Add the launch-failure tests**

For a failed Call, set `debugLauncher = (Uri uri) async => false`, tap the Call key, pump the SnackBar entrance, and assert both the visible message and the stored error:

```dart
expect(find.text('Could not open the phone app.'), findsOneWidget);
expect(
  BuyerContactLauncher.lastError.value,
  'Could not open the phone app.',
);
```

Repeat for Message with `Could not open the messaging app.`. Prove the app did not attempt a fallback number by asserting the launcher was called exactly once with `tel:+919003122448` or `sms:+919003122448`.

Add one throwing-launcher case as well:

```dart
BuyerContactLauncher.debugLauncher = (Uri uri) async =>
    throw PlatformException(code: 'ACTIVITY_NOT_FOUND');
```

After tapping Call and pumping, expect `Could not open the phone app.` and no uncaught exception (`tester.takeException()` is `null`).

- [ ] **Step 4: Add the missing-phone test**

Seed one order with `buyerPhone: ''`, capture the attempted URIs, pump it, tap Call, and assert:

```dart
expect(find.text('Buyer phone number is unavailable.'), findsOneWidget);
expect(attempted, isEmpty);
```

- [ ] **Step 5: Run the focused tests**

Run:

```bash
flutter test test/order_details_buyer_test.dart
```

Expected: all tests pass. If the edge-tap test fails, the fix is to keep the `GestureDetector` wrapping the full `162x40` `Container` with `behavior: HitTestBehavior.opaque`; do not shrink the hit area to the icon or label.

- [ ] **Step 6: Delete the scratch test**

```bash
rm test/tmp_bug010_repro_test.dart
```

- [ ] **Step 7: Commit**

```bash
git add test/order_details_buyer_test.dart
git commit -m "test: lock buyer call and message hand-off"
```

### Task 2: Remove the obsolete static buyer card

**Files:**
- Delete: `lib/widgets/order_buyer_card.dart`

**Interfaces:**
- Consumes: nothing.
- Produces: no replacement; the live cards remain in `order_details_screen.dart` and `order_pickup_code_screen.dart`.

- [ ] **Step 1: Confirm the widget is unused**

```bash
grep -rn "OrderBuyerCard\|order_buyer_card" lib test --include="*.dart"
```

Expected: only `lib/widgets/order_buyer_card.dart` itself. Do not delete `lib/widgets/label_text.dart`; it is still used by other screens and `order_progress_hero.dart`.

- [ ] **Step 2: Delete the file**

```bash
git rm lib/widgets/order_buyer_card.dart
```

- [ ] **Step 3: Verify the tree**

```bash
flutter analyze
flutter test test/order_details_buyer_test.dart
```

Expected: `No issues found!` and the focused test suite passes.

- [ ] **Step 4: Commit**

```bash
git commit -m "chore: remove unused static buyer card"
```

### Task 3: Rebuild and verify the demo release APK on a physical phone

**Files:**
- Build artifact: `build/app/outputs/flutter-apk/app-release.apk` (gitignored; do not commit)

**Interfaces:**
- Consumes: the current `HEAD` source and the Android manifest queries.
- Produces: a verified APK, a commit hash, and device evidence for the bug ticket.

- [ ] **Step 1: Build from a clean tree**

```bash
flutter clean
flutter pub get
flutter build apk --release --dart-define=APP_DEMO_BUILD=true
```

Expected: `Built build/app/outputs/flutter-apk/app-release.apk`.

- [ ] **Step 2: Verify the APK contains the wired buttons**

```bash
tmpdir="$(mktemp -d)"
unzip -o -q build/app/outputs/flutter-apk/app-release.apk \
  'lib/arm64-v8a/libapp.so' -d "$tmpdir"
grep -a -c -F 'buyer-call-button' "$tmpdir/lib/arm64-v8a/libapp.so"
grep -a -c -F 'buyer-message-button' "$tmpdir/lib/arm64-v8a/libapp.so"
```

Expected: `1` for each key. If either is `0`, the APK was not built from this tree; stop and rebuild.

- [ ] **Step 3: Verify the manifest still declares the schemes**

```bash
"$LOCALAPPDATA/Android/Sdk/build-tools/36.0.0/aapt.exe" \
  dump xmltree build/app/outputs/flutter-apk/app-release.apk \
  AndroidManifest.xml | grep -A 2 'scheme.*tel'
```

Expected: a `tel` data element. Repeat for `sms`.

- [ ] **Step 4: Install and run on a physical Android phone**

```bash
adb install -r build/app/outputs/flutter-apk/app-release.apk
adb shell am start -n com.example.seller_app/.MainActivity
```

Log in with the registered seller phone and OTP `123123`, then:

1. Open Orders and open an order whose buyer phone is known.
2. Scroll to Buyer Details.
3. Tap Call. Expected: the dialer opens with that order's number; the app does not place the call.
4. Return to the app and tap Message. Expected: the default SMS composer opens with that order's number.

- [ ] **Step 5: Capture failure diagnostics if the hand-off does not happen**

If the dialer/SMS app does not open, capture the visible SnackBar and:

```bash
adb logcat -d -t 400 | grep -i -E "ACTIVITY_NOT_FOUND|url_launcher|PlatformException|BuyerContact"
```

Record the phone model, Android version, default dialer app, default SMS app, the exact order id, and the logcat lines in the bug ticket. Do not change the intent action until this evidence is available.

- [ ] **Step 6: Record the build evidence**

Write the commit hash (`git rev-parse --short HEAD`), version code/name, and the Task 3 step 4 result into the bug ticket. No source commit is required for this task.

### Task 4: Hand the verified build back to QA

**Files:**
- Modify: none (bug-ticket text only)

**Interfaces:**
- Consumes: Task 3's APK and evidence.
- Produces: a re-test request that can close BUG-010 and BUG-011.

- [ ] **Step 1: Attach the new APK and provenance**

Include the APK, commit hash, version code/name, and the demo login phone used.

- [ ] **Step 2: State the root cause and the re-test**

Tell QA the previous APK showed the old hardcoded sample screen (evidence: `#NX4582`, `12 Mar 2024, 10:30 AM`, `Order Accepte`), while the new build must show the selected order's live buyer name, phone, and date. Ask QA to re-run the BUG-010 and BUG-011 steps on the attached APK.

- [ ] **Step 3: Close or escalate**

If both external apps open with the correct buyer number, close BUG-010 and BUG-011. If Call still does nothing, attach the Task 3 step 5 diagnostics and re-open with the platform hand-off evidence.
