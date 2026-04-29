#!/usr/bin/env bash
# Mason Core — OcuDu gNB Bootstrap
#
# Installs all build dependencies, downloads USRP B210 FPGA firmware,
# builds the OcuDu gNB binary, deploys an n78 / 20 MHz / B210 config
# pointing at Mason Core's AMF, then starts the gNB as a systemd service.
#
# Usage (from repo root):
#   sudo ./mason-core/scripts/bootstrap-gnb.sh
#
# Optional env overrides (all have safe defaults):
#   MCC=999  MNC=70  TAC=1
#   AMF_ADDR=<auto-detected from /etc/mason-core/amf.yaml>
#   GNB_PCI=1   TX_GAIN=80   RX_GAIN=40
#
# Re-run safely — completed phases are skipped.
# Log: /var/log/mason-core/bootstrap-gnb.log
#
# If a phase failed and you need to re-run just that phase:
#   sudo ./mason-core/scripts/bootstrap-gnb.sh --retry-phase 4

set -euo pipefail

# ── Guard: must be root ────────────────────────────────────────────────────────
if [[ "${EUID}" -ne 0 ]]; then
    echo "Run as root:  sudo $0" >&2
    exit 1
fi

# ── Handle --retry-phase N ────────────────────────────────────────────────────
STATE_DIR="/var/lib/mason-core/bootstrap-gnb"
if [[ "${1:-}" == "--retry-phase" ]]; then
    PHASE="${2:-}"
    if [[ -z "${PHASE}" ]]; then
        echo "Usage: sudo $0 --retry-phase <N>" >&2; exit 1
    fi
    rm -f "${STATE_DIR}/phase_${PHASE}"
    echo "Phase ${PHASE} state cleared — re-running bootstrap-gnb..."
fi

# ── Paths ──────────────────────────────────────────────────────────────────────
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MASON_DIR="${SCRIPT_DIR}/.."
REPO_DIR="$(cd "${MASON_DIR}/.." && pwd)"

LOG_FILE="/var/log/mason-core/bootstrap-gnb.log"
CONF_DIR="/etc/mason-core"
SYSTEMD_DIR="/etc/systemd/system"

# ── Phase tracking ─────────────────────────────────────────────────────────────
mkdir -p /var/log/mason-core "${STATE_DIR}"
exec > >(tee -a "${LOG_FILE}") 2>&1

phase_done() { touch "${STATE_DIR}/phase_${1}"; }
phase_skip() { [[ -f "${STATE_DIR}/phase_${1}" ]]; }

# ── Colour helpers ─────────────────────────────────────────────────────────────
BOLD='\033[1m'; GREEN='\033[0;32m'; YELLOW='\033[0;33m'
CYAN='\033[0;36m'; RED='\033[0;31m'; RESET='\033[0m'

banner() { echo -e "\n${BOLD}${CYAN}━━━  $*  ━━━${RESET}"; }
ok()     { echo -e "  ${GREEN}✔${RESET}  $*"; }
info()   { echo -e "  ${YELLOW}→${RESET}  $*"; }
err()    { echo -e "  ${RED}✘${RESET}  $*" >&2; }

# ── Banner ─────────────────────────────────────────────────────────────────────
echo ""
echo -e "${BOLD}╔══════════════════════════════════════════════════════╗${RESET}"
echo -e "${BOLD}║   OcuDu gNB Bootstrap — USRP B210 / n78 / 20 MHz    ║${RESET}"
echo -e "${BOLD}╚══════════════════════════════════════════════════════╝${RESET}"
echo "  Started: $(date)"
echo "  Log:     ${LOG_FILE}"
echo ""

# ── PLMN / RF parameters ──────────────────────────────────────────────────────
MCC="${MCC:-999}"
MNC="${MNC:-70}"
TAC="${TAC:-1}"
GNB_PCI="${GNB_PCI:-1}"
TX_GAIN="${TX_GAIN:-80}"
RX_GAIN="${RX_GAIN:-40}"

# PLMN string: MCC + zero-padded MNC (2 digits for MNC<100, 3 digits otherwise)
if [[ "${#MNC}" -le 2 ]]; then
    PLMN="${MCC}$(printf '%02d' "${MNC}")"
else
    PLMN="${MCC}$(printf '%03d' "${MNC}")"
fi

