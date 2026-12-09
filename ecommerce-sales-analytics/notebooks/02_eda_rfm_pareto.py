import os
from pathlib import Path
import numpy as np
import pandas as pd
import matplotlib.pyplot as plt
import seaborn as sns
from sqlalchemy import create_engine

sns.set_theme(style="whitegrid", context="notebook")

BASE_DIR = Path(__file__).resolve().parent.parent
PROCESSED_DIR = BASE_DIR / "data" / "processed"
IMAGES_DIR = BASE_DIR / "images"
PROCESSED_DIR.mkdir(parents=True, exist_ok=True)
IMAGES_DIR.mkdir(parents=True, exist_ok=True)

DATABASE_URL = os.getenv(
    "DATABASE_URL",
    "postgresql+psycopg2://localhost:5432/ecommerce_analytics",
)
engine = create_engine(DATABASE_URL)

fact_orders = pd.read_sql("SELECT * FROM fact_orders", engine)
dim_customer = pd.read_sql("SELECT * FROM dim_customer", engine)
dim_product = pd.read_sql("SELECT * FROM dim_product", engine)
dim_region = pd.read_sql("SELECT * FROM dim_region", engine)
dim_date = pd.read_sql("SELECT * FROM dim_date", engine)
sql_kpis = pd.read_sql("SELECT * FROM vw_executive_kpis", engine).iloc[0]

fact_orders["order_date"] = pd.to_datetime(fact_orders["order_date"])
dim_date["date_key"] = pd.to_datetime(dim_date["date_key"])

completed = fact_orders[~fact_orders["is_returned"]].copy()

py_net_revenue = round(fact_orders["net_revenue"].sum(), 2)
py_net_profit = round(fact_orders["net_profit"].sum(), 2)
py_margin_pct = round(py_net_profit / py_net_revenue * 100, 2)
py_aov = round(completed["net_revenue"].mean(), 2)
py_return_rate = round(fact_orders["is_returned"].mean() * 100, 2)

reconciliation = pd.DataFrame(
    {
        "metric": [
            "Net Revenue",
            "Net Profit",
            "Net Profit Margin %",
            "AOV",
            "Return Rate %",
        ],
        "sql_value": [
            float(sql_kpis["net_revenue"]),
            float(sql_kpis["net_profit"]),
            float(sql_kpis["net_profit_margin_pct"]),
            float(sql_kpis["aov"]),
            float(sql_kpis["return_rate_pct"]),
        ],
        "python_value": [
            py_net_revenue,
            py_net_profit,
            py_margin_pct,
            py_aov,
            py_return_rate,
        ],
    }
)
reconciliation["diff"] = (reconciliation["sql_value"] - reconciliation["python_value"]).round(2)

print("=== SQL vs Python KPI Reconciliation ===")
print(reconciliation.to_string(index=False))

snapshot_date = fact_orders["order_date"].max() + pd.Timedelta(days=1)

rfm = (
    completed.groupby("customer_id", as_index=False)
    .agg(
        last_order_date=("order_date", "max"),
        frequency=("order_id", "count"),
        monetary=("net_revenue", "sum"),
    )
)
rfm["recency_days"] = (snapshot_date - rfm["last_order_date"]).dt.days
rfm["monetary"] = rfm["monetary"].round(2)

rfm["r_score"] = pd.qcut(
    rfm["recency_days"].rank(method="first"),
    q=5,
    labels=[5, 4, 3, 2, 1],
).astype(int)
rfm["f_score"] = pd.qcut(
    rfm["frequency"].rank(method="first"),
    q=5,
    labels=[1, 2, 3, 4, 5],
).astype(int)
rfm["m_score"] = pd.qcut(
    rfm["monetary"].rank(method="first"),
    q=5,
    labels=[1, 2, 3, 4, 5],
).astype(int)

rfm["rfm_code"] = (
    rfm["r_score"].astype(str)
    + rfm["f_score"].astype(str)
    + rfm["m_score"].astype(str)
)

def assign_rfm_segment(row):
    r, f, m = row["r_score"], row["f_score"], row["m_score"]
    if r >= 4 and f >= 4 and m >= 4:
        return "Champions"
    if r >= 3 and f >= 4:
        return "Loyal Customers"
    if r >= 4 and 2 <= f <= 3:
        return "Potential Loyalists"
    if r == 5 and f == 1:
        return "New Customers"
    if r <= 2 and f >= 4:
        return "At Risk"
    if r <= 2 and 2 <= f <= 3:
        return "About to Sleep"
    if r <= 2 and f == 1:
        return "Hibernating"
    return "Need Attention"

