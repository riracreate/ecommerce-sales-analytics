# Ecommerce Sales Analytics

An end-to-end sales analytics project for a 34,500-order ecommerce dataset. Orders are loaded into PostgreSQL, modeled as a star schema, scored with SQL KPI views, and explored in Python with RFM segmentation, Pareto analysis, and charts ready for a Power BI model.

The project files live in [`ecommerce-sales-analytics/`](ecommerce-sales-analytics/).

## Snapshot

Figures below are computed from the committed `fact_orders` extract. Returned orders contribute zero net revenue and zero net profit.

| Metric | Value |
| --- | ---: |
| Orders | 34,500 |
| Date range | 12 Sep 2023 – 11 Sep 2025 |
| Customers | 7,903 |
| Products | 24,912 |
| Categories | 7 |
| Regions | Central, East, North, South, West |
| Net revenue | 5,476,537.08 |
| Net profit | 908,213.95 |
| Net profit margin | 16.58% |
| Average order value (completed orders) | 168.01 |
| Return rate | 5.52% (1,903 orders) |
| Repeat purchase rate | 92.69% of customers with a completed order |
| Top 20% of products | 71.32% of net revenue |
| Top 20% of customers | 55.01% of net revenue |

Electronics is the largest category by net revenue, followed by Home, Sports, and Fashion.

## Repository layout

```text
ecommerce-sales-analytics/
├── data/
│   ├── raw/                         # local source CSV (not committed)
│   └── processed/                   # star-schema extracts for Power BI
├── images/                          # charts from the Python analysis
├── notebooks/
│   ├── 01_data_audit.py
│   ├── 02_eda_rfm_pareto.py
│   └── 03_export_excel_bundle.py
├── sql/
│   ├── 01_staging_load.sql
│   ├── 02_star_schema.sql
│   └── 03_kpi_and_analysis.sql
└── requirements.txt
```

## Data model

`sql/02_star_schema.sql` cleans the staging table and builds one fact table plus four dimensions.

| Table | Grain | Notes |
| --- | --- | --- |
| `fact_orders` | one row per order | revenue, discount, shipping, cost, profit, return flag |
| `dim_customer` | customer | age, gender, primary region, first order date |
| `dim_product` | product | category and average unit price |
| `dim_region` | region | five regions |
| `dim_date` | calendar day | year, quarter, month, week, weekend flag |

Revenue rules used in the fact table:

- Gross revenue is the source `total_amount`.
- Net revenue and net profit are zero when the order is returned.
- Discount amount is `unit_price * quantity * discount_rate`.
- Cost is `max(total_amount - profit_amount, 0)`.

### Source columns

`order_id`, `customer_id`, `product_id`, `category`, `price`, `discount`, `quantity`, `payment_method`, `order_date`, `delivery_time_days`, `region`, `returned`, `total_amount`, `shipping_cost`, `profit_margin`, `customer_age`, `customer_gender`.

Categories are Beauty, Electronics, Fashion, Grocery, Home, Sports, and Toys. Payment methods are COD, Credit Card, Debit Card, PayPal, UPI, and Wallet.

## SQL analysis

`sql/03_kpi_and_analysis.sql` creates these views:

| View | What it answers |
| --- | --- |
| `vw_executive_kpis` | Orders, revenue, profit, margin, AOV, orders per customer, return rate, average discount, repeat purchase rate |
| `vw_monthly_trend` | Monthly revenue, profit, margin, return rate, and month-over-month revenue growth |
| `vw_category_performance` | Category revenue, profit, margin, return rate, and ranks |
| `vw_product_ranking_pareto` | Product ranks plus an A/B/C Pareto tier |
| `vw_region_performance` | Region revenue, profit, AOV, delivery time, and return rate |
| `vw_discount_impact` | Margin, AOV, and return rate by discount band |
| `vw_customer_rfm` | Recency, frequency, monetary scores and a segment label |

