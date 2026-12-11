# Seller Demo-Build Authentication, Orders and KYC Implementation Plan

> **Status:** Implemented on branch `hajith` on 2026-12-08. Remaining server
> migration steps and APK packaging are listed at the end.

**Goal:** Let a tester install a release APK, log in with the demo OTP, and
exercise the complete seller flow — products, orders, sales, pickup codes,
wallet and KYC — using only that seller's rows in the test Supabase project,
without weakening production authentication.

**Architecture:** An explicit `APP_DEMO_BUILD=true` define opts a release APK
into the demo environment, but only while the app is connected to a recognised
test Supabase project. The demo OTP creates a local session without a Firebase
identity. After login, the app matches the entered phone to a seller profile
and resolves that profile's server owner id (Firebase UID first, legacy
profile id second). Every product, order, wallet and KYC request is scoped to
that owner. Debug APKs keep the no-SMS test environment by default; setting
`APP_USE_FIREBASE_OTP=true` selects real Firebase OTP for a debug run.
Production release builds without the demo define behave exactly as before.

**Tech Stack:** Flutter/Dart, Firebase Phone Auth, Supabase REST, Storage and
Edge Functions, PostgreSQL migrations, Flutter tests.

## Environment Rules

- Demo mode requires **all** of:
  - `APP_DEMO_BUILD=true` at compile time (or `kDebugMode` for a debug run),
  - `APP_USE_FIREBASE_OTP` not set,
  - a Supabase URL recognised as the test database
    (`josthmsndbjviwnszgml`, `rqvxjqpjhvmnpzhuuhro`, localhost).
- Demo login OTP is `123123`; the demo pickup code is `1234`.
- A demo session never creates a Firebase UID, token or verified-phone claim.
  `SessionStore.localUserId` holds the local profile scope and
  `SessionStore.testOrderSellerId` holds the resolved server owner; neither is
  ever treated as a Firebase identity.
- A local test session can read only the owner id resolved from the exact
  phone-matched profile. Product and order APIs reject a mismatched owner.
- Writes additionally require `APP_TEST_DATA_WRITES=true` (debug launch
  profile or demo build defaults).
- If the phone does not match any profile, login falls back to the local
  registration scope and the normal onboarding flow; it never inherits another
  tester's owner.

## Completed Work

### 1. Demo build and OTP

- [x] Added `APP_DEMO_BUILD` and `AppEnvironment.isTestDatabaseUrl()`; demo
      mode is impossible on an unrecognised (production) host.
- [x] Debug builds default to the test environment; Firebase requires an
      explicit debug define.
- [x] OTP screen accepts and displays the demo OTP only in demo/test mode; the
      demo-banner text no longer names one hardcoded phone.
- [x] Registration-status lookup falls back to the seller profile table in a
      demo build if the Edge Function is unavailable.

### 2. Per-seller owner resolution

- [x] `SessionStore.serverDataOwnerId` resolves test owner -> Firebase UID ->
      local scope.
- [x] OTP login reads the profile matched by phone and stores
      `testOrderSellerId` (profile Firebase UID, else profile `user_id`) plus
      the local profile scope; products/orders refresh again once resolved.
- [x] Product, order, wallet, bank and KYC access all use the same owner.
- [x] Cold start restores the same owner from the persisted session.
- [x] Removed the hardcoded designated-test-phone gate; any registered seller
      may use their own test data in a demo build.

### 3. Orders and sales

- [x] `OrderItem.fromJson` reads `name`/`current_price` with
      `product_name`/`rate` fallbacks, numeric quantities and both image
      columns. Order creation writes both column pairs.
- [x] Order details therefore show the DB product name, price, quantity and
      line total.
- [x] `isTestOrderId()` covers `#AN-TEST-`, `#DEMO-` and app-created `#NX`
      ids; only those may use the test pickup path.
- [x] Pickup screen shows `TEST CODE: 1234` only for a test order in a
      writable test session.
