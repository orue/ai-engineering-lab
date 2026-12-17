import json
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import guard  # noqa: E402


class CheckSelect(unittest.TestCase):
    def test_plain_selects_pass(self):
        for sql in ("select 1", "SELECT * FROM analytics.posts;", "with a as (select 1) select * from a",
                    "select 'delete me' as note", "select 1 -- drop table x"):
            guard.check_select(sql)

    def test_writes_and_ddl_are_refused(self):
        for sql in ("insert into t values (1)", "update t set a = 1", "delete from t", "drop table t",
                    "create table t (a int)", "alter table t add b int", "truncate t", "copy t to stdout",
                    "grant all on t to x", "set role postgres", "select pg_sleep(100)",
                    "select * from t; drop table t", "select 1; select 2",
                    "with d as (delete from t returning *) select * from d",
                    "select pg_read_file('/etc/passwd')"):
            with self.assertRaises(guard.QueryRefused, msg=sql):
                guard.check_select(sql)

    def test_empty_or_not_text(self):
        for sql in ("", "   ", None, 5):
            with self.assertRaises(guard.QueryRefused):
                guard.check_select(sql)  # type: ignore[arg-type]

    def test_trailing_semicolon_is_dropped(self):
        self.assertEqual(guard.check_select("select 1;  "), "select 1")


class ClampLimit(unittest.TestCase):
    def test_limits(self):
        self.assertEqual(guard.clamp_limit(None), 100)
        self.assertEqual(guard.clamp_limit(0), 1)
        self.assertEqual(guard.clamp_limit(10**6), guard.MAX_ROWS)
        self.assertEqual(guard.clamp_limit("7"), 7)
        with self.assertRaises(guard.QueryRefused):
            guard.clamp_limit("many")


class Catalog(unittest.TestCase):
    sample = json.dumps({"stacks": [
        {"key": "postgres", "name": "PostgreSQL", "status": "available", "tier": "minimum", "phase": "1-database",
         "summary": "db", "services": [{"port": 5432}, {"port": None}]},
        {"key": "zenml", "name": "ZenML", "status": "planned", "tier": "optional", "phase": "6-mlops",
         "summary": "ml", "services": []},
    ]})

    def test_summary(self):
        out = guard.summarize_catalog(self.sample)
        self.assertEqual([s["key"] for s in out], ["postgres", "zenml"])
        self.assertEqual(out[0]["ports"], [5432])

    def test_filter(self):
        self.assertEqual([s["key"] for s in guard.summarize_catalog(self.sample, ["zenml"])], ["zenml"])


if __name__ == "__main__":
    unittest.main()
