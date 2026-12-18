-- 030_order_completion_code.sql
-- Fixes BUG-023: the seller app accepted ANY 4-digit pickup code and moved
-- the order to Confirmed.
--
--   1. Stores each order's 4-digit pickup code in a dedicated
--      `order_pickup_codes` table. The table is NOT readable by anon or
--      authenticated roles: with the current public-read policy on `orders`,
--      keeping the code on that row would let any client read every buyer's
--      code and bypass the check entirely.
--   2. Adds `confirm_order_pickup(order_id, code, seller_id)`, the only write
--      path that can move an order to Confirmed. It checks the seller, the
--      code, the order status and a per-order attempt limit in one locked
--      transaction. It returns JSON instead of raising for a wrong code so
--      the failed-attempt counter is committed before the error is reported.
--   3. Adds a guard trigger so a direct PostgREST PATCH cannot skip the code:
--      `confirmed` requires the RPC's transaction-local flag, and `delivered`
--      is only allowed from `confirmed`.
--
-- Safe to re-run: every statement is idempotent and no row is deleted.
--
-- Apply with:
--   supabase db query --remote --yes --file seller-backend/db/030_order_completion_code.sql
--
-- The buyer app must read the code through the `order-pickup-code` Edge
-- Function (or another buyer-authenticated service). The seller app never
-- receives the code in its order payloads.

-- ---------------------------------------------------------------------------
-- Remove the previous version of this migration, if it was ever applied.
-- ---------------------------------------------------------------------------
DROP TRIGGER IF EXISTS set_order_completion_code_on_orders ON public.orders;
DROP FUNCTION IF EXISTS public.set_order_completion_code() CASCADE;
DROP FUNCTION IF EXISTS public.confirm_order_pickup(TEXT, TEXT);

-- ---------------------------------------------------------------------------
-- Protected pickup-code table
-- ---------------------------------------------------------------------------
CREATE UNIQUE INDEX IF NOT EXISTS orders_order_id_key ON public.orders(order_id);

