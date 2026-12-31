\set ON_ERROR_STOP on

DROP TABLE IF EXISTS order_items, orders, customers CASCADE;

CREATE TABLE customers (
    id         bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name       text NOT NULL,
    city       text NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE orders (
    id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    customer_id bigint NOT NULL REFERENCES customers (id),
    status      text NOT NULL CHECK (status IN ('pending', 'paid', 'cancelled')),
    created_at  timestamptz NOT NULL
);

CREATE TABLE order_items (
    order_id   bigint NOT NULL REFERENCES orders (id) ON DELETE CASCADE,
    line_no    int NOT NULL,
    quantity   int NOT NULL CHECK (quantity > 0),
    unit_price numeric(10, 2) NOT NULL,
    PRIMARY KEY (order_id, line_no)
);

INSERT INTO customers (name, city)
SELECT 'Customer ' || g,
       (ARRAY['Bangalore', 'Mumbai', 'Delhi', 'Chennai', 'Pune'])[1 + g % 5]
FROM generate_series(1, 10000) g;

INSERT INTO orders (customer_id, status, created_at)
SELECT 1 + (g * 7919) % 10000,
       (ARRAY['paid', 'paid', 'paid', 'pending', 'cancelled'])[1 + (g / 7) % 5],
       timestamptz '2026-01-01 00:00+00' + (g * 2) * interval '1 minute'
FROM generate_series(1, 200000) g;

INSERT INTO order_items (order_id, line_no, quantity, unit_price)
SELECT o.id, l, 1 + (o.id + l) % 4, 100 + (o.id * l) % 900
FROM orders o CROSS JOIN generate_series(1, 2) l;

ANALYZE;
