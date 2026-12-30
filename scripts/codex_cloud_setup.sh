#!/bin/sh
set -eu
export CARGO_HOME=/workspace/.sitepulse-tools/cargo RUSTUP_HOME=/workspace/.sitepulse-tools/rustup
if [ ! -x "$CARGO_HOME/bin/rustup" ]; then
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs -o /tmp/sitepulse-rustup.sh
  sh /tmp/sitepulse-rustup.sh -y --no-modify-path --profile minimal --component rustfmt --component clippy
fi
if [ ! -d /workspace/.sitepulse-tools/flutter/.git ]; then
  git clone --depth 1 --branch 3.47.5 https://github.com/flutter/flutter.git /workspace/.sitepulse-tools/flutter
fi
cd /workspace/ai-powered-engineering/apps/development-time/SitePulse/backend
if [ ! -e .env ]; then
  python3 -c 'import secrets,pathlib; p=pathlib.Path(".env"); p.write_text("DB_PASS="+secrets.token_hex(24)+"\nSITEPULSE_JWT_SECRET="+secrets.token_hex(32)+"\n"); p.chmod(0o600)'
fi
"$CARGO_HOME/bin/cargo" fetch --locked
cd ../flutter
tmpdir=$(mktemp -d)
cp pubspec.lock "$tmpdir/pubspec.lock"
cp windows/flutter/generated_plugin_registrant.cc "$tmpdir/generated_plugin_registrant.cc"
cp windows/flutter/generated_plugins.cmake "$tmpdir/generated_plugins.cmake"
restore_files() {
  cp "$tmpdir/pubspec.lock" pubspec.lock
  cp "$tmpdir/generated_plugin_registrant.cc" windows/flutter/generated_plugin_registrant.cc
  cp "$tmpdir/generated_plugins.cmake" windows/flutter/generated_plugins.cmake
}
trap restore_files EXIT
/workspace/.sitepulse-tools/flutter/bin/flutter pub get
