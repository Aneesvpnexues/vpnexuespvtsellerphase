-- Audit query to identify demo orders, items, and transactions
-- These are identified by their order_id pattern.
SELECT 
    o.id AS order_uuid,
    o.order_id AS business_order_id,
    o.status,
    i.product_name,
    i.quantity,
    t.id AS transaction_id,
    t.title AS transaction_title,
    t.amount AS transaction_amount
FROM public.orders o
LEFT JOIN public.order_items i ON o.id = i.order_id OR o.order_id = i.order_id::text
LEFT JOIN public.transactions t ON o.order_id = t.order_id
WHERE o.order_id LIKE '#DEMO-%'
   OR o.order_id LIKE '#AN-TEST-%'
   OR o.order_id LIKE '#NX%';
