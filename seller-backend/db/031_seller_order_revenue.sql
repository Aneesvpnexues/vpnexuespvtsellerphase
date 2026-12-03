-- Credit each seller once when an order becomes Delivered.
-- Run after 017_seller_transactions.sql and 026_order_delivered_at.sql.

DO $$
BEGIN
  IF EXISTS (
    SELECT 1
    FROM public.seller_transactions
    WHERE order_id IS NOT NULL
    GROUP BY user_id, order_id, type
    HAVING COUNT(*) > 1
  ) THEN
    RAISE EXCEPTION
      'Duplicate seller_transactions exist for the same seller/order/type; resolve them before enabling order revenue.';
  END IF;
END;
$$;

CREATE UNIQUE INDEX IF NOT EXISTS seller_transactions_user_order_type_uidx
  ON public.seller_transactions (user_id, order_id, type);

CREATE OR REPLACE FUNCTION public.record_delivered_order_revenue()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_amount NUMERIC(12, 2);
BEGIN
  IF NEW.status <> 'delivered'
     OR BTRIM(COALESCE(NEW.seller_id, '')) = ''
     OR BTRIM(COALESCE(NEW.order_id, '')) = '' THEN
    RETURN NEW;
  END IF;

  IF TG_OP = 'UPDATE' AND OLD.status = 'delivered' THEN
    RETURN NEW;
  END IF;

  v_amount := COALESCE(NEW.total_amount, 0)
    + COALESCE(NEW.delivery_charges, 0);

  IF v_amount <= 0 THEN
    RETURN NEW;
  END IF;

  INSERT INTO public.seller_transactions (
    user_id,
    type,
    amount,
    title,
    order_id,
    created_at
  ) VALUES (
    BTRIM(NEW.seller_id),
    'credit',
    v_amount,
    'Order ' || NEW.order_id || ' completed',
    NEW.order_id,
    COALESCE(NEW.delivered_at, NEW.updated_at, NEW.created_at, NOW())
  )
  ON CONFLICT (user_id, order_id, type) DO NOTHING;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS record_delivered_order_revenue_on_orders
  ON public.orders;
CREATE TRIGGER record_delivered_order_revenue_on_orders
AFTER INSERT OR UPDATE OF status ON public.orders
FOR EACH ROW
EXECUTE FUNCTION public.record_delivered_order_revenue();

INSERT INTO public.seller_transactions (
  user_id,
  type,
  amount,
  title,
  order_id,
  created_at
)
SELECT
  BTRIM(o.seller_id),
  'credit',
  COALESCE(o.total_amount, 0) + COALESCE(o.delivery_charges, 0),
  'Order ' || o.order_id || ' completed',
  o.order_id,
  COALESCE(o.delivered_at, o.updated_at, o.created_at, NOW())
FROM public.orders AS o
WHERE o.status = 'delivered'
  AND BTRIM(COALESCE(o.seller_id, '')) <> ''
  AND BTRIM(COALESCE(o.order_id, '')) <> ''
  AND COALESCE(o.total_amount, 0) + COALESCE(o.delivery_charges, 0) > 0
ON CONFLICT (user_id, order_id, type) DO NOTHING;

NOTIFY pgrst, 'reload schema';
