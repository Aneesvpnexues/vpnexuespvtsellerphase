# Seller → Delivery Partner integration readiness

Status: **end-to-end chain implemented and verified; dispatch is behind a default-off flag.**
The Buyer backend attributes buyer orders to a seller and snapshots the seller-side
columns, the Seller app reads those buyer-shaped rows/items, the Delivery Partner backend
exposes an idempotent `POST /v1/seller/orders` route, and the Seller app sends the payload
with a shared ingest key as soon as the seller accepts a delivery order. The partner
broadcasts the job to every eligible driver within 7 km and the first to accept claims it.
Runtime behaviour is unchanged until `DELIVERY_PARTNER_SYNC_ENABLED=true` is set with a
reachable endpoint and matching ingest key.

See §13 for the end-to-end wiring that was added after the original analysis.

Scope: sending a **confirmed delivery order** from the Seller app to the Delivery Partner
backend.

Constraints honoured:

- No changes to the Buyer/Seller Supabase database.
- No direct connection to the Delivery Partner database.
- No service keys or DB credentials in the Flutter app.
- The existing `/v1/seller/orders/{id}/confirm` endpoint is **not** called with the Seller's
  text order id (`#NX7001`).
- The existing confirmation flow is unchanged at runtime: the new dispatch path is behind a
  default-off flag (`DELIVERY_PARTNER_SYNC_ENABLED`, default `false`).
- No Supabase schema change, no Delivery Partner DB access, and no credentials in Flutter.

---

## 0. Verified end-to-end (2026-12-04)

The Delivery Partner backend route is implemented and was exercised against the live
delivery database.

| Item | Implemented value |
|---|---|
| Endpoint | `POST /v1/seller/orders` (`backend/src/modules/seller.ts`) |
| Auth | `X-Seller-Api-Key: <SELLER_INGEST_API_KEY>` — shared server-to-server secret |
| Idempotency | Unique `(seller_id, seller_order_id)`; a replay returns `200` + `idempotent: true` |
| Dispatch trigger | When the seller **accepts** the order (`pending → accepted`), not at confirmation |
| Driver reach | Broadcast to every `active` partner in the order's hub whose radius covers the drop (`SELLER_BROADCAST_RADIUS_KM`, default 7 km) |
| Claiming | The order stays `created` with no `partner_id`; eligible drivers see it as `assigned`, and `POST /v1/orders/:id/accept` claims it atomically |
| Coordinates | Missing `delivery.latitude/longitude` are geocoded from `delivery.address`; failure returns `422 MISSING_DROP_COORDINATES` |
| Customer delivery code | Generated and hashed partner-side; never returned to the seller |
| Seller ↔ driver handover OTP | Temporary sample code `1234` (configurable with `SELLER_SAMPLE_HANDOVER_CODE`); shown in the partner order detail and entered in the Seller app |
| Partner app sign-in | **One-time code** login calls `POST /v1/auth/login/otp/start` / `verify` and stores a real partner session; the development OTP is returned by the API and auto-filled |
| Partner app live updates | Orders tab polls `GET /v1/orders` every 10 s and shows a toast when a new nearby order appears; Home polls unread notifications |
| Test order | **Test order** button on Seller → My Orders creates a local delivery order with real Anna Nagar coordinates |
| Physical-device check | Seller APK on the I2018 (`30876268020001Y`) created `#NXT886428` (`VPN-2007`); the partner app claimed it, and entering `1234` moved it to `picked_up` |

Verified first response:

```json
{
  "delivery_order_id": "731d8993-1a5b-4335-b7ca-4d027425d374",
  "order_code": "VPN-2004",
  "status": "created",
  "notified_partners": 1,
  "distance_km": 6.57,
  "eta_minutes": 20
}
```

Verified replay: `200` with `{"idempotent": true}`. Verified driver flow: the unclaimed
order appears in `GET /v1/orders?tab=active` as `assigned`, the detail includes the hub
pickup and drop coordinates, and `POST /v1/orders/{id}/accept` returns
`{"status":"accepted"}` while setting `partner_id` and `status='accepted'` in the DB.

### 0.1 Connect the Seller app

Two ready-made define files are in the Seller repo (git-ignored because they hold the key):

```bash
# Android emulator (host loopback)
flutter run --dart-define-from-file=dart_defines.delivery.emulator.json

# Physical phone over USB debugging (uses `adb reverse`, see below)
flutter run -d <device-id> --dart-define-from-file=dart_defines.delivery.device.json
```

For a USB device, forward the backend port first so the phone can use `127.0.0.1:4000`
without relying on Wi-Fi or Windows Firewall:

```bash
adb reverse tcp:4000 tcp:4000
adb reverse --list
```

The equivalent explicit defines:

```bash
flutter run \
  --dart-define=DELIVERY_PARTNER_SYNC_ENABLED=true \
  --dart-define=DELIVERY_PARTNER_API_BASE_URL=http://<delivery-backend-host>:4000 \
  --dart-define=DELIVERY_PARTNER_ORDERS_PATH=/v1/seller/orders \
  --dart-define=DELIVERY_PARTNER_API_KEY=<SELLER_INGEST_API_KEY>
```

Android emulator: `http://10.0.2.2:4000`. A phone on the same Wi-Fi can instead use the PC's
LAN IP (currently `192.168.1.7`) if port 4000 is allowed through the firewall.
`.vscode/launch.json` has matching run configurations.

### 0.2 Partner app sign-in and live orders

The Partner app's **One-time code** login now calls the backend
(`POST /v1/auth/login/otp/start` then `/otp/verify`). In development the backend returns
the code and the app fills it in; in production the code arrives by SMS. This matters
because the Orders tab only reads `/v1/orders` when the app holds a real partner session —
the old offline login (`123456`) never created one.

Once signed in as `+918248143980` (`VPN-P-10012`):

1. **Home** shows the partner online in Anna Nagar with the 7 km radius.
2. **Orders → Active** polls every 10 s. A new seller order appears without a manual
   refresh and a toast announces it.
3. Open the order: the **Handover OTP** (`1234`) is shown under the status pill on the map
   header, and **ACCEPT ORDER** claims the order atomically.
4. After the seller enters `1234`, the next poll shows the order as **Picked up**.

