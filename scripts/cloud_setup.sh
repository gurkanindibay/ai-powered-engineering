#!/bin/bash
# Installs the tools and dependencies Claude cloud sessions need on top of the base image.
# Run as root: bash scripts/cloud_setup.sh
# Bash, not Python: the cloud "Setup script" setting that mirrors these steps runs a shell script.
# The cloud environment's "Setup script" setting holds a copy of these steps; change both together.
set -euo pipefail

# Flutter (same version as sitepulse-ci.yml)
if [ ! -x /opt/flutter/bin/flutter ]; then
  curl -fsSL --retry 4 -o /tmp/flutter.tar.xz \
    https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_3.47.5-stable.tar.xz
  tar -xJf /tmp/flutter.tar.xz -C /opt
  rm /tmp/flutter.tar.xz
  git config --system --add safe.directory /opt/flutter
fi
ln -sf /opt/flutter/bin/flutter /opt/flutter/bin/dart /usr/local/bin/
# The E2E suite and PM workbench look for Flutter in ~/flutter.
[ -e "$HOME/flutter" ] || ln -s /opt/flutter "$HOME/flutter"
flutter --disable-analytics
flutter precache --web

# graphify knowledge graph CLI
command -v graphify >/dev/null || UV_TOOL_BIN_DIR=/usr/local/bin uv tool install graphifyy

# Rust test runner (same version as sitepulse-ci.yml)
if ! command -v cargo-nextest >/dev/null; then
  curl -fsSL --retry 4 -o /tmp/nextest.tar.gz \
    https://github.com/nextest-rs/nextest/releases/download/cargo-nextest-0.9.152/cargo-nextest-0.9.152-x86_64-unknown-linux-gnu.tar.gz
  tar -xzf /tmp/nextest.tar.gz -C /usr/local/bin
  rm /tmp/nextest.tar.gz
fi

# Project dependencies
APP="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/apps/development-time/SitePulse"
if [ -d "$APP" ]; then
  python3 -m pip install -q -r "$APP/e2e/requirements.txt"
  (cd "$APP/flutter" && flutter pub get && git checkout -q -- pubspec.lock windows)
  (cd "$APP/backend" && cargo fetch --locked)
fi
