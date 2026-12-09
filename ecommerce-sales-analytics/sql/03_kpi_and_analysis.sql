CREATE OR REPLACE VIEW vw_executive_kpis AS
WITH order_metrics AS (
    SELECT
        COUNT(*) AS total_orders,
        COUNT(*) FILTER (WHERE NOT is_returned) AS completed_orders,
        COUNT(*) FILTER (WHERE is_returned) AS returned_orders,
        COUNT(DISTINCT customer_id) AS unique_customers,
        ROUND(SUM(gross_revenue), 2) AS gross_revenue,
        ROUND(SUM(net_revenue), 2) AS net_revenue,
        ROUND(SUM(net_profit), 2) AS net_profit,
        ROUND(SUM(net_profit) / NULLIF(SUM(net_revenue), 0) * 100, 2) AS net_profit_margin_pct,
        ROUND(SUM(net_revenue) / NULLIF(COUNT(*) FILTER (WHERE NOT is_returned), 0), 2) AS aov,
        ROUND(COUNT(*)::NUMERIC / NULLIF(COUNT(DISTINCT customer_id), 0), 2) AS orders_per_customer,
        ROUND(COUNT(*) FILTER (WHERE is_returned)::NUMERIC / NULLIF(COUNT(*), 0) * 100, 2) AS return_rate_pct,
        ROUND(AVG(discount_rate) * 100, 2) AS avg_discount_pct
    FROM fact_orders
),
customer_orders AS (
    SELECT
        customer_id,
        COUNT(*) AS order_count
    FROM fact_orders
    WHERE NOT is_returned
    GROUP BY customer_id
),
repeat_metrics AS (
    SELECT
        ROUND(
            COUNT(*) FILTER (WHERE order_count > 1)::NUMERIC / NULLIF(COUNT(*), 0) * 100,
            2
        ) AS repeat_purchase_rate_pct
    FROM customer_orders
)
SELECT
    o.*,
    r.repeat_purchase_rate_pct
FROM order_metrics o
CROSS JOIN repeat_metrics r;

CREATE OR REPLACE VIEW vw_monthly_trend AS
WITH monthly AS (
    SELECT
        d.year,
        d.month,
        d.year_month,
        COUNT(*) AS total_orders,
        COUNT(*) FILTER (WHERE NOT f.is_returned) AS completed_orders,
        ROUND(SUM(f.net_revenue), 2) AS net_revenue,
        ROUND(SUM(f.net_profit), 2) AS net_profit,
        ROUND(SUM(f.net_profit) / NULLIF(SUM(f.net_revenue), 0) * 100, 2) AS profit_margin_pct,
        ROUND(COUNT(*) FILTER (WHERE f.is_returned)::NUMERIC / NULLIF(COUNT(*), 0) * 100, 2) AS return_rate_pct
    FROM fact_orders f
    JOIN dim_date d ON f.order_date = d.date_key
    GROUP BY d.year, d.month, d.year_month
)
SELECT
    year,
    month,
    year_month,
    total_orders,
    completed_orders,
    net_revenue,
    net_profit,
    profit_margin_pct,
    return_rate_pct,
    ROUND(
        (net_revenue - LAG(net_revenue) OVER (ORDER BY year, month))
        / NULLIF(LAG(net_revenue) OVER (ORDER BY year, month), 0) * 100,
        2
    ) AS mom_revenue_growth_pct
FROM monthly
ORDER BY year, month;

CREATE OR REPLACE VIEW vw_category_performance AS
WITH category_agg AS (
    SELECT
        p.category,
        COUNT(*) AS total_orders,
        SUM(f.quantity) FILTER (WHERE NOT f.is_returned) AS units_sold,
        ROUND(SUM(f.net_revenue), 2) AS net_revenue,
        ROUND(SUM(f.net_profit), 2) AS net_profit,
        ROUND(SUM(f.net_profit) / NULLIF(SUM(f.net_revenue), 0) * 100, 2) AS profit_margin_pct,
        ROUND(COUNT(*) FILTER (WHERE f.is_returned)::NUMERIC / NULLIF(COUNT(*), 0) * 100, 2) AS return_rate_pct,
        ROUND(AVG(f.discount_rate) * 100, 2) AS avg_discount_pct
    FROM fact_orders f
    JOIN dim_product p ON f.product_id = p.product_id
    GROUP BY p.category
)
SELECT
    *,
    DENSE_RANK() OVER (ORDER BY net_revenue DESC) AS revenue_rank,
    DENSE_RANK() OVER (ORDER BY net_profit DESC) AS profit_rank
FROM category_agg
ORDER BY net_revenue DESC;

CREATE OR REPLACE VIEW vw_product_ranking_pareto AS
WITH product_agg AS (
    SELECT
        p.product_id,
        p.category,
        COUNT(*) AS total_orders,
        ROUND(SUM(f.net_revenue), 2) AS net_revenue,
        ROUND(SUM(f.net_profit), 2) AS net_profit,
        ROUND(SUM(f.net_profit) / NULLIF(SUM(f.net_revenue), 0) * 100, 2) AS profit_margin_pct,
        ROUND(COUNT(*) FILTER (WHERE f.is_returned)::NUMERIC / NULLIF(COUNT(*), 0) * 100, 2) AS return_rate_pct
    FROM fact_orders f
    JOIN dim_product p ON f.product_id = p.product_id
    GROUP BY p.product_id, p.category
),
pareto_calc AS (
    SELECT
        *,
        DENSE_RANK() OVER (ORDER BY net_revenue DESC) AS revenue_rank,
        DENSE_RANK() OVER (ORDER BY net_profit DESC) AS profit_rank,
        ROUND(
            SUM(net_revenue) OVER (
                ORDER BY net_revenue DESC, product_id
                ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
            ) / NULLIF(SUM(net_revenue) OVER (), 0) * 100,
            2
        ) AS cumulative_revenue_pct
    FROM product_agg
)
SELECT
    *,
    CASE
        WHEN cumulative_revenue_pct <= 80 THEN 'Top 80% (A)'
        WHEN cumulative_revenue_pct <= 95 THEN 'Next 15% (B)'
        ELSE 'Bottom 5% (C)'
    END AS pareto_tier
