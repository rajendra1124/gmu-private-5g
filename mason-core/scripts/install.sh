#!/usr/bin/env bash
# Mason Core — Install Script
# Installs NF binaries, configs, hnet keys, systemd units, and log dirs.
# Sets up the dedicated mason-mongod (NOT the system mongod.service).
# Must run as root (or with sudo).
#
# Usage: sudo ./mason-core/scripts/install.sh

set -euo pipefail

if [[ "${EUID}" -ne 0 ]]; then
    echo "ERROR: Please run as root: sudo $0" >&2
    exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MASON_DIR="${SCRIPT_DIR}/.."

# ── Smart open5gs source detection ────────────────────────────────────────────
# Honour OPEN5GS_DIR if bootstrap.sh exported it; otherwise detect automatically.
# Full-repo layout:   MASON_DIR/../open5gs   (open5gs is sibling to mason-core)
# Standalone layout:  MASON_DIR/open5gs      (cloned by bootstrap.sh Phase 8)
if [[ -n "${OPEN5GS_DIR:-}" ]]; then
    : # already set by bootstrap.sh — use it as-is
elif [[ -d "${MASON_DIR}/../open5gs/src" ]]; then
    OPEN5GS_DIR="$(cd "${MASON_DIR}/../open5gs" && pwd)"
else
    OPEN5GS_DIR="$(cd "${MASON_DIR}" && pwd)/open5gs"
fi
BUILD_DIR="${OPEN5GS_DIR}/build-mason"

CONF_DIR="/etc/mason-core"
HNET_DIR="${CONF_DIR}/hnet"
LOG_DIR="/var/log/mason-core"
DATA_DIR="/var/lib/mason-core"
SYSTEMD_DIR="/etc/systemd/system"

echo "==> Mason Core Install (max UEs: 32)"

# ── Binaries & shared libraries ───────────────────────────────────────────────
echo "--> Installing NF binaries and shared libraries (ninja install)..."
if [ ! -d "${BUILD_DIR}" ]; then
    echo "ERROR: Build directory not found: ${BUILD_DIR}" >&2
    echo "       Run ./mason-core/scripts/build.sh first." >&2
    exit 1
fi
ninja -C "${BUILD_DIR}" install
ldconfig
echo "    Binaries and libraries installed, ldconfig updated"

# ── Config directories and files ──────────────────────────────────────────────
echo "--> Installing configs to ${CONF_DIR}/..."
install -d -m 755 "${CONF_DIR}"
install -d -m 755 "${CONF_DIR}/mongod"

for nf in nrf amf smf upf ausf udm udr; do
    src="${MASON_DIR}/configs/${nf}.yaml"
    dst="${CONF_DIR}/${nf}.yaml"
    if [ -f "${dst}" ]; then
        echo "    Skipping ${nf}.yaml (already exists)"
    else
        install -m 644 "${src}" "${dst}"
        echo "    ${nf}.yaml"
    fi
done

# Install dedicated mongod config only when using mongod (not FerretDB)
if ! command -v ferretdb &>/dev/null; then
    if [ -f "${CONF_DIR}/mongod/mongod.conf" ]; then
        echo "    Skipping mongod/mongod.conf (already exists)"
    elif [ -f "${MASON_DIR}/mongod/mongod.conf" ]; then
        install -m 644 "${MASON_DIR}/mongod/mongod.conf" "${CONF_DIR}/mongod/mongod.conf"
        echo "    mongod/mongod.conf"
    fi
fi

# ── Database data directory ────────────────────────────────────────────────────
install -d -m 755 "${DATA_DIR}"
if command -v ferretdb &>/dev/null; then
    # FerretDB: data dir and ownership already set up in bootstrap Phase 3
    echo "--> FerretDB detected — database data dir managed by Phase 3, skipping."
elif id mongodb &>/dev/null; then
    echo "--> Creating MongoDB data directory ${DATA_DIR}/mongodb..."
    install -d -m 750 "${DATA_DIR}/mongodb"
    chown mongodb:mongodb "${DATA_DIR}/mongodb"
    echo "    Ownership set to mongodb:mongodb"
else
    echo "    WARNING: Neither ferretdb nor mongodb user found — check your DB install."
fi

# ── HomeNet keys (SUCI concealment) ───────────────────────────────────────────
echo "--> Setting up HomeNet keys in ${HNET_DIR}/..."
install -d -m 750 "${HNET_DIR}"

if [ ! -f "${HNET_DIR}/curve25519-1.key" ]; then
    echo "    Generating curve25519-1.key (ECIES profile A)..."
    openssl genpkey -algorithm X25519 -out "${HNET_DIR}/curve25519-1.key"
    chmod 640 "${HNET_DIR}/curve25519-1.key"
else
    echo "    curve25519-1.key already exists — skipping."
fi

if [ ! -f "${HNET_DIR}/secp256r1-2.key" ]; then
    echo "    Generating secp256r1-2.key (ECIES profile B)..."
    openssl ecparam -name prime256v1 -genkey -conv_form compressed \
        -out "${HNET_DIR}/secp256r1-2.key"
    chmod 640 "${HNET_DIR}/secp256r1-2.key"
else
    echo "    secp256r1-2.key already exists — skipping."
fi

# ── Log directory ──────────────────────────────────────────────────────────────
echo "--> Creating log directory ${LOG_DIR}/..."
install -d -m 755 "${LOG_DIR}"

# ── Systemd units ──────────────────────────────────────────────────────────────
echo "--> Installing systemd units..."
for f in "${MASON_DIR}/systemd/"*.{service,target}; do
    [ -f "${f}" ] || continue
    name="$(basename "${f}")"
    install -m 644 "${f}" "${SYSTEMD_DIR}/${name}"
    echo "    ${name}"
done

systemctl daemon-reload
systemctl enable mason-core.target
for unit in mason-mongod mason-nrf mason-udr mason-udm mason-ausf \
            mason-upf mason-smf mason-amf mason-webui \
            mason-prometheus mason-grafana; do
    systemctl enable "${unit}.service"
done

# ── Disable system mongod to avoid port conflict ──────────────────────────────
if systemctl is-enabled mongod.service &>/dev/null; then
    echo "--> Disabling system mongod.service (mason-mongod replaces it)..."
    systemctl disable --now mongod.service || true
fi

# ── IP forwarding ──────────────────────────────────────────────────────────────
if ! grep -q "net.ipv4.ip_forward=1" /etc/sysctl.conf 2>/dev/null; then
    echo "--> Enabling IPv4 forwarding..."
    echo "net.ipv4.ip_forward=1" >> /etc/sysctl.conf
    sysctl -p /etc/sysctl.conf
fi

echo ""
echo "==> Mason Core installed."
echo ""
if command -v ferretdb &>/dev/null; then
    echo "  Database: FerretDB (MongoDB-compatible, SQLite backend)"
    echo "  Data dir: ${DATA_DIR}/ferretdb"
else
    echo "  Database: mongod (dedicated mason-mongod.service)"
    echo "  Data dir: ${DATA_DIR}/mongodb"
fi
echo "  Binaries: /usr/bin/open5gs-{nrf,amf,smf,upf,ausf,udm,udr}d"
echo "  Config:   ${CONF_DIR}/"
echo "  Max UEs:  32"
echo ""
echo "Start:   sudo systemctl start mason-core.target"
echo "Status:  sudo ./mason-core/scripts/status.sh"
echo ""
echo "NOTE: Edit /etc/mason-core/amf.yaml to set your PLMN (mcc/mnc/tac)"
echo "      before starting."
