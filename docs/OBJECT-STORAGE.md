# Object storage

Stacks that use S3 read one set of variables in `~/.config/containers/systemd/.env`. The storage behind them is either the lab's Garage or an S3-compatible provider of yours.

| Variable | Meaning |
|---|---|
| `S3_PROVIDER` | `garage` (default) or `external` |
| `S3_ENDPOINT` | `http(s)://host[:port]` as containers reach it, without a bucket or path |
| `S3_REGION` | The region requests are signed for |
| `S3_URL_STYLE` | `path` (`host/bucket/key`) or `vhost` (`bucket.host/key`) |
| `S3_ACCESS_KEY_ID`, `S3_SECRET_ACCESS_KEY` | The key |
| `S3_BUCKET_LAKEHOUSE`, `S3_BUCKET_MLFLOW`, `S3_BUCKET_LANGFUSE` | Bucket names. Set one to nothing (`S3_BUCKET_MLFLOW=`) to skip it; the lakehouse bucket is required |

Write values without quotes: Podman passes quotes on as part of the value.

## Garage (default)

Install the **Object storage** stack. The installers fill in every variable above and write over the endpoint, region, style and keys each time they run.

With several servers, install Garage first, then copy `S3_ACCESS_KEY_ID` and `S3_SECRET_ACCESS_KEY` from its server's `.env` into the `.env` of each server that uses it, and keep the bucket names the same.

## An external provider

1. At the provider, create the buckets (or a key that may create them) and an access key.
2. Set the variables in `.env`:

   ```
   S3_PROVIDER=external
   S3_ENDPOINT=https://s3.eu-central-1.amazonaws.com
   S3_REGION=eu-central-1
   S3_URL_STYLE=vhost
   S3_ACCESS_KEY_ID=...
   S3_SECRET_ACCESS_KEY=...
   S3_BUCKET_LAKEHOUSE=yourname-lakehouse
   S3_BUCKET_MLFLOW=yourname-mlflow
   S3_BUCKET_LANGFUSE=yourname-langfuse
   ```

3. Run `./scripts/install-object-storage.sh`, then the installer of each stack that uses storage (`./scripts/install-jupyter.sh`).

Object storage then counts as a satisfied dependency and Garage is not installed. The installers check the access: they list the buckets, create missing ones, and write and delete a test object in each. A bucket they can't create is listed for you to create. A key that may not list all buckets passes with a warning.

On several servers, set the same variables on every server that uses storage.

### Providers

**None of these has been tested by the lab.** The "external" path hasn't been verified on a real server. The values below follow each provider's usual S3 endpoint form; check the provider's documentation for yours.

| Provider | `S3_ENDPOINT` | `S3_REGION` | `S3_URL_STYLE` |
|---|---|---|---|
| AWS S3 | `https://s3.<region>.amazonaws.com` | the bucket's region | `vhost` |
| Cloudflare R2 | `https://<account id>.r2.cloudflarestorage.com` | `auto` | `path` |
| Backblaze B2 | `https://s3.<region>.backblazeb2.com` | e.g. `us-west-004` | `path` |
| Wasabi | `https://s3.<region>.wasabisys.com` | the bucket's region | `path` |
| DigitalOcean Spaces | `https://<region>.digitaloceanspaces.com` | e.g. `fra1` | `vhost` |
| Hetzner Object Storage | `https://<location>.your-objectstorage.com` | e.g. `fsn1` | `vhost` |
| Akamai (Linode) | `https://<cluster>.linodeobjects.com` | the cluster | `path` |
| Google Cloud Storage | `https://storage.googleapis.com` | `auto` | `path` |

- **Google Cloud Storage** works only through its S3 interoperability API with an HMAC key. Compatibility is partial: verify each stack against it before relying on it.
- **Azure Blob Storage** has no S3 API and is not supported in this version.

### Path or virtual-host style

`vhost` puts the bucket in the host name, so it needs DNS for `<bucket>.<endpoint host>`. AWS recommends it. `path` works with a plain host name and is what Garage here uses. Bucket names with dots break TLS certificates under `vhost`.

### Cost

Providers charge for storage, requests and often **egress**: data leaving their network. Your server is outside it, so every query that scans a remote table downloads data you may pay for. Check the pricing, and set a budget alert.

### Keys

Use a key limited to the lab's buckets (read, write, list, delete), never an account-wide or root key. Every container that reads `.env`, including your notebooks, can see it.

### Switching

- Data is not copied between providers. Copy it yourself first if you need it.
- Switching back to `garage` writes over the external endpoint and key in `.env`. Save them first.
- After any change, run the installers of the stacks that use storage.
- A Garage that was installed stays until you remove it.
- Backups cover Garage's volumes, not an external provider's data.

## In notebooks

JupyterLab has `ailab_storage`, which configures the libraries from these variables:

```python
import ailab_storage as storage

storage.uri("sales/2026.parquet")      # s3://<lakehouse bucket>/sales/2026.parquet
storage.boto3_client()                 # boto3
storage.duckdb_connect()               # DuckDB with an S3 secret
storage.filesystem()                   # fsspec
storage.polars_options()               # Polars: storage_options=
storage.iceberg_catalog()              # PyIceberg, catalog in a SQLite file in ~/work
```

`work/quickstart.ipynb` uses each of them. A server that already had JupyterLab keeps its old notebook: delete or rename it and run `./scripts/install-jupyter.sh` to get the new one.

## Catalog

`STACK_S3_TESTED` records, for each stack that uses S3, what it was run against: `garage` or `garage,external`.
