#!/usr/bin/env bash
# Mason Core — One-Command Bootstrap
#
# Installs all dependencies, builds the 7 NF binaries, configures the system,
# and starts Mason Core 5G SA on a Raspberry Pi (Bookworm 64-bit).
#
# Usage (from repo root):
#   sudo ./mason-core/scripts/bootstrap.sh
#
# Optional env overrides (all have safe defaults):
#   MCC=999  MNC=70  TAC=1
#   ADMIN_USER=admin  ADMIN_PASS=mason5g
#   SECRET_KEY=<random>
#
# Re-run safely at any time — completed phases are skipped.
# Progress is logged to /var/log/mason-core/bootstrap.log
#
# If a phase failed and you need to re-run just that phase:
#   sudo ./mason-core/scripts/bootstrap.sh --retry-phase 3

set -euo pipefail

# ── Guard: must be root ────────────────────────────────────────────────────────
if [[ "${EUID}" -ne 0 ]]; then
    echo "Run as root:  sudo $0" >&2
    exit 1
fi

# ── Handle --retry-phase N  (clears phase state so it runs again) ─────────────
STATE_DIR="/var/lib/mason-core/bootstrap"
if [[ "${1:-}" == "--retry-phase" ]]; then
    PHASE="${2:-}"
    if [[ -z "${PHASE}" ]]; then
        echo "Usage: sudo $0 --retry-phase <N>" >&2; exit 1
    fi
    rm -f "${STATE_DIR}/phase_${PHASE}"
    echo "Phase ${PHASE} state cleared — re-running bootstrap..."
fi

# ── Paths ──────────────────────────────────────────────────────────────────────
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MASON_DIR="${SCRIPT_DIR}/.."

LOG_FILE="/var/log/mason-core/bootstrap.log"
CONF_DIR="/etc/mason-core"

# ── User-configurable PLMN (override via env) ──────────────────────────────────
MCC="${MCC:-999}"
MNC="${MNC:-70}"
TAC="${TAC:-1}"
ADMIN_USER="${ADMIN_USER:-admin}"
ADMIN_PASS="${ADMIN_PASS:-mason5g}"
SECRET_KEY="${SECRET_KEY:-$(head -c 32 /dev/urandom | base64 | tr -dc 'a-zA-Z0-9' | head -c 32)}"

# ── Colour helpers ─────────────────────────────────────────────────────────────
BOLD='\033[1m'; GREEN='\033[0;32m'; YELLOW='\033[0;33m'
CYAN='\033[0;36m'; RED='\033[0;31m'; RESET='\033[0m'

banner()  { echo -e "\n${BOLD}${CYAN}━━━  $*  ━━━${RESET}"; }
ok()      { echo -e "  ${GREEN}✔${RESET}  $*"; }
info()    { echo -e "  ${YELLOW}→${RESET}  $*"; }
err()     { echo -e "  ${RED}✘${RESET}  $*" >&2; }
phase_done()  { touch "${STATE_DIR}/phase_${1}"; }
phase_skip()  { [[ -f "${STATE_DIR}/phase_${1}" ]]; }

# ── Logging (tee everything to log file) ───────────────────────────────────────
mkdir -p /var/log/mason-core "${STATE_DIR}"
exec > >(tee -a "${LOG_FILE}") 2>&1

echo ""
echo -e "${BOLD}╔══════════════════════════════════════════════════════╗${RESET}"
echo -e "${BOLD}║         Mason Core 5G SA  —  Bootstrap Installer     ║${RESET}"
echo -e "${BOLD}╚══════════════════════════════════════════════════════╝${RESET}"
echo "  Started: $(date)"
echo "  Log:     ${LOG_FILE}"
echo "  PLMN:    MCC=${MCC}  MNC=${MNC}  TAC=${TAC}"
echo ""

# ══════════════════════════════════════════════════════════════════════════════
# PHASE 0 — Detect hardware
# ══════════════════════════════════════════════════════════════════════════════
banner "Phase 0 — Detecting hardware"

PI_MODEL="$(tr -d '\0' < /proc/device-tree/model 2>/dev/null || echo 'unknown')"
ARCH="$(uname -m)"
RAM_KB="$(grep MemTotal /proc/meminfo | awk '{print $2}')"
RAM_MB=$((RAM_KB / 1024))

ok "Board:  ${PI_MODEL}"
ok "Arch:   ${ARCH}"
ok "RAM:    ${RAM_MB} MB"

# Detect OS (Raspberry Pi OS = Debian; Ubuntu also supported)
# shellcheck source=/dev/null
source /etc/os-release 2>/dev/null || true
OS_ID="${ID:-debian}"
OS_CODENAME="${VERSION_CODENAME:-bookworm}"
ok "OS:     ${PRETTY_NAME:-${OS_ID} ${OS_CODENAME}}"

