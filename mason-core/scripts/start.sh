#!/usr/bin/env bash
# Mason Core — Start Script
# Starts dedicated mongod then all 7 NFs in dependency order.
# Works without systemd (e.g. during development/testing).
#
# Usage: sudo ./mason-core/scripts/start.sh [--foreground]
#   --foreground   Keep last NF (AMF) in the foreground (useful for testing)

set -euo pipefail

CONF_DIR="${MASON_CONF_DIR:-/etc/mason-core}"
LOG_DIR="${MASON_LOG_DIR:-/var/log/mason-core}"
PID_DIR="/run/mason-core"
MONGO_CONF="${CONF_DIR}/mongod/mongod.conf"
MONGO_DATA="/var/lib/mason-core/mongodb"

mkdir -p "${LOG_DIR}" "${PID_DIR}"

# ── Start FerretDB (MongoDB wire-protocol, SQLite backend) ────────────────────
start_ferretdb() {
    local pid_file="${PID_DIR}/mongod.pid"
    local data_dir="/var/lib/mason-core/ferretdb"
    local log="${LOG_DIR}/ferretdb.log"

    if [ -f "${pid_file}" ] && kill -0 "$(cat "${pid_file}")" 2>/dev/null; then
        echo "  ferretdb: already running (pid $(cat "${pid_file}"))"
        return 0
    fi

    echo "  Starting FerretDB (MongoDB-compatible, SQLite backend)..."
    mkdir -p "${data_dir}"
    ferretdb \
        --listen-addr=127.0.0.1:27017 \
        --handler=sqlite \
        --sqlite-url="file://${data_dir}/" \
        --log-level=warn \
        --state-dir="${data_dir}/.ferretdb-state" \
        >> "${log}" 2>&1 &
    echo $! > "${pid_file}"
    sleep 2
    if kill -0 "$(cat "${pid_file}")" 2>/dev/null; then
        echo "  ferretdb: started (pid $(cat "${pid_file}"))"
    else
        echo "  ERROR: ferretdb failed to start. Check ${log}" >&2
        exit 1
    fi
}

# ── Start dedicated mongod ─────────────────────────────────────────────────────
start_mongod() {
    local pid_file="${PID_DIR}/mongod.pid"

    mkdir -p "${MONGO_DATA}"
    chown -f mongodb:mongodb "${MONGO_DATA}" 2>/dev/null || true

    if [ -f "${pid_file}" ] && kill -0 "$(cat "${pid_file}")" 2>/dev/null; then
        echo "  mongod: already running (pid $(cat "${pid_file}"))"
        return 0
    fi

    echo "  Starting dedicated mongod (wiredTigerCacheSizeGB=0.1)..."
    mongod --config "${MONGO_CONF}" --fork
    sleep 2
    local pid
    pid=$(pgrep -f "mongod --config ${MONGO_CONF}" | head -1)
    if [ -n "${pid}" ]; then
        echo "${pid}" > "${pid_file}"
        echo "  mongod: started (pid ${pid})"
    else
        echo "  ERROR: mongod failed to start. Check ${LOG_DIR}/mongod.log" >&2
        exit 1
    fi
}

# ── Auto-detect and start DB backend ─────────────────────────────────────────
start_db() {
    if command -v ferretdb &>/dev/null; then
        start_ferretdb
    else
        start_mongod
    fi
}

start_nf() {
    local name="$1"
    local bin="/usr/bin/open5gs-${name}d"
    local conf="${CONF_DIR}/${name}.yaml"
    local log="${LOG_DIR}/${name}.log"
    local pid_file="${PID_DIR}/${name}.pid"

    if [ -f "${pid_file}" ] && kill -0 "$(cat "${pid_file}")" 2>/dev/null; then
        echo "  ${name}: already running (pid $(cat "${pid_file}"))"
        return 0
    fi

    echo "  Starting ${name}..."
    "${bin}" -c "${conf}" >> "${log}" 2>&1 &
    echo $! > "${pid_file}"
    sleep 1
    echo "  ${name}: started (pid $!)"
}

# ── Enable all units for auto-start on reboot ────────────────────────────────
enable_units() {
    echo "  Enabling mason-core.target and all NF services for auto-start..."
    systemctl enable \
        mason-core.target \
        mason-mongod.service \
        mason-nrf.service \
        mason-udr.service \
        mason-udm.service \
        mason-ausf.service \
        mason-upf.service \
        mason-smf.service \
        mason-amf.service \
        mason-webui.service \
        mason-prometheus.service \
        mason-grafana.service \
        2>/dev/null && echo "  All units enabled." || echo "  WARNING: systemctl enable failed — services will not auto-start on reboot."
}

echo "==> Starting Mason Core (max UEs: 32)"
echo "    Configs: ${CONF_DIR}"
echo "    Logs:    ${LOG_DIR}"
echo ""

# ── Enable units for boot persistence ────────────────────────────────────────
enable_units

# ── 0. Database (FerretDB or mongod, must come before UDR) ───────────────────
start_db

# ── TUN interface for UPF ─────────────────────────────────────────────────────
if ! ip link show ogstun &>/dev/null; then
    echo "  Setting up ogstun TUN device..."
    ip tuntap add name ogstun mode tun
    ip addr add 10.45.0.1/16 dev ogstun
    ip link set ogstun up
    iptables -t nat -A POSTROUTING -s 10.45.0.0/16 ! -o ogstun -j MASQUERADE
fi

# ── Start NFs in dependency order ─────────────────────────────────────────────
start_nf nrf    # 1. Service registry
sleep 1
start_nf udr    # 2. Data repository (needs mongod)
start_nf udm    # 3. Data management
start_nf ausf   # 4. Authentication
start_nf upf    # 5. User plane
start_nf smf    # 6. Session management
if [[ "${1:-}" == "--foreground" ]]; then
    echo ""
    echo "  Starting AMF in foreground (Ctrl-C to stop all)..."
    trap 'echo "Stopping..."; ./mason-core/scripts/stop.sh' INT TERM
    /usr/bin/open5gs-amfd -c "${CONF_DIR}/amf.yaml"
else
    start_nf amf  # 7. Access & mobility
fi

echo ""
echo "==> All Mason Core services running."
echo "    Check status: ./mason-core/scripts/status.sh"
echo "    View logs:    tail -f ${LOG_DIR}/*.log"
