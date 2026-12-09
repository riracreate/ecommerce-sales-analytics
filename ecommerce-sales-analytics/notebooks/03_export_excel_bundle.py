from pathlib import Path
import pandas as pd
from openpyxl.utils import get_column_letter
from openpyxl.worksheet.table import Table, TableStyleInfo

BASE_DIR = Path(__file__).resolve().parent.parent
PROCESSED_DIR = BASE_DIR / "data" / "processed"
OUTPUT_FILE = PROCESSED_DIR / "ecommerce_star_schema.xlsx"

TABLES = [
    "fact_orders",
    "dim_customer_enriched",
    "dim_product_enriched",
    "dim_region",
    "dim_date",
]

with pd.ExcelWriter(OUTPUT_FILE, engine="openpyxl") as writer:
    for name in TABLES:
        df = pd.read_csv(PROCESSED_DIR / f"{name}.csv")
        for col in df.columns:
            if "date" in col:
                df[col] = pd.to_datetime(df[col], errors="coerce").dt.date
        df.to_excel(writer, sheet_name=name, index=False)
        ws = writer.sheets[name]
        end_col = get_column_letter(df.shape[1])
        end_row = len(df) + 1
        table = Table(displayName=name, ref=f"A1:{end_col}{end_row}")
        table.tableStyleInfo = TableStyleInfo(
            name="TableStyleMedium2",
            showFirstColumn=False,
            showLastColumn=False,
            showRowStripes=True,
            showColumnStripes=False,
        )
        ws.add_table(table)

print(f"Saved {OUTPUT_FILE} with {len(TABLES)} formatted Excel tables.")