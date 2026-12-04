import re
import sys

import pandas as pd

COLUMNS = [
    "VendorID", "tpep_pickup_datetime", "tpep_dropoff_datetime", "passenger_count",
    "trip_distance", "PULocationID", "DOLocationID", "payment_type",
    "fare_amount", "tip_amount", "total_amount",
]


def clean(df: pd.DataFrame, month: str) -> pd.DataFrame:
    missing = set(COLUMNS) - set(df.columns)
    if missing:
        raise ValueError(f"Faltan columnas: {sorted(missing)}")
    df = df[COLUMNS].rename(columns=str.lower)
    start = pd.Timestamp(f"{month}-01")
    df = df[(df.tpep_pickup_datetime >= start) & (df.tpep_pickup_datetime < start + pd.offsets.MonthBegin())]
    return df[df.total_amount >= 0].drop_duplicates()


if __name__ == "__main__":
    import awswrangler as wr
    from awsglue.utils import getResolvedOptions

    args = getResolvedOptions(sys.argv, ["key", "raw_bucket", "lake_bucket"])
    month = re.search(r"\d{4}-\d{2}", args["key"]).group()
    df = clean(wr.s3.read_parquet(f"s3://{args['raw_bucket']}/{args['key']}"), month)
    wr.s3.to_parquet(df, f"s3://{args['lake_bucket']}/curated/current/", dataset=True, mode="overwrite")
    print(f"{len(df)} filas curadas de {args['key']}")