rfm["rfm_segment"] = rfm.apply(assign_rfm_segment, axis=1)

rfm_summary = (
    rfm.groupby("rfm_segment", as_index=False)
    .agg(
        customers=("customer_id", "count"),
        avg_recency=("recency_days", "mean"),
        avg_frequency=("frequency", "mean"),
        total_revenue=("monetary", "sum"),
        avg_spend=("monetary", "mean"),
    )
    .sort_values("total_revenue", ascending=False)
)
rfm_summary["revenue_share_pct"] = (
    rfm_summary["total_revenue"] / rfm_summary["total_revenue"].sum() * 100
).round(2)

print("\n=== RFM Segment Summary ===")
print(rfm_summary.round(2).to_string(index=False))

def build_pareto(df, entity_col, value_col="net_revenue"):
    agg = (
        df.groupby(entity_col, as_index=False)[value_col]
        .sum()
        .sort_values([value_col, entity_col], ascending=[False, True])
        .reset_index(drop=True)
    )
    total_val = agg[value_col].sum()
    agg["entity_rank"] = np.arange(1, len(agg) + 1)
    agg["cum_entity_pct"] = agg["entity_rank"] / len(agg) * 100
    agg["cum_value_pct"] = agg[value_col].cumsum() / total_val * 100
    agg["pareto_tier"] = np.where(
        agg["cum_value_pct"] <= 80,
        "Top 80% (A)",
        np.where(agg["cum_value_pct"] <= 95, "Next 15% (B)", "Bottom 5% (C)"),
    )
    top_20_idx = max(int(np.ceil(len(agg) * 0.20)) - 1, 0)
    top_20_share = round(float(agg.loc[top_20_idx, "cum_value_pct"]), 2)
    return agg, top_20_share

product_pareto, top_20_prod_share = build_pareto(fact_orders, "product_id")
customer_pareto, top_20_cust_share = build_pareto(fact_orders, "customer_id")

print("\n=== Pareto Findings ===")
print(f"Top 20% of products drive {top_20_prod_share}% of net revenue.")
print(f"Top 20% of customers drive {top_20_cust_share}% of net revenue.")

monthly = (
    fact_orders.merge(dim_date[["date_key", "year_month"]], left_on="order_date", right_on="date_key")
    .groupby("year_month", as_index=False)
    .agg(net_revenue=("net_revenue", "sum"), net_profit=("net_profit", "sum"))
    .sort_values("year_month")
)
monthly["profit_margin_pct"] = monthly["net_profit"] / monthly["net_revenue"] * 100

fig, ax1 = plt.subplots(figsize=(12, 5))
ax1.plot(monthly["year_month"], monthly["net_revenue"], marker="o", color="#1f4e79", linewidth=2.2, label="Net Revenue")
ax1.set_ylabel("Net Revenue", color="#1f4e79", fontweight="bold")
ax1.tick_params(axis="x", rotation=45)
ax2 = ax1.twinx()
ax2.plot(monthly["year_month"], monthly["profit_margin_pct"], marker="s", linestyle="--", color="#d95f02", linewidth=1.8, label="Profit Margin %")
ax2.set_ylabel("Profit Margin (%)", color="#d95f02", fontweight="bold")
ax2.grid(False)
plt.title("Monthly Net Revenue & Profit Margin Trend", fontsize=13, fontweight="bold")
fig.tight_layout()
plt.savefig(IMAGES_DIR / "01_monthly_revenue_profit.png", dpi=200)
plt.close()

discount_bins = [-0.001, 0.0, 0.10, 0.20, 1.0]
discount_labels = ["0% (No Discount)", "1% - 10%", "11% - 20%", "21%+"]
fact_orders["discount_band"] = pd.cut(fact_orders["discount_rate"], bins=discount_bins, labels=discount_labels)
discount_df = (
    fact_orders.groupby("discount_band", observed=False, as_index=False)
    .agg(
        net_revenue=("net_revenue", "sum"),
        net_profit=("net_profit", "sum"),
        return_rate_pct=("is_returned", lambda s: s.mean() * 100),
    )
)
discount_df["profit_margin_pct"] = discount_df["net_profit"] / discount_df["net_revenue"] * 100