# ── AMF address: read from amf.yaml ngap.server.address ──────────────────────
AMF_ADDR="${AMF_ADDR:-}"
if [[ -z "${AMF_ADDR}" ]]; then
    if [[ -f "${CONF_DIR}/amf.yaml" ]]; then
        AMF_ADDR=$(awk '/ngap:/{f=1} f && /address:/{print $2; exit}' \
                   "${CONF_DIR}/amf.yaml" | tr -d ' "')
    fi
    if [[ -z "${AMF_ADDR}" ]] || [[ "${AMF_ADDR}" == "0.0.0.0" ]]; then
        AMF_ADDR=$(ip route get 1.1.1.1 2>/dev/null | awk 'NR==1{print $7}' \
                   || echo "127.0.0.1")
        info "amf.yaml has no explicit NGAP address — using host IP: ${AMF_ADDR}"
    fi
fi

ok "AMF address : ${AMF_ADDR}:38412"
echo "  PLMN       : MCC=${MCC}  MNC=${MNC}  TAC=${TAC}"
echo "  PCI        : ${GNB_PCI}"
echo "  RF gains   : TX=${TX_GAIN} dB  RX=${RX_GAIN} dB"
echo ""

# ── OcuDu source detection ────────────────────────────────────────────────────
# Search standard locations in this repo before falling back to a clone target.
OCUDU_SRC=""
for candidate in \
    "${REPO_DIR}/agentic-5g/ocudu" \
    "${REPO_DIR}/ocudu" \
    "${MASON_DIR}/../ocudu" \
    "/opt/ocudu"; do
    if [[ -f "${candidate}/CMakeLists.txt" ]]; then
        OCUDU_SRC="${candidate}"
        break
    fi
done
# Default clone destination when source is not found locally
[[ -z "${OCUDU_SRC}" ]] && OCUDU_SRC="/opt/ocudu"

BUILD_DIR="${OCUDU_SRC}/build"
GNB_BIN_DIR="${BUILD_DIR}/apps/gnb"
GNB_BIN="${GNB_BIN_DIR}/gnb"
# Config deployed alongside the binary (per user convention)
GNB_CONF_DEPLOY="${GNB_BIN_DIR}/gnb_rf_b200_tdd_n78_20mhz.yml"
# Canonical system config used by the systemd unit
GNB_CONF_SYSTEM="${CONF_DIR}/gnb.yml"

ok "OcuDu source : ${OCUDU_SRC}"
ok "Build dir    : ${BUILD_DIR}"
ok "gNB binary   : /usr/local/bin/gnb → ${GNB_BIN}"

# ══════════════════════════════════════════════════════════════════════════════
# PHASE 1 — System build dependencies
# ══════════════════════════════════════════════════════════════════════════════
banner "Phase 1 — System build dependencies"

if phase_skip 1; then
    ok "Already installed — skipping"
else
    info "Updating package lists..."
    apt-get update -qq

    info "Installing C++ build tools..."
    apt-get install -y --no-install-recommends \
        build-essential cmake ninja-build pkg-config git curl wget \
        g++ ccache python3 python3-pip python3-mako python3-requests

    info "Installing UHD (USRP Hardware Driver)..."
    apt-get install -y --no-install-recommends \
        libuhd-dev uhd-host

    info "Installing signal processing and RF libraries..."
    apt-get install -y --no-install-recommends \
        libfftw3-dev \
        libmbedtls-dev \
        libboost-program-options-dev \
        libboost-system-dev \
        libboost-thread-dev \
        libconfig++-dev \
        libsctp-dev \
        libzmq3-dev \
        libyaml-cpp-dev

    info "Installing test framework (GTest)..."
    apt-get install -y --no-install-recommends libgtest-dev

    ok "All build dependencies installed"
    phase_done 1
fi

# ══════════════════════════════════════════════════════════════════════════════
# PHASE 2 — USRP B210 FPGA firmware + USB tuning
# ══════════════════════════════════════════════════════════════════════════════
banner "Phase 2 — USRP B210 FPGA firmware"

if phase_skip 2; then
    ok "Already configured — skipping"
