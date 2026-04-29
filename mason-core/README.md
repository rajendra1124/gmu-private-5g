# Mason Core — Lightweight 5G SA Core for Single-Board Computers

Mason Core is a production-deployable **5G Standalone (SA) core network** built on
[Open5GS](https://open5gs.org), optimised for **Raspberry Pi 4/5** and other ARM64
single-board computers. It runs all 7 essential 3GPP NFs in under **200 MB RAM**,
bootstraps from a single script, and pairs directly with the **OcuDu gNB** (USRP B210)
for a complete private 5G testbed costing under $150 in compute + storage.

> **Research context** — George Mason University private 5G testbed.
> Platform: Raspberry Pi 5 (8 GB) · OS: DietPi / Debian Bookworm (arm64) · RF: USRP B210

---

## Architecture

### Network Function Stack

Open5GS ships 17 NFs. Mason Core compiles and runs 7.

```
 ┌────────────────────────────────────────────────────────────────┐
 │                    Mason Core 5G SA                            │
 │                                                                │
 │   ┌─────┐   ┌─────┐   ┌──────┐   ┌─────┐                     │
 │   │ NRF │   │ UDR │   │ UDM  │   │AUSF │   (service registry  │
 │   │.10  │   │.20  │   │ .12  │   │ .11 │    + data layer)     │
 │   └──┬──┘   └──┬──┘   └──┬───┘   └──┬──┘                     │
 │      │  SBI (HTTP/2)      │          │                         │
 │   ┌──┴──────────────────────────────┴──┐                      │
 │   │              AMF  .5               │ ◄── NGAP / SCTP N2   │
 │   └──────────────┬─────────────────────┘     (from gNB)        │
 │                  │ N11 SBI                                      │
 │   ┌──────────────┴─────────────────────┐                      │
 │   │              SMF  .4               │                       │
 │   └──────────────┬─────────────────────┘                      │
 │                  │ N4 / PFCP                                    │
 │   ┌──────────────┴─────────────────────┐                      │
 │   │              UPF  .7               │ ◄── GTP-U N3          │
 │   └──────────────┬─────────────────────┘     (from gNB)        │
 │                  │ ogstun (TUN)                                 │
 └──────────────────┼────────────────────────────────────────────┘
                    │
                Internet / UE subnet 10.45.0.0/26
```

All SBI communication uses loopback (`127.0.0.x`). NGAP and GTP-U use the
Pi's physical Ethernet IP.

### NF Address Map

| NF | SBI Address | Port | Role |
|----|------------|------|------|
| NRF | 127.0.0.10 | 7777 | Service registry — all NFs register here |
| AMF | 127.0.0.5 | 7777 | UE registration, authentication, mobility (N1/N2) |
| SMF | 127.0.0.4 | 7777 | PDU session management, PFCP control (N4/N11) |
| UPF | 127.0.0.7 | — | User-plane forwarding, GTP-U encap/decap (N3/N4) |
| AUSF | 127.0.0.11 | 7777 | 5G-AKA / EAP-AKA' authentication (N12) |
| UDM | 127.0.0.12 | 7777 | Subscription data management (N10/N13) |
| UDR | 127.0.0.20 | 7777 | Unified data repository, MongoDB client (N35) |

**Excluded NFs** (not compiled or started):
PCF, SCP, SEPP, NSSF, BSF, MME, HSS, SGW-C, SGW-U, PCRF

> PCF is excluded and AMF is configured for local policy fallback — UE
> registration completes without a running PCF instance.

### NF Startup Order

```
NRF  →  UDR  →  UDM  →  AUSF  →  UPF  →  SMF  →  AMF
  \_____________________________ all register with NRF ___/
```

### Default PLMN

| Parameter | Value |
|-----------|-------|
| MCC | 999 |
| MNC | 70 |
| TAC | 1 |
| SST | 1 (eMBB) |
| DNN | internet |
| UE subnet | 10.45.0.0/26 |

---

## Hardware Requirements

### Mason Core (5G core only)

| Component | Minimum | Recommended |
|-----------|---------|-------------|
| Board | Raspberry Pi 4 (2 GB) | Raspberry Pi 4/5 (4–8 GB) |
| OS | Raspberry Pi OS Bookworm 64-bit | DietPi / Debian Bookworm (arm64) |
| Storage | 16 GB SD Class 10 | 32 GB SD or USB SSD |
| Network | Ethernet | Ethernet (WiFi for backhaul only) |

### Mason Core + OcuDu gNB (full testbed)

| Component | Specification |
|-----------|--------------|
| Raspberry Pi 5 | 4× Cortex-A76 @ 2.4 GHz, 8 GB LPDDR4X |
| USRP B210 | Ettus, 70 MHz–6 GHz, 61.44 Msps, USB 3.0 |
| USB 3.0 hub | Powered, 4-port |
| UE | 5G SA-capable smartphone (PLMN 999/70) |

---

## Installation

### Option A — One-command bootstrap (recommended)

Installs all dependencies, builds open5gs with `mason_core=true`, configures
systemd services, and starts the core. Re-run safely at any time — completed
phases are skipped.

```bash
git clone https://github.com/your-org/gmu-private-5g.git
cd gmu-private-5g

# Install and start Mason Core 5G SA
sudo ./mason-core/scripts/bootstrap.sh

# Install and start OcuDu gNB (USRP B210 / n78 / 20 MHz)
# Run AFTER bootstrap.sh completes
sudo ./mason-core/scripts/bootstrap-gnb.sh
```

Both scripts support `--retry-phase N` to re-run a specific failed phase:

```bash
sudo ./mason-core/scripts/bootstrap.sh    --retry-phase 8   # rebuild NFs
sudo ./mason-core/scripts/bootstrap-gnb.sh --retry-phase 4   # rebuild gNB
```

Bootstrap phases — **Mason Core** (`bootstrap.sh`):

| Phase | Action |
|-------|--------|
| 0 | Detect hardware (Pi 4/5, RAM, OS, MongoDB version) |
| 1 | Create swap file to prevent OOM during build |
| 2 | Install APT build dependencies |
| 3 | Install database (FerretDB on Debian 13 · MongoDB on Debian ≤12/Ubuntu) |
| 4 | Install Node.js 20 LTS |
| 5 | Install Prometheus + Node Exporter |
| 6 | Install Grafana |
| 7 | Load kernel modules (`tun`, `sctp`) |
| 8 | Clone open5gs, apply `mason_core` patch, build 7 NF binaries (~20–30 min) |
| 9 | Install binaries, configs, systemd units, HomeNet keys |
| 10 | Write PLMN (MCC/MNC/TAC) into `amf.yaml` and `nrf.yaml` |
| 11 | Deploy Prometheus + Grafana configs |
| 12 | Install WebUI Node.js dependencies |
| 13 | Enable IP forwarding + NAT masquerade rule |
| 14 | Start `mason-core.target` and run health check |

Bootstrap phases — **OcuDu gNB** (`bootstrap-gnb.sh`):

| Phase | Action |
|-------|--------|
| 1 | Install APT dependencies (UHD, FFTW, mbedTLS, Boost, ZMQ, yaml-cpp) |
| 2 | Tune USB memory limit for B210 · download USRP B210 FPGA firmware |
| 3 | Locate OcuDu source in repo or clone srsRAN_Project |
| 4 | Build `gnb` binary with CMake/Ninja — Release, UHD=ON, tests=OFF (~15–30 min) |
| 5 | Write n78/20 MHz/B210 config (AMF addr auto-read from `amf.yaml`) |
| 6 | Install and enable `mason-gnb.service` |
| 7 | Start gNB and verify NGAP handshake with AMF |

### Option B — Manual step-by-step

See [INSTALL.md](INSTALL.md) for a full 21-step manual installation guide
covering each dependency, build command, and config file individually.

### Option C — Custom PLMN

Override the defaults with environment variables before running bootstrap:

```bash
sudo MCC=001 MNC=01 TAC=7 ./mason-core/scripts/bootstrap.sh
```

---

## Configuration Files

All runtime configs are installed to `/etc/mason-core/`.

```
/etc/mason-core/
├── amf.yaml        # AMF — PLMN, NGAP bind address, security algorithms
├── smf.yaml        # SMF — DNN, UE subnet, PFCP, DNS
├── upf.yaml        # UPF — GTP-U, ogstun, UE pool
├── nrf.yaml        # NRF — PLMN serving list
├── ausf.yaml       # AUSF — SBI bind
├── udm.yaml        # UDM — HomeNet key paths
├── udr.yaml        # UDR — MongoDB/FerretDB connection string
├── gnb.yml         # OcuDu gNB — AMF addr, RF params, cell config
├── hnet/
│   ├── curve25519-1.key    # SUCI concealment key (ECIES profile A)
│   └── secp256r1-2.key     # SUCI concealment key (ECIES profile B)
├── mongod/
│   └── mongod.conf         # Pi-tuned: wiredTigerCacheSizeGB=0.1
└── webui.env               # Subscriber portal credentials
```

### Changing the PLMN after install

```bash
# Edit AMF
sudo nano /etc/mason-core/amf.yaml
# Change mcc/mnc/tac values under guami/tai/plmn_support

# Edit NRF
sudo nano /etc/mason-core/nrf.yaml
# Change mcc/mnc under nrf.serving

# Restart affected NFs
sudo systemctl restart mason-nrf mason-amf
```

### Changing the gNB AMF address

```bash
sudo nano /etc/mason-core/gnb.yml
# Edit cu_cp.amf.addr and cu_cp.amf.bind_addr

sudo systemctl restart mason-gnb
```

---

## Starting and Stopping

```bash
# Start everything (core + monitoring + WebUI)
sudo systemctl start mason-core.target

# Start gNB separately (requires core to be up first)
sudo systemctl start mason-gnb.service

# Stop gNB
sudo systemctl stop mason-gnb.service

# Stop core
sudo systemctl stop mason-core.target

# Restart a single NF (e.g. after editing its config)
sudo systemctl restart mason-amf.service
```

---

## Verification

### 1. Core NF health check

```bash
sudo ./mason-core/scripts/status.sh
```

Expected output:

```
==> Mason Core NF Status

NF         STATUS   PID        MEM      LAST LOG LINE
---------- -------- ---------- -------- --------------------
ferretdb   RUNNING  1234       38MB     ...
nrf        RUNNING  1301       12MB     ...
udr        RUNNING  1344       13MB     ...
udm        RUNNING  1389       16MB     ...
ausf       RUNNING  1421       14MB     ...
upf        RUNNING  1468       31MB     ...
smf        RUNNING  1512       19MB     ...
amf        RUNNING  1567       28MB     ...

  ogstun:  UP  (10.45.0.1/26)

  All NFs are RUNNING.
```

### 2. Verify individual service status

```bash
# Check any specific NF
sudo systemctl status mason-amf.service

# Check all core services at once
for u in mason-mongod mason-nrf mason-udr mason-udm \
          mason-ausf mason-upf mason-smf mason-amf; do
    printf "%-20s %s\n" "${u}" "$(systemctl is-active ${u}.service)"
done
```

### 3. Verify NRF registrations

All NFs self-register with NRF on startup. Confirm they appear in its registry:

```bash
curl -s http://127.0.0.10:7777/nnrf-nfm/v1/nf-instances | \
    python3 -m json.tool | grep '"nfType"'
```

Expected output includes entries for: `AMF`, `SMF`, `UPF`, `AUSF`, `UDM`, `UDR`.

### 4. Verify TUN interface (UPF data plane)

```bash
ip link show ogstun
ip addr show ogstun
```

Expected:

```
ogstun: <POINTOPOINT,MULTICAST,NOARP,UP,LOWER_UP> ...
    inet 10.45.0.1/26 ...
```

### 5. Verify OcuDu gNB

```bash
# Service status
sudo systemctl status mason-gnb.service

# Live gNB log (shows NGAP handshake with AMF)
journalctl -u mason-gnb -f

# Or tail the log file
tail -f /var/log/mason-core/gnb.log
```

A successful NGAP handshake produces a log line similar to:

```
[INFO] [GNB] NG setup successful — AMF: MasonCore (region 2, set 1)
```

### 6. Verify UE registration

After connecting a UE to the gNB:

```bash
# AMF log shows Registration Accept
journalctl -u mason-amf --no-pager | grep -i "registration"

# SMF log shows PDU session
journalctl -u mason-smf --no-pager | grep -i "session"

# UPF ogstun shows traffic
sudo tcpdump -i ogstun -n -c 20
```

A registered UE receives an IP from the `10.45.0.0/26` pool and traffic
appears on `ogstun`. Test internet connectivity from the UE:

```bash
# From the UE
ping 8.8.8.8
```

### 7. Verify subscriber database

```bash
# List registered subscribers (FerretDB / MongoDB)
mongosh open5gs --eval "db.subscribers.find({},{imsi:1,_id:0}).pretty()"
```

### 8. Monitoring dashboard

Open Grafana in a browser:

```
http://<pi-ip>:3001
```

Default login: **admin / mason5g**

The **Mason Core 5G Overview** dashboard shows:
- Live attached UEs and gNB count
- AMF registration rate and authentication counters
- PDU session creation rate
- GTP-U packet rate and throughput by QFI
- UPF data-plane throughput (Mbps)
- Raspberry Pi CPU, RAM, and temperature

Check Prometheus targets are all `UP`:

```bash
curl -s http://localhost:9090/api/v1/targets | \
    python3 -m json.tool | grep -E '"health"|"job"'
```

---

## Subscriber Portal (WebUI)

```
http://<pi-ip>:3000
```

Default login: **admin / mason5g**

Register a subscriber (SIM card):

| Field | Example | Notes |
|-------|---------|-------|
| IMSI | `999700000000001` | Must match physical SIM |
| K | `465B5CE8B199B49FAA5F0A2EE238A6BC` | 128-bit auth key |
| OPc | `E8ED289DEBA952E4283B54E88E6183CA` | Operator code |
| SST | `1` (eMBB) | Must match gNB slice config |
| DNN | `internet` | Must match gNB DNN |

> Change the default password before connecting to a network:
> edit `/etc/mason-core/webui.env` then `sudo systemctl restart mason-webui`.

---

## Port Reference

| Service | Bind | Port | Protocol |
|---------|------|------|----------|
| AMF NGAP | `<eth0 IP>` | 38412 | SCTP |
| UPF GTP-U (N3) | `127.0.0.7` | 2152 | UDP |
| NRF SBI | `127.0.0.10` | 7777 | HTTP/2 |
| AMF SBI | `127.0.0.5` | 7777 | HTTP/2 |
| SMF SBI | `127.0.0.4` | 7777 | HTTP/2 |
| AUSF SBI | `127.0.0.11` | 7777 | HTTP/2 |
| UDM SBI | `127.0.0.12` | 7777 | HTTP/2 |
| UDR SBI | `127.0.0.20` | 7777 | HTTP/2 |
| UPF PFCP | `127.0.0.7` | 8805 | UDP |
| MongoDB / FerretDB | `127.0.0.1` | 27017 | TCP |
| Subscriber WebUI | `0.0.0.0` | 3000 | HTTP |
| Grafana | `0.0.0.0` | 3001 | HTTP |
| Prometheus | `0.0.0.0` | 9090 | HTTP |

---

## Logs

```bash
# Follow a specific NF in real time
journalctl -u mason-amf -f
journalctl -u mason-smf -f
journalctl -u mason-gnb -f

# View last 50 lines of any NF
journalctl -u mason-upf -n 50 --no-pager

# Log files (also written to disk)
tail -f /var/log/mason-core/amf.log
tail -f /var/log/mason-core/gnb.log

# Bootstrap logs
cat /var/log/mason-core/bootstrap.log
cat /var/log/mason-core/bootstrap-gnb.log
```

---

## Troubleshooting

**AMF does not start — "SCTP bind failed"**
```bash
sudo modprobe sctp
echo "sctp" | sudo tee -a /etc/modules
sudo systemctl restart mason-amf
```

**UPF does not start — "cannot open /dev/net/tun"**
```bash
sudo modprobe tun
echo "tun" | sudo tee -a /etc/modules
sudo systemctl restart mason-upf
```

**gNB cannot reach AMF — "NGAP connection refused"**
```bash
# Confirm AMF is bound on the correct IP
ss -lnp | grep 38412
# If empty, check /etc/mason-core/amf.yaml ngap.server.address
# It must be the Pi's eth0 IP, not 127.0.0.1
```

**USRP B210 USB overflow errors**
```bash
# Check current memory limit
cat /sys/module/usbcore/parameters/usbfs_memory_mb
# Set unlimited (bootstrap-gnb.sh does this automatically)
echo 0 | sudo tee /sys/module/usbcore/parameters/usbfs_memory_mb
```

**UE registration fails — 5GMM cause code**
```bash
# Check AMF log for the reject cause
journalctl -u mason-amf --no-pager | grep -i "reject\|cause\|fail"
# Check subscriber is registered in WebUI (http://<pi-ip>:3000)
# Verify PLMN in gnb.yml matches amf.yaml (MCC/MNC/TAC)
```

**WebUI "MongoDB connection failed"**
```bash
sudo systemctl status mason-mongod
sudo journalctl -u mason-mongod -n 30 --no-pager
```

---

## Repository Structure

```
gmu-private-5g/
├── mason-core/                  # This repo — 5G core
│   ├── configs/                 # NF YAML configs (amf, smf, upf, nrf, ...)
│   ├── monitoring/              # Prometheus rules + Grafana dashboard
│   ├── mongod/                  # Pi-tuned mongod.conf
│   ├── scripts/
│   │   ├── bootstrap.sh         # One-command core installer
│   │   ├── bootstrap-gnb.sh     # One-command gNB installer (OcuDu + B210)
│   │   ├── start.sh             # Start without systemd (dev/testing)
│   │   ├── stop.sh              # Stop all NFs
│   │   ├── status.sh            # Show NF status + memory
│   │   ├── build.sh             # Build open5gs NF binaries only
│   │   └── install.sh           # Install binaries + configs + systemd units
│   ├── systemd/                 # Systemd service units
│   │   ├── mason-core.target
│   │   ├── mason-nrf.service
│   │   ├── mason-amf.service
│   │   └── ...
│   ├── webui/                   # Open5GS subscriber portal (Node.js)
│   ├── requirements.txt         # Python + system dependency reference
│   ├── INSTALL.md               # Manual step-by-step install guide
│   └── README.md                # This file
├── open5gs/                     # open5gs source (patched for mason_core)
└── agentic-5g/
    └── ocudu/                   # OcuDu gNB source (srsRAN-derived)
        └── configs/
            └── gnb_rf_b200_tdd_n78_20mhz.yml  # n78 / 20 MHz / B210 base config
```

---

## What Changed vs Vanilla Open5GS

| Component | Change |
|-----------|--------|
| `meson_options.txt` | Added `mason_core` boolean build flag |
| `src/meson.build` | Gates PCF, NSSF, BSF, SCP, SEPP, MME, HSS, SGW-C, SGW-U, PCRF behind `mason_core=false` |
| `configs/amf.yaml` | PCF client removed — local AM policy fallback; NGAP bound to eth0 IP |
| `configs/smf.yaml` | No PCF client; static session config with DNN + subnet |
| All NF configs | `max.ue=32`, `max.peer=64`, `level=warn`, IPv4-only, no SCP routing |

No open5gs C source code is modified — Mason Core is purely a build-time
flag (`mason_core=true`) plus Pi-tuned YAML configs.

---

## License

Open5GS is licensed under [AGPL-3.0](https://github.com/open5gs/open5gs/blob/main/LICENSE).
Mason Core build scripts and configs: MIT.
OcuDu / srsRAN Project: [BSD-3-Clause](https://github.com/srsran/srsRAN_Project/blob/main/LICENSE).
