DROP TABLE IF EXISTS fact_orders;
DROP TABLE IF EXISTS dim_customer;
DROP TABLE IF EXISTS dim_product;
DROP TABLE IF EXISTS dim_date;
DROP TABLE IF EXISTS dim_region;
DROP TABLE IF EXISTS stg_orders_clean;

CREATE TABLE stg_orders_clean AS
WITH deduplicated AS (
    SELECT
        TRIM(order_id) AS order_id,
        TRIM(customer_id) AS customer_id,
        TRIM(product_id) AS product_id,
        COALESCE(NULLIF(TRIM(category), ''), 'Unknown') AS category,
        COALESCE(price, 0) AS unit_price,
        COALESCE(discount, 0) AS discount_rate,
        COALESCE(quantity, 0) AS quantity,
        COALESCE(NULLIF(TRIM(payment_method), ''), 'Unknown') AS payment_method,
        order_date,
        delivery_time_days,
        COALESCE(NULLIF(TRIM(region), ''), 'Unknown') AS region_name,
        CASE
            WHEN LOWER(TRIM(COALESCE(returned, 'no'))) IN ('yes', 'true', '1') THEN TRUE
            ELSE FALSE
        END AS is_returned,
        COALESCE(total_amount, 0) AS total_amount,
        COALESCE(shipping_cost, 0) AS shipping_cost,
        COALESCE(profit_margin, 0) AS profit_amount,
        customer_age,
        COALESCE(NULLIF(TRIM(customer_gender), ''), 'Unknown') AS customer_gender,
        ROW_NUMBER() OVER (PARTITION BY TRIM(order_id) ORDER BY order_date DESC) AS rn
    FROM stg_ecommerce_raw
    WHERE order_id IS NOT NULL
      AND order_date IS NOT NULL
)
SELECT
    order_id,
    customer_id,
    product_id,
    category,
    unit_price,
    discount_rate,
    quantity,
    payment_method,
    order_date,
    delivery_time_days,
    region_name,
    is_returned,
    total_amount,
    shipping_cost,
    profit_amount,
    customer_age,
    customer_gender
FROM deduplicated
WHERE rn = 1;

CREATE TABLE dim_region (
    region_id SERIAL PRIMARY KEY,
    region_name VARCHAR(50) UNIQUE NOT NULL
);

INSERT INTO dim_region (region_name)
SELECT DISTINCT region_name
FROM stg_orders_clean
ORDER BY region_name;

CREATE TABLE dim_customer (
    customer_id VARCHAR(20) PRIMARY KEY,
    customer_age INTEGER,
    customer_gender VARCHAR(20),
    primary_region_id INTEGER REFERENCES dim_region(region_id),
    first_order_date DATE
);

WITH ranked_customers AS (
    SELECT
        s.customer_id,
        s.customer_age,
        s.customer_gender,
        r.region_id,
        MIN(s.order_date) OVER (PARTITION BY s.customer_id) AS first_order_date,
        ROW_NUMBER() OVER (PARTITION BY s.customer_id ORDER BY s.order_date DESC, s.order_id DESC) AS rn
    FROM stg_orders_clean s
    JOIN dim_region r ON s.region_name = r.region_name
)
INSERT INTO dim_customer (customer_id, customer_age, customer_gender, primary_region_id, first_order_date)
SELECT customer_id, customer_age, customer_gender, region_id, first_order_date
FROM ranked_customers
WHERE rn = 1;

CREATE TABLE dim_product (
    product_id VARCHAR(20) PRIMARY KEY,
    category VARCHAR(50) NOT NULL,
    avg_unit_price NUMERIC(10, 2)
);

WITH product_stats AS (
    SELECT
        product_id,
        category,
        AVG(unit_price) OVER (PARTITION BY product_id) AS avg_unit_price,
        ROW_NUMBER() OVER (PARTITION BY product_id ORDER BY order_date DESC, order_id DESC) AS rn
    FROM stg_orders_clean
)
INSERT INTO dim_product (product_id, category, avg_unit_price)
SELECT product_id, category, ROUND(avg_unit_price, 2)
FROM product_stats
WHERE rn = 1;

