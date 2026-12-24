-- 033_demo_orders_fixture.sql
-- TEST DATABASE ONLY. Run in the Supabase SQL Editor for testing.
--
-- Seeds three demo orders (pending, accepted, delivered) for any seller
-- who already has products but no orders, so the tester APK can exercise
-- the full order lifecycle without inventing rows in the live app.
--
-- Idempotent: re-running changes nothing that already exists. The seller list
-- is derived from `sellers_products`, so no phone or UID is hardcoded.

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
          ELSE 'Local Fresh Shop'
        END,
        CASE v_index
          WHEN 1 THEN 'pending'
          WHEN 2 THEN 'accepted'
          ELSE 'delivered'
        END,
        'buyer_pickup',
        CASE v_index
          WHEN 1 THEN 'Demo Buyer Store'
          WHEN 2 THEN 'Green Agro Mart'
          ELSE 'Local Fresh Shop'
        END,
        'Local Market, Tamil Nadu',
        '+91 98765 4321' || v_index,
        'Retailer',
        'Automated demo fixture order for testing lifecycle.',
        CURRENT_DATE + 1,
        v_total,
        v_total,
        true,
        false,
        0,
        NOW() - make_interval(hours => v_index * 4),
        NOW()
      );

      INSERT INTO public.order_items (
        order_id, product_id, quantity, unit, rate, total_price,
        product_name, name, current_price
      ) VALUES (
        v_order_id,
        NULL,
        v_qty,
        v_unit,
        v_price,
        v_total,
        v_name,
        v_name,
        v_price
      );
    END LOOP;
  END LOOP;
END$$;