### 0.3 Still open

1. Real drop coordinates / street address: the seller order carries only a display location
   (`buyer_location`). Until the Buyer app stores a real address and lat/lng, geocoding can
   only approximate the drop point.
2. Item weight in grams: not stored on seller lines; the partner defaults each crate to 1 kg.
3. Customer delivery code delivery: generated and hashed partner-side, but the buyer does not
   receive it yet. Agree how the buyer gets the 4-digit delivery code.
4. Seller ↔ driver handover OTP is a fixed sample (`1234`) so the test flow works end-to-end.
   Replace `SELLER_SAMPLE_HANDOVER_CODE` with a per-order secret before production.
5. Status callbacks: the Delivery Partner does not push accepted/picked-up/delivered back to
   the seller order yet; polling or a webhook is still to be agreed.
6. Key handling: `X-Seller-Api-Key` embedded in a Flutter build is extractable. For
   production, proxy the call through the Seller backend and keep the key server-side.

---

## 1. Executive summary

| Question | Finding |
|---|---|
| Is there a `delivery_partner_api.dart` in this repo? | **Yes — implemented in this change** at `lib/services/delivery_partner_api.dart`. It is used only when the integration flag is enabled. |
| Does the Delivery Partner backend expose a Seller-order ingestion route? | **Yes — added in this change.** `POST /v1/seller/orders` (`backend/src/modules/seller.ts`) accepts the payload in §6.3, authenticates with `X-Seller-Api-Key`, and derives hub/distance/ETA/crates/pay/delivery-code hash. The partner-side UUID is returned as `delivery_order_id`; the seller text id stays in the body. |
| Are buyer delivery coordinates available? | **No.** The Seller app has no buyer latitude/longitude data in the database or cache; `Order` now has optional `buyerLatitude` / `buyerLongitude` fields for when the backend supplies them. Only the Seller's own pickup coordinates exist. |
| Is a full delivery address available? | **Only a free-text display value** (`orders.buyer_location`, e.g. `Trichy, Tamil Nadu`). No street address, pincode, or coordinates. |
| Are items/quantities/product names available? | **Yes** — full `order_items` rows are loaded with the order. |
| Are delivery charges available? | **Yes** — `orders.delivery_charges`. |
| Is a scheduled delivery date available? | **Partially** — `orders.expected_pickup_date` is a `DATE` (no time slot). It is the only date on the order and is displayed for both pickup and delivery. |
| Can the current flow safely dispatch? | **With the flag on, yes.** `confirmDeliveryOrder` only marks `confirmed` after a 2xx response; failures leave the previous status and stay on the screen. With the flag off, the original local-only flow is preserved. |

**Remaining blockers before integration can be switched on in production:**

1. Buyer delivery coordinates are still not persisted. The partner route geocodes the
   address when coordinates are absent and returns `MISSING_DROP_COORDINATES` if that
   fails; a real street address/pincode is required for reliable dispatch.
2. The shared ingest key (`SELLER_INGEST_API_KEY` / `DELIVERY_PARTNER_API_KEY`) must be
   configured on both sides, and the partner migration `0012_seller_orders.sql` applied.
3. The hand-over code is still a placeholder and item weights are not captured; the partner
   derives crate weights from 1 kg defaults until item weights exist.
4. `DEFAULT_SELLER_ID` should be set in the Buyer backend (or `SELLER_INCLUDE_UNASSIGNED_ORDERS`
   left on) so buyer orders are attributable to the Seller app.

---

## 2. Current Seller confirmation flow

### 2.1 Screen flow

`lib/screens/order_details_screen.dart`

| Trigger | Current behaviour | Network call |
|---|---|---|
| Slide on `pending` (`_onSlide`) | `OrderStore.markOrder(orderId, accepted)` then notifies the Delivery Partner in the background and opens the pickup-code screen | `POST /v1/seller/orders` when on (delivery only); none when off |
| Slide on `accepted` | Opens the pickup-code screen | None |
| 4-digit code submitted (`order_pickup_code_screen.dart`, `_submit`) | **Flag off:** any 4-digit code is accepted; `OrderStore.markOrder(orderId, confirmed)`; records a sale and opens confirmation. **Flag on:** `confirmDeliveryOrder` re-sends the same idempotent payload (a no-op if the accept-time send succeeded) and only then marks it confirmed; on failure the order keeps `accepted` and the seller stays on the screen. | None when off; `POST /v1/seller/orders` when on (delivery only) |
| Slide on `confirmed` | `SellerOrderRepository.markDelivered(...)` then opens the completed screen | Supabase PATCH (best-effort to Delivered only) |
| Reject | `OrderStore.markOrder(orderId, rejected)` | None |

### 2.2 Status persistence

`lib/data/order_store.dart`

- `markOrder` (lines 632–651) writes `_localStatus` and notifies listeners **first**; the
  `SharedPreferences` write is best-effort and never blocks or rolls back.
- `markDelivered` (lines 658–682) does the same for Delivered and records a local timestamp.
- `applyRemoteOrder` (lines 686–711) is the only path that replaces local state with a server
  response.

### 2.3 Supabase writes

`lib/data/seller_order_repository.dart`

- `markDelivered` (lines 56–100) marks the order delivered locally **before** attempting the
  Supabase PATCH and deliberately swallows failures.
- This is acceptable for an offline-first Delivered timestamp, but it is **not** acceptable
  for confirming/accepting a delivery order, where a failed dispatch must leave the order in
  its previous state.

`lib/data/supabase_order_api.dart`

- `updateOrderStatus` (lines 186–222) PATCHes by `order_id` + `seller_id` and returns the row.
- `confirmOrderPickup` (lines 224–251) sets `confirmed` **before** writing the wallet
  transaction; a failed transaction is only logged. It must not be reused as the delivery
  dispatch path without restructuring.

### 2.4 What "confirmed" means today

`OrderStatus.confirmed` is a local/Supabase seller status. There is no Delivery Partner
order, no delivery job id, and no acceptance handshake. For a `pickup_type = delivery` order
the UI even says "Waiting for the delivery partner to arrive at your location", so the
Delivery Partner is currently external to the app.

---

## 3. Data model review

### 3.1 `Order` — `lib/data/order_store.dart` (lines 200–347)

