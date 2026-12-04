-- 025_order_item_image_and_demo_orders.sql
-- Run this in the Supabase SQL Editor at:
-- https://supabase.com/dashboard/project/rqvxjqpjhvmnpzhuuhro/sql
--
-- Fixes BUG-015 (Order Details showed a fixed 3 rows / My Orders a fixed
-- "5 items" for every order) from the data side:
--
--   1. `order_items.product_image` — the photo each line renders. The app
--      already denormalises `product_name` onto the line so one round trip
--      renders the whole card; the image now travels with it. Lines written
--      before this migration have NULL and the UI shows its placeholder
--      tile, so nothing breaks.
--   2. Optional buyer display columns on `orders` (name/location/phone/
--      type). The schema only ever stored `buyer_id`; without these the
--      Buyer card falls back to the buyer id. They are nullable on purpose:
--      every existing row keeps working.
--   3. Sample orders with DIFFERENT line counts (1, 2, 3, 5, 7) so the
--      dynamic item list can be verified end to end — the count on the
--      My Orders row must equal the rows the Order Items card draws for
--      the same order. Photos are copied from the seller's own
--      `sellers_products` rows when there are any, so no new image files
--      are needed; otherwise the app shows its placeholder tile.
--
-- Safe to re-run: every statement is idempotent. No data is deleted —
-- sample orders are only inserted when their order_id is still absent.
--
-- NOTE: this app uses Firebase Phone Auth (not Supabase Auth), so `auth.uid()`
-- is always null and row privacy is enforced by the `seller_id=eq.{uid}`
-- filter the app already sends.

-- ---------------------------------------------------------------------------
-- 1. Per-line product photo
-- ---------------------------------------------------------------------------
ALTER TABLE public.order_items
  ADD COLUMN IF NOT EXISTS product_image TEXT;

-- ---------------------------------------------------------------------------
-- 2. Optional buyer display columns
-- ---------------------------------------------------------------------------
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS buyer_name TEXT;
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS buyer_location TEXT;
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS buyer_phone TEXT;
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS buyer_type TEXT;

-- Let PostgREST pick the new columns up without waiting for a schema cache
-- refresh.
NOTIFY pgrst, 'reload schema';

-- ---------------------------------------------------------------------------
-- 3. Sample orders
--
-- EDIT v_seller_id BELOW to the seller you want them filed under (the app
-- queries `seller_id=eq.{firebaseUid}`, so an order filed under any other
-- seller will not appear in that seller's My Orders list). Leave it as ''
-- to insert them unfiled — the app's public read policy still shows them.
-- ---------------------------------------------------------------------------
DO $$
DECLARE
  -- >>> SET THIS to your seller's Firebase UID (Authentication -> Users,
  -- >>> or: SELECT DISTINCT user_id FROM sellers_products)
  v_seller_id TEXT := '';

  v_image TEXT;
  v_order_id BIGINT;
  v_total NUMERIC;
  i INT;

  s RECORD;
  l RECORD;
