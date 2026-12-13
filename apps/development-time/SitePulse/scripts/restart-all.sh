#!/usr/bin/env bash
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SITEPULSE_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

echo "========================================================================"
echo "                 RESTARTING FULL SITEPULSE STACK                        "
echo "========================================================================"

# 1. Clean stale processes on ports 8080, 9090, 9091
echo "▶ Freeing development ports (8080: Backend, 9090: Flutter, 9091: Prototype)..."
fuser -k -9 8080/tcp > /dev/null 2>&1 || true
fuser -k -9 9090/tcp > /dev/null 2>&1 || true
fuser -k -9 9091/tcp > /dev/null 2>&1 || true
sleep 1
echo "  [OK] All ports freed."

# 2. Start PostgreSQL 16 & Adminer database containers
echo "▶ Starting PostgreSQL 16 Database & Adminer Web Client..."
bash "$SCRIPT_DIR/dev-db-up.sh" || {
    echo "  [WARN] Could not auto-start database containers. You can run 'sudo ./dev-db-up.sh' manually."
}

# 3. Start Prototype Web Server on port 9091 in background
echo "▶ Starting Prototype server on port 9091 (background)..."
nohup python3 -m http.server 9091 --directory "$SITEPULSE_ROOT" > /tmp/sitepulse-prototype.log 2>&1 &
disown 2>/dev/null || true
echo "  [OK] Prototype server active: http://localhost:9091/mvp_ux_prototype.html"
echo "  [OK] Bank & FAST Simulator:   http://localhost:9091/bank_transfer_simulator.html"

# 4. Start Rust Backend on port 8080 in background
BACKEND_LOG="/tmp/sitepulse-backend.log"
BACKEND_STARTUP_TIMEOUT_SECONDS="${BACKEND_STARTUP_TIMEOUT_SECONDS:-600}"
if ! [[ "$BACKEND_STARTUP_TIMEOUT_SECONDS" =~ ^[1-9][0-9]*$ ]]; then
    echo "[ERROR] BACKEND_STARTUP_TIMEOUT_SECONDS must be a positive integer."
    exit 1
fi

echo "▶ Starting Rust Backend API on port 8080..."
echo "  Build and startup output: $BACKEND_LOG"
nohup bash "$SCRIPT_DIR/run-backend.sh" > "$BACKEND_LOG" 2>&1 < /dev/null &
BACKEND_PID=$!
disown 2>/dev/null || true

echo "  Waiting for backend build and health check (timeout: ${BACKEND_STARTUP_TIMEOUT_SECONDS}s)..."
BACKEND_ELAPSED_SECONDS=0
while (( BACKEND_ELAPSED_SECONDS < BACKEND_STARTUP_TIMEOUT_SECONDS )); do
    if curl --silent --show-error --fail --max-time 2 \
        http://127.0.0.1:8080/api/v1/health > /dev/null 2>&1; then
        echo "  [OK] Backend started successfully (PID: $BACKEND_PID)."
        echo "       Health: http://localhost:8080/api/v1/health"
        break
    fi

    if ! kill -0 "$BACKEND_PID" 2>/dev/null; then
        echo "  [ERROR] Backend process exited before becoming healthy."
        echo "  Last backend log lines ($BACKEND_LOG):"
        tail -20 "$BACKEND_LOG" 2>/dev/null || true
        exit 1
    fi

    sleep 2
    BACKEND_ELAPSED_SECONDS=$((BACKEND_ELAPSED_SECONDS + 2))
    if (( BACKEND_ELAPSED_SECONDS % 10 == 0 )); then
        echo "  Still building or starting (${BACKEND_ELAPSED_SECONDS}s elapsed)..."
    fi
done

if (( BACKEND_ELAPSED_SECONDS >= BACKEND_STARTUP_TIMEOUT_SECONDS )); then
    echo "  [ERROR] Backend did not become healthy within ${BACKEND_STARTUP_TIMEOUT_SECONDS}s."
    echo "  Last backend log lines ($BACKEND_LOG):"
    tail -20 "$BACKEND_LOG" 2>/dev/null || true
    exit 1
fi

if [ "${SEED_DEMO_TRANSACTIONS:-false}" = "true" ]; then
    echo "▶ Seeding settled Virtual IBAN demo state (SEED_DEMO_TRANSACTIONS=true)..."
    bash "$SCRIPT_DIR/test-virtual-iban-e2e.sh" > /dev/null 2>&1 || true
    echo "  [OK] Demo settlement & advance balance seeded."
fi

# 5. Launch Flutter Web in foreground
echo "▶ Starting Flutter client on port 9090..."
exec "$SCRIPT_DIR/run-flutter.sh" web
