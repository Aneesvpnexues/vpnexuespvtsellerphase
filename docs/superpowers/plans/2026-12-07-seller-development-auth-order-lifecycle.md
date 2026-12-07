# Seller Development Authentication and Order Lifecycle Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use task-by-task execution with a failing regression test before each production change.

**Goal:** Provide an explicitly debug-only phone-auth bypass while keeping production Firebase authentication and the existing order lifecycle secure and consistent.

**Architecture:** Keep the bypass behind `kDebugMode` and `APP_TEST_AUTH_BYPASS`; it creates a locally scoped test session rather than a Firebase identity. Registration bypasses only Firebase phone verification, while login continues to validate an existing registered seller and the configured demo code. Order transitions remain repository-validated and the protected pickup-code Edge Function remains the only production confirmation path.

**Tech Stack:** Flutter/Dart, Firebase Phone Auth, Supabase REST and Edge Functions, PostgreSQL migrations, Flutter tests.

**Spec:** `C:\Users\Admin\.codex\attachments\db2febf9-3725-4d17-9f1a-379f3e05d8be\Pasted text.txt`

## Global Constraints

- All changes stay on branch `hajith`.
- The bypass requires both a debug build and `APP_TEST_AUTH_BYPASS=true`; release builds always use Firebase.
- The local demo session must never create a Firebase UID, token, or verified-phone claim.
- Do not weaken RLS, deploy backend changes, or read/write a backend that has not been confirmed as test/staging.
- Login demo OTP and order pickup/delivery codes remain separate mechanisms.
- Preserve the existing UI architecture and use tests to prove behavior.

## Review Focus

- Debug sign-up must persist one pending registration and reach onboarding without rendering or requesting a login OTP.
- Debug login must reject an invalid OTP and unregistered number without a Firebase request.
- A release build must leave `testAuthBypassEnabled` false even with the dart define present.
- A terminal or stale order must not advance through another lifecycle action.
- A protected real-order pickup code must remain inaccessible to a debug session; only isolated sample orders may display a test code.

### Task 1: Development registration bypass

**Files:**
- Modify: `lib/screens/welcome_seller_screen.dart`
- Modify: `test/signup_flow_test.dart`

- [ ] Prove the debug Sign Up path validates, creates one pending registration, starts a local session, and opens Step 01 without invoking `AuthFlow.sendOtp`.
- [ ] Implement the dedicated debug path while leaving the production Firebase route unchanged.
- [ ] Run the focused widget test and the complete relevant test set.

### Task 2: Test-session boundaries and login behavior

**Files:**
- Modify: `lib/services/app_environment.dart`
- Modify: `lib/services/auth_flow.dart`
- Modify: `lib/data/session_store.dart`
- Modify: `lib/screens/otp_screen.dart`
- Test: `test/auth_flow_error_mapping_test.dart` (if present) or focused new tests

- [ ] Prove the flag is debug-only, the configured login OTP is displayed and accepted only in test mode, and no Firebase credential is created.
- [ ] Keep the local seller scope separate from Firebase UID/token fields.
- [ ] Run focused tests and static analysis.

### Task 3: Lifecycle and protected order-code regression audit

**Files:**
- Modify only where a failing lifecycle regression demonstrates a defect.
- Test: `test/order_*_test.dart`, `test/seller_order_repository_refresh_test.dart`

- [ ] Prove allowed transitions and terminal-state rejection, idempotent actions, server timestamp precedence, and protected pickup confirmation behavior.
- [ ] Preserve `confirm-order-pickup` as the Firebase-authorized production path and label sample-only code displays.
- [ ] Run the order regression suite.

### Task 4: Verification and audit report

**Files:**
- Modify: `docs/superpowers/plans/2026-12-07-seller-development-auth-order-lifecycle.md`

- [ ] Run formatter, focused tests, complete Flutter test suite, and static analysis.
- [ ] Record the repository-established lifecycle map, notification implementation, and the live-environment audit limitations without exposing secrets or customer data.

## Repository Audit Findings

### Authentication

- Production authentication remains `FirebaseAuth.verifyPhoneNumber()` followed by `signInWithCredential()` in `lib/services/auth_flow.dart`.
- The development bypass is guarded by both `kDebugMode` and the explicit `APP_TEST_AUTH_BYPASS` dart define. Its only accepted login code is `SessionStore.validOtp` (`123123`), which is also the code shown on the OTP screen.
- A bypass registration writes the existing `seller_registrations` record with `status = pending`, `phone_verified = false`, and no Firebase UID. It stores the registration id only as `SessionStore.localUserId`, never as `SessionStore.uid`.
- Login still checks `seller-registration-status` before opening the OTP page. A bypass session cannot call the real-order REST API, because it lacks Firebase authorization and the configured endpoint has not been established as a test environment.

### Order Lifecycle

| Current status | Seller action | Backend path | Result | Time source |
| --- | --- | --- | --- | --- |
| Pending | Accept or reject | Seller-scoped status PATCH guarded by expected status | Accepted or Rejected | `status_changed_at` trigger (029) |
| Accepted | Confirm buyer pickup code | `confirm-order-pickup` Edge Function -> locked `confirm_order_pickup` RPC | Confirmed | `status_changed_at` trigger (029) |
| Confirmed | Complete order | Seller-scoped status PATCH guarded by expected status | Delivered | `delivered_at` (026) and `status_changed_at` (029) triggers |
| Delivered / Rejected / Cancelled | None | No allowed forward transition | Terminal | Existing stored timestamps |

- The app enforces the same allowed transitions in `OrderStatusTransitions`; the database guard in migration 030 additionally rejects `confirmed` without the protected pickup RPC and `delivered` from anything other than `confirmed`.
- Pickup codes are four digits, generated per order in the protected `order_pickup_codes` table. They are not returned in seller order payloads. The seller sees a code only for explicitly isolated in-memory sample orders; the buyer-facing `order-pickup-code` function requires buyer Firebase authentication.
- There is no separately implemented delivery OTP in this repository. Completion is the confirmed-to-delivered transition. A delivery OTP must not be invented or substituted for the pickup code.

### Notifications

- Device notifications use Firebase Cloud Messaging plus `flutter_local_notifications`; the app requests permission, creates Android channel `seller_app_default`, persists the FCM token, renders foreground data messages locally, and routes notification taps to Home.
- The in-app notification list derives pending-order notices from `OrderStore`. No checked-in backend function sends lifecycle FCM messages, so end-to-end delivery cannot be confirmed from this codebase alone.

### Database and Live-Audit Boundary

- `assets/config/supabase.json` is present but its host name does not identify a test, development, or staging environment. No backend request, query, order mutation, pricing audit, or notification send was made.
- The checked-in historical migration `019_seller_orders.sql` grants broad anon order access. Firebase-based ownership checks exist in later Edge Functions, but the live migration state and deployed policy cannot be inferred safely. Correcting RLS or moving all direct status updates behind a Firebase-verifying Edge Function needs an approved staging target and the backend owner; no production security policy was changed.
- The Spring Boot backend source is not present, so its order creation, notification generation, order history, and price-snapshot behavior cannot be audited or changed from this repository.
