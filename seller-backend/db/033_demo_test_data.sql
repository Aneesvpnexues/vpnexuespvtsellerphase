-- 033_demo_test_data.sql
-- SCHEMA MIGRATION ONLY. Run in the Supabase SQL Editor after 032.
--
--   1. Normalises `order_items` rows so the app can read either the legacy
--      `name`/`current_price` pair or the newer `product_name`/`rate` pair.
--
-- Idempotent: re-running changes nothing that already exists.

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