else
    # ── USB transfer buffer (critical for B210 USB 3.0 on Raspberry Pi) ──────
    # Default usbfs_memory_mb=16 causes "USB overflow" errors under load.
    # Setting 0 allows the kernel to allocate as needed.
    info "Tuning USB memory limit for USRP B210..."
    if [[ -f /sys/module/usbcore/parameters/usbfs_memory_mb ]]; then
        echo 0 > /sys/module/usbcore/parameters/usbfs_memory_mb
        ok "usbfs_memory_mb set to 0 (unlimited)"
    fi
    # Persist across reboots via udev/modprobe
    echo "options usbcore usbfs_memory_mb=0" \
        > /etc/modprobe.d/usrp-b210.conf
    ok "USB memory limit persisted in /etc/modprobe.d/usrp-b210.conf"

    # ── Download B210 FPGA bitfile images ────────────────────────────────────
    # -t b2xx downloads only B200/B210 images (~50 MB) instead of all images.
    B210_IMG=$(find /usr/share/uhd/images /usr/lib/uhd/images \
               -name "*b210*" 2>/dev/null | head -1 || true)

    if [[ -z "${B210_IMG}" ]]; then
        info "Downloading USRP B210 FPGA images (b2xx family)..."
        if command -v uhd_images_downloader &>/dev/null; then
            uhd_images_downloader -t b2xx
        elif [[ -f /usr/lib/uhd/utils/uhd_images_downloader.py ]]; then
            python3 /usr/lib/uhd/utils/uhd_images_downloader.py -t b2xx
        elif [[ -f /usr/share/uhd/utils/uhd_images_downloader.py ]]; then
            python3 /usr/share/uhd/utils/uhd_images_downloader.py -t b2xx
        else
            err "uhd_images_downloader not found — install uhd-host and retry"
            exit 1
        fi
    else
        ok "USRP B210 firmware already present: ${B210_IMG}"
    fi

    # Confirm image landed
    B210_IMG=$(find /usr/share/uhd/images /usr/lib/uhd/images \
               -name "*b2*" 2>/dev/null | head -1 || true)
    [[ -n "${B210_IMG}" ]] && ok "B210 firmware: ${B210_IMG}" \
                           || info "B210 firmware not found in standard paths — check manually"

    phase_done 2
fi

# ══════════════════════════════════════════════════════════════════════════════
# PHASE 3 — OcuDu source (use repo copy or clone srsRAN_Project)
# ══════════════════════════════════════════════════════════════════════════════
banner "Phase 3 — OcuDu source"

if phase_skip 3; then
    ok "OcuDu source ready — skipping"
else
    if [[ -f "${OCUDU_SRC}/CMakeLists.txt" ]]; then
        ok "OcuDu source present: ${OCUDU_SRC}"
    else
        info "OcuDu source not found locally — cloning srsRAN_Project (shallow)..."
        mkdir -p "$(dirname "${OCUDU_SRC}")"
        git clone --depth 1 \
            https://github.com/srsran/srsRAN_Project.git \
            "${OCUDU_SRC}"
        ok "OcuDu (srsRAN_Project) cloned → ${OCUDU_SRC}"
    fi
    phase_done 3
fi

# ══════════════════════════════════════════════════════════════════════════════
# PHASE 4 — Build OcuDu gNB binary
# ══════════════════════════════════════════════════════════════════════════════
banner "Phase 4 — Build OcuDu gNB  (this takes ~15–30 min on Pi)"

if phase_skip 4; then
    ok "Already built — skipping"
else
    if [[ -f "${GNB_BIN}" ]]; then
        ok "gnb binary already exists at ${GNB_BIN} — skipping compile"
    else
        info "Configuring OcuDu with CMake (Release, UHD=ON, tests=OFF)..."
        mkdir -p "${BUILD_DIR}"

        cmake -S "${OCUDU_SRC}" -B "${BUILD_DIR}" \
            -DCMAKE_BUILD_TYPE=Release \
            -DENABLE_UHD=ON \
            -DENABLE_ZEROMQ=ON \
            -DENABLE_FFTW=ON \
            -DBUILD_TESTING=OFF \
            -DCMAKE_INSTALL_PREFIX=/usr/local \
            -GNinja

        JOBS=$(nproc)
        info "Compiling gnb target with -j${JOBS}  (started $(date '+%H:%M'))..."
        # Build only the gnb target — avoids compiling cu/du/cu_cp/cu_up binaries
        ninja -C "${BUILD_DIR}" gnb -j"${JOBS}"
        ok "Build complete at $(date '+%H:%M')"
    fi

    # Install binary to system path so the systemd unit can find it
    install -m 755 "${GNB_BIN}" /usr/local/bin/gnb
    ok "gnb installed → /usr/local/bin/gnb  ($(du -sh "${GNB_BIN}" | cut -f1))"

    phase_done 4
fi

# ══════════════════════════════════════════════════════════════════════════════
# PHASE 5 — Deploy gNB config  (n78 / 20 MHz / B210 / Mason Core)
# ══════════════════════════════════════════════════════════════════════════════
banner "Phase 5 — gNB configuration  (n78 / 20 MHz / USRP B210)"

