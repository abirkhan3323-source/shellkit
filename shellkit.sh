#!/usr/bin/env bash
# shellkit — collection of portable shell utilities.
# Source this file or run individual functions.

set -euo pipefail

# ── Colors ────────────────────────────────────────────
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
BLUE='\033[0;34m'; NC='\033[0m' # No Color

# ── check — assert a condition ────────────────────────
# Usage: check "port not in use" is_port_free 3000
check() { local msg="$1"; shift; if "$@"; then echo -e "${GREEN}✓${NC} $msg"; else echo -e "${RED}✗${NC} $msg"; return 1; fi; }

# ── is_port_free ──────────────────────────────────────
is_port_free() { ! nc -z 127.0.0.1 "$1" 2>/dev/null; }

# ── is_command ────────────────────────────────────────
is_command() { command -v "$1" >/dev/null 2>&1; }

# ── ensure — install if missing ───────────────────────
# Usage: ensure brew
ensure() {
    local cmd="$1"
    if is_command "$cmd"; then echo -e "${GREEN}✓${NC} $cmd found"; return 0; fi
    echo -e "${YELLOW}→${NC} Installing $cmd..."
    case "$cmd" in
        brew) /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)" ;;
        node) curl -fsSL https://deb.nodesource.com/setup_20.x | sudo -E bash - && sudo apt-get install -y nodejs ;;
        *)   sudo apt-get update -qq && sudo apt-get install -y "$cmd" ;;
    esac
}