CREATE TABLE dim_date (
    date_key DATE PRIMARY KEY,
    year INTEGER NOT NULL,
    quarter INTEGER NOT NULL,
    month INTEGER NOT NULL,
    month_name VARCHAR(15) NOT NULL,
    year_month VARCHAR(7) NOT NULL,
    week_of_year INTEGER NOT NULL,
    day_of_week INTEGER NOT NULL,
    day_name VARCHAR(15) NOT NULL,
    is_weekend BOOLEAN NOT NULL
);

INSERT INTO dim_date
SELECT
    d::DATE AS date_key,
    EXTRACT(YEAR FROM d)::INTEGER AS year,
    EXTRACT(QUARTER FROM d)::INTEGER AS quarter,
    EXTRACT(MONTH FROM d)::INTEGER AS month,
    TRIM(TO_CHAR(d, 'Month')) AS month_name,
    TO_CHAR(d, 'YYYY-MM') AS year_month,
    EXTRACT(WEEK FROM d)::INTEGER AS week_of_year,
    EXTRACT(ISODOW FROM d)::INTEGER AS day_of_week,
    TRIM(TO_CHAR(d, 'Day')) AS day_name,
    EXTRACT(ISODOW FROM d) IN (6, 7) AS is_weekend
FROM generate_series(
    (SELECT MIN(order_date) FROM stg_orders_clean),
    (SELECT MAX(order_date) FROM stg_orders_clean),
    INTERVAL '1 day'
) AS d;

CREATE TABLE fact_orders (
    order_id VARCHAR(20) PRIMARY KEY,
    order_date DATE NOT NULL REFERENCES dim_date(date_key),
    customer_id VARCHAR(20) NOT NULL REFERENCES dim_customer(customer_id),
    product_id VARCHAR(20) NOT NULL REFERENCES dim_product(product_id),
    region_id INTEGER NOT NULL REFERENCES dim_region(region_id),
    payment_method VARCHAR(50) NOT NULL,
    quantity INTEGER NOT NULL,
    unit_price NUMERIC(10, 2) NOT NULL,
    discount_rate NUMERIC(5, 4) NOT NULL,
    discount_amount NUMERIC(12, 2) NOT NULL,
    shipping_cost NUMERIC(10, 2) NOT NULL,
    gross_revenue NUMERIC(12, 2) NOT NULL,
    net_revenue NUMERIC(12, 2) NOT NULL,
    cost NUMERIC(12, 2) NOT NULL,
    gross_profit NUMERIC(12, 2) NOT NULL,
    net_profit NUMERIC(12, 2) NOT NULL,
    profit_margin_pct NUMERIC(8, 4),
    delivery_time_days INTEGER,
    is_returned BOOLEAN NOT NULL
);

INSERT INTO fact_orders
SELECT
    s.order_id,
    s.order_date,
    s.customer_id,
    s.product_id,
    r.region_id,
    s.payment_method,
    s.quantity,
    s.unit_price,
    s.discount_rate,
    ROUND(s.unit_price * s.quantity * s.discount_rate, 2) AS discount_amount,
    s.shipping_cost,
    s.total_amount AS gross_revenue,
    CASE WHEN s.is_returned THEN 0 ELSE s.total_amount END AS net_revenue,
    GREATEST(ROUND(s.total_amount - s.profit_amount, 2), 0) AS cost,
    s.profit_amount AS gross_profit,
    CASE WHEN s.is_returned THEN 0 ELSE s.profit_amount END AS net_profit,
    ROUND(s.profit_amount / NULLIF(s.total_amount, 0), 4) AS profit_margin_pct,
    s.delivery_time_days,
    s.is_returned
FROM stg_orders_clean s
JOIN dim_region r ON s.region_name = r.region_name;

CREATE INDEX idx_fact_orders_date ON fact_orders(order_date);
CREATE INDEX idx_fact_orders_customer ON fact_orders(customer_id);
CREATE INDEX idx_fact_orders_product ON fact_orders(product_id);
CREATE INDEX idx_fact_orders_region ON fact_orders(region_id);