| Field | Type | JSON key | Source / notes |
|---|---|---|---|
| `id` | `int` | `id` | Local `BIGSERIAL`; not a cross-system identifier. UUID rows parse to `0` (BUG-002). |
| `orderId` | `String` | `order_id` | Stable business key, e.g. `#NX7001`. **This is the Seller order id to send.** |
| `buyerId` | `String` | `buyer_id` | Buyer Firebase UID (or `demo-buyer`). |
| `sellerId` | `String` | `seller_id` | Seller Firebase UID. |
| `totalAmount` | `double` | `total_amount` | Stored order total (INR). |
| `deliveryCharges` | `double` | `delivery_charges` | Flat delivery fee (INR). |
| `status` | `OrderStatus` | `status` | pending / accepted / confirmed / delivered / rejected / cancelled. |
| `pickupType` | `PickupType` | `pickup_type` | `buyer_pickup` or `delivery`. |
| `expectedPickupDate` | `DateTime?` | `expected_pickup_date` | DB `DATE`; the only scheduled date. No time/slot. |
| `buyerNote` | `String?` | `buyer_note` | Free text; sometimes contains delivery instructions. |
| `sellerNote` | `String?` | `seller_note` | Seller's own note. |
| `buyerPickupEnabled` | `bool` | `buyer_pickup_enabled` | Fulfilment flags. |
| `deliveryEnabled` | `bool` | `delivery_enabled` | Fulfilment flags. |
| `items` | `List<OrderItem>` | `order_items` | Embedded rows from PostgREST. |
| `createdAt` | `DateTime?` | `created_at` | Placed timestamp. |
| `updatedAt` | `DateTime?` | `updated_at` | Last update. |
| `deliveredAt` | `DateTime?` | `delivered_at` | Backend trigger timestamp. |
| `buyerName` | `String?` | `buyer_name` | Nullable; added by migration 025. |
| `buyerLocation` | `String?` | `buyer_location` | **Free-text display location only** (e.g. city/state). |
| `buyerPhone` | `String?` | `buyer_phone` | Nullable; may be formatted (`+91 98765 43210`). |
| `buyerType` | `String?` | `buyer_type` | Optional category badge. |

Derived values:

- `subtotal = sum(item.lineTotal)`
- `finalTotal = subtotal + deliveryCharges`
- `itemCount = items.length`

### 3.2 `OrderItem` — `lib/data/order_store.dart` (lines 136–198)

| Field | Type | JSON key | Notes |
|---|---|---|---|
| `id` | `int` | `id` | Local line id. |
| `orderId` | `int` | `order_id` | Numeric FK, **not** the text order id. |
| `productId` | `int` | `product_id` | Seller's product id (0 for sample rows). |
| `quantity` | `int` | `quantity` | Quantity in `unit`. |
| `unit` | `String` | `unit` | `kg`, `liters`, `pieces`, `bundles`. |
| `rate` | `double` | `rate` | Price per unit (INR). |
| `totalPrice` | `double` | `total_price` | Line total (INR). |
| `productName` | `String` | `product_name` | Denormalised display name. |
| `imageUrl` | `String?` | `product_image` | Optional product photo URL. |

**Missing from `OrderItem`:** weight in grams, per-unit weight, SKU, packaging/crate
information.

### 3.3 Seller Supabase schema (`seller-backend/db/`)

`019_seller_orders.sql` defines `public.orders` with:

```
order_id, buyer_id, seller_id, total_amount, delivery_charges, status,
pickup_type, expected_pickup_date, buyer_note, seller_note,
buyer_pickup_enabled, delivery_enabled, created_at, updated_at
```

`025_order_item_image_and_demo_orders.sql` adds:

```
orders.buyer_name, orders.buyer_location, orders.buyer_phone, orders.buyer_type
order_items.product_image
```

There is **no** `buyer_latitude`, `buyer_longitude`, `delivery_address`, `pincode`,
`delivery_slot`, or `weight_grams` column in the Seller schema.

---

## 4. Availability matrix for the integration

| Required for Delivery Partner | Seller value | Available? | Where it comes from | Gap / action |
|---|---|---|---|---|
| Seller order id | `order.orderId` (`#NX7001`) | Yes | `orders.order_id` | Send as `seller_order_id`; never as a path UUID. |
| Seller id | `order.sellerId` | Yes | Firebase UID | Send for ownership/idempotency. |
| Customer name | `order.buyerName` | Yes, nullable | `orders.buyer_name` | Fall back to buyer id or reject dispatch if contract requires it. |
| Customer phone | `order.buyerPhone` | Yes, nullable | `orders.buyer_phone` | Normalise to E.164 (`BuyerContactLauncher.normalizePhone` already exists). |
| Delivery address (text) | `order.buyerLocation` | Partial | `orders.buyer_location` | Usually city/state only. No street/pincode. Not enough to deliver. |
| Delivery latitude | — | **No** | — | Must be captured by the Buyer app/backend or geocoded. `NOT NULL` in partner schema. |
| Delivery longitude | — | **No** | — | Same as above. |
| Delivery instructions | `order.buyerNote` | Optional | `orders.buyer_note` | Free text, not guaranteed to be an address. |
| Items | `order.items` | Yes | `order_items` | Map to partner line/crate format. |
| Quantities | `item.quantity` + `item.unit` | Yes | `order_items` | Unit is a string; partner needs agreed unit handling. |
| Product names | `item.productName` | Yes | `order_items` | Denormalised. |
| Line prices | `item.rate`, `item.totalPrice` | Yes | `order_items` | INR decimals. |
| Delivery charges | `order.deliveryCharges` | Yes | `orders.delivery_charges` | INR. Partner money is integer paise. |
| Order total | `order.totalAmount` / `order.finalTotal` | Yes | `orders.total_amount` + derived | Prefer stored `total_amount`; reconcile with line sum. |
| Scheduled delivery date | `order.expectedPickupDate` | Partial | `orders.expected_pickup_date` | Date only, no time/slot; named "pickup". |
| Scheduled delivery time/slot | — | **No** | — | Must be agreed if partner needs `scheduled_for` with time. |
| Item weight (grams) | — | **No** | — | Partner `order_crates.weight_grams` is `NOT NULL`. |
| Delivery hand-over code | — | **No** | — | Current 4-digit code is a placeholder; partner stores `delivery_code_hash`. |
| Pickup/hub assignment | Seller profile address/coords | Partial | `seller_profiles` | Partner needs `hub_id`; must be resolved server-side. |
| Distance / ETA | — | **No** | — | Partner schema requires `distance_km` / `eta_minutes`; compute server-side. |
| Partner earnings | — | **No / should not send** | — | Partner computes `pay_base_paise` etc.; Seller must not set them. |

