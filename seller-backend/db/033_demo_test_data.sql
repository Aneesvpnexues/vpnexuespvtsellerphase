-- 033_demo_test_data.sql
-- TEST DATABASE ONLY. Run in the Supabase SQL Editor after 032.
--
--   1. Normalises `order_items` rows so the app can read either the legacy
--      `name`/`current_price` pair or the newer `product_name`/`rate` pair.
--   2. Seeds three demo orders (pending, accepted, delivered) for any seller
--      who already has products but no orders, so the tester APK can exercise
--      the full order lifecycle without inventing rows in the live app.
--
-- Idempotent: re-running changes nothing that already exists. The seller list
-- is derived from `sellers_products`, so no phone or UID is hardcoded.

-- ---------------------------------------------------------------------------
-- 1. Keep both order-item column pairs populated
-- ---------------------------------------------------------------------------
ALTER TABLE public.order_items ADD COLUMN IF NOT EXISTS name TEXT DEFAULT '';
ALTER TABLE public.order_items ADD COLUMN IF NOT EXISTS current_price NUMERIC DEFAULT 0;
ALTER TABLE public.order_items ADD COLUMN IF NOT EXISTS product_image TEXT;
ALTER TABLE public.order_items ADD COLUMN IF NOT EXISTS image_url TEXT;

UPDATE public.order_items
SET name = product_name
WHERE COALESCE(name, '') = ''
  AND COALESCE(product_name, '') <> '';

UPDATE public.order_items
SET product_name = name
WHERE COALESCE(product_name, '') = ''
  AND COALESCE(name, '') <> '';

UPDATE public.order_items
SET current_price = rate
WHERE COALESCE(current_price, 0) = 0
  AND COALESCE(rate, 0) > 0;

UPDATE public.order_items
SET rate = current_price
WHERE COALESCE(rate, 0) = 0
  AND COALESCE(current_price, 0) > 0;

NOTIFY pgrst, 'reload schema';

-- ---------------------------------------------------------------------------
-- 2. Seed demo orders for sellers with products but no orders
-- ---------------------------------------------------------------------------
DO $$
DECLARE
  r_seller   RECORD;
  v_order_id UUID;
  v_code     TEXT;
  v_total    NUMERIC;
  v_qty      INT;
  v_unit     TEXT;
  v_price    NUMERIC;
  v_name     TEXT;
  v_index    INT;
BEGIN
  FOR r_seller IN
    SELECT DISTINCT p.user_id AS seller_id
    FROM public.sellers_products p
    WHERE COALESCE(p.user_id, '') <> ''
      AND NOT EXISTS (
        SELECT 1 FROM public.orders o WHERE o.seller_id = p.user_id
      )
  LOOP
    FOR v_index IN 1..3 LOOP
      v_order_id := gen_random_uuid();
      v_code := '#DEMO-' || upper(substr(replace(v_order_id::text, '-', ''), 1, 10));

      -- Pick the seller's own product for this order.
      SELECT product_name, COALESCE(price, 0), COALESCE(unit, 'kg')
        INTO v_name, v_price, v_unit
        FROM public.sellers_products
       WHERE user_id = r_seller.seller_id
       ORDER BY id
       LIMIT 1;

      IF v_name IS NULL THEN
        CONTINUE;
      END IF;

      v_qty := CASE v_index WHEN 1 THEN 2 WHEN 2 THEN 5 ELSE 3 END;
      v_total := v_qty * v_price;

      INSERT INTO public.orders (
        id, order_id, seller_id, buyer_id, user_id,
        customer_name, status, pickup_type,
        buyer_name, buyer_location, buyer_phone, buyer_type, buyer_note,
        expected_pickup_date, subtotal, total_amount,
        buyer_pickup_enabled, delivery_enabled,
        delivery_charges, created_at, updated_at
      ) VALUES (
        v_order_id,
        v_code,
        r_seller.seller_id,
        'demo-buyer-' || v_index,
        'demo-buyer-' || v_index,
        CASE v_index
          WHEN 1 THEN 'Demo Buyer Store'
          WHEN 2 THEN 'Green Agro Mart'
          ELSE 'Fresh Basket'
        END,
        CASE v_index
          WHEN 1 THEN 'pending'
          WHEN 2 THEN 'accepted'
          ELSE 'delivered'
        END,
        CASE v_index WHEN 1 THEN 'delivery' ELSE 'buyer_pickup' END,
        CASE v_index
          WHEN 1 THEN 'Demo Buyer Store'
          WHEN 2 THEN 'Green Agro Mart'
          ELSE 'Fresh Basket'
        END,
        CASE v_index
          WHEN 1 THEN 'Coimbatore, Tamil Nadu'
          WHEN 2 THEN 'Salem, Tamil Nadu'
          ELSE 'Erode, Tamil Nadu'
        END,
        '+9198765432' || v_index,
        CASE v_index WHEN 1 THEN 'Retailer' WHEN 2 THEN 'Supermarket' ELSE 'Wholesaler' END,
        'Demo order seeded for testing.',
        CURRENT_DATE + v_index,
        v_total,
        v_total,
        true,
        v_index = 1,
        0,
        now(),
        now()
      );

      INSERT INTO public.order_items (
        order_id, product_id, quantity, unit,
        rate, current_price, total_price,
        product_name, name, item_order, created_at
      ) VALUES (
        v_order_id,
        NULL,
        v_qty,
        v_unit,
        v_price,
        v_price,
        v_total,
        v_name,
        v_name,
        1,
        now()
      );

      IF v_index = 3 THEN
        INSERT INTO public.seller_transactions (
          user_id, type, amount, title, order_id, created_at
        ) VALUES (
          r_seller.seller_id,
          'credit',
          v_total,
          'Order ' || v_code || ' completed',
          v_code,
          now()
        );
      END IF;
    END LOOP;
  END LOOP;
END $$;

NOTIFY pgrst, 'reload schema';
