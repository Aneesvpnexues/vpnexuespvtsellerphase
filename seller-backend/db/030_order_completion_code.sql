-- 030_order_completion_code.sql
-- Fixes BUG-023: the seller app accepted ANY 4-digit pickup code and moved
-- the order to Confirmed.
--
--   1. Adds `orders.completion_code` — the 4-digit code the buyer shows at
--      handover. Existing rows are backfilled with a random code and every
--      new row gets one automatically.
--   2. Adds `confirm_order_pickup(order_id, code)`, the only write path the
--      seller app uses to confirm a pickup. It checks the code and the order
--      status in one locked transaction, so a wrong code can never move the
--      order forward.
--   3. Keeps the existing `delivered_at` (026) and `status_changed_at` (029)
--      triggers untouched: the RPC changes `status` and those triggers own
--      the timestamps.
--
-- Safe to re-run: every statement is idempotent and no row is deleted.
--
-- Apply with:
--   supabase db query --remote --yes --file seller-backend/db/030_order_completion_code.sql
--
-- The buyer app must display `completion_code` for the order to be
-- completable end to end. Until it does, sellers cannot confirm a real
-- pickup (the app fails closed instead of accepting an arbitrary code).

ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS completion_code TEXT;

-- Historical orders: give every row a usable code. Re-running the migration
-- must not re-randomise codes that are already valid.
UPDATE public.orders
SET completion_code = LPAD((FLOOR(RANDOM() * 10000))::INT::TEXT, 4, '0')
WHERE completion_code IS NULL
   OR BTRIM(completion_code) !~ '^[0-9]{4}$';

-- New orders: preserve a code supplied by the buyer app when it is valid,
-- otherwise generate one. The DEFAULT below covers INSERTs that omit the
-- column; this trigger also covers an explicit NULL / malformed value.
CREATE OR REPLACE FUNCTION public.set_order_completion_code()
RETURNS TRIGGER AS $$
BEGIN
  IF NEW.completion_code IS NULL
     OR BTRIM(NEW.completion_code) !~ '^[0-9]{4}$' THEN
    NEW.completion_code :=
      LPAD((FLOOR(RANDOM() * 10000))::INT::TEXT, 4, '0');
  ELSE
    NEW.completion_code := BTRIM(NEW.completion_code);
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS set_order_completion_code_on_orders ON public.orders;
CREATE TRIGGER set_order_completion_code_on_orders
BEFORE INSERT ON public.orders
FOR EACH ROW EXECUTE FUNCTION public.set_order_completion_code();

ALTER TABLE public.orders
  ALTER COLUMN completion_code
  SET DEFAULT LPAD((FLOOR(RANDOM() * 10000))::INT::TEXT, 4, '0');

ALTER TABLE public.orders
  ALTER COLUMN completion_code SET NOT NULL;

ALTER TABLE public.orders
  DROP CONSTRAINT IF EXISTS orders_completion_code_check;
ALTER TABLE public.orders
  ADD CONSTRAINT orders_completion_code_check
  CHECK (completion_code ~ '^[0-9]{4}$');

-- Validates the buyer's code and moves the order to Confirmed atomically.
-- Returns the updated row so the app can apply the server timestamps.
--
-- `pending` / `placed` / `accepted` are allowed because the seller app
-- accepts an order locally and then opens the code screen immediately; the
-- accept PATCH may still be in flight. A terminal order is rejected.
CREATE OR REPLACE FUNCTION public.confirm_order_pickup(
  p_order_id TEXT,
  p_code TEXT
)
RETURNS public.orders
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_order public.orders;
  v_code TEXT := BTRIM(COALESCE(p_code, ''));
BEGIN
  IF v_code !~ '^[0-9]{4}$' THEN
    RAISE EXCEPTION 'invalid_completion_code' USING ERRCODE = 'P0001';
  END IF;

  SELECT *
  INTO v_order
  FROM public.orders
  WHERE order_id = p_order_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'order_not_found' USING ERRCODE = 'P0002';
  END IF;

  IF v_order.completion_code IS DISTINCT FROM v_code THEN
    RAISE EXCEPTION 'invalid_completion_code' USING ERRCODE = 'P0001';
  END IF;

  IF v_order.status IN ('delivered', 'rejected', 'cancelled') THEN
    RAISE EXCEPTION 'order_not_awaiting_pickup' USING ERRCODE = 'P0001';
  END IF;

  -- Retrying after a lost response is safe: the code already matched and the
  -- order is already confirmed, so return the existing row unchanged.
  IF v_order.status <> 'confirmed' THEN
    UPDATE public.orders
    SET status = 'confirmed'
    WHERE id = v_order.id
    RETURNING * INTO v_order;
  END IF;

  RETURN v_order;
END;
$$;

REVOKE ALL ON FUNCTION public.confirm_order_pickup(TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.confirm_order_pickup(TEXT, TEXT)
  TO anon, authenticated;

-- Let PostgREST expose the new column/function without waiting for a cache
-- refresh.
NOTIFY pgrst, 'reload schema';
