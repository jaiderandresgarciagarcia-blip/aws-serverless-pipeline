import os

import boto3


def handler(event, context=None):
    if event.get("keys"):
        return {"keys": event["keys"]}
    resp = boto3.client("s3").list_objects_v2(Bucket=os.environ["RAW_BUCKET"], Prefix="incoming/")
    return {"keys": [o["Key"] for o in resp.get("Contents", []) if o["Key"].endswith(".parquet")]}
