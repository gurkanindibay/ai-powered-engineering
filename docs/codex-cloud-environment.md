# Codex cloud environment

The setup script prepares the SitePulse Rust and Flutter development tools in a
Codex cloud workspace. It expects this repository at
`/workspace/ai-powered-engineering`, Docker with Compose, Python 3, Git and curl.
It installs Rust under `/workspace/.sitepulse-tools`, checks out Flutter 3.47.5,
and generates development-only database and JWT credentials in the ignored
`backend/.env` file when one does not already exist. Do not commit that file.

Run the setup with `sh scripts/codex_cloud_setup.sh`. The script needs access to
GitHub, the Rust package registry, pub.dev and `storage.googleapis.com`. The
project's current lockfile cannot be resolved in strict mode with Flutter
3.47.5. The script resolves dependencies and restores the tracked lockfile and
generated Windows files afterward. This leaves the local package configuration
using the resolved versions until dependencies are refreshed.

For a new shell, set `CARGO_HOME=/workspace/.sitepulse-tools/cargo` and
`RUSTUP_HOME=/workspace/.sitepulse-tools/rustup`, and add `$CARGO_HOME/bin` and
`/workspace/.sitepulse-tools/flutter/bin` to `PATH`. Start PostgreSQL from
`apps/development-time/SitePulse/backend` with `docker compose up -d postgres`.
Check it with `docker compose exec -T postgres pg_isready -U sitepulse_user -d sitepulse`.
Run Flutter tests from the `flutter` directory with `flutter test --no-pub`.

Codex cloud environment settings and snapshots are managed by Codex. Adding
this script to the repository does not publish or change those settings.