### 4.1 Delivery coordinates — definitive answer

**The Seller app does not store the customer's delivery latitude and longitude.**

Evidence:

- `Order` has no latitude/longitude fields (`lib/data/order_store.dart`, lines 200–252).
- `Order.fromJson` reads no coordinate keys (lines 265–300).
- Seller schema migrations have no order-level coordinate columns (`seller-backend/db/019`, `025`).
- The only lat/lng in the Seller app are the **seller's own** location:
  - `SellerProfileStore.pickedLatitude/pickedLongitude`
  - `location_confirm_screen.dart` map pick
  - `business_farm_screen.dart` map pick
- The Buyer app does hold coordinates in its `Address` model
  (`vpnexuesandroidapp-main/.../core/models/address.dart`), but its order API sends only
  `deliveryAddress`, `city`, `pincode`, `deliveryInstruction` — not coordinates.

**Consequence:** coordinates must be captured/persisted somewhere both systems can read
before a delivery order can satisfy the partner schema's `drop_lat` / `drop_lng NOT NULL`
constraints. Candidate paths (to be agreed, no DB change made here):

1. Buyer app includes `delivery_latitude` / `delivery_longitude` in its order payload and the
   Seller order read model exposes them.
2. Seller app geocodes `buyerLocation` at confirmation time (less reliable; city-level text is
   not sufficient).
3. Delivery Partner geocodes the address server-side and allows null until then (requires a
   schema/API change on their side).

---

## 5. `delivery_partner_api.dart` — implemented service

### 5.1 Implemented state

`lib/services/delivery_partner_api.dart` now contains `DeliveryPartnerApi`,
`DeliveryOrderSyncResult` and `DeliveryPartnerException`.

- `syncConfirmedOrder(payload, idempotencyKey:)` sends `POST baseUrl + ordersPath`.
- 20-second timeout, mapped to a retryable `TIMEOUT`.
- `X-Seller-Api-Key` from `DELIVERY_PARTNER_API_KEY` when configured; otherwise
  `Authorization: Bearer <Firebase ID token>` from `AuthFlow.instance.getIdToken()`.
- `Idempotency-Key: <sellerId>:<sellerOrderId>` on every attempt, including retries.
- Parses the partner's `{ "error": { "code", "message", "details" } }` shape; 408/429/5xx,
  timeout and network failures are `retryable`, while validation/auth failures are not.
- No database client, no Supabase service key, no partner secret.

The mapper is `lib/data/delivery_order_payload.dart`, the local sync record is
`lib/data/delivery_order_sync_store.dart`, and the coordinator is
`SellerOrderRepository.confirmDeliveryOrder` (`lib/data/seller_order_repository.dart`).

### 5.2 Service surface

```dart
class DeliveryPartnerApi {
  DeliveryPartnerApi({
    http.Client? client,
    String? baseUrl,
    String? ordersPath,
    Future<String?> Function()? idTokenProvider,
  });

  bool get isConfigured;

  Future<DeliveryOrderSyncResult> syncConfirmedOrder(
    DeliveryOrderPayload payload, {
    required String idempotencyKey,
  });
}
```

`fetchStatus` is **not implemented yet**; reconciliation after a conflict is an open item.

Non-negotiable details:

- **Auth:** `Authorization: Bearer <Firebase ID token>` from
  `AuthFlow.instance.getIdToken()`, or no token when routed through the Seller backend that
  performs its own auth. Never a Supabase service-role key or DB password.
- **Idempotency:** send `Idempotency-Key: <sellerId>:<sellerOrderId>` (or the agreed scheme).
  Retries reuse the same key.
- **Timeouts:** bounded (e.g. 15–20 s) and mapped to a retryable `DeliveryPartnerException`.
- **Errors:** parse the partner's `{ "error": { "code", "message", "details" } }` shape.
  Distinguish validation (no retry), auth (refresh/re-login), conflict (reconcile), and
  transient/network (retry).
- **No DB access:** HTTPS only. The service never imports a Postgres/Supabase admin client.
- **Base URL:** supplied via `ApiConfig` / `--dart-define` (`DELIVERY_PARTNER_API_BASE_URL`).
  Do not hard-code a secret-bearing URL.

### 5.3 Delivery Partner schema constraints to respect

From `vpnexues-delivery-person-app-shizan/backend/migrations/0006_orders.sql`:

```
customer_name        NOT NULL
customer_phone       NOT NULL
drop_address         NOT NULL
drop_lat             NOT NULL
drop_lng             NOT NULL
delivery_code_hash   NOT NULL
distance_km          NOT NULL
hub_id               NOT NULL
order_code           UNIQUE
```

From `orders.ts`:

- `POST /orders/:id/accept` expects the partner-side UUID and only works on `assigned`.
- `POST /orders/:id/deliver` requires a 4-digit hand-over code.
- The partner app never receives the customer's real phone (masked response).

Any contract must let the Delivery Partner backend derive `hub_id`, `distance_km`,
`eta_minutes`, `order_code`, pay amounts, and the delivery-code hash. The Seller must not send
partner-internal fields.

The closest existing route is the ops-only `POST /v1/admin/orders`
(`backend/src/modules/admin.ts`, lines 367–415). It confirms the same required fields and adds
`distanceKm`, `payBasePaise`, `payDistancePaise`, `tipPaise`, and one or more
`crates: [{ label, weightGrams }]`. It requires an **admin** token, so the Seller app cannot
use it as-is. It is useful as the shape the agreed seller-ingestion endpoint should mirror
(after the partner backend derives hub/pay/distance/crates).

---

## 6. Implemented API contract

