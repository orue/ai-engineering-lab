"""Object storage for notebooks, configured from the S3_* variables in .env.

The same code runs against the lab's Garage and an external S3-compatible
provider (docs/OBJECT-STORAGE.md):

    import ailab_storage as storage

    storage.uri("sales/2026.parquet")   # s3://<lakehouse bucket>/sales/2026.parquet
    storage.boto3_client()              # boto3
    storage.duckdb_connect()            # DuckDB, with an S3 secret
    storage.filesystem()                # fsspec (s3fs)
    storage.polars_options()            # storage_options= for Polars
    storage.iceberg_catalog()           # PyIceberg

The libraries are imported when first used.
"""

import hashlib
import os
from dataclasses import dataclass, field
from urllib.parse import urlsplit


@dataclass(frozen=True)
class Settings:
    provider: str
    endpoint: str
    region: str
    url_style: str  # "path" or "vhost"
    access_key_id: str = field(repr=False)
    secret_access_key: str = field(repr=False)

    @property
    def host(self):
        return urlsplit(self.endpoint).netloc

    @property
    def secure(self):
        return urlsplit(self.endpoint).scheme == "https"


def settings():
    names = ("S3_ENDPOINT", "S3_REGION", "S3_ACCESS_KEY_ID", "S3_SECRET_ACCESS_KEY")
    missing = [n for n in names if not os.environ.get(n)]
    if missing:
        raise RuntimeError(
            f"Object storage isn't configured: {', '.join(missing)} not set. "
            "Run scripts/install-object-storage.sh, then scripts/install-jupyter.sh."
        )
    style = os.environ.get("S3_URL_STYLE") or "path"
    if style not in ("path", "vhost"):
        raise RuntimeError(f"S3_URL_STYLE={style}: use 'path' or 'vhost'.")
    return Settings(
        provider=os.environ.get("S3_PROVIDER") or "garage",
        endpoint=os.environ["S3_ENDPOINT"].rstrip("/"),
        region=os.environ["S3_REGION"],
        url_style=style,
        access_key_id=os.environ["S3_ACCESS_KEY_ID"],
        secret_access_key=os.environ["S3_SECRET_ACCESS_KEY"],
    )


def bucket(name="lakehouse"):
    """The real bucket name behind a lab bucket (S3_BUCKET_<NAME>)."""
    key = f"S3_BUCKET_{name.upper()}"
    value = os.environ.get(key)
    if not value:
        raise RuntimeError(f"{key} isn't set in .env.")
    return value


def uri(path="", name="lakehouse"):
    return f"s3://{bucket(name)}/{path.lstrip('/')}"


def _botocore_options(s):
    return {
        "s3": {"addressing_style": "virtual" if s.url_style == "vhost" else "path"},
        # Several S3-compatible stores reject the checksums boto3 adds by default.
        "request_checksum_calculation": "when_required",
        "response_checksum_validation": "when_required",
    }


def boto3_client():
    import boto3
    from botocore.config import Config

    s = settings()
    return boto3.client(
        "s3",
        endpoint_url=s.endpoint,
        region_name=s.region,
        aws_access_key_id=s.access_key_id,
        aws_secret_access_key=s.secret_access_key,
        config=Config(**_botocore_options(s)),
    )


def filesystem():
    """An fsspec filesystem for s3:// paths."""
    import s3fs

    s = settings()
    return s3fs.S3FileSystem(
        key=s.access_key_id,
        secret=s.secret_access_key,
        client_kwargs={"endpoint_url": s.endpoint, "region_name": s.region},
        config_kwargs=_botocore_options(s),
    )


def duckdb_connect(database=":memory:"):
    """A DuckDB connection that reads and writes s3:// paths."""
    import duckdb

    s = settings()

    def quote(value):
        return "'" + value.replace("'", "''") + "'"

    con = duckdb.connect(database)
    con.execute("INSTALL httpfs; LOAD httpfs;")
    con.execute(
        "CREATE OR REPLACE SECRET ailab_s3 ("
        "TYPE s3, "
        f"KEY_ID {quote(s.access_key_id)}, "
        f"SECRET {quote(s.secret_access_key)}, "
        f"REGION {quote(s.region)}, "
        f"ENDPOINT {quote(s.host)}, "
        f"URL_STYLE {quote(s.url_style)}, "
        f"USE_SSL {'true' if s.secure else 'false'})"
    )
    return con


def polars_options(name="lakehouse"):
    """storage_options for Polars. With virtual-host style they are per bucket."""
    s = settings()
    endpoint = s.endpoint
    if s.url_style == "vhost":
        scheme = urlsplit(s.endpoint).scheme
        endpoint = f"{scheme}://{bucket(name)}.{s.host}"
    return {
        "aws_endpoint_url": endpoint,
        "aws_region": s.region,
        "aws_access_key_id": s.access_key_id,
        "aws_secret_access_key": s.secret_access_key,
        "aws_virtual_hosted_style_request": "true" if s.url_style == "vhost" else "false",
        "aws_allow_http": "false" if s.secure else "true",
    }


def iceberg_properties():
    """PyIceberg's FileIO properties, for any catalog."""
    s = settings()
    return {
        "s3.endpoint": s.endpoint,
        "s3.region": s.region,
        "s3.access-key-id": s.access_key_id,
        "s3.secret-access-key": s.secret_access_key,
        "s3.force-virtual-addressing": "true" if s.url_style == "vhost" else "false",
    }


def iceberg_catalog(name="lab", database=None):
    """A catalog kept in a SQLite file, with its tables in the lakehouse bucket.

    Each storage has its own file: the catalog records where tables are, so one
    kept for another provider or bucket would point at objects that aren't there.
    """
    from pyiceberg.catalog.sql import SqlCatalog

    if database is None:
        where = f"{settings().endpoint}/{bucket()}".encode()
        database = os.path.expanduser(
            f"~/work/iceberg-{hashlib.sha256(where).hexdigest()[:8]}.db"
        )
    return SqlCatalog(
        name,
        uri=f"sqlite:///{database}",
        warehouse=uri("iceberg"),
        **iceberg_properties(),
    )