BEGIN
  -- Sample definitions live in temp tables so every column is named and
  -- the block can be re-run safely (both are dropped before it ends).
  DROP TABLE IF EXISTS _demo_samples;
  DROP TABLE IF EXISTS _demo_lines;

  CREATE TEMP TABLE _demo_samples (
    order_id        TEXT PRIMARY KEY,
    status          TEXT NOT NULL,
    pickup_type     TEXT NOT NULL,
    buyer_name      TEXT NOT NULL,
    buyer_location  TEXT NOT NULL,
    buyer_phone     TEXT NOT NULL,
    buyer_type      TEXT NOT NULL,
    buyer_note      TEXT NOT NULL,
    expected_days   INT  NOT NULL,
    line_count      INT  NOT NULL
  ) ON COMMIT DROP;

  -- One product line per row, cycled across each sample's line_count.
  -- total_price = quantity * rate, computed while inserting.
  CREATE TEMP TABLE _demo_lines (
    name TEXT NOT NULL,
    qty  INT  NOT NULL,
    unit TEXT NOT NULL,
    rate NUMERIC NOT NULL
  ) ON COMMIT DROP;

  -- One sample per status, and per line count 1/2/3/5/7 — the point of the
  -- seed is that no two orders carry the same number of items.
  INSERT INTO _demo_samples VALUES
    ('#NX7001', 'pending',   'delivery',     'Annapoorna Mess',
     'Trichy, Tamil Nadu',  '+91 90031 22448', 'Mess',
     'Deliver to the mess kitchen gate. Call on arrival.', 1, 1),
    ('#NX7002', 'accepted',  'buyer_pickup', 'Hotel Green Leaf',
     'Erode, Tamil Nadu',   '+91 98450 12345', 'Hotel',
     'Please pack the leaves separately. Reach before 11 AM.', 2, 2),
    ('#NX7003', 'confirmed', 'buyer_pickup', 'Akash Stores',
     'Salem, Tamil Nadu',   '+91 98765 43210', 'Retailer',
     'Please ensure fresh quality and proper packing.', 3, 3),
    ('#NX7004', 'delivered', 'buyer_pickup', 'Daily Needs',
     'Pollachi, Tamil Nadu', '+91 90255 66778', 'Shop',
     'Need clean retail packaging. No plastic covers please.', 4, 5),
    ('#NX7005', 'rejected',  'buyer_pickup', 'Daily Needs',
     'Karur, Tamil Nadu',   '+91 93456 88990', 'Trader',
     'Same quality expected for next week''s order.', 5, 7);

  INSERT INTO _demo_lines VALUES
    ('Fresh Tomatoes', 25, 'kg', 24),
    ('Green Chillies', 20, 'kg', 40),
    ('Onion',          30, 'kg', 22),
    ('Potato',         40, 'kg', 18),
    ('Coriander',      10, 'kg', 60),
    ('Cabbage',        15, 'kg', 28),
    ('Carrot',         35, 'kg', 32);

  -- First photo of the seller's own products, reused for every line so the
  -- sample orders look like real ones without shipping new image files.
  SELECT COALESCE(product_img_1, product_img_2)
    INTO v_image
    FROM public.sellers_products
   WHERE (v_seller_id = '' OR user_id = v_seller_id)
     AND (product_img_1 IS NOT NULL OR product_img_2 IS NOT NULL)
   ORDER BY id
   LIMIT 1;

  FOR s IN SELECT * FROM _demo_samples ORDER BY order_id LOOP
    -- Idempotency: skip a sample whose order_id already exists.
    CONTINUE WHEN EXISTS (
      SELECT 1 FROM public.orders WHERE order_id = s.order_id
    );

    SELECT COALESCE(SUM(qty * rate), 0)
      INTO v_total
      FROM (
        SELECT d.qty, d.rate
          FROM _demo_lines d
         ORDER BY d.name, d.qty
         LIMIT s.line_count
      ) lines_chosen;

    INSERT INTO public.orders (
      order_id, buyer_id, seller_id, total_amount, delivery_charges,
      status, pickup_type, expected_pickup_date, buyer_note,
      buyer_pickup_enabled, delivery_enabled,
      buyer_name, buyer_location, buyer_phone, buyer_type,
      created_at, updated_at
    ) VALUES (
      s.order_id,
      'demo-buyer',
      v_seller_id,
      v_total,
      CASE WHEN s.pickup_type = 'delivery' THEN 50 ELSE 0 END,
      s.status,
      s.pickup_type,
      (CURRENT_DATE + s.expected_days)::DATE,
      s.buyer_note,
      s.pickup_type = 'buyer_pickup',
      s.pickup_type = 'delivery',
      s.buyer_name, s.buyer_location, s.buyer_phone, s.buyer_type,
      NOW() - make_interval(days => s.expected_days),
      NOW()
    )
    RETURNING id INTO v_order_id;

    i := 0;
    FOR l IN SELECT * FROM _demo_lines ORDER BY name, qty LOOP
      EXIT WHEN i >= s.line_count;
      i := i + 1;
      INSERT INTO public.order_items (
        order_id, product_id, quantity, unit, rate, total_price,
        product_name, product_image
      ) VALUES (
        v_order_id,
        NULL,               -- sample lines are not tied to a listing
        l.qty, l.unit, l.rate, (l.qty * l.rate),
        l.name,
        v_image             -- NULL when the seller has no photos yet
      );
    END LOOP;
  END LOOP;

  DROP TABLE _demo_samples;
  DROP TABLE _demo_lines;
END$$;

-- ---------------------------------------------------------------------------
-- 4. Verification: each order's stored line count vs its item rows.
--
--    The app derives the "N items" label on My Orders AND the rows the
--    Order Items card draws from these same `order_items` rows, so `lines`
--    below is exactly what both screens must show. The five #NX700x rows
--    should read 1, 2, 3, 5, 7.
-- ---------------------------------------------------------------------------
SELECT o.order_id,
       o.status,
       o.pickup_type,
       o.buyer_name,
       COUNT(i.id) AS lines,
       o.total_amount
  FROM public.orders o
  LEFT JOIN public.order_items i ON i.order_id = o.id
 GROUP BY o.id
 ORDER BY o.order_id;