> The route and payload below are now implemented in `vpnexues-delivery-person-app-shizan`
> (`backend/src/modules/seller.ts`, migration `0012_seller_orders.sql`). The identifiers,
> auth, idempotency, and required fields are the load-bearing parts.

### 6.1 Recommended topology

```text
Seller Flutter app
   │  HTTPS + Firebase ID token (no service keys)
   ▼
Seller backend / Supabase Edge Function  ← holds the Delivery Partner service credential
   │  HTTPS + service-to-service auth
   ▼
Delivery Partner API  →  Delivery Partner DB (never touched by Flutter)
```

Why a proxy is recommended:

- The Delivery Partner backend's JWT is an HS256 **partner** token; it does not verify
  Firebase ID tokens today.
- It lets the seller backend map `seller_order_id` to a partner `order_id`, resolve the hub,
  geocode/validate the drop, and store the sync result without exposing credentials.
- Flutter stays a thin client and can be retried safely.

If the Delivery Partner team instead exposes a Firebase-verifiable seller endpoint, the
Flutter app can call it directly with the same payload; the rest of this document still
applies.

### 6.2 Endpoint proposal

```
POST /v1/seller/orders
X-Seller-Api-Key: <shared ingest secret>
Idempotency-Key: <sellerId>:<sellerOrderId>
Content-Type: application/json
```

Response `201` (new) or `200` (idempotent replay):

```json
{
  "delivery_order_id": "3f1c2b7e-9d4a-4c1e-8f2a-1b2c3d4e5f60",
  "order_code": "VPN-2048",
  "status": "created",
  "seller_order_id": "#NX7001",
  "received_at": "2026-12-03T10:31:12Z"
}
```

**Do not** call `/v1/seller/orders/{id}/confirm` with `#NX7001`. If a path id is required, it
must be the Delivery Partner's `delivery_order_id` (a UUID) returned by the create/sync call;
the Seller text id belongs only in the body as `seller_order_id`.

### 6.3 Proposed request payload

See `docs/delivery_partner_confirmed_order.example.json` for the machine-readable example.

```json
{
  "source": "seller_app",
  "seller_order_id": "#NX7001",
  "seller_id": "firebase-seller-uid",
  "seller": {
    "business_name": "Green Farm Produce",
    "phone": "+919876543210",
    "pickup_address": "12, Market Road, Salem, Tamil Nadu 636001",
    "pickup_latitude": 11.6643,
    "pickup_longitude": 78.1460
  },
  "customer": {
    "name": "Annapoorna Mess",
    "phone": "+919003122448"
  },
  "delivery": {
    "address": "Trichy, Tamil Nadu",
    "instructions": "Deliver to the mess kitchen gate. Call on arrival.",
    "scheduled_date": "2026-12-04",
    "scheduled_slot": null
  },
  "items": [
    {
      "seller_item_id": "123",
      "product_id": "45",
      "product_name": "Fresh Tomatoes",
      "quantity": 25,
      "unit": "kg",
      "rate": 24.0,
      "total_price": 600.0
    },
    {
      "seller_item_id": "124",
      "product_id": "46",
      "product_name": "Green Chillies",
      "quantity": 20,
      "unit": "kg",
      "rate": 40.0,
      "total_price": 800.0
    }
  ],
  "amounts": {
    "subtotal": 1400.0,
    "delivery_charges": 50.0,
    "total": 1450.0,
    "currency": "INR"
  },
  "order": {
    "pickup_type": "delivery",
    "seller_status": "confirmed",
    "placed_at": "2026-12-03T10:30:00Z",
    "confirmed_at": "2026-12-03T10:31:00Z"
  }
}
```

Notes:

- `latitude` / `longitude` are **omitted** until the coordinate gap is solved; the partner
  should reject the order with a specific `MISSING_DROP_COORDINATES` code rather than
  silently dropping it or accepting a job with no drop point.
- `delivery_charges` is the customer-facing fee from `orders.delivery_charges`. It is **not**
  the partner's earning; never send `pay_*`.
- `scheduled_date` comes from `expected_pickup_date` (`YYYY-MM-DD`). There is no time/slot
  today.
- `seller_item_id` is the local `order_items.id`; `product_id` may be `0` for sample rows.
- `phone` must be E.164. `buyerPhone` may be formatted; normalise before sending.
- Do not send `delivery_code_hash`, `hub_id`, `distance_km`, `eta_minutes`, or partner pay
  fields; the partner backend owns them.

### 6.4 Field mapping

| Payload field | Seller source | Transformation |
|---|---|---|
| `seller_order_id` | `Order.orderId` | Trim; keep the `#` prefix. |
| `seller_id` | `Order.sellerId` | Firebase UID. |
| `seller.business_name` | `SellerProfileStore.businessName` | Optional; from seller profile. |
| `seller.phone` | `SellerProfileStore.mobile` | Optional; E.164. |
| `seller.pickup_address` | `SellerProfileStore.businessAddress` / picked address | Optional, seller-side. |
| `seller.pickup_latitude` | `SellerProfileStore.pickedLatitude` | Optional, seller-side. |
| `seller.pickup_longitude` | `SellerProfileStore.pickedLongitude` | Optional, seller-side. |
| `customer.name` | `Order.buyerName` | Fallback to `buyerId`. |
| `customer.phone` | `Order.buyerPhone` | Normalise to E.164. |
| `delivery.address` | `Order.buyerLocation` | Trim; no street/pincode available. |
| `delivery.latitude` | — | **Missing.** |
| `delivery.longitude` | — | **Missing.** |
| `delivery.instructions` | `Order.buyerNote` | Optional. |
| `delivery.scheduled_date` | `Order.expectedPickupDate` | `yyyy-MM-dd`; date only. |
| `items[].seller_item_id` | `OrderItem.id` | String. |
| `items[].product_id` | `OrderItem.productId` | String; 0 for samples. |
| `items[].product_name` | `OrderItem.productName` | As-is. |
| `items[].quantity` | `OrderItem.quantity` | Integer. |
| `items[].unit` | `OrderItem.unit` | Agree allowed values (`kg`, `liters`, `pieces`, `bundles`). |
| `items[].rate` | `OrderItem.rate` | Decimal INR. |
| `items[].total_price` | `OrderItem.totalPrice` / `lineTotal` | Decimal INR; prefer stored value, fall back to qty × rate. |
| `amounts.subtotal` | `Order.subtotal` | Sum of line totals. |
| `amounts.delivery_charges` | `Order.deliveryCharges` | Decimal INR. |
| `amounts.total` | `Order.totalAmount` | Stored total; reconcile with `subtotal + deliveryCharges`. |
| `order.pickup_type` | `Order.pickupType` | Must be `delivery` to dispatch. |
| `order.seller_status` | `OrderStatus.confirmed` | Only sent after the order is genuinely confirmed. |
| `order.placed_at` | `Order.createdAt` | ISO-8601 UTC. |
| `order.confirmed_at` | Now / server response | ISO-8601 UTC. |

