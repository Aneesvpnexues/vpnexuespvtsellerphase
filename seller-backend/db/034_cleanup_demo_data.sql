-- 034_cleanup_demo_data.sql
-- WARNING: This script deletes demo records from the production database.
-- Run this in the Supabase SQL Editor only after auditing with 
-- 'seller-backend/db/audit_demo_orders.sql'.

BEGIN;

-- 1. Delete transactions associated with demo orders
DELETE FROM public.transactions
WHERE order_id IN (
    SELECT order_id FROM public.orders 
    WHERE order_id LIKE '#DEMO-%' 
       OR order_id LIKE '#AN-TEST-%' 
       OR order_id LIKE '#NX%'
);

-- 2. Delete order items associated with demo orders
DELETE FROM public.order_items
WHERE order_id IN (
    SELECT id FROM public.orders 
    WHERE order_id LIKE '#DEMO-%' 
       OR order_id LIKE '#AN-TEST-%' 
       OR order_id LIKE '#NX%'
);

-- 3. Delete the demo orders themselves
DELETE FROM public.orders
WHERE order_id LIKE '#DEMO-%' 
   OR order_id LIKE '#AN-TEST-%' 
   OR order_id LIKE '#NX%';

COMMIT;

-- Post-cleanup: reload schema
NOTIFY pgrst, 'reload schema';