# ── spinner — run a command with a spinner ────────────
# Usage: spinner "Deploying..." deploy_command
spinner() {
    local msg="$1"; shift
    local chars='⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏'
    "$@" &
    local pid=$!
    local i=0
    while kill -0 "$pid" 2>/dev/null; do
        printf "\r${BLUE}%s${NC} %s" "${chars:$i:1}" "$msg"
        i=$(( (i + 1) % ${#chars} ))
        sleep 0.1
    done
    wait "$pid"
    local exit_code=$?
    if [ $exit_code -eq 0 ]; then
        printf "\r${GREEN}✓${NC} %s\n" "$msg"
    else
        printf "\r${RED}✗${NC} %s (exit %d)\n" "$msg" $exit_code
    fi
    return $exit_code
}

# ── backup — create a timestamped backup ──────────────
# Usage: backup /path/to/file
backup() {
    local src="$1"
    local ts
    ts=$(date +%Y%m%d_%H%M%S)
    local dst="${src}.${ts}.bak"
    cp -a "$src" "$dst"
    echo -e "${GREEN}✓${NC} Backed up: $dst"
}

# ── confirm — ask y/n ─────────────────────────────────
confirm() {
    local prompt="${1:-Continue?}"
    read -r -p "$prompt [y/N] " reply
    [[ "$reply" =~ ^[Yy]$ ]]
}

# ── bench — time a command ────────────────────────────
# Usage: bench "gzip test" gzip -k test.txt
bench() {
    local label="$1"; shift
    local start
    start=$(date +%s%N)
    "$@" >/dev/null 2>&1
    local end
    end=$(date +%s%N)
    local elapsed=$(( (end - start) / 1000000 ))
    echo -e "${BLUE}⏱${NC} $label: ${elapsed}ms"
}

# ── random_string — generate random alphanumeric ──────
random_string() {
    local length="${1:-32}"
    LC_ALL=C tr -dc 'A-Za-z0-9' < /dev/urandom | head -c "$length"
}

# ── jsonval — extract a value from JSON without jq ───
# Usage: jsonval '.key' file.json
jsonval() {
    local path="$1"; local file="$2"
    python3 -c "import json,sys; d=json.load(open('$file')); print(d$path)" 2>/dev/null || echo "null"
}

# ── dedup — remove duplicate lines preserving order ───
dedup() { awk '!seen[$0]++' "$@"; }

# ── coln — show column N from each line ───────────────
coln() { awk "{print \$${1:-1}}"; }

# ── sum — sum a column of numbers ─────────────────────
sum() { awk '{s+=$1} END {print s}'; }

# ── running — keep a command running, restart on exit ─
running() {
    local label="${1:-process}"; shift
    echo "Running: $label"
    until "$@"; do
        echo -e "${RED}✗${NC} $label exited. Restarting in 2s..."
        sleep 2
    done
}

# ── countdown — visual countdown timer ─────────────────
# Usage: countdown 10 "Liftoff!"
countdown() {
    local secs="${1:-5}"
    local msg="${2:-Done}"
    while [ "$secs" -gt 0 ]; do
        printf "\r${YELLOW}⏳${NC} %2d seconds... " "$secs"
        sleep 1
        secs=$((secs - 1))
    done
    printf "\r${GREEN}✓${NC} %s          \n" "$msg"
}

# ── progress — draw a progress bar ────────────────────
# Usage: for i in $(seq 1 100); do progress $i 100 "Processing"; sleep 0.05; done; echo
progress() {
    local current="${1:-0}"
    local total="${2:-100}"
    local label="${3:-}"
    local width=40
    local pct=$((current * 100 / total))
    local filled=$((pct * width / 100))
    local empty=$((width - filled))
    printf "\r${label:+$label }["
    printf "%${filled}s" | tr ' ' '█'
    printf "%${empty}s" | tr ' ' '░'
    printf "] %3d%%" "$pct"
}

# ── http_status — quick HTTP status check ─────────────
# Usage: http_status https://example.com
http_status() {
    local url="$1"
    local code
    code=$(curl -s -o /dev/null -w "%{http_code}" --max-time 5 "$url" 2>/dev/null)
    if [ -z "$code" ]; then
        echo -e "${RED}✗${NC} $url — unreachable"
        return 1
    elif [ "${code:0:1}" = "2" ] || [ "${code:0:1}" = "3" ]; then
        echo -e "${GREEN}✓${NC} $url — $code"
        return 0
    else
        echo -e "${RED}✗${NC} $url — $code"
        return 1
    fi
}

# ── envfile — load .env files safely ──────────────────
# Usage: envfile .env
envfile() {
    local file="${1:-.env}"
    if [ ! -f "$file" ]; then
        echo -e "${RED}✗${NC} $file not found"
        return 1
    fi
    while IFS='=' read -r key value; do
        # Skip comments and empty lines
        case "$key" in
            ""|\#*) continue ;;
        esac
        # Strip quotes and whitespace
        value="${value#\"}"; value="${value%\"}"
        value="${value#\'}"; value="${value%\'}"
        export "$key"="$value"
    done < "$file"
    local count
    count=$(grep -c '=' "$file" 2>/dev/null || echo 0)
    echo -e "${GREEN}✓${NC} Loaded $count vars from $file"
}

# ── healthcheck — TCP port check with timeout ─────────
# Usage: healthcheck localhost 5432 5
healthcheck() {
    local host="${1:-localhost}"
    local port="${2:-80}"
    local timeout="${3:-3}"
    if timeout "$timeout" bash -c "echo >/dev/tcp/$host/$port" 2>/dev/null; then
        echo -e "${GREEN}✓${NC} $host:$port — healthy"
        return 0
    else
        echo -e "${RED}✗${NC} $host:$port — not responding"
        return 1
    fi
}

# ── retry — retry a command N times with backoff ──────
# Usage: retry 3 2 curl https://flakey-api.example.com
retry() {
    local max="${1:-3}"
    local delay="${2:-1}"
    shift 2
    local attempt=0
    until "$@"; do
        attempt=$((attempt + 1))
        if [ "$attempt" -ge "$max" ]; then
            echo -e "${RED}✗${NC} Failed after $max attempts"
            return 1
        fi
        echo -e "${YELLOW}→${NC} Attempt $attempt/$max failed, retrying in ${delay}s..."
        sleep "$delay"
        delay=$((delay * 2))
    done
    return 0
}

echo "shellkit loaded. Available: check, ensure, spinner, backup, confirm, bench, random_string, jsonval, dedup, coln, sum, running, countdown, progress, http_status, envfile, healthcheck, retry"