---

## 7. Failure-safe confirmation design (task 7)

### 7.1 Current risk

The current code can present an order as accepted/confirmed even though nothing reached any
backend:

- `order_details_screen.dart` marks `accepted` synchronously on slide.
- `order_pickup_code_screen.dart` accepts **any** 4-digit code and marks `confirmed`
  synchronously.
- `seller_order_repository.dart` marks Delivered locally first and swallows remote errors.

If a Delivery Partner call were inserted *after* these local writes, a timeout would leave the
Seller UI showing a confirmed order that the Delivery Partner never received.

This risk is now closed for the flag-on dispatch path: `confirmDeliveryOrder` performs the
local write **second**. The `pending → accepted` slide is still local because it does not yet
create a partner task.

### 7.2 Implemented rule

> The order's local/remote status must only move to `accepted` or `confirmed` after the
> integration call returns a successful response. A failed/timed-out request must leave the
> previous status, keep the user on the current screen, and expose a retry.

### 7.3 Implemented coordinator

`SellerOrderRepository.confirmDeliveryOrder` is the single path used by the pickup screen:

```text
confirmDeliveryOrder(order):
  1. Guard:
     - order.pickupType == delivery
     - order.orderId and sellerId non-empty
     - buyerName, buyerPhone, address, items present
     - delivery latitude/longitude present   // currently fails
  2. Build payload + idempotency key = "<sellerId>:<sellerOrderId>"
  3. Call DeliveryPartnerApi.syncConfirmedOrder(payload, key)
  4. On 2xx:
       - persist the returned delivery_order_id mapping
       - OrderStore.markOrder(orderId, confirmed)
       - update the Seller backend status if the contract requires it
       - navigate / record the sale
  5. On validation error:
       - do NOT change status
       - show the specific missing/invalid field
  6. On transient error/timeout:
       - do NOT change status
       - mark the sync attempt as "failed, retryable"
       - keep the same idempotency key for the retry
  7. On conflict/duplicate:
       - reconcile with fetchStatus(sellerOrderId)
       - adopt the existing delivery_order_id if it matches
```

Implementation notes:

- Do not navigate away from the pickup/confirmation screen before step 4 succeeds.
- Disable the slide action while the request is in flight and show a progress/disabled state.
- If an offline outbox is added, the order must show "Confirmation pending" and must **not**
  appear as confirmed/accepted in counts or the dashboard until the server acknowledges it.
- `OrderStore.markOrder` is currently optimistic-by-design. Either add a guarded
  `markOrderAfterServerAck` or make the new coordinator the only caller for delivery
  confirmations.
- Keep `markDelivered`'s offline-first behaviour only for the *Delivered* transition unless
  the business decides otherwise; do not copy it for confirmation.

### 7.4 Status semantics to agree

For delivery orders, clarify which transition triggers dispatch:

| Option | Trigger | Pros | Cons |
|---|---|---|---|
| A | `pending → accepted` | Courier can be assigned early | Order may not be packed; cancellation risk |
| B | `accepted → confirmed` (after handover code) | Matches "confirmed delivery order" | Courier is assigned late |
| C | New explicit `ready_for_pickup` state | Clear semantics | Requires schema/API changes |

The objective says "confirmed delivery orders", so **B** is the baseline assumption, but this
must be agreed before the flag is enabled.

---

## 8. Seller-side code changes — status

### 8.1 Implemented in this change

| File | Status | What it does |
|---|---|---|
| `lib/services/delivery_partner_api.dart` | **Done** | HTTPS client, Firebase ID-token header, idempotency key, 20 s timeout, typed `DeliveryPartnerException`, no secrets. |
| `lib/data/delivery_order_payload.dart` | **Done** | `Order → JSON`, required-field validation, E.164 phone normalisation, date/UTC formatting, coordinate and weight warnings. |
| `lib/data/delivery_order_sync_store.dart` | **Done** | Persists `seller_order_id → delivery_order_id`, partner status/code and the last error in `SharedPreferences`; no PII or tokens. |
| `lib/data/seller_order_repository.dart` | **Done** | `confirmDeliveryOrder` orchestrator: validates, sends, records the link, marks confirmed **only after 2xx**, then best-effort syncs the Seller backend. |
| `lib/screens/order_pickup_code_screen.dart` | **Done** | `_submit` is async, awaits the coordinator, keeps the seller on screen and shows the error on failure, and prevents double-submit. |
| `lib/data/order_store.dart` | **Done** | Optional `buyerLatitude` / `buyerLongitude` on `Order`, parsed from `buyer_*` or `delivery_*` keys and null until the backend supplies them. |
| `lib/data/api_config.dart` | **Done** | `DELIVERY_PARTNER_API_BASE_URL`, `DELIVERY_PARTNER_ORDERS_PATH`, `DELIVERY_PARTNER_SYNC_ENABLED` (default `false`). |

Tests added:

- `test/delivery_order_payload_test.dart` — field mapping, missing fields, phone/date/amount
  formatting, buyer-pickup refusal.
- `test/delivery_partner_api_test.dart` — success headers/body, 422 validation, timeout,
  missing token, unconfigured base URL.
- `test/seller_order_repository_dispatch_test.dart` — **a failed request leaves the order in
  its previous status**, success marks confirmed and stores the link, validation never calls
  the partner, and the flag-off/buyer-pickup paths keep the local flow.

### 8.2 Still open

- Screen-level widget tests for double-tap/navigation (the state-integrity rule itself is
  covered by the repository tests).