# Pick MongoDB version based on CPU capability
# Pi 4 = Cortex-A72 (ARMv8.0-A) → MongoDB 4.4 max
# Pi 5 = Cortex-A76 (ARMv8.2-A) → MongoDB 7.x supported
#
# REPO MATRIX — MongoDB hosts separate repos per distro:
#   Pi 5 / Debian 12 (bookworm) → apt/debian  bookworm/mongodb-org/7.0 main
#   Pi 5 / Ubuntu 22.04 (jammy) → apt/ubuntu  jammy/mongodb-org/7.0    multiverse
#   Pi 4 / Debian 12 (bookworm) → apt/debian  bookworm/mongodb-org/4.4 main
#   Pi 4 / Ubuntu 20.04 (focal) → apt/ubuntu  focal/mongodb-org/4.4    multiverse
#   Pi 4 / other Ubuntu         → fall back to focal arm64 binaries

# ── MongoDB repo codename mapping ─────────────────────────────────────────────
# MongoDB publishes APT repos only for specific OS versions.
# Map any unsupported codename to the highest supported one.
#
#   Debian:  trixie(13)/sid → bookworm(12)  [latest MongoDB support]
#            bookworm(12)/bullseye(11)       → use as-is
#   Ubuntu:  noble(24.04)/oracular/plucky   → jammy(22.04)
#            jammy(22.04)/focal(20.04)       → use as-is

if [[ "${OS_ID}" == "debian" ]]; then
    case "${OS_CODENAME}" in
        bookworm|bullseye) MONGO_REPO_CODENAME="${OS_CODENAME}" ;;
        *)                 MONGO_REPO_CODENAME="bookworm"        # trixie, sid, etc.
                           info "Debian ${OS_CODENAME} has no MongoDB repo — using bookworm packages" ;;
    esac
    MONGO_REPO_DISTRO="debian"
    MONGO_REPO_COMPONENT="main"
else
    case "${OS_CODENAME}" in
        jammy|focal) MONGO_REPO_CODENAME="${OS_CODENAME}" ;;
        *)           MONGO_REPO_CODENAME="jammy"
                     info "Ubuntu ${OS_CODENAME} has no MongoDB repo — using jammy packages" ;;
    esac
    MONGO_REPO_DISTRO="ubuntu"
    MONGO_REPO_COMPONENT="multiverse"
fi

# ── Debian 13 (Trixie) SHA1 workaround ────────────────────────────────────────
# Debian 13 uses Sequoia PGP (sqv) which banned SHA1 binding signatures on
# 2026-02-01. The MongoDB 7.0 signing key uses SHA1. Allow it only for the
# MongoDB hostname — this does NOT affect system-wide crypto policy.
NEED_SHA1_WORKAROUND=false
if [[ "${OS_ID}" == "debian" ]]; then
    DEBIAN_MAJOR="${VERSION_ID%%.*}"
    if [[ "${DEBIAN_MAJOR:-0}" -ge 13 ]] || [[ "${OS_CODENAME}" == "trixie" ]] || \
       [[ "${OS_CODENAME}" == "sid" ]]; then
        NEED_SHA1_WORKAROUND=true
        info "Debian ${OS_CODENAME} detected — will apply MongoDB SHA1 key workaround"
    fi
fi

if grep -q "Raspberry Pi 5" /proc/device-tree/model 2>/dev/null; then
    MONGO_VER="7.0"
    MONGO_GPG_URL="https://www.mongodb.org/static/pgp/server-7.0.asc"
    MONGO_GPG_FILE="/usr/share/keyrings/mongodb-server-7.0.gpg"
    MONGO_LIST="/etc/apt/sources.list.d/mongodb-org-7.0.list"
    MONGO_LIST_ENTRY="deb [ arch=arm64 signed-by=${MONGO_GPG_FILE} ] https://repo.mongodb.org/apt/${MONGO_REPO_DISTRO} ${MONGO_REPO_CODENAME}/mongodb-org/7.0 ${MONGO_REPO_COMPONENT}"
    ok "MongoDB: 7.0 (Pi 5, ARMv8.2-A, ${MONGO_REPO_DISTRO}/${MONGO_REPO_CODENAME} repo)"
else
    MONGO_VER="4.4"
    MONGO_GPG_URL="https://www.mongodb.org/static/pgp/server-4.4.asc"
    MONGO_GPG_FILE="/usr/share/keyrings/mongodb-server-4.4.gpg"
    MONGO_LIST="/etc/apt/sources.list.d/mongodb-org-4.4.list"
    MONGO_LIST_ENTRY="deb [ arch=arm64 signed-by=${MONGO_GPG_FILE} ] https://repo.mongodb.org/apt/${MONGO_REPO_DISTRO} ${MONGO_REPO_CODENAME}/mongodb-org/4.4 ${MONGO_REPO_COMPONENT}"
    ok "MongoDB: 4.4 (Pi 4, ARMv8.0-A compatible, ${MONGO_REPO_DISTRO}/${MONGO_REPO_CODENAME} repo)"
fi

# ══════════════════════════════════════════════════════════════════════════════
# PHASE 1 — Swap (prevent OOM during C++ link step on low-RAM boards)
# ══════════════════════════════════════════════════════════════════════════════
banner "Phase 1 — Clock sync & swap file"

if phase_skip 1; then
    ok "Already configured — skipping"
