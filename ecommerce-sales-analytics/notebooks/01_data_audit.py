import pandas as pd

df = pd.read_csv("data/raw/ecommerce_sales_34500.csv")

print("Shape:", df.shape)
print("\nExact duplicate rows:", df.duplicated().sum())
print("Unique order_ids:", df["order_id"].nunique())
print("Unique customer_ids:", df["customer_id"].nunique())
print("Unique product_ids:", df["product_id"].nunique())

print("\nMissing values:")
missing = df.isnull().sum()
print(missing[missing > 0] if missing.any() else "None")

df["calc_net_sales"] = df["price"] * df["quantity"] * (1 - df["discount"])
df["diff_without_ship"] = (df["total_amount"] - df["calc_net_sales"]).abs()
df["diff_with_ship"] = (df["total_amount"] - (df["calc_net_sales"] + df["shipping_cost"])).abs()

print("\nFormula checks (max absolute difference):")
print("total_amount vs price*qty*(1-discount):", round(df["diff_without_ship"].max(), 4))
print("total_amount vs net_sales + shipping:", round(df["diff_with_ship"].max(), 4))

print("\nFinancial & numeric summary:")
cols = ["price", "discount", "quantity", "shipping_cost", "total_amount", "profit_margin", "delivery_time_days"]
print(df[cols].describe().T[["min", "mean", "50%", "max"]].round(2))

print("\nReturned value counts & mean total_amount / profit_margin:")
print(df.groupby("returned")[["total_amount", "profit_margin"]].agg(["count", "mean"]).round(2))

print("\nDimension consistency checks (IDs with >1 attribute value):")
print("customer_id -> multiple ages:", (df.groupby("customer_id")["customer_age"].nunique() > 1).sum())
print("customer_id -> multiple genders:", (df.groupby("customer_id")["customer_gender"].nunique() > 1).sum())
print("customer_id -> multiple regions:", (df.groupby("customer_id")["region"].nunique() > 1).sum())
print("product_id -> multiple categories:", (df.groupby("product_id")["category"].nunique() > 1).sum())

print("\nCategorical distinct values:")
for col in ["category", "payment_method", "region", "customer_gender", "returned"]:
    print(f"{col}: {sorted(df[col].dropna().unique().tolist())}")