RFM uses quintiles on completed orders. Recency is days since the last completed order, measured from the day after the latest order in the data. Higher scores mean more recent, more frequent, and higher spend.

| Segment | Rule |
| --- | --- |
| Champions | R, F, and M all 4 or 5 |
| Loyal Customers | R at least 3 and F at least 4 |
| Potential Loyalists | R at least 4 and F of 2 or 3 |
| New Customers | R of 5 and F of 1 |
| At Risk | R of 1 or 2 and F at least 4 |
| About to Sleep | R of 1 or 2 and F of 2 or 3 |
| Hibernating | R of 1 or 2 and F of 1 |
| Need Attention | everyone else |

Pareto tiers are based on cumulative net revenue: **Top 80% (A)**, **Next 15% (B)**, and **Bottom 5% (C)**.

## Python analysis

Run the scripts from `ecommerce-sales-analytics/`.

1. `notebooks/01_data_audit.py` checks duplicates, missing values, the revenue formula, and whether customer and product attributes stay consistent.
2. `notebooks/02_eda_rfm_pareto.py` reconciles SQL KPIs with pandas, builds RFM segments and Pareto curves, writes the charts in `images/`, and exports the Power BI tables to `data/processed/`.
3. `notebooks/03_export_excel_bundle.py` packs those tables into `data/processed/ecommerce_star_schema.xlsx` as formatted Excel tables. The workbook is generated locally and is not committed.

![Monthly net revenue and profit margin](ecommerce-sales-analytics/images/01_monthly_revenue_profit.png)

![Discount impact on margin and return rate](ecommerce-sales-analytics/images/02_discount_margin_impact.png)

![RFM segment revenue and customer counts](ecommerce-sales-analytics/images/03_rfm_segments.png)

![Product and customer Pareto curves](ecommerce-sales-analytics/images/04_pareto_products_customers.png)

The Python export adds RFM scores and Pareto tiers onto the customer and product dimensions. Customers who only have returned orders are labeled `Returned Only`.

## Run it locally

Requirements: Python 3.11+ and PostgreSQL. The default connection is `postgresql+psycopg2://localhost:5432/ecommerce_analytics`. Override it with `DATABASE_URL`.

```bash
git clone https://github.com/riracreate/ecommerce-sales-analytics.git
cd ecommerce-sales-analytics
python -m venv .venv
source .venv/bin/activate
pip install -r ecommerce-sales-analytics/requirements.txt

createdb ecommerce_analytics
cd ecommerce-sales-analytics
psql -d ecommerce_analytics -f sql/01_staging_load.sql
# place the source file at data/raw/ecommerce_sales_34500.csv, then:
psql -d ecommerce_analytics -c "\copy stg_ecommerce_raw FROM 'data/raw/ecommerce_sales_34500.csv' WITH (FORMAT csv, HEADER true)"
psql -d ecommerce_analytics -f sql/02_star_schema.sql
psql -d ecommerce_analytics -f sql/03_kpi_and_analysis.sql

python notebooks/01_data_audit.py
python notebooks/02_eda_rfm_pareto.py
python notebooks/03_export_excel_bundle.py
```

`notebooks/02_eda_rfm_pareto.py` reads `fact_orders`, the four dimensions, and `vw_executive_kpis`, then prints a SQL-versus-Python reconciliation before it writes charts and CSVs.

## Power BI

Load the processed extracts, or the Excel workbook from script 03:

- `fact_orders`
- `dim_customer_enriched`
- `dim_product_enriched`
- `dim_region`
- `dim_date`

Relate `fact_orders.order_date` to `dim_date.date_key`, and the customer, product, and region keys to their dimensions. `dim_customer_enriched.primary_region_id` also relates to `dim_region.region_id`.

The committed CSVs are enough to build the model without rerunning the database. The raw CSV and the Excel workbook stay local: `data/raw/` and `data/processed/*.xlsx` are listed in `.gitignore`.