else
    # Sync system clock BEFORE any GPG/APT key operations.
    # A skewed clock causes "No binding signature at time" GPG errors.
    info "Synchronising system clock (required for GPG key validation)..."
    apt-get install -y --no-install-recommends ntpdate ca-certificates 2>/dev/null || true
    ntpdate -s pool.ntp.org 2>/dev/null \
        || timedatectl set-ntp true 2>/dev/null \
        || true
    # Give chrony/systemd-timesyncd a moment to step the clock
    sleep 3
    ok "System time: $(date -u '+%Y-%m-%d %H:%M:%S UTC')"

    SWAP_FILE="/swapfile-mason"
    if [[ ! -f "${SWAP_FILE}" ]] && [[ ${RAM_MB} -lt 3000 ]]; then
        info "RAM < 3 GB — creating 1 GB swap file (prevents OOM during build)..."
        dd if=/dev/zero of="${SWAP_FILE}" bs=1M count=1024 status=none
        chmod 600 "${SWAP_FILE}"
        mkswap "${SWAP_FILE}" -q
        swapon "${SWAP_FILE}"
        echo "${SWAP_FILE} none swap sw 0 0" >> /etc/fstab
        ok "Swap created and activated: ${SWAP_FILE}"
    else
        ok "Sufficient RAM or swap already present — skipping"
    fi
    phase_done 1
fi

# ══════════════════════════════════════════════════════════════════════════════
# PHASE 2 — System update & apt build dependencies
# ══════════════════════════════════════════════════════════════════════════════
banner "Phase 2 — System update & build dependencies"

if phase_skip 2; then
    ok "Already installed — skipping"
else
    info "Updating package lists..."
    apt-get update -qq

    info "Installing build tools and C libraries..."
    apt-get install -y --no-install-recommends \
        git curl wget gnupg2 ca-certificates \
        build-essential cmake meson ninja-build pkg-config \
        flex bison python3-setuptools python3-wheel \
        libgnutls28-dev libgcrypt-dev libssl-dev libidn11-dev \
        libmongoc-dev libbson-dev libsctp-dev libyaml-dev \
        libmicrohttpd-dev libcurl4-gnutls-dev libnghttp2-dev \
        libtins-dev libtalloc-dev \
        iptables-persistent netfilter-persistent

    ok "All build dependencies installed"
    phase_done 2
fi

# ══════════════════════════════════════════════════════════════════════════════
# PHASE 3 — Database (FerretDB on Debian 13+ · mongod on Debian ≤12/Ubuntu)
#
# WHY FerretDB on Debian 13 (DietPi/Trixie):
#   MongoDB dropped arm64 server packages for Debian in 7.0. The bookworm
#   arm64 Packages index contains ONLY cli tools (mongocli, atlas-cli, mongosh)
#   — mongodb-org-server is simply absent. There is nothing to download.
#
# FerretDB v1.x is a MongoDB wire-protocol server backed by SQLite:
#   • Single ~25 MB arm64 binary, no external deps
#   • ~40 MB RAM idle (vs ~300 MB for mongod)
#   • SQLite storage in /var/lib/mason-core/ferretdb/
#   • 100% compatible with open5gs UDR's libmongoc client
#   • Same connection string: mongodb://127.0.0.1:27017/open5gs
#
# Debian ≤12 / Ubuntu: standard mongod APT repo path (unchanged).
# ══════════════════════════════════════════════════════════════════════════════
banner "Phase 3 — Database"

# Tracks which backend was chosen — read by Phase 9 to install the right service
DB_BACKEND="mongod"   # overridden to "ferretdb" below if needed

