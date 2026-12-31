\set ON_ERROR_STOP on

\echo '1. JOIN and aggregate: revenue by city'
SELECT c.city,
       count(DISTINCT o.id) AS orders,
       sum(i.quantity * i.unit_price) AS revenue
FROM customers c
JOIN orders o ON o.customer_id = c.id
JOIN order_items i ON i.order_id = o.id
WHERE o.status = 'paid'
GROUP BY c.city
ORDER BY revenue DESC;

\echo '2. CTE and window function: top 2 customers in each city'
WITH spend AS (
    SELECT c.id, c.name, c.city, sum(i.quantity * i.unit_price) AS total
    FROM customers c
    JOIN orders o ON o.customer_id = c.id AND o.status = 'paid'
    JOIN order_items i ON i.order_id = o.id
    GROUP BY c.id
), ranked AS (
    SELECT *, row_number() OVER (PARTITION BY city ORDER BY total DESC, id) AS rn
    FROM spend
)
SELECT city, name, total FROM ranked WHERE rn <= 2 ORDER BY city, rn;

\echo '3. Running total and month-on-month change'
WITH monthly AS (
    SELECT date_trunc('month', o.created_at, 'UTC') AS month,
           sum(i.quantity * i.unit_price) AS revenue
    FROM orders o
    JOIN order_items i ON i.order_id = o.id
    WHERE o.status = 'paid'
    GROUP BY 1
)
SELECT to_char(month AT TIME ZONE 'UTC', 'YYYY-MM') AS month,
       revenue,
       revenue - lag(revenue) OVER (ORDER BY month) AS change,
       sum(revenue) OVER (ORDER BY month) AS running_total
FROM monthly
ORDER BY 1;

\echo '4. Anti-join: customers without a paid order'
SELECT count(*) AS customers_without_paid_order
FROM customers c
WHERE NOT EXISTS (
    SELECT 1 FROM orders o WHERE o.customer_id = c.id AND o.status = 'paid'
);

\echo '5. Stored procedure with validation and row locking'
CREATE OR REPLACE PROCEDURE cancel_order(p_order_id bigint)
LANGUAGE plpgsql AS $$
DECLARE
    v_status text;
BEGIN
    SELECT status INTO v_status FROM orders WHERE id = p_order_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'order % not found', p_order_id;
    ELSIF v_status <> 'pending' THEN
        RAISE EXCEPTION 'order % is %, only pending orders can be cancelled',
            p_order_id, v_status;
    END IF;
    UPDATE orders SET status = 'cancelled' WHERE id = p_order_id;
END;
$$;

SELECT min(id) AS pending_id FROM orders WHERE status = 'pending' \gset
BEGIN;
CALL cancel_order(:pending_id);
SELECT id, status FROM orders WHERE id = :pending_id;
ROLLBACK;
