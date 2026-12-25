"""scripts/db_psql.py: the local runtime-role split that mirrors CI.

The row-level-security gates cannot fail closed under a superuser or a
`BYPASSRLS` role, so a development machine that connects as the schema owner
would pass them for the wrong reason. These tests pin the provisioning decision
without touching PostgreSQL.
"""
import importlib.util
import os
import sys
import unittest
from pathlib import Path
from unittest import mock

SCRIPTS = Path(__file__).resolve().parents[2] / "scripts"


def _load(name: str):
    if str(SCRIPTS) not in sys.path:
        sys.path.insert(0, str(SCRIPTS))
    spec = importlib.util.spec_from_file_location(name, SCRIPTS / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


db_psql = _load("db_psql")


class FakePsql:
    """Records SQL and replays canned single-row answers."""

    instances = []

    def __init__(self, container: str):
        self.container = container
        self.user = "sitepulse_user"
        self.calls = []
        self.answers = []
        FakePsql.instances.append(self)

    def run(self, db: str, sql: str) -> str:
        self.calls.append(sql)
        return self.answers.pop(0) if self.answers else ""


BASE_ENV = {
    "DB_USER": "sitepulse_user",
    "DB_PASS": "owner-secret",
    "DB_HOST": "127.0.0.1",
}


class EnsureRuntimeIdentityTests(unittest.TestCase):
    def setUp(self):
        FakePsql.instances = []

    def env(self, **extra):
        return {**BASE_ENV, **extra}

    def test_split_identities_are_left_alone(self):
        env = self.env(DB_ADMIN_USER="owner", DB_ADMIN_PASS="owner-secret")
        with mock.patch.object(db_psql, "Psql", FakePsql):
            self.assertIsNone(db_psql.ensure_runtime_identity(env=env))
        self.assertEqual(FakePsql.instances, [], "CI's split must not be re-provisioned")

    def test_already_safe_identity_needs_no_provisioning(self):
        env = self.env()
        with mock.patch.object(db_psql, "Psql", self._fake_with(["f"])):
            self.assertIsNone(db_psql.ensure_runtime_identity(env=env))
        self.assertEqual(len(FakePsql.instances[-1].calls), 1)

    def test_owner_identity_provisions_and_returns_the_split(self):
        env = self.env()
        # blocked?, role exists?, create, still safe?, tenant role exists?, grant
        with mock.patch.object(db_psql, "Psql", self._fake_with(["t", "", "", "t", "1", ""])):
            split = db_psql.ensure_runtime_identity(env=env)
        self.assertEqual(
            split,
            {
                "DB_ADMIN_USER": "sitepulse_user",
                "DB_ADMIN_PASS": "owner-secret",
                "DB_USER": "sitepulse_runtime",
                "DB_PASS": "sitepulse_runtime_local",
            },
        )
        sql = FakePsql.instances[-1].calls
        self.assertTrue(any(call.startswith("CREATE ROLE sitepulse_runtime") for call in sql))
        self.assertIn("GRANT sitepulse_tenant TO sitepulse_runtime", sql)

    def test_an_existing_unsafe_runtime_role_is_refused(self):
        env = self.env()
        with mock.patch.object(db_psql, "Psql", self._fake_with(["t", "1", "f"])):
            self.assertIsNone(db_psql.ensure_runtime_identity(env=env))
        self.assertFalse(any("CREATE ROLE" in call for call in FakePsql.instances[-1].calls))

    def test_unreadable_role_attributes_are_not_guessed(self):
        env = self.env()
        with mock.patch.object(db_psql, "Psql", self._fake_with([""])):
            self.assertIsNone(db_psql.ensure_runtime_identity(env=env))

    def test_a_connection_without_psql_or_docker_is_skipped(self):
        env = self.env()
        with mock.patch.object(db_psql, "Psql", side_effect=db_psql.SetupError("no psql")):
            self.assertIsNone(db_psql.ensure_runtime_identity(env=env))

    def test_the_role_is_provisioned_in_the_selected_container(self):
        env = self.env(SITEPULSE_PG_CONTAINER="sitepulse-test-pg")
        with mock.patch.object(db_psql, "Psql", self._fake_with(["f"])):
            db_psql.ensure_runtime_identity(env=env)
        self.assertEqual(FakePsql.instances[-1].container, "sitepulse-test-pg")

    def _fake_with(self, answers):
        owner = self

        class Sequenced(FakePsql):
            def __init__(self, container):
                super().__init__(container)
                self.answers = list(answers)
                owner.last = self

        return Sequenced


class SplitIdentityGateTests(unittest.TestCase):
    def setUp(self):
        self.run_tests = _load("run_tests")
        self.run_tests._split_resolved = False
        self.run_tests._split_env = None

    def tearDown(self):
        self.run_tests._split_resolved = False
        self.run_tests._split_env = None

    def test_non_split_gates_keep_the_environment(self):
        with mock.patch.object(self.run_tests, "ensure_runtime_identity") as ensure:
            with self.run_tests.split_identity_gate("gui-e2e"):
                pass
        ensure.assert_not_called()

    def test_split_gates_apply_and_restore_the_environment(self):
        split = {"DB_USER": "sitepulse_runtime", "DB_PASS": "runtime", "DB_ADMIN_USER": "owner", "DB_ADMIN_PASS": "secret"}
        fake_environ = {"DB_USER": "sitepulse_user", "DB_PASS": "owner-secret"}
        with mock.patch.object(os, "environ", fake_environ):
            with mock.patch.object(self.run_tests, "ensure_runtime_identity", return_value=split):
                with self.run_tests.split_identity_gate("rust-db-test"):
                    self.assertEqual(os.environ["DB_USER"], "sitepulse_runtime")
                    self.assertEqual(os.environ["DB_ADMIN_USER"], "owner")
            self.assertEqual(fake_environ["DB_USER"], "sitepulse_user")
            self.assertNotIn("DB_ADMIN_USER", fake_environ)

    def test_the_split_is_resolved_once_per_run(self):
        with mock.patch.object(self.run_tests, "ensure_runtime_identity", return_value=None) as ensure:
            with self.run_tests.split_identity_gate("rust-db-test"):
                pass
            with self.run_tests.split_identity_gate("api-system"):
                pass
        self.assertEqual(ensure.call_count, 1)


if __name__ == "__main__":
    unittest.main()
