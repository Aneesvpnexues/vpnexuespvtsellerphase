-- 026_order_delivered_at.sql
-- Applied to the linked Supabase project with:
-- supabase db query --remote --yes --file seller-backend/db/026_order_delivered_at.sql
--
-- Fixes BUG-002: the Order Details hero showed the order's creation date
-- (e.g. "12 Mar 2024, 4:20 AM") after the order was marked Delivered.
--
--   1. Adds `orders.delivered_at` — the authoritative completion instant.
--   2. Backfills already-delivered rows from their last update/creation time
--      so existing order history keeps a sensible value.
--   3. Records `NOW()` exactly when a row enters `delivered` (INSERT or
--      UPDATE). Later edits and every other status leave the value alone,
--      so neither `created_at` nor other status timestamps are affected.
--
-- Safe to re-run: every statement is idempotent and nothing is deleted.
-- The app already selects `*` from orders, so the new column rides along in
-- the existing fetch/update responses without any extra request.

ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS delivered_at TIMESTAMPTZ;

-- Historical delivered orders: keep the best known completion time.
UPDATE public.orders
SET delivered_at = COALESCE(updated_at, created_at, NOW())
WHERE status = 'delivered'
  AND delivered_at IS NULL;

CREATE OR REPLACE FUNCTION public.set_order_delivered_at()
RETURNS TRIGGER AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NEW.status = 'delivered' THEN
      NEW.delivered_at = NOW();
    END IF;
  ELSIF TG_OP = 'UPDATE' THEN
    -- Only the transition into Delivered stamps the column. Re-saving a
    -- delivered row (or moving through any other status) cannot overwrite it.
    IF NEW.status = 'delivered'
       AND OLD.status IS DISTINCT FROM 'delivered' THEN
      NEW.delivered_at = NOW();
    END IF;
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS set_order_delivered_at_on_orders ON public.orders;
CREATE TRIGGER set_order_delivered_at_on_orders
BEFORE INSERT OR UPDATE ON public.orders
FOR EACH ROW EXECUTE FUNCTION public.set_order_delivered_at();

-- Let PostgREST pick the new column up without waiting for a cache refresh.
NOTIFY pgrst, 'reload schema';
