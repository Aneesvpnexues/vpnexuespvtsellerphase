-- =============================================================================
-- 032_debug_test_order_pickup.sql
--
-- TEST DATABASE ONLY. Do not run this file in a production Supabase project.
--
-- The no-SMS Flutter launch profile has no Firebase ID token, while migration
-- 030 deliberately blocks direct Accepted -> Confirmed PATCH requests. This
-- narrow RPC makes that one lifecycle step testable for the seller supplied
-- by the app, without weakening the production confirm_order_pickup function.
-- The test-only pickup code is 1234.
-- =============================================================================

CREATE OR REPLACE FUNCTION public.confirm_debug_test_order_pickup(
  p_order_id TEXT,
  p_code TEXT,
  p_seller_id TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_order public.orders;
  v_order_id TEXT := BTRIM(COALESCE(p_order_id, ''));
  v_code TEXT := BTRIM(COALESCE(p_code, ''));
  v_seller_id TEXT := BTRIM(COALESCE(p_seller_id, ''));
BEGIN
  IF v_code <> '1234' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_completion_code');
  END IF;

  IF v_order_id = '' OR v_seller_id = '' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'order_not_found');
  END IF;

  SELECT *
    INTO v_order
    FROM public.orders
   WHERE order_id = v_order_id
     AND seller_id = v_seller_id
   FOR UPDATE;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'order_not_found');
  END IF;

  IF v_order.status <> 'accepted' THEN
    RETURN jsonb_build_object(
      'ok', false,
      'error', 'order_not_awaiting_pickup'
    );
  END IF;

  -- The normal trigger permits this transaction only after the trusted
  -- completion path sets this local marker.
  PERFORM set_config('app.pickup_verified', 'on', true);
  UPDATE public.orders
     SET status = 'confirmed'
   WHERE id = v_order.id
   RETURNING * INTO v_order;

  RETURN jsonb_build_object('ok', true, 'order', to_jsonb(v_order));
END;
$$;

REVOKE ALL ON FUNCTION public.confirm_debug_test_order_pickup(TEXT, TEXT, TEXT)
  FROM PUBLIC, authenticated;
GRANT EXECUTE ON FUNCTION public.confirm_debug_test_order_pickup(TEXT, TEXT, TEXT)
  TO anon;

NOTIFY pgrst, 'reload schema';
