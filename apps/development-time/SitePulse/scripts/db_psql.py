"""PostgreSQL access for the SitePulse scripts.

SQL is run with `psql` when it is on `PATH`, otherwise through
`docker exec <container> psql` (default container `sitepulse-postgres`).

The provisioning identity (`DB_ADMIN_USER`/`DB_ADMIN_PASS`, falling back to
`DB_USER`/`DB_PASS`) creates databases, applies migrations and asserts stored
rows. When those identities are split, the application under test connects as
`DB_USER`, which is the narrower runtime role.

`ensure_runtime_identity()` closes the local gap where a single development
identity is a superuser or has `BYPASSRLS`: the row-level-security gates cannot
fail closed under such a role, so the gates provision a non-owner runtime role
once and run the database gates split, exactly as CI does.
"""

from __future__ import annotations

import os
import shutil
import subprocess
from pathlib import Path
from typing import Mapping, Optional

ROOT = Path(__file__).resolve().parent.parent
BACKEND = ROOT / "backend"

DEFAULT_RUNTIME_USER = "sitepulse_runtime"
DEFAULT_RUNTIME_PASSWORD = "sitepulse_runtime_local"
TENANT_ROLE = "sitepulse_tenant"


def default_container(env=None) -> str:
    """Database container the tooling talks to: SITEPULSE_PG_CONTAINER, else the dev one."""
    values = os.environ if env is None else env
    return values.get("SITEPULSE_PG_CONTAINER", "sitepulse-postgres")


class SetupError(RuntimeError):
    pass


def load_env_file(path: Path) -> None:
    if not path.is_file():
        return
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        os.environ.setdefault(key.strip(), value.strip().strip('"').strip("'"))


class Psql:
    def __init__(self, container: str):
        if not os.environ.get("DB_PASS"):
            load_env_file(BACKEND / ".env")
        # Provisioning identity: this side creates databases, applies migrations and
        # asserts stored rows, so it runs as the schema owner when CI separates it
        # from the runtime role the backend under test connects with.
        self.user = os.environ.get("DB_ADMIN_USER") or os.environ.get("DB_USER", "sitepulse_user")
        self.password = os.environ.get("DB_ADMIN_PASS") or os.environ.get("DB_PASS", "")
        self.runtime_user = os.environ.get("DB_USER", "sitepulse_user")
        self.split_identity = bool(os.environ.get("DB_ADMIN_USER"))
        self.host = os.environ.get("DB_HOST", "127.0.0.1")
        self.port = os.environ.get("DB_PORT", "5432")
        self.container = container
        if not self.password:
            raise SetupError("DB_PASS must be set")
        self.local = shutil.which("psql") is not None
        if not self.local and shutil.which("docker") is None:
            raise SetupError("Neither psql nor docker is available to reach PostgreSQL")

    def run(self, db: str, sql: str) -> str:
        if self.local:
            argv = ["psql", f"postgresql://{self.user}:{self.password}@{self.host}:{self.port}/{db}", "-v", "ON_ERROR_STOP=1", "-At", "-q"]
        else:
            argv = ["docker", "exec", "-i", self.container, "psql", "-U", self.user, "-d", db, "-v", "ON_ERROR_STOP=1", "-At", "-q"]
        proc = subprocess.run(argv, input=sql, capture_output=True, text=True, timeout=120)
        if proc.returncode != 0:
            raise SetupError(f"psql failed: {proc.stderr.strip()}")
        return proc.stdout.strip()

    def run_status(self, db: str, sql: str) -> int:
        """Run SQL that is expected to be refused; returns psql's exit code (0 = it succeeded)."""
        try:
            self.run(db, sql)
            return 0
        except SetupError:
            return 1


def runtime_identity(env: Optional[Mapping[str, str]] = None) -> dict[str, str]:
    """The environment a database gate needs to run under the split identities."""
    values = os.environ if env is None else env
    return {
        "DB_ADMIN_USER": values.get("DB_USER", "sitepulse_user"),
        "DB_ADMIN_PASS": values.get("DB_PASS", ""),
        "DB_USER": values.get("SITEPULSE_RUNTIME_DB_USER", DEFAULT_RUNTIME_USER),
        "DB_PASS": values.get("SITEPULSE_RUNTIME_DB_PASS", DEFAULT_RUNTIME_PASSWORD),
    }


def owner_identity_blocks_rls(psql: Psql) -> Optional[bool]:
    """True when the current identity is a superuser or `BYPASSRLS`.

    Such a role is never narrowed by a policy, so the isolation gates cannot
    fail closed under it. Returns `None` when the role cannot be read.
    """
    try:
        row = psql.run(
            "postgres",
            "SELECT rolsuper OR rolbypassrls FROM pg_roles WHERE rolname = current_user",
        )
    except SetupError:
        return None
    if not row:
        return None
    return row.splitlines()[0].strip() == "t"


def ensure_runtime_identity(
    container: Optional[str] = None,
    env: Optional[Mapping[str, str]] = None,
) -> Optional[dict[str, str]]:
    """Provision a safe runtime role locally and return the split environment.

    Returns `None` when the identities are already split (CI), when the current
    identity is already safe, or when provisioning is not possible. Callers then
    keep the environment unchanged.
    """
    values = os.environ if env is None else env
    if values.get("DB_ADMIN_USER"):
        return None
    try:
        psql = Psql(container or default_container(values))
    except SetupError:
        return None
    blocked = owner_identity_blocks_rls(psql)
    if blocked is None:
        return None
    if not blocked:
        return None

    split = runtime_identity(values)
    runtime_user = split["DB_USER"]
    if runtime_user == psql.user:
        return None
    if not runtime_user.replace("_", "").isalnum():
        print(f"warning: refusing to provision the runtime role '{runtime_user}'", flush=True)
        return None
    runtime_password = split["DB_PASS"].replace("'", "''")
    try:
        exists = psql.run("postgres", f"SELECT 1 FROM pg_roles WHERE rolname = '{runtime_user}'")
        if not exists:
            psql.run(
                "postgres",
                f"CREATE ROLE {runtime_user} LOGIN PASSWORD '{runtime_password}' "
                "NOSUPERUSER NOBYPASSRLS NOCREATEROLE NOCREATEDB",
            )
        safe = psql.run(
            "postgres",
            f"SELECT NOT (rolsuper OR rolbypassrls) FROM pg_roles WHERE rolname = '{runtime_user}'",
        )
        if safe != "t":
            print(f"warning: '{runtime_user}' is a superuser or has BYPASSRLS; keeping '{psql.user}'", flush=True)
            return None
        tenant = psql.run("postgres", f"SELECT 1 FROM pg_roles WHERE rolname = '{TENANT_ROLE}'")
        if tenant:
            psql.run("postgres", f"GRANT {TENANT_ROLE} TO {runtime_user}")
    except SetupError as err:
        print(f"warning: could not provision the runtime role: {err}", flush=True)
        return None

    print(
        f"note: database gates run as '{runtime_user}' (owner '{psql.user}' provisions), matching CI",
        flush=True,
    )
    return split
