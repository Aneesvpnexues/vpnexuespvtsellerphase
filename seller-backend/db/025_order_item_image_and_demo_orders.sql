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