CREATE TABLE IF NOT EXISTS public.order_pickup_codes (
  order_id TEXT PRIMARY KEY
    REFERENCES public.orders(order_id) ON DELETE CASCADE,
  code TEXT NOT NULL CHECK (code ~ '^[0-9]{4}$'),
  failed_attempts INTEGER NOT NULL DEFAULT 0,
  locked_until TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Move any code that the old migration put on `orders` into the protected
-- table before dropping the column. This is a no-op on the linked project
-- (030 was never applied there), but makes the migration safe elsewhere.
DO $$
BEGIN
  IF EXISTS (
    SELECT 1
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'orders'
      AND column_name = 'completion_code'
  ) THEN
    INSERT INTO public.order_pickup_codes (order_id, code)
    SELECT o.order_id, o.completion_code
    FROM public.orders o
    WHERE o.order_id IS NOT NULL
      AND o.completion_code ~ '^[0-9]{4}$'
    ON CONFLICT (order_id) DO NOTHING;

    ALTER TABLE public.orders DROP COLUMN completion_code;
  END IF;
END $$;

-- Populate workable buyer phone numbers on synthetic #AN-TEST- demo orders
-- that were inserted without phone numbers so Call / Message work during QA.
UPDATE public.orders
SET buyer_phone = CASE
  WHEN order_id LIKE '%-P' THEN '+91 98765 43210'
  WHEN order_id LIKE '%-A' THEN '+91 98450 12345'
  WHEN order_id LIKE '%-C' THEN '+91 90031 22448'
  WHEN order_id LIKE '%-D' THEN '+91 90255 66778'
  WHEN order_id LIKE '%-R' THEN '+91 93456 88990'
  WHEN order_id LIKE '%-X' THEN '+91 94431 55667'
  ELSE '+91 98765 43210'
END
WHERE (order_id LIKE '#AN-TEST-%' OR buyer_id LIKE 'seller-test-buyer-%')
  AND COALESCE(BTRIM(buyer_phone), '') = '';

-- Historical orders: synthetic demo orders get deterministic workable 4-digit
-- test codes (like Firebase test phone numbers), while real customer orders
-- receive random 4-digit codes.
INSERT INTO public.order_pickup_codes (order_id, code)
SELECT o.order_id,
       CASE
         WHEN o.order_id LIKE '#AN-TEST-%'
           OR o.buyer_id LIKE 'seller-test-buyer-%'
           THEN '1234'
         WHEN o.buyer_id = 'demo-buyer' AND o.order_id ~ '^#NX[0-9]{4}$'
           THEN RIGHT(o.order_id, 4)
         ELSE LPAD((FLOOR(RANDOM() * 10000))::INT::TEXT, 4, '0')
       END
FROM public.orders o
WHERE o.order_id IS NOT NULL
  AND NOT EXISTS (
    SELECT 1
    FROM public.order_pickup_codes c
    WHERE c.order_id = o.order_id
  );

-- Ensure synthetic demo orders always keep their known workable test codes.
INSERT INTO public.order_pickup_codes (order_id, code)
SELECT o.order_id,
       CASE
         WHEN o.order_id LIKE '#AN-TEST-%'
           OR o.buyer_id LIKE 'seller-test-buyer-%'
           THEN '1234'
         ELSE RIGHT(o.order_id, 4)
       END
FROM public.orders o
WHERE o.order_id IS NOT NULL
  AND (
    o.order_id LIKE '#AN-TEST-%'
    OR o.buyer_id LIKE 'seller-test-buyer-%'
    OR (o.buyer_id = 'demo-buyer' AND o.order_id ~ '^#NX[0-9]{4}$')
  )
ON CONFLICT (order_id) DO UPDATE
SET code = EXCLUDED.code,
    failed_attempts = 0,
    locked_until = NULL,
    updated_at = NOW();

-- New orders: generate a code automatically. SECURITY DEFINER is required
-- because the buyer app inserts orders with the anon role and has no direct
-- grant on the protected table.
CREATE OR REPLACE FUNCTION public.create_order_pickup_code()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_code TEXT;
BEGIN
  IF NEW.order_id IS NOT NULL THEN
    v_code := CASE
      WHEN NEW.order_id LIKE '#AN-TEST-%'
        OR NEW.buyer_id LIKE 'seller-test-buyer-%'
        THEN '1234'
      WHEN NEW.buyer_id = 'demo-buyer' AND NEW.order_id ~ '^#NX[0-9]{4}$'
        THEN RIGHT(NEW.order_id, 4)
      ELSE LPAD((FLOOR(RANDOM() * 10000))::INT::TEXT, 4, '0')
    END;
    INSERT INTO public.order_pickup_codes (order_id, code)
    VALUES (NEW.order_id, v_code)
    ON CONFLICT (order_id) DO NOTHING;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS create_order_pickup_code_on_orders ON public.orders;
CREATE TRIGGER create_order_pickup_code_on_orders
AFTER INSERT ON public.orders
FOR EACH ROW EXECUTE FUNCTION public.create_order_pickup_code();

-- Deny all direct access. Only service_role (the Edge Functions) can read or
-- write these rows; RLS is enabled with no permissive policies.
ALTER TABLE public.order_pickup_codes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.order_pickup_codes FROM PUBLIC, anon, authenticated;
GRANT ALL ON public.order_pickup_codes TO service_role;

-- ---------------------------------------------------------------------------
-- Status-transition guard
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.guard_order_status_transition()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  -- A direct PATCH must never be able to skip the buyer's code. The RPC sets
  -- this transaction-local flag immediately before its own UPDATE.
  IF NEW.status = 'confirmed'
     AND OLD.status IS DISTINCT FROM 'confirmed'
     AND current_setting('app.pickup_verified', true) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'pickup_code_required' USING ERRCODE = 'P0001';
  END IF;

  -- Delivered means the pickup/collection actually happened. Only a
  -- Confirmed order may be completed; this closes the "accept -> delivered"
  -- shortcut.
  IF NEW.status = 'delivered'
     AND OLD.status NOT IN ('confirmed', 'delivered') THEN
    RAISE EXCEPTION 'order_not_confirmed' USING ERRCODE = 'P0001';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS guard_order_status_transition ON public.orders;
CREATE TRIGGER guard_order_status_transition
BEFORE UPDATE ON public.orders
FOR EACH ROW EXECUTE FUNCTION public.guard_order_status_transition();

-- ---------------------------------------------------------------------------
-- Seller-scoped pickup confirmation
-- ---------------------------------------------------------------------------
-- Returns a JSON object:
--   { ok: true,  order: {...} }
--   { ok: false, error: 'invalid_completion_code', attempts_left: N }
--   { ok: false, error: 'order_not_found' | 'order_not_awaiting_pickup' |
--                       'too_many_attempts' | 'pickup_code_missing' |
--                       'unauthorized' }
--
-- Returning the failure instead of raising is deliberate: a raised exception
-- rolls back the failed-attempt counter, which would make the 4-digit code
-- brute-forceable. The Edge Function maps `error` to the HTTP status.
CREATE OR REPLACE FUNCTION public.confirm_order_pickup(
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
  v_code public.order_pickup_codes;
  v_code_text TEXT := BTRIM(COALESCE(p_code, ''));
  v_seller TEXT := BTRIM(COALESCE(p_seller_id, ''));
  v_attempts INTEGER;
BEGIN
  IF v_seller = '' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'unauthorized');
  END IF;

  IF v_code_text !~ '^[0-9]{4}$' THEN
    RETURN jsonb_build_object(
      'ok', false,
      'error', 'invalid_completion_code',
      'attempts_left', 5
    );
  END IF;

  SELECT *
  INTO v_order
  FROM public.orders
  WHERE order_id = p_order_id
    AND seller_id = v_seller
  FOR UPDATE;

  IF NOT FOUND THEN
    -- Also the answer for another seller's order: never reveal that it
    -- exists, and never let a valid code confirm it.
    RETURN jsonb_build_object('ok', false, 'error', 'order_not_found');
  END IF;

  SELECT *
  INTO v_code
  FROM public.order_pickup_codes
  WHERE order_id = p_order_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'pickup_code_missing');
  END IF;

  -- An expired lock starts a fresh window.
  IF v_code.locked_until IS NOT NULL AND v_code.locked_until <= NOW() THEN
    v_code.failed_attempts := 0;
    v_code.locked_until := NULL;
  END IF;

  IF v_code.locked_until IS NOT NULL AND v_code.locked_until > NOW() THEN
    RETURN jsonb_build_object('ok', false, 'error', 'too_many_attempts');
  END IF;

  IF v_order.status IN ('delivered', 'rejected', 'cancelled') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'order_not_awaiting_pickup');
  END IF;

  IF v_code.code IS DISTINCT FROM v_code_text THEN
    v_attempts := v_code.failed_attempts + 1;
    UPDATE public.order_pickup_codes
    SET failed_attempts = v_attempts,
        locked_until = CASE
          WHEN v_attempts >= 5 THEN NOW() + INTERVAL '15 minutes'
          ELSE v_code.locked_until
        END,
        updated_at = NOW()
    WHERE order_id = p_order_id;

    RETURN jsonb_build_object(
      'ok', false,
      'error', 'invalid_completion_code',
      'attempts_left', GREATEST(0, 5 - v_attempts)
    );
  END IF;

  -- Success: clear the attempt window.
  UPDATE public.order_pickup_codes
  SET failed_attempts = 0,
      locked_until = NULL,
      updated_at = NOW()
  WHERE order_id = p_order_id;

  -- Retrying after a lost response is safe: the code already matched and the
  -- order is already confirmed, so return the existing row unchanged.
  IF v_order.status <> 'confirmed' THEN
    -- The guard trigger only trusts this transaction-local flag.
    PERFORM set_config('app.pickup_verified', 'on', true);
    UPDATE public.orders
    SET status = 'confirmed'
    WHERE id = v_order.id
    RETURNING * INTO v_order;
  END IF;

  RETURN jsonb_build_object('ok', true, 'order', to_jsonb(v_order));
END;
$$;

REVOKE ALL ON FUNCTION public.confirm_order_pickup(TEXT, TEXT, TEXT)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.confirm_order_pickup(TEXT, TEXT, TEXT)
  TO service_role;

-- Let PostgREST expose the new table/function without waiting for a cache
-- refresh.
NOTIFY pgrst, 'reload schema';
