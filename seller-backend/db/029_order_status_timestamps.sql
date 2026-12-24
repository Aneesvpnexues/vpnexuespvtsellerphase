-- 029_order_status_timestamps.sql
-- Applied to the linked Supabase project with:
-- supabase db query --remote --yes --file seller-backend/db/029_order_status_timestamps.sql
--
-- Option A for status-time display: one `orders.status_changed_at` instant
-- that records when the order entered its *current* status.
--
--   1. Adds `orders.status_changed_at` (nullable, additive).
--   2. Backfills existing rows from their last update/creation time.
--   3. On INSERT the value starts at `created_at`; on a real status change
--      the trigger stamps `NOW()`. Edits that leave `status` untouched keep
--      the previous instant.
--
-- `delivered_at` from 026 stays the authoritative completion time. This
-- column exists so Accepted / Confirmed / Rejected / Cancelled can show the
-- moment they happened without a full per-status history.
--
-- Safe to re-run: every statement is idempotent and nothing is deleted.
-- The app already selects `*` from orders, so the new column rides along in
-- the existing fetch/update responses without any extra request.

ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS status_changed_at TIMESTAMPTZ;

-- Historical rows: keep the best known status instant.
UPDATE public.orders
SET status_changed_at = COALESCE(updated_at, created_at, NOW())
WHERE status_changed_at IS NULL;

CREATE OR REPLACE FUNCTION public.set_order_status_changed_at()
RETURNS TRIGGER AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    NEW.status_changed_at = COALESCE(
      NEW.status_changed_at,
      NEW.created_at,
      NOW()
    );
  ELSIF TG_OP = 'UPDATE' THEN
    -- Only a real status move stamps a new instant. Re-saving the same
    -- status (notes, pickup type, …) keeps the original timestamp.
    IF NEW.status IS DISTINCT FROM OLD.status THEN
      NEW.status_changed_at = NOW();
    END IF;
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS set_order_status_changed_at_on_orders ON public.orders;
CREATE TRIGGER set_order_status_changed_at_on_orders
BEFORE INSERT OR UPDATE ON public.orders
FOR EACH ROW EXECUTE FUNCTION public.set_order_status_changed_at();

-- Let PostgREST pick the new column up without waiting for a cache refresh.
NOTIFY pgrst, 'reload schema';
