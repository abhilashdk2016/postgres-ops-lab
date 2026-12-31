\set ON_ERROR_STOP on
DROP INDEX IF EXISTS orders_customer_created_idx;

\echo 'BEFORE: latest orders for one customer'
EXPLAIN (ANALYZE, BUFFERS)
SELECT id, status, created_at FROM orders
WHERE customer_id = 42 ORDER BY created_at DESC LIMIT 10;

-- Equality column first, then the sort column.
CREATE INDEX CONCURRENTLY orders_customer_created_idx
    ON orders (customer_id, created_at DESC);

\echo 'AFTER'
EXPLAIN (ANALYZE, BUFFERS)
SELECT id, status, created_at FROM orders
WHERE customer_id = 42 ORDER BY created_at DESC LIMIT 10;