fig, ax1 = plt.subplots(figsize=(9, 5))
sns.barplot(data=discount_df, x="discount_band", y="profit_margin_pct", color="#2b8cbe", ax=ax1)
ax1.set_xlabel("Discount Band")
ax1.set_ylabel("Profit Margin (%)", color="#2b8cbe", fontweight="bold")
ax2 = ax1.twinx()
ax2.plot(discount_df["discount_band"].astype(str), discount_df["return_rate_pct"], color="#e34a33", marker="o", linewidth=2.2)
ax2.set_ylabel("Return Rate (%)", color="#e34a33", fontweight="bold")
ax2.grid(False)
plt.title("Discount Impact on Profit Margin & Return Rate", fontsize=13, fontweight="bold")
fig.tight_layout()
plt.savefig(IMAGES_DIR / "02_discount_margin_impact.png", dpi=200)
plt.close()

fig, axes = plt.subplots(1, 2, figsize=(13, 5))
sns.barplot(data=rfm_summary, y="rfm_segment", x="total_revenue", color="#1b9e77", ax=axes[0])
axes[0].set_title("Net Revenue by RFM Segment", fontweight="bold")
axes[0].set_xlabel("Net Revenue")
axes[0].set_ylabel("")
sns.barplot(data=rfm_summary, y="rfm_segment", x="customers", color="#7570b3", ax=axes[1])
axes[1].set_title("Customer Count by RFM Segment", fontweight="bold")
axes[1].set_xlabel("Customers")
axes[1].set_ylabel("")
fig.tight_layout()
plt.savefig(IMAGES_DIR / "03_rfm_segments.png", dpi=200)
plt.close()

fig, axes = plt.subplots(1, 2, figsize=(13, 5))
for ax, p_df, share, title in [
    (axes[0], product_pareto, top_20_prod_share, "Product Revenue Pareto"),
    (axes[1], customer_pareto, top_20_cust_share, "Customer Revenue Pareto"),
]:
    ax.plot(p_df["cum_entity_pct"], p_df["cum_value_pct"], color="#1f4e79", linewidth=2.4)
    ax.plot([0, 100], [0, 100], linestyle=":", color="gray", linewidth=1.2)
    ax.axvline(20, color="#d95f02", linestyle="--", linewidth=1.3)
    ax.axhline(share, color="#d95f02", linestyle="--", linewidth=1.3)
    ax.scatter([20], [share], color="#d95f02", zorder=5)
    ax.annotate(f"Top 20% = {share}%", xy=(20, share), xytext=(28, max(share - 12, 10)), fontweight="bold", color="#d95f02")
    ax.set_title(title, fontweight="bold")
    ax.set_xlabel("Cumulative % of Entities")
    ax.set_ylabel("Cumulative % of Net Revenue")
fig.tight_layout()
plt.savefig(IMAGES_DIR / "04_pareto_products_customers.png", dpi=200)
plt.close()

dim_customer_enriched = (
    dim_customer.merge(
        rfm[["customer_id", "recency_days", "frequency", "monetary", "r_score", "f_score", "m_score", "rfm_code", "rfm_segment"]],
        on="customer_id",
        how="left",
    )
    .merge(
        customer_pareto[["customer_id", "entity_rank", "cum_value_pct", "pareto_tier"]].rename(
            columns={"entity_rank": "revenue_rank", "cum_value_pct": "cum_revenue_pct"}
        ),
        on="customer_id",
        how="left",
    )
)
dim_customer_enriched["rfm_segment"] = dim_customer_enriched["rfm_segment"].fillna("Returned Only")
dim_customer_enriched["pareto_tier"] = dim_customer_enriched["pareto_tier"].fillna("No Net Revenue")

dim_product_enriched = dim_product.merge(
    product_pareto[["product_id", "entity_rank", "cum_value_pct", "pareto_tier"]].rename(
        columns={"entity_rank": "revenue_rank", "cum_value_pct": "cum_revenue_pct"}
    ),
    on="product_id",
    how="left",
)

fact_orders.drop(columns=["discount_band"]).to_csv(PROCESSED_DIR / "fact_orders.csv", index=False)
dim_customer_enriched.to_csv(PROCESSED_DIR / "dim_customer_enriched.csv", index=False)
dim_product_enriched.to_csv(PROCESSED_DIR / "dim_product_enriched.csv", index=False)
dim_region.to_csv(PROCESSED_DIR / "dim_region.csv", index=False)
dim_date.to_csv(PROCESSED_DIR / "dim_date.csv", index=False)

print("\nExported 5 Power BI tables to data/processed/ and 4 charts to images/.")