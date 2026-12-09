DROP TABLE IF EXISTS stg_ecommerce_raw;

CREATE TABLE stg_ecommerce_raw (
    order_id VARCHAR(20),
    customer_id VARCHAR(20),
    product_id VARCHAR(20),
    category VARCHAR(50),
    price NUMERIC(10, 2),
    discount NUMERIC(5, 4),
    quantity INTEGER,
    payment_method VARCHAR(50),
    order_date DATE,
    delivery_time_days INTEGER,
    region VARCHAR(50),
    returned VARCHAR(10),
    total_amount NUMERIC(12, 2),
    shipping_cost NUMERIC(10, 2),
    profit_margin NUMERIC(12, 2),
    customer_age INTEGER,
    customer_gender VARCHAR(20)
);