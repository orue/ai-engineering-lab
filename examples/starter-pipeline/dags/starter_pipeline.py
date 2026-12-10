"""Starter pipeline: dlt loads a small public dataset into PostgreSQL, dbt (through
Cosmos) turns it into a clean table and tests it, then the rows are embedded
through LiteLLM into pgvector.

Deploy with examples/starter-pipeline/deploy.sh, then trigger "starter_pipeline"
in the Airflow UI. Connections come from the environment the lab sets up
(pipelines.env): LAB_PG_* for the "lab" database, LAB_OPENAI_* for LiteLLM.
"""

from __future__ import annotations

import os
import pathlib

import pendulum
from airflow.sdk import dag, task
from cosmos import DbtTaskGroup, ExecutionConfig, ProfileConfig, ProjectConfig

DBT_DIR = pathlib.Path(__file__).parent / "starter_dbt"
SOURCE_URL = "https://jsonplaceholder.typicode.com/posts"
EMBED_MODEL = os.environ.get("LAB_EMBED_MODEL", "embed")
EMBED_DIM = 768  # nomic-embed-text


def _conninfo() -> str:
    e = os.environ
    return (
        f"host={e['LAB_PG_HOST']} port={e['LAB_PG_PORT']} dbname={e['LAB_PG_DATABASE']} "
        f"user={e['LAB_PG_USER']} password={e['LAB_PG_PASSWORD']}"
    )


@dag(
    dag_id="starter_pipeline",
    schedule=None,
    start_date=pendulum.datetime(2026, 1, 1, tz="UTC"),
    catchup=False,
    tags=["ai-lab", "starter"],
)
def starter_pipeline():
    @task
    def ingest() -> int:
        """Load the posts into raw.posts with dlt (replaced on every run)."""
        import dlt
        import requests

        e = os.environ
        url = (
            f"postgresql://{e['LAB_PG_USER']}:{e['LAB_PG_PASSWORD']}"
            f"@{e['LAB_PG_HOST']}:{e['LAB_PG_PORT']}/{e['LAB_PG_DATABASE']}"
        )

        @dlt.resource(name="posts", write_disposition="replace", primary_key="id")
        def posts():
            response = requests.get(SOURCE_URL, timeout=30)
            response.raise_for_status()
            yield from response.json()

        pipeline = dlt.pipeline(
            pipeline_name="starter",
            destination=dlt.destinations.postgres(credentials=url),
            dataset_name="raw",
        )
        pipeline.run(posts())
        return len(requests.get(SOURCE_URL, timeout=30).json())

    transform = DbtTaskGroup(
        group_id="dbt",
        project_config=ProjectConfig(DBT_DIR),
        profile_config=ProfileConfig(
            profile_name="lab",
            target_name="lab",
            profiles_yml_filepath=DBT_DIR / "profiles.yml",
        ),
        execution_config=ExecutionConfig(dbt_executable_path="dbt"),
    )

    @task
    def embed() -> int:
        """Embed the posts not embedded yet, through LiteLLM, into pgvector."""
        import psycopg2
        from openai import OpenAI

        client = OpenAI(
            base_url=os.environ["LAB_OPENAI_BASE_URL"],
            api_key=os.environ["LAB_OPENAI_API_KEY"],
        )
        done = 0
        with psycopg2.connect(_conninfo()) as conn, conn.cursor() as cur:
            cur.execute("CREATE EXTENSION IF NOT EXISTS vector")
            cur.execute(
                f"CREATE TABLE IF NOT EXISTS analytics.post_embeddings "
                f"(post_id int PRIMARY KEY, embedding vector({EMBED_DIM}))"
            )
            cur.execute(
                "SELECT p.post_id, p.title || '. ' || p.body FROM analytics.posts p "
                "LEFT JOIN analytics.post_embeddings e USING (post_id) WHERE e.post_id IS NULL"
            )
            rows = cur.fetchall()
            for start in range(0, len(rows), 20):
                batch = rows[start : start + 20]
                result = client.embeddings.create(model=EMBED_MODEL, input=[text for _, text in batch])
                for (post_id, _), item in zip(batch, result.data):
                    cur.execute(
                        "INSERT INTO analytics.post_embeddings (post_id, embedding) VALUES (%s, %s::vector) "
                        "ON CONFLICT (post_id) DO UPDATE SET embedding = EXCLUDED.embedding",
                        (post_id, "[" + ",".join(str(x) for x in item.embedding) + "]"),
                    )
                    done += 1
        return done

    ingest() >> transform >> embed()


starter_pipeline()