if phase_skip 5; then
    ok "Already configured — skipping"
else
    mkdir -p "${GNB_BIN_DIR}" "${CONF_DIR}"

    # Write config tuned for Mason Core + USRP B210 + n78 / 20 MHz TDD
    cat > "${GNB_CONF_DEPLOY}" << EOF
# OcuDu gNB — USRP B210 / TDD n78 / 20 MHz / 30 kHz SCS
# Mason Core:  MCC=${MCC}  MNC=${MNC}  TAC=${TAC}  PCI=${GNB_PCI}
# AMF address: ${AMF_ADDR}:38412
# Generated by bootstrap-gnb.sh  $(date)
# ──────────────────────────────────────────────────────────

# ── CU-CP → AMF (N2 / NGAP / SCTP) ──────────────────────
cu_cp:
  amf:
    addr: ${AMF_ADDR}
    port: 38412
    bind_addr: ${AMF_ADDR}
    supported_tracking_areas:
      - tac: ${TAC}
        plmn_list:
          - plmn: "${PLMN}"
            tai_slice_support_list:
              - sst: 1

# ── USRP B200/B210 RF frontend (Split 8) ─────────────────
# B210 uses the same UHD type=b200 device string as B200.
# num_recv_frames / num_send_frames increased for USB 3.0 on Pi.
ru_sdr:
  device_driver: uhd
  device_args: type=b200,num_recv_frames=64,num_send_frames=64
  clock: internal
  srate: 23.04           # 23.04 Msps → 20 MHz BW with 30 kHz SCS
  otw_format: sc12       # 12-bit over-the-wire — lower USB bandwidth
  tx_gain: ${TX_GAIN}
  rx_gain: ${RX_GAIN}

# ── Cell: TDD Band 78 / 20 MHz / 30 kHz SCS ─────────────
# dl_arfcn 632628 = 3.5 GHz (3300 + 632628*0.005 MHz = 3489.14 MHz center)
cell_cfg:
  dl_arfcn: 632628
  band: 78
  channel_bandwidth_MHz: 20
  common_scs: 30
  plmn: "${PLMN}"
  tac: ${TAC}
  pci: ${GNB_PCI}

  prach:
    prach_config_index: 1   # Format 0, period 10 ms

  pdsch:
    mcs_table: qam64

  pusch:
    mcs_table: qam64

  pucch:
    sr_period_ms: 40
    nof_cell_sr_res: 8
    nof_cell_csi_res: 8

  csi:
    csi_rs_period: 40

  ul_common:
    max_ul_grants_per_slot: 16
    max_pucchs_per_slot: 8

# ── Thread pool (Pi-optimised — leave 2 cores for mason-core) ────────────────
expert_execution:
  threads:
    main_pool:
      nof_threads: 2
      task_queue_size: 512
      backoff_period: 100

# ── Buffer pool (256 K segments — Pi memory constraint) ──
buffer_pool:
  nof_segments: 262144

# ── Logging ───────────────────────────────────────────────
log:
  filename: /var/log/mason-core/gnb.log
  all_level: warning

# ── PCAPs (disabled by default — enable for debugging) ───
pcap:
  mac_enable: false
  mac_filename: /tmp/gnb_mac.pcap
  ngap_enable: false
  ngap_filename: /tmp/gnb_ngap.pcap
EOF

    ok "Config deployed → ${GNB_CONF_DEPLOY}"

    # Also install to canonical /etc/mason-core/gnb.yml (used by systemd unit)
    install -m 644 "${GNB_CONF_DEPLOY}" "${GNB_CONF_SYSTEM}"
    ok "Config also at  → ${GNB_CONF_SYSTEM}"

    phase_done 5
fi

# ══════════════════════════════════════════════════════════════════════════════
# PHASE 6 — Systemd service unit
# ══════════════════════════════════════════════════════════════════════════════
banner "Phase 6 — Systemd service (mason-gnb.service)"

if phase_skip 6; then
    ok "Already installed — skipping"
else
    cat > "${SYSTEMD_DIR}/mason-gnb.service" << 'UNIT'
[Unit]
Description=OcuDu gNB (USRP B210 / n78 / 20 MHz)
Documentation=https://github.com/your-org/mason-core
# gNB connects to AMF via SCTP — AMF must be up first
After=network.target mason-amf.service
Wants=mason-amf.service