- Gate `pending → accepted` in `order_details_screen.dart` if acceptance also creates a
  partner task. **Done:** dispatch now happens on accept (see §0.3).
- `fetchStatus` / conflict reconciliation after a duplicate response.
- Replace the placeholder "any 4-digit code" check once real hand-over verification exists.
- `lib/data/supabase_order_api.dart` is untouched; `confirmOrderPickup` is not used for
  delivery dispatch.

### 8.3 Data prerequisites (outside this codebase)

These are blockers, not Seller-app edits:

- Buyer/backend must persist and expose delivery latitude/longitude.
- A real delivery address (street, pincode) is needed for a usable courier job.
- Agree how item weights map to partner crates.
- Agree who generates the hand-over code and how the buyer receives it.
- Delivery Partner must expose an ingestion endpoint and auth for the Seller backend.

---

## 9. Contract questions to settle before enabling the flag

1. Endpoint and version (`POST /v1/seller/orders` vs an existing partner route).
2. Auth: Firebase token accepted directly, or Seller backend proxy with service credentials?
3. Identifier semantics: does the partner return a UUID that the Seller must store? Is
   `seller_order_id` unique per seller?
4. Idempotency key format and replay response (200 vs 201, same body?).
5. Required fields: can `drop_lat`/`drop_lng` be null on ingest, or must the Seller provide
   them?
6. Which Seller status triggers dispatch (accepted vs confirmed vs a new ready state)?
7. How is the partner-side status reported back to the Seller (webhook/poll/manual)?
8. Delivery code ownership and delivery OTP flow.
9. `expected_pickup_date` semantics: is it the delivery date for `pickup_type = delivery`?
   Is a time slot required?
10. Money: confirm `delivery_charges` is informational and partner pay is computed
    independently.
11. Privacy: real customer phone in the payload; confirm partner storage/masking rules.
12. Error model and retry guidance (`4xx` no retry, `5xx`/timeout retry with same key).

---

## 10. Acceptance-criteria check

| Criterion | Status |
|---|---|
| Seller team can provide all available order information | Documented in §3 and §4. |
| Missing delivery information is identified | Coordinates, real address/pincode, time slot, item weight, delivery code, hub/distance/ETA — §4 and §8.4. |
| Proposed JSON payload prepared | §6.3 and `docs/delivery_partner_confirmed_order.example.json`. |
| Flutter API changes prepared | **Implemented** — `delivery_partner_api.dart`, payload mapper, sync store and coordinator (§5, §8.1). |
| Failed requests cannot mark orders confirmed/accepted | **Implemented and tested** — `confirmDeliveryOrder` writes `confirmed` only after 2xx; `test/seller_order_repository_dispatch_test.dart` proves a 503 leaves the order `accepted`. |
| No DB/credential/flow changes | No schema change and no credentials in Flutter. Runtime flow is unchanged while the default-off flag stays off. |

---

## 11. Key file references

| Purpose | Path |
|---|---|
| Order + item models, status store | `lib/data/order_store.dart` |
| Order list / **Test order** button | `lib/screens/my_orders_screen.dart` |
| Order detail screen / slide actions | `lib/screens/order_details_screen.dart` |
| Handover OTP entry | `lib/screens/order_pickup_code_screen.dart` |
| Order repository / Delivered sync / dispatch coordinator | `lib/data/seller_order_repository.dart` |
| Delivery Partner HTTP client | `lib/services/delivery_partner_api.dart` |
| Order → payload mapper | `lib/data/delivery_order_payload.dart` |
| Seller order → delivery order link store | `lib/data/delivery_order_sync_store.dart` |
| Dispatch tests | `test/delivery_order_payload_test.dart`, `test/delivery_partner_api_test.dart`, `test/seller_order_repository_dispatch_test.dart` |
| Supabase order API | `lib/data/supabase_order_api.dart` |
| Config / base URLs | `lib/data/api_config.dart` |
| Existing backend HTTP patterns | `lib/services/backend_service.dart`, `lib/services/edge_api.dart` |
| Seller orders schema | `seller-backend/db/019_seller_orders.sql` |
| Buyer display columns + demo data | `seller-backend/db/025_order_item_image_and_demo_orders.sql` |
| Delivery Partner order schema | `../vpnexues-delivery-person-app-shizan/backend/migrations/0006_orders.sql` |
| Delivery Partner routes | `../vpnexues-delivery-person-app-shizan/backend/src/app.ts`, `src/modules/orders.ts`, `src/modules/seller.ts` |
| Partner app live order list | `../vpnexues-delivery-person-app-shizan/mobile/lib/screens/orders_tab.dart` |
| Partner app handover OTP display | `../vpnexues-delivery-person-app-shizan/mobile/lib/screens/order_detail_screen.dart` |
| Delivery Partner demo-order shape | `../vpnexues-delivery-person-app-shizan/backend/src/modules/trial.ts` |

---

## 12. How to enable and verify

The integration is off by default. When the contract is agreed:

```bash
flutter run \
  --dart-define=DELIVERY_PARTNER_SYNC_ENABLED=true \
  --dart-define=DELIVERY_PARTNER_API_BASE_URL=http://10.0.2.2:4000 \
  --dart-define=DELIVERY_PARTNER_ORDERS_PATH=/v1/seller/orders \
  --dart-define=DELIVERY_PARTNER_API_KEY=<same secret as SELLER_INGEST_API_KEY>
```

Use `http://localhost:4000` for desktop/web (Android emulator reaches the host as
`10.0.2.2`). On the partner side:

```bash
# backend/.env
SELLER_INGEST_API_KEY=<at least 16 characters, same as DELIVERY_PARTNER_API_KEY>
# optional: pin the receiving hub; otherwise the first active hub is used
SELLER_DEFAULT_HUB_ID=
SELLER_BASE_PAY_PAISE=5000
SELLER_DISTANCE_PAISE_PER_KM=500
# temporary seller ↔ driver handover OTP (default 1234)
SELLER_SAMPLE_HANDOVER_CODE=1234
```

Then apply `backend/migrations/0012_seller_orders.sql` and restart the partner backend.

To test the full flow without a buyer-created order:

1. Open **Seller → My Orders** and tap **Test order** (bottom-right). It creates a pending
   delivery order at Anna Nagar with real coordinates.
