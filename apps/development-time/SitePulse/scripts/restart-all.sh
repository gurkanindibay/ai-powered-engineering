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
if ! command -v setsid > /dev/null 2>&1; then
    echo "[ERROR] setsid is required to stop the backend process group on startup failure."
    exit 1
fi
nohup setsid bash "$SCRIPT_DIR/run-backend.sh" > "$BACKEND_LOG" 2>&1 < /dev/null &
BACKEND_PID=$!

stop_backend_launch() {
    local backend_process_group="-$BACKEND_PID"
    if kill -0 -- "$backend_process_group" 2>/dev/null; then
        kill -TERM -- "$backend_process_group" 2>/dev/null || true
    else
        # Handle the brief interval before setsid creates the dedicated group.
        kill -TERM "$BACKEND_PID" 2>/dev/null || true
    fi
    for _ in {1..5}; do
        if ! kill -0 -- "$backend_process_group" 2>/dev/null &&
            ! kill -0 "$BACKEND_PID" 2>/dev/null; then
            break
        fi
        sleep 1
    done
    if kill -0 -- "$backend_process_group" 2>/dev/null; then
        kill -KILL -- "$backend_process_group" 2>/dev/null || true
    elif kill -0 "$BACKEND_PID" 2>/dev/null; then
        kill -KILL "$BACKEND_PID" 2>/dev/null || true
    fi
    wait "$BACKEND_PID" 2>/dev/null || true
}

handle_backend_startup_signal() {
    local signal_name="$1"
    local exit_status="$2"
    trap '' INT TERM
    echo "  [WARN] Received SIG${signal_name}; stopping backend startup..."
    stop_backend_launch
    exit "$exit_status"
}

echo "  Waiting for backend build and health check (timeout: ${BACKEND_STARTUP_TIMEOUT_SECONDS}s)..."
BACKEND_STARTUP_STARTED_AT_NS="$(python3 -c 'import time; print(time.monotonic_ns())')"
BACKEND_READY=0
BACKEND_EXITED_EARLY=0
BACKEND_NEXT_PROGRESS_SECONDS=10
trap 'handle_backend_startup_signal INT 130' INT
trap 'handle_backend_startup_signal TERM 143' TERM
backend_startup_status() {
    python3 - "$BACKEND_STARTUP_TIMEOUT_SECONDS" "$BACKEND_STARTUP_STARTED_AT_NS" <<'PY'
import sys
import time

timeout_ns = int(sys.argv[1]) * 1_000_000_000
elapsed_ns = time.monotonic_ns() - int(sys.argv[2])
remaining_ns = timeout_ns - elapsed_ns
print(max(0, remaining_ns), elapsed_ns // 1_000_000_000)
PY
}

backend_nanoseconds_as_seconds() {
    printf '%d.%09d' "$(( $1 / 1000000000 ))" "$(( $1 % 1000000000 ))"
}

while true; do
    read -r BACKEND_REMAINING_NS BACKEND_ELAPSED_SECONDS <<< "$(backend_startup_status)"
    if (( BACKEND_REMAINING_NS <= 0 )); then
        break
    fi

    BACKEND_PROBE_TIMEOUT_SECONDS=2
    if (( BACKEND_REMAINING_NS < 2000000000 )); then
        BACKEND_PROBE_TIMEOUT_SECONDS="$(backend_nanoseconds_as_seconds "$BACKEND_REMAINING_NS")"
    fi

    if curl --silent --show-error --fail --max-time "$BACKEND_PROBE_TIMEOUT_SECONDS" \
        http://127.0.0.1:8080/api/v1/health > /dev/null 2>&1; then
        read -r BACKEND_REMAINING_NS BACKEND_ELAPSED_SECONDS <<< "$(backend_startup_status)"
        if (( BACKEND_REMAINING_NS > 0 )); then
            BACKEND_READY=1
            break
        fi
        break
    fi

    if ! kill -0 "$BACKEND_PID" 2>/dev/null; then
        BACKEND_EXITED_EARLY=1
        break
    fi

    read -r BACKEND_REMAINING_NS BACKEND_ELAPSED_SECONDS <<< "$(backend_startup_status)"
    if (( BACKEND_REMAINING_NS <= 0 )); then
        break
    fi

    BACKEND_SLEEP_SECONDS=2
    if (( BACKEND_REMAINING_NS < 2000000000 )); then
        BACKEND_SLEEP_SECONDS="$(backend_nanoseconds_as_seconds "$BACKEND_REMAINING_NS")"
    fi
    sleep "$BACKEND_SLEEP_SECONDS"

    read -r BACKEND_REMAINING_NS BACKEND_ELAPSED_SECONDS <<< "$(backend_startup_status)"
    if (( BACKEND_ELAPSED_SECONDS >= BACKEND_NEXT_PROGRESS_SECONDS )); then
        echo "  Still building or starting (${BACKEND_ELAPSED_SECONDS}s elapsed)..."
        BACKEND_NEXT_PROGRESS_SECONDS=$((BACKEND_ELAPSED_SECONDS + 10))
    fi
done

if (( BACKEND_READY )); then
    trap - INT TERM
    echo "  [OK] Backend started successfully (PID: $BACKEND_PID)."
    echo "       Health: http://localhost:8080/api/v1/health"
    disown "$BACKEND_PID" 2>/dev/null || true
elif (( BACKEND_EXITED_EARLY )); then
    echo "  [ERROR] Backend process exited before becoming healthy."
    trap '' INT TERM
    stop_backend_launch
    trap - INT TERM
    echo "  Last backend log lines ($BACKEND_LOG):"
    tail -20 "$BACKEND_LOG" 2>/dev/null || true
    exit 1
else
    echo "  [ERROR] Backend did not become healthy within ${BACKEND_STARTUP_TIMEOUT_SECONDS}s."
    trap '' INT TERM
    stop_backend_launch
    trap - INT TERM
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