install_ferretdb() {
    info "Installing FerretDB (MongoDB-compatible · SQLite backend)..."

    # Resolve latest stable 1.x release from GitHub API
    local FERRETDB_VER
    FERRETDB_VER=$(curl -fsSL --retry 3 \
        "https://api.github.com/repos/FerretDB/FerretDB/releases?per_page=20" \
        | python3 -c "
import sys, json
for r in json.load(sys.stdin):
    tag = r['tag_name']
    if tag.startswith('v1.') and not r['prerelease']:
        print(tag.lstrip('v')); break
" 2>/dev/null || echo "1.24.2")

    info "FerretDB version: ${FERRETDB_VER}"

    local DEB_URL="https://github.com/FerretDB/FerretDB/releases/download/v${FERRETDB_VER}/ferretdb-linux-arm64.deb"
    local TMP_DEB
    TMP_DEB=$(mktemp /tmp/ferretdb.XXXXXX.deb)

    info "Downloading ferretdb-linux-arm64.deb ..."
    if ! curl -fsSL --retry 3 -L -o "${TMP_DEB}" "${DEB_URL}"; then
        err "Failed to download FerretDB from: ${DEB_URL}"
        rm -f "${TMP_DEB}"; return 1
    fi
    if [[ ! -s "${TMP_DEB}" ]]; then
        err "Downloaded FerretDB .deb is empty."
        rm -f "${TMP_DEB}"; return 1
    fi

    dpkg -i "${TMP_DEB}" 2>&1 || true
    apt-get install -f -y       # resolve any missing system deps
    rm -f "${TMP_DEB}"

    if ! command -v ferretdb &>/dev/null; then
        err "ferretdb binary not found after install — check dpkg output above."
        return 1
    fi

    # Ensure the ferretdb system user exists — DietPi's minimal environment
    # sometimes silently skips .deb postinst scripts that create system users.
    if ! id ferretdb &>/dev/null; then
        info "ferretdb system user missing — creating it now..."
        useradd --system --no-create-home --shell /bin/false ferretdb
        ok "ferretdb user created"
    fi

    # Create data directory (the .deb may not create it under /var/lib/mason-core)
    mkdir -p /var/lib/mason-core/ferretdb
    chown ferretdb:ferretdb /var/lib/mason-core/ferretdb

    ok "FerretDB ${FERRETDB_VER} installed ($(ferretdb --version 2>&1 | head -1))"
}

install_mongod_apt() {
    info "Adding MongoDB ${MONGO_VER} APT repository..."

    local TMP_KEY
    TMP_KEY=$(mktemp /tmp/mongodb-key.XXXXXX)
    if ! curl -fsSL --retry 3 -o "${TMP_KEY}" "${MONGO_GPG_URL}"; then
        err "Failed to download MongoDB GPG key."; rm -f "${TMP_KEY}"; return 1
    fi
    [[ -s "${TMP_KEY}" ]] || { err "MongoDB GPG key is empty."; rm -f "${TMP_KEY}"; return 1; }

    mkdir -p /usr/share/keyrings
    gpg --dearmor < "${TMP_KEY}" > "${MONGO_GPG_FILE}"
    chmod 644 "${MONGO_GPG_FILE}"
    rm -f "${TMP_KEY}"
    ok "GPG key imported"

    echo "${MONGO_LIST_ENTRY}" > "${MONGO_LIST}"
    apt-get update -qq
    apt-get install -y mongodb-org
    ok "MongoDB ${MONGO_VER} installed"
}

if phase_skip 3; then
    ok "Already installed — skipping"
    # Restore DB_BACKEND for Phase 9 decision
    command -v ferretdb &>/dev/null && DB_BACKEND="ferretdb"
else
    if [[ "${NEED_SHA1_WORKAROUND}" == "true" ]]; then
        # Debian 13+ (DietPi/Trixie): mongodb-org-server arm64 simply does not
        # exist in any MongoDB Debian repo. Use FerretDB instead.
        install_ferretdb
        DB_BACKEND="ferretdb"
        systemctl disable --now mongod.service 2>/dev/null || true
    else
        # Debian ≤12 / Ubuntu: standard mongod from APT repo
        if ! command -v mongod &>/dev/null; then
            install_mongod_apt
        else
            ok "mongod already present: $(mongod --version 2>&1 | head -1)"
        fi
        systemctl disable --now mongod.service 2>/dev/null || true
    fi
    phase_done 3
fi

# ── APT sources sanity check (runs unconditionally on every bootstrap) ────────
# Previous failed attempts may have left stale MongoDB APT sources on disk.
# Any leftover mongodb-org-*.list file causes every subsequent apt-get update
# to fail with the sqv/SHA1 error — even in unrelated phases like Grafana.
# When FerretDB is the chosen backend, MongoDB APT entries serve no purpose.
if [[ "${NEED_SHA1_WORKAROUND}" == "true" ]]; then
    STALE_REMOVED=false
    for f in /etc/apt/sources.list.d/mongodb-org-*.list \
              /etc/apt/apt.conf.d/99mongodb-*.conf \
              /usr/share/keyrings/mongodb-server-*.gpg; do
        if [[ -f "${f}" ]]; then
            rm -f "${f}"
            info "Removed stale APT artifact: ${f}"
            STALE_REMOVED=true
        fi
    done
    if [[ "${STALE_REMOVED}" == "true" ]]; then
        info "Refreshing APT cache after cleanup..."
        apt-get update -qq
        ok "APT cache refreshed — MongoDB sources removed"
    fi
fi

# ══════════════════════════════════════════════════════════════════════════════
# PHASE 4 — Node.js 20 LTS
# ══════════════════════════════════════════════════════════════════════════════
banner "Phase 4 — Node.js 20 LTS"

if phase_skip 4; then
    ok "Already installed — skipping"
else
    if ! command -v node &>/dev/null || ! command -v npm &>/dev/null || \
       [[ "$(node -e 'process.stdout.write(process.version.split(".")[0].slice(1))')" -lt 20 ]]; then
        info "Installing Node.js 20..."
        curl -fsSL https://deb.nodesource.com/setup_20.x | bash - >/dev/null 2>&1
        apt-get install -y nodejs
        ok "Node.js $(node --version) / npm $(npm --version) installed"
    else
        ok "Node.js $(node --version) / npm $(npm --version) already present"
    fi
    phase_done 4
fi

# ══════════════════════════════════════════════════════════════════════════════
# PHASE 5 — Prometheus + Node Exporter
# ══════════════════════════════════════════════════════════════════════════════
banner "Phase 5 — Prometheus & Node Exporter"

if phase_skip 5; then
    ok "Already installed — skipping"
else
    PROM_VER="2.51.2"
    NE_VER="1.8.0"

    if ! command -v prometheus &>/dev/null; then
        info "Downloading Prometheus ${PROM_VER} (arm64)..."
        TMP=$(mktemp -d)
        wget -q -O "${TMP}/prom.tar.gz" \
            "https://github.com/prometheus/prometheus/releases/download/v${PROM_VER}/prometheus-${PROM_VER}.linux-arm64.tar.gz"
        tar xzf "${TMP}/prom.tar.gz" -C "${TMP}"
        install -m 755 "${TMP}/prometheus-${PROM_VER}.linux-arm64/prometheus"  /usr/local/bin/
        install -m 755 "${TMP}/prometheus-${PROM_VER}.linux-arm64/promtool"    /usr/local/bin/
        mkdir -p /usr/share/prometheus
        cp -r "${TMP}/prometheus-${PROM_VER}.linux-arm64/consoles"             /usr/share/prometheus/
        cp -r "${TMP}/prometheus-${PROM_VER}.linux-arm64/console_libraries"    /usr/share/prometheus/
        rm -rf "${TMP}"
        useradd --no-create-home --shell /bin/false prometheus 2>/dev/null || true
        mkdir -p /var/lib/mason-core/prometheus
        chown prometheus:prometheus /var/lib/mason-core/prometheus
        ok "Prometheus ${PROM_VER} installed"
    else
        ok "Prometheus already present: $(prometheus --version 2>&1 | head -1)"
    fi

    if ! command -v node_exporter &>/dev/null; then
        info "Downloading Node Exporter ${NE_VER} (arm64)..."
        TMP=$(mktemp -d)
        wget -q -O "${TMP}/ne.tar.gz" \
            "https://github.com/prometheus/node_exporter/releases/download/v${NE_VER}/node_exporter-${NE_VER}.linux-arm64.tar.gz"
        tar xzf "${TMP}/ne.tar.gz" -C "${TMP}"
        install -m 755 "${TMP}/node_exporter-${NE_VER}.linux-arm64/node_exporter" /usr/local/bin/
        rm -rf "${TMP}"

        # Systemd unit for node exporter
        cat > /etc/systemd/system/node-exporter.service << 'EOF'
[Unit]
Description=Prometheus Node Exporter
After=network.target

[Service]
Type=simple
User=nobody
ExecStart=/usr/local/bin/node_exporter
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
        systemctl daemon-reload
        systemctl enable --now node-exporter.service
        ok "Node Exporter ${NE_VER} installed and started"
    else
        ok "Node Exporter already present"
    fi
    phase_done 5
fi

# ══════════════════════════════════════════════════════════════════════════════
# PHASE 6 — Grafana
# ══════════════════════════════════════════════════════════════════════════════
banner "Phase 6 — Grafana OSS"

if phase_skip 6; then
    ok "Already installed — skipping"
else
    if ! command -v grafana-server &>/dev/null; then
        info "Adding Grafana APT repository..."

        # Download GPG key to a temp file first — verify it is non-empty
        # before dearmoring so a failed download doesn't produce a corrupt keyring.
        TMP_GKEY="$(mktemp /tmp/grafana-key.XXXXXX)"
        if ! curl -fsSL --retry 3 --retry-delay 5 \
                -o "${TMP_GKEY}" https://apt.grafana.com/gpg.key; then
            err "Failed to download Grafana GPG key."; rm -f "${TMP_GKEY}"; exit 1
        fi
        if [[ ! -s "${TMP_GKEY}" ]]; then
            err "Grafana GPG key is empty."; rm -f "${TMP_GKEY}"; exit 1
        fi
        gpg --dearmor < "${TMP_GKEY}" > /usr/share/keyrings/grafana.gpg
        chmod 644 /usr/share/keyrings/grafana.gpg
        rm -f "${TMP_GKEY}"
        ok "Grafana GPG key imported"

        echo "deb [signed-by=/usr/share/keyrings/grafana.gpg] https://apt.grafana.com stable main" \
            > /etc/apt/sources.list.d/grafana.list

        apt-get update -qq
        info "Installing Grafana..."
        apt-get install -y grafana
        mkdir -p /var/lib/mason-core/grafana
        chown grafana:grafana /var/lib/mason-core/grafana
        ok "Grafana $(grafana-server -v 2>&1 | head -1) installed"
    else
        ok "Grafana already present: $(grafana-server -v 2>&1 | head -1)"
    fi
    phase_done 6
fi

# ══════════════════════════════════════════════════════════════════════════════
# PHASE 7 — Kernel modules
# ══════════════════════════════════════════════════════════════════════════════
banner "Phase 7 — Kernel modules (tun, sctp)"

if phase_skip 7; then
    ok "Already configured — skipping"
else
    for mod in tun sctp; do
        modprobe "${mod}"
        grep -qx "${mod}" /etc/modules 2>/dev/null || echo "${mod}" >> /etc/modules
        ok "${mod} loaded and persisted"
    done
    phase_done 7
fi

# ══════════════════════════════════════════════════════════════════════════════
# PHASE 8 — Build Mason Core NF binaries
# ══════════════════════════════════════════════════════════════════════════════
banner "Phase 8 — Build Mason Core (this takes ~20–30 min on Pi 4)"

# ── Smart open5gs source detection ────────────────────────────────────────────
# Full-repo layout:   gmu-private-5g/
#                       mason-core/   ← MASON_DIR
#                       open5gs/      ← sibling directory (pre-patched)
# Standalone layout:  ~/mason-core/  ← MASON_DIR  (open5gs cloned below)
#                       open5gs/      ← cloned here by bootstrap Phase 8
if [[ -d "${MASON_DIR}/../open5gs/src" ]]; then
    OPEN5GS_DIR="$(cd "${MASON_DIR}/../open5gs" && pwd)"
    info "Found open5gs source (full-repo layout): ${OPEN5GS_DIR}"
else
    OPEN5GS_DIR="$(cd "${MASON_DIR}" && pwd)/open5gs"
fi
# Export so install.sh (Phase 9) can use the same path without re-detecting
export OPEN5GS_DIR
BUILD_DIR="${OPEN5GS_DIR}/build-mason"

if phase_skip 8; then
    ok "Already built — skipping"
else
    # ── Clone open5gs if not present ──────────────────────────────────────────
    if [[ ! -d "${OPEN5GS_DIR}/src" ]]; then
        info "open5gs source not found — cloning from GitHub..."
        OPEN5GS_TAG=$(curl -fsSL --retry 3 \
            "https://api.github.com/repos/open5gs/open5gs/releases/latest" \
            | python3 -c "
import sys, json
try:
    d = json.load(sys.stdin)
    print(d.get('tag_name', 'v2.7.2'))
except Exception:
    print('v2.7.2')
" 2>/dev/null || echo "v2.7.2")
        info "Cloning open5gs ${OPEN5GS_TAG} (shallow clone, ~150 MB)..."
        git clone --depth 1 --branch "${OPEN5GS_TAG}" \
            https://github.com/open5gs/open5gs.git "${OPEN5GS_DIR}"
        ok "open5gs ${OPEN5GS_TAG} cloned → ${OPEN5GS_DIR}"
    else
        ok "open5gs source present: ${OPEN5GS_DIR}"
    fi

    # ── Apply mason_core build patches if not yet present ─────────────────────
    # Patch 1 — meson_options.txt: add the mason_core boolean option
    MESON_OPTS="${OPEN5GS_DIR}/meson_options.txt"
    if ! grep -q "mason_core" "${MESON_OPTS}"; then
        info "Patching meson_options.txt (adding mason_core option)..."
        cat >> "${MESON_OPTS}" << 'MESON_PATCH'

option('mason_core',
  type: 'boolean', value: false,
  description: 'Build only the 7 SA NFs (NRF/AMF/SMF/UPF/AUSF/UDM/UDR). Excludes MME, HSS, SGWC, SGWU, PCRF, SCP, SEPP, PCF, NSSF, BSF.'
)
MESON_PATCH
        ok "meson_options.txt patched"
    else
        ok "meson_options.txt already has mason_core option"
    fi

    # Patch 2 — src/meson.build: wrap LTE + optional 5G NFs with a guard block
    SRC_MESON="${OPEN5GS_DIR}/src/meson.build"
    if ! grep -q "mason_core" "${SRC_MESON}"; then
        info "Patching src/meson.build (guarding LTE/optional NFs)..."
        python3 - "${SRC_MESON}" << 'PYEOF'
import sys, re

path = sys.argv[1]
with open(path) as f:
    content = f.read()

# NFs excluded under mason_core=true:
#   LTE NFs (mme, hss, sgwc, sgwu, pcrf) and non-essential 5G NFs
OPTIONAL_NFS = ['mme', 'hss', 'sgwc', 'sgwu', 'pcrf',
                'scp', 'sepp', 'pcf', 'nssf', 'bsf']

for nf in OPTIONAL_NFS:
    # Match bare  subdir('nf')  lines (any leading whitespace, optional trailing)
    pattern = r"^([ \t]*subdir\('" + re.escape(nf) + r"'\)[ \t]*)$"
    replacement = (
        "if not get_option('mason_core')\n"
        "  subdir('" + nf + "')\n"
        "endif"
    )
    content = re.sub(pattern, replacement, content, flags=re.MULTILINE)

with open(path, 'w') as f:
    f.write(content)
print("src/meson.build patched OK")
PYEOF
        ok "src/meson.build patched"
    else
        ok "src/meson.build already has mason_core guards"
    fi

    # ── Fetch Meson subprojects (freeDiameter, libsctp, etc.) ─────────────────
    if [[ ! -d "${OPEN5GS_DIR}/subprojects/freeDiameter" ]]; then
        info "Fetching Meson subprojects (freeDiameter, etc.)..."
        (cd "${OPEN5GS_DIR}" && meson subprojects download)
    fi

    info "Configuring build (mason_core=true, release)..."
    meson setup "${BUILD_DIR}" "${OPEN5GS_DIR}" \
        --prefix=/usr \
        -Dmason_core=true \
        -Dbuildtype=release \
        --wipe 2>/dev/null \
    || meson setup "${BUILD_DIR}" "${OPEN5GS_DIR}" \
        --prefix=/usr \
        -Dmason_core=true \
        -Dbuildtype=release

    JOBS=$(nproc)
    info "Compiling with -j${JOBS} (started at $(date '+%H:%M'))..."
    ninja -C "${BUILD_DIR}" -j"${JOBS}"
    ok "Build complete at $(date '+%H:%M')"
    phase_done 8
fi

# ══════════════════════════════════════════════════════════════════════════════
# PHASE 9 — Install binaries, configs, keys, systemd units
# ══════════════════════════════════════════════════════════════════════════════
banner "Phase 9 — Install NF binaries & configs"

if phase_skip 9; then
    ok "Already installed — skipping"
else
    bash "${MASON_DIR}/scripts/install.sh"

    # install.sh copies the repo's mason-mongod.service which already
    # contains the FerretDB config. Reload so systemd picks up the new unit.
    systemctl daemon-reload
    ok "systemd units reloaded"
    phase_done 9
fi

# ── DB backend label for health-check output ──────────────────────────────────
# Restore DB_BACKEND if this is a re-run (phase 3 was already skipped above)
if [[ "${DB_BACKEND}" == "mongod" ]] && command -v ferretdb &>/dev/null; then
    DB_BACKEND="ferretdb"
fi
ok "Database backend: ${DB_BACKEND}"

# ══════════════════════════════════════════════════════════════════════════════
# PHASE 10 — Configure PLMN (amf.yaml + nrf.yaml)
# ══════════════════════════════════════════════════════════════════════════════
banner "Phase 10 — Configuring PLMN (MCC=${MCC} MNC=${MNC} TAC=${TAC})"

if phase_skip 10; then
    ok "Already configured — skipping"
else
    AMF_YAML="${CONF_DIR}/amf.yaml"
    NRF_YAML="${CONF_DIR}/nrf.yaml"

    # Patch MCC/MNC/TAC in amf.yaml using sed (safe: only changes numeric values)
    sed -i "s/mcc: [0-9]*/mcc: ${MCC}/g"  "${AMF_YAML}"
    sed -i "s/mnc: [0-9]*/mnc: ${MNC}/g"  "${AMF_YAML}"
    sed -i "s/tac: [0-9]*/tac: ${TAC}/g"  "${AMF_YAML}"

    # Patch NRF
    sed -i "s/mcc: [0-9]*/mcc: ${MCC}/g"  "${NRF_YAML}"
    sed -i "s/mnc: [0-9]*/mnc: ${MNC}/g"  "${NRF_YAML}"

    ok "PLMN written to ${AMF_YAML} and ${NRF_YAML}"
    phase_done 10
fi

# ══════════════════════════════════════════════════════════════════════════════
# PHASE 11 — Monitoring configs (Prometheus + Grafana)
# ══════════════════════════════════════════════════════════════════════════════
banner "Phase 11 — Monitoring configuration"

if phase_skip 11; then
    ok "Already configured — skipping"
else
    # Prometheus
    install -m 644 -o prometheus -g prometheus \
        "${MASON_DIR}/monitoring/prometheus.yml" "${CONF_DIR}/prometheus.yml"
    install -m 644 -o prometheus -g prometheus \
        "${MASON_DIR}/monitoring/alert-rules.yml" "${CONF_DIR}/alert-rules.yml"
    ok "Prometheus config installed"

    # Grafana provisioning
    mkdir -p "${CONF_DIR}/grafana/provisioning/datasources"
    mkdir -p "${CONF_DIR}/grafana/provisioning/dashboards"
    mkdir -p "${CONF_DIR}/grafana/provisioning/alerting"
    mkdir -p "${CONF_DIR}/grafana/dashboards"

    cp "${MASON_DIR}/monitoring/grafana/provisioning/datasources/prometheus.yml" \
        "${CONF_DIR}/grafana/provisioning/datasources/"
    cp "${MASON_DIR}/monitoring/grafana/provisioning/dashboards/mason-core.yml" \
        "${CONF_DIR}/grafana/provisioning/dashboards/"
    cp "${MASON_DIR}/monitoring/grafana/provisioning/alerting/mason-alerts.yml" \
        "${CONF_DIR}/grafana/provisioning/alerting/"
    cp "${MASON_DIR}/monitoring/grafana/dashboards/mason-core-overview.json" \
        "${CONF_DIR}/grafana/dashboards/"
    chown -R grafana:grafana "${CONF_DIR}/grafana/"
    ok "Grafana provisioning config installed"
    phase_done 11
fi

# ══════════════════════════════════════════════════════════════════════════════
# PHASE 12 — Web NF (Node.js dependencies)
# ══════════════════════════════════════════════════════════════════════════════
banner "Phase 12 — Web NF (subscriber portal)"

if phase_skip 12; then
    ok "Already configured — skipping"
else
    WEBUI_DEST="/opt/mason-core/webui"
    mkdir -p "${WEBUI_DEST}"
    cp -r "${MASON_DIR}/webui/"* "${WEBUI_DEST}/"

    info "Installing Node.js dependencies (npm install)..."
    (cd "${WEBUI_DEST}" && npm install --omit=dev --silent)
    ok "Web NF dependencies installed"

    # Write environment file only if not already customised
    ENV_FILE="${CONF_DIR}/webui.env"
    if [[ ! -f "${ENV_FILE}" ]]; then
        cat > "${ENV_FILE}" << EOF
ADMIN_USER=${ADMIN_USER}
ADMIN_PASS=${ADMIN_PASS}
SECRET_KEY=${SECRET_KEY}
DB_URI=mongodb://localhost/open5gs
PORT=3000
EOF
        chmod 600 "${ENV_FILE}"
        ok "webui.env written"
    else
        ok "webui.env already exists — preserving"
    fi
    phase_done 12
fi

# ══════════════════════════════════════════════════════════════════════════════
# PHASE 13 — IP forwarding & NAT
# ══════════════════════════════════════════════════════════════════════════════
banner "Phase 13 — IP forwarding & NAT"

if phase_skip 13; then
    ok "Already configured — skipping"
else
    if ! grep -q "net.ipv4.ip_forward=1" /etc/sysctl.conf 2>/dev/null; then
        echo "net.ipv4.ip_forward=1" >> /etc/sysctl.conf
        sysctl -p /etc/sysctl.conf -q
        ok "IPv4 forwarding enabled"
    else
        ok "IPv4 forwarding already enabled"
    fi

    # NAT rule for UE subnet (10.45.0.0/26 matches smf.yaml)
    if ! iptables -t nat -C POSTROUTING -s 10.45.0.0/26 ! -o ogstun -j MASQUERADE 2>/dev/null; then
        iptables -t nat -A POSTROUTING -s 10.45.0.0/26 ! -o ogstun -j MASQUERADE
        ok "NAT masquerade rule added (10.45.0.0/26)"
    else
        ok "NAT masquerade rule already present"
    fi

    netfilter-persistent save -q 2>/dev/null || true
    phase_done 13
fi

# ══════════════════════════════════════════════════════════════════════════════
# PHASE 14 — Start all services
# ══════════════════════════════════════════════════════════════════════════════
banner "Phase 14 — Starting Mason Core"

systemctl daemon-reload
systemctl start mason-core.target

info "Waiting 15 s for NFs to complete NRF registration..."
sleep 15

# ── Health check ───────────────────────────────────────────────────────────────
banner "Health check"

ALL_OK=true
for unit in mason-mongod mason-nrf mason-udr mason-udm mason-ausf \
            mason-upf mason-smf mason-amf mason-webui \
            mason-prometheus mason-grafana; do
    state=$(systemctl is-active "${unit}.service" 2>/dev/null || echo "failed")
    if [[ "${state}" == "active" ]]; then
        ok "${unit}"
    else
        err "${unit}  (${state})"
        ALL_OK=false
    fi
done

echo ""
if ip link show ogstun &>/dev/null; then
    TUN_ADDR=$(ip addr show ogstun | grep "inet " | awk '{print $2}' || echo "?")
    ok "ogstun UP  (${TUN_ADDR})"
else
    err "ogstun NOT found — UPF may not have started"
    ALL_OK=false
fi

# ── Get Pi IP for summary ──────────────────────────────────────────────────────
PI_IP=$(ip route get 1.1.1.1 2>/dev/null | awk 'NR==1{print $7}' || echo "<pi-ip>")

# ══════════════════════════════════════════════════════════════════════════════
# DONE — Print summary
# ══════════════════════════════════════════════════════════════════════════════
echo ""
if ${ALL_OK}; then
    echo -e "${BOLD}${GREEN}╔══════════════════════════════════════════════════════╗${RESET}"
    echo -e "${BOLD}${GREEN}║          Mason Core is UP and running!               ║${RESET}"
    echo -e "${BOLD}${GREEN}╚══════════════════════════════════════════════════════╝${RESET}"
else
    echo -e "${BOLD}${YELLOW}╔══════════════════════════════════════════════════════╗${RESET}"
    echo -e "${BOLD}${YELLOW}║   Mason Core started with warnings — check above     ║${RESET}"
    echo -e "${BOLD}${YELLOW}╚══════════════════════════════════════════════════════╝${RESET}"
fi

echo ""
echo -e "  ${BOLD}Access Points${RESET}"
echo "  ─────────────────────────────────────────────────────"
echo "  Web NF (subscriber portal)   http://${PI_IP}:3000"
echo "  Grafana dashboard            http://${PI_IP}:3001"
echo "  Prometheus                   http://${PI_IP}:9090"
echo ""
echo -e "  ${BOLD}Web NF Login${RESET}"
echo "  Username:  ${ADMIN_USER}"
echo "  Password:  ${ADMIN_PASS}"
echo ""
echo -e "  ${BOLD}gNB Configuration${RESET}"
echo "  AMF address:  ${PI_IP}:38412 (SCTP)"
echo "  PLMN:         MCC=${MCC}  MNC=${MNC}  TAC=${TAC}"
echo "  Slice:        SST=1 (eMBB)    DNN=internet"
echo ""
echo -e "  ${BOLD}Operations${RESET}"
echo "  Status:   sudo ./mason-core/scripts/status.sh"
echo "  Stop:     sudo systemctl stop  mason-core.target"
echo "  Start:    sudo systemctl start mason-core.target"
echo "  Logs:     journalctl -u mason-amf -f"
echo "  Bootstrap log: ${LOG_FILE}"
echo ""
echo "  Completed: $(date)"
echo ""

# ── Remind user to change the default password ────────────────────────────────
if [[ "${ADMIN_PASS}" == "mason5g" ]]; then
    echo -e "  ${YELLOW}NOTE: Change the default Web NF password before connecting to a network.${RESET}"
    echo "        Edit ${CONF_DIR}/webui.env then: sudo systemctl restart mason-webui"
    echo ""
fi
