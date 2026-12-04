import boto3
from moto import mock_aws

from list_pending import handler


def test_usa_las_keys_del_evento():
    assert handler({"keys": ["incoming/a.parquet"]}) == {"keys": ["incoming/a.parquet"]}


@mock_aws
def test_sin_keys_lista_incoming(monkeypatch):
    monkeypatch.setenv("RAW_BUCKET", "raw")
    monkeypatch.setenv("AWS_DEFAULT_REGION", "us-east-1")
    s3 = boto3.client("s3")
    s3.create_bucket(Bucket="raw")
    for key in ("incoming/2024-04.parquet", "incoming/notas.txt", "processed/2024-03.parquet"):
        s3.put_object(Bucket="raw", Key=key, Body=b"x")

    assert handler({}) == {"keys": ["incoming/2024-04.parquet"]}