- [x] Pickup confirmation uses `confirm_debug_test_order_pickup`;
      when migration 032 is absent on the test database it falls back to a
      guarded accepted -> confirmed PATCH (test host, test session, demo code
      only). Any other environment keeps the setup-requirement message.
- [x] Home refreshes products, orders and wallet on every open; the login and
      cold-start paths refresh once the owner is known.
- [x] Sales Overview and Profile use `seller_transactions` credits only, so
      pending/accepted orders never count as sales and delivered orders do.

### 4. KYC

- [x] `saveVerifyDetails` writes under the resolved server owner, so a demo
      login and a later Firebase login see the same row.
- [x] KYC identity candidates include the resolved owner.
- [x] Legacy rows with a filename but no `*_storage_path` recover the object
      by listing `${owner}/` in the `kyc-documents` bucket and matching the
      slot prefix (`aadhaar_`, `pan_`, `business_`).
- [x] Uploaded documents are previewable through the existing signed-URL
      viewer; unrecoverable device-only files are shown as unavailable.

### 5. Server data

- [x] `seller-backend/db/032_debug_test_order_pickup.sql` defines the
      test-only pickup RPC (code `1234`, seller + status checked).
- [x] `seller-backend/db/033_demo_test_data.sql` normalises item columns and
      seeds a pending, accepted and delivered demo order plus one ledger
      credit for every seller with products but no orders.
- [x] Anees (`+919092300365`) has three seeded orders in the test project:
      - `#DEMO-2E29C192C6` — pending, 2 x Apple, 480
      - `#DEMO-ACCC3D3434` — accepted, 5 x Apple, 1200
      - `#DEMO-38BF133600` — delivered, 3 x Apple, 720 + 720 credit
      Each item row has both `name`/`rate` and `product_name`/`current_price`.
- [x] `seller-backend/db/033_demo_test_data.sql` is idempotent enough to
      re-run; it derives sellers from `sellers_products`, so no owner id or
      phone is hardcoded.

### 6. Verification

- [x] `dart format` on all touched files.
- [x] `flutter analyze` — no issues.
- [x] `flutter test` — 272 tests passed.
- [x] Regression tests added for demo-build gating, per-owner isolation,
      order-item parsing, KYC object recovery, pickup RPC routing and the
      guarded fallback, and the demo-OTP notice.
- [x] `test/flutter_test_config.dart` opts every test out of the new debug
      defaults so production-style behaviour stays the test baseline.

## Remaining Manual Steps

1. **Test database migrations.** The current test project
   (`josthmsndbjviwnszgml`) does not have migration 030's guard trigger or the
   032 pickup RPC. A direct `confirmed` PATCH succeeded during verification,
   which is why the guarded fallback exists. Run, in the Supabase SQL Editor:
   - `seller-backend/db/030_order_completion_code.sql`
   - `seller-backend/db/032_debug_test_order_pickup.sql`
   - `seller-backend/db/033_demo_test_data.sql`
   After 030 + 032 are installed, pickup uses the RPC again and the fallback is
   no longer reached.
2. **Build the tester APK.**
   `flutter build apk --release --dart-define=APP_DEMO_BUILD=true`
   Output: `build/app/outputs/flutter-apk/app-release.apk`.
3. **Install and log in** with the tester's registered phone; enter OTP
   `123123`. Any seller can use their own data; a seller with products but no
   orders gets demo orders once 033 runs (or after manually seeding them).

## Safety Notes

- Production release builds without `APP_DEMO_BUILD` never enter demo mode,
  even if the define is present, because the connected host must be a known
  test database.
- `APP_USE_FIREBASE_OTP=true` always selects Firebase and disables demo mode.
- The 032 RPC and the guarded fallback are test-only paths; the production
  pickup Edge Function and the 030 trigger remain the production rules.
- Real buyer orders (`#ON…`) never match the test-order id check.