[Service]
Type=simple
ExecStart=/usr/local/bin/gnb -c /etc/mason-core/gnb.yml
Restart=on-failure
RestartSec=5
LimitNOFILE=65536
# Slightly elevated priority helps UHD USB transfers on Pi
Nice=-10

[Install]
WantedBy=multi-user.target
UNIT

    systemctl daemon-reload
    systemctl enable mason-gnb.service
    ok "mason-gnb.service installed and enabled for auto-start"
    phase_done 6
fi

# ══════════════════════════════════════════════════════════════════════════════
# PHASE 7 — Start gNB
# ══════════════════════════════════════════════════════════════════════════════
banner "Phase 7 — Starting OcuDu gNB"

# Require Mason Core AMF to be up — gNB NGAP handshake will fail without it
if ! systemctl is-active --quiet mason-amf.service 2>/dev/null; then
    err "mason-amf.service is NOT running."
    err "Start Mason Core first, then rerun this phase:"
    err "  sudo systemctl start mason-core.target"
    err "  sudo systemctl start mason-gnb.service"
    err "  (or: sudo $0 --retry-phase 7)"
    exit 1
fi

ok "mason-amf.service is active — proceeding"

systemctl start mason-gnb.service
info "Waiting 8 s for gNB to complete NGAP handshake with AMF..."
sleep 8

if systemctl is-active --quiet mason-gnb.service; then
    ok "mason-gnb.service: active"
else
    err "mason-gnb.service failed to start. Diagnostics:"
    err "  journalctl -u mason-gnb -n 50 --no-pager"
    err "  tail -n 50 /var/log/mason-core/gnb.log"
    exit 1
fi

# ── Summary ────────────────────────────────────────────────────────────────────
PI_IP=$(ip route get 1.1.1.1 2>/dev/null | awk 'NR==1{print $7}' || echo "<pi-ip>")

echo ""
echo -e "${BOLD}${GREEN}╔══════════════════════════════════════════════════════╗${RESET}"
echo -e "${BOLD}${GREEN}║           OcuDu gNB is UP and running!               ║${RESET}"
echo -e "${BOLD}${GREEN}╚══════════════════════════════════════════════════════╝${RESET}"
echo ""
echo -e "  ${BOLD}Radio Configuration${RESET}"
echo "  ─────────────────────────────────────────────────────"
echo "  RF frontend:    USRP B210  (USB 3.0)"
echo "  Band:           n78  (TDD, 3.5 GHz)"
echo "  Bandwidth:      20 MHz  /  30 kHz SCS"
echo "  dl_arfcn:       632628  (~3489 MHz center)"
echo "  PLMN:           ${PLMN}  (MCC=${MCC} MNC=${MNC})"
echo "  TAC:            ${TAC}     PCI: ${GNB_PCI}"
echo "  TX gain:        ${TX_GAIN} dB    RX gain: ${RX_GAIN} dB"
echo ""
echo -e "  ${BOLD}Connectivity${RESET}"
echo "  AMF:            ${AMF_ADDR}:38412  (SCTP / NGAP)"
echo "  UPF GTP-U:      10.45.0.1:2152  (via ogstun)"
echo ""
echo -e "  ${BOLD}Paths${RESET}"
echo "  Binary:         /usr/local/bin/gnb"
echo "  Config:         ${GNB_CONF_SYSTEM}"
echo "                  ${GNB_CONF_DEPLOY}"
echo "  Log:            /var/log/mason-core/gnb.log"
echo "  OcuDu source:   ${OCUDU_SRC}"
echo "  Build dir:      ${BUILD_DIR}"
echo ""
echo -e "  ${BOLD}Operations${RESET}"
echo "  Status:     sudo systemctl status mason-gnb"
echo "  Live log:   journalctl -u mason-gnb -f"
echo "              tail -f /var/log/mason-core/gnb.log"
echo "  Stop:       sudo systemctl stop mason-gnb"
echo "  Restart:    sudo systemctl restart mason-gnb"
echo "  Retry build:  sudo $0 --retry-phase 4"
echo "  Retry config: sudo $0 --retry-phase 5"
echo ""
echo -e "  ${BOLD}UE Setup${RESET}"
echo "  Point your UE to PLMN ${PLMN}  /  TAC ${TAC}  /  SST 1"
echo "  DNN: internet    UE subnet: 10.45.0.0/26"
echo ""
echo "  Bootstrap log: ${LOG_FILE}"
echo "  Completed: $(date)"
echo ""