2. Slide to accept it. The order is dispatched immediately and the partner app shows it
   within ~10 seconds.
3. In the partner app (Chrome), open **Orders → Active**, open the new order, accept it, and
   read the **Handover OTP** shown on the order detail.
4. In the Seller app, open the same order and slide **confirm pickup**, then enter `1234`.
   The partner order moves to `picked_up`.

Only do this when:

1. the endpoint accepts the payload in §6.3 (implemented);
2. the Delivery Partner can derive `hub_id`, `distance_km`, `eta_minutes`, `order_code`,
   crate weights and the delivery-code hash (implemented);
3. the partner can geocode the address or the Buyer backend supplies coordinates;
4. the ingest key is configured on both sides and kept out of source control.

Verification (no live endpoint needed):

```bash
flutter test test/delivery_order_payload_test.dart \
  test/delivery_partner_api_test.dart \
  test/seller_order_repository_dispatch_test.dart
```

The repository test with a 503 response asserts the order is still `accepted`, which is the
core failure-safety guarantee.

---

## 13. End-to-end wiring (Buyer → shared DB → Seller → Delivery Partner)

Both Flutter apps already share the Supabase project `josthmsndbjviwnszgml`; the chain was
missing seller attribution and schema-compatible parsing, not a new database.

### 13.1 Buyer backend (`vpnexuesandroidapp-main/vpnexues-backend`)

- `Order.java` maps the seller-owned columns that already exist on the shared `orders`
  table: `seller_id`, `buyer_id`, `buyer_name`, `buyer_phone`, `buyer_location`,
  `buyer_type`, `pickup_type`, `delivery_enabled`, `buyer_pickup_enabled`, `buyer_note`,
  `delivery_charges`, `updated_at`.
- `OrderItem` mirrors the buyer line into the Seller names: `product_name`, `product_image`,
  `rate`, `total_price` (in addition to `name`, `image_url`, `current_price`, `quantity`).
- `PlaceOrderRequest` accepts an optional `sellerId`.
- `OrderService.placeOrder` resolves the seller as `request.sellerId` →
  `app.default-seller-id` (`DEFAULT_SELLER_ID`) → empty, snapshots the buyer fields, and
  marks the order as a delivery order.
- `application.yml`: `app.default-seller-id: ${DEFAULT_SELLER_ID:}`.

Set `DEFAULT_SELLER_ID` to the Seller app's Firebase UID (or local session UID) for a clean
single-seller deployment. When it is empty, buyer orders keep `seller_id = ""` and remain
visible through the Seller app's unassigned-order scope.

### 13.2 Seller app

- `Order.fromJson` / `OrderItem.fromJson` read buyer-shaped rows too: `name`/`image_url`/
  `current_price` fall back into `productName`/`imageUrl`/`rate`, `delivery_fee` falls back
  into `deliveryCharges`, and `customer_name`/`customer_phone`/`delivery_address` fall back
  into `buyerName`/`buyerPhone`/`buyerLocation`.
- Buyer `pickup_type = buyer_pickup` rows with `delivery_enabled = true` are treated as
  delivery orders.
- `SupabaseOrderApi` reads `seller_id` + empty/null rows (behind
  `SELLER_INCLUDE_UNASSIGNED_ORDERS`, default `true`) and scopes status writes the same way,
  so a buyer-created order can be confirmed/delivered from the Seller app.
- `SellerOrderRepository` uses the Firebase UID, then the persisted local session UID, and
  falls back to that id for the dispatch payload when a row is unassigned.

### 13.3 Delivery Partner backend

- Migration `0012_seller_orders.sql` adds `seller_order_id` and `seller_id`, a per-seller
  unique index for idempotency, and a seller lookup index.
- `POST /v1/seller/orders` (`backend/src/modules/seller.ts`):
  - authenticates with `X-Seller-Api-Key` (constant-time compare; 503 when unset, 401 when
    wrong);
  - returns the existing partner order for a replayed `seller_id + seller_order_id`;
  - validates the payload with Zod (including Indian mobile normalisation);
  - resolves the hub (`SELLER_DEFAULT_HUB_ID` or first active hub);
  - uses supplied drop coordinates or geocodes the address via Nominatim;
  - computes distance, ETA, order code, crate rows and the delivery-code hash server-side;
  - writes an `order_events` row and returns `delivery_order_id`, `order_code`, `status`,
    `notified_partners`, `distance_km`, `eta_minutes`.
  - `SELLER_BROADCAST_RADIUS_KM` (default `7`) makes the order visible to every `active`
    partner in the order's hub whose delivery radius covers the drop (or the broadcast
    radius, whichever is larger). Each gets an `order` notification; the order stays
    `created` with no `partner_id` until one driver accepts it.
  - `GET /v1/orders` exposes an unclaimed `created` order to eligible drivers as `assigned`,
    and `POST /v1/orders/:id/accept` claims it atomically (`FOR UPDATE`, then
    `UPDATE ... WHERE partner_id IS NULL`), so two drivers racing cannot both get it.
  - `POST /v1/seller/orders/:id/handover` (same `X-Seller-Api-Key`) verifies the sample
    handover OTP, requires a claimed order, and moves it to `picked_up`; repeat calls are
    idempotent. The partner order detail returns `handover_code` so the driver app can show
    the OTP the seller enters.
  - The customer's delivery `delivery_code` is **never** returned to the Seller app; only the
    separate seller ↔ driver handover OTP is shared.
- `app.ts` registers the route under `/v1/seller` and allows the `X-Seller-Api-Key` CORS
  header.

### 13.4 Still not automated

- Buyer coordinates, pincode and time slot are not persisted; the partner geocodes the
  free-text address.
- Item weights are not stored; the partner defaults each crate to 1 kg.
- `fetchStatus` / webhook reconciliation of partner status changes back into the Seller app
  is still open.
- Dispatch happens when the seller accepts the order (`pending → accepted`), not when the
  pickup code is confirmed. Acceptance is local and immediate; the partner call runs in the
  background and is retried idempotently on confirm if it failed.
- A driver only receives the order when a partner in the order's hub is `active`. Activate
  the intended account and link it to the hub before expecting it in `GET /v1/orders`.