FROM pareto_calc
ORDER BY revenue_rank, product_id;

CREATE OR REPLACE VIEW vw_region_performance AS
WITH region_agg AS (
    SELECT
        r.region_name,
        COUNT(*) AS total_orders,
        COUNT(DISTINCT f.customer_id) AS unique_customers,
        ROUND(SUM(f.net_revenue), 2) AS net_revenue,
        ROUND(SUM(f.net_profit), 2) AS net_profit,
        ROUND(SUM(f.net_profit) / NULLIF(SUM(f.net_revenue), 0) * 100, 2) AS profit_margin_pct,
        ROUND(SUM(f.net_revenue) / NULLIF(COUNT(*) FILTER (WHERE NOT f.is_returned), 0), 2) AS aov,
        ROUND(AVG(f.delivery_time_days), 2) AS avg_delivery_days,
        ROUND(COUNT(*) FILTER (WHERE f.is_returned)::NUMERIC / NULLIF(COUNT(*), 0) * 100, 2) AS return_rate_pct
    FROM fact_orders f
    JOIN dim_region r ON f.region_id = r.region_id
    GROUP BY r.region_name
)
SELECT
    *,
    DENSE_RANK() OVER (ORDER BY net_revenue DESC) AS revenue_rank,
    DENSE_RANK() OVER (ORDER BY net_profit DESC) AS profit_rank
FROM region_agg
ORDER BY net_revenue DESC;

CREATE OR REPLACE VIEW vw_discount_impact AS
WITH banded AS (
    SELECT
        CASE
            WHEN discount_rate = 0 THEN 1
            WHEN discount_rate <= 0.10 THEN 2
            WHEN discount_rate <= 0.20 THEN 3
            ELSE 4
        END AS band_order,
        CASE
            WHEN discount_rate = 0 THEN '0% (No Discount)'
            WHEN discount_rate <= 0.10 THEN '1% - 10%'
            WHEN discount_rate <= 0.20 THEN '11% - 20%'
            ELSE '21%+'
        END AS discount_band,
        is_returned,
        net_revenue,
        net_profit
    FROM fact_orders
)
SELECT
    discount_band,
    COUNT(*) AS total_orders,
    ROUND(SUM(net_revenue), 2) AS net_revenue,
    ROUND(SUM(net_profit), 2) AS net_profit,
    ROUND(SUM(net_profit) / NULLIF(SUM(net_revenue), 0) * 100, 2) AS profit_margin_pct,
    ROUND(SUM(net_revenue) / NULLIF(COUNT(*) FILTER (WHERE NOT is_returned), 0), 2) AS aov,
    ROUND(COUNT(*) FILTER (WHERE is_returned)::NUMERIC / NULLIF(COUNT(*), 0) * 100, 2) AS return_rate_pct
FROM banded
GROUP BY band_order, discount_band
ORDER BY band_order;

CREATE OR REPLACE VIEW vw_customer_rfm AS
WITH reference_date AS (
    SELECT MAX(order_date) + 1 AS as_of_date
    FROM fact_orders
),
rfm_base AS (
    SELECT
        f.customer_id,
        (SELECT as_of_date FROM reference_date) - MAX(f.order_date) AS recency_days,
        COUNT(f.order_id) AS frequency,
        ROUND(SUM(f.net_revenue), 2) AS monetary
    FROM fact_orders f
    WHERE NOT f.is_returned
    GROUP BY f.customer_id
),
rfm_scores AS (
    SELECT
        customer_id,
        recency_days,
        frequency,
        monetary,
        NTILE(5) OVER (ORDER BY recency_days DESC) AS r_score,
        NTILE(5) OVER (ORDER BY frequency ASC, monetary ASC) AS f_score,
        NTILE(5) OVER (ORDER BY monetary ASC) AS m_score
    FROM rfm_base
)
SELECT
    customer_id,
    recency_days,
    frequency,
    monetary,
    r_score,
    f_score,
    m_score,
    r_score::TEXT || f_score::TEXT || m_score::TEXT AS rfm_code,
    CASE
        WHEN r_score >= 4 AND f_score >= 4 AND m_score >= 4 THEN 'Champions'
        WHEN r_score >= 3 AND f_score >= 4 THEN 'Loyal Customers'
        WHEN r_score >= 4 AND f_score BETWEEN 2 AND 3 THEN 'Potential Loyalists'
        WHEN r_score = 5 AND f_score = 1 THEN 'New Customers'
        WHEN r_score <= 2 AND f_score >= 4 THEN 'At Risk'
        WHEN r_score <= 2 AND f_score BETWEEN 2 AND 3 THEN 'About to Sleep'
        WHEN r_score <= 2 AND f_score = 1 THEN 'Hibernating'
        ELSE 'Need Attention'
    END AS rfm_segment
FROM rfm_scores;