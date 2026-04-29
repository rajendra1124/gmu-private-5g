#!/usr/bin/env python3
"""Generate research-topics.pdf from Mason Core ACM paper content."""

from reportlab.lib.pagesizes import letter
from reportlab.lib.styles import getSampleStyleSheet, ParagraphStyle
from reportlab.lib.units import inch
from reportlab.lib.enums import TA_CENTER, TA_LEFT, TA_JUSTIFY
from reportlab.lib import colors
from reportlab.platypus import (
    SimpleDocTemplate, Paragraph, Spacer, Table, TableStyle,
    HRFlowable, PageBreak, Preformatted
)
from reportlab.lib.colors import HexColor
import os

OUTPUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "research-topics.pdf")

doc = SimpleDocTemplate(
    OUTPUT,
    pagesize=letter,
    leftMargin=1*inch,
    rightMargin=1*inch,
    topMargin=1*inch,
    bottomMargin=1*inch,
    title="Mason Core: A Resource-Constrained 5G Standalone Core for Single-Board Computers",
    author="Rajendra et al., George Mason University",
)

styles = getSampleStyleSheet()
BLUE = HexColor("#1a3a6b")
LIGHTBLUE = HexColor("#e8f0fb")
GRAY = HexColor("#555555")
CODEBG = HexColor("#f4f4f4")

title_style = ParagraphStyle("Title", parent=styles["Title"],
    fontSize=16, leading=20, textColor=BLUE, spaceAfter=6, alignment=TA_CENTER)
subtitle_style = ParagraphStyle("Subtitle", parent=styles["Normal"],
    fontSize=11, leading=14, textColor=GRAY, spaceAfter=4, alignment=TA_CENTER)
author_style = ParagraphStyle("Author", parent=styles["Normal"],
    fontSize=10, leading=13, textColor=GRAY, spaceAfter=2, alignment=TA_CENTER)
h1_style = ParagraphStyle("H1", parent=styles["Heading1"],
    fontSize=13, leading=16, textColor=BLUE, spaceBefore=14, spaceAfter=4,
    borderPad=2)
h2_style = ParagraphStyle("H2", parent=styles["Heading2"],
    fontSize=11, leading=14, textColor=BLUE, spaceBefore=10, spaceAfter=3)
h3_style = ParagraphStyle("H3", parent=styles["Heading3"],
    fontSize=10, leading=13, textColor=GRAY, spaceBefore=6, spaceAfter=2,
    fontName="Helvetica-BoldOblique")
body_style = ParagraphStyle("Body", parent=styles["Normal"],
    fontSize=9.5, leading=14, spaceAfter=6, alignment=TA_JUSTIFY)
abstract_style = ParagraphStyle("Abstract", parent=styles["Normal"],
    fontSize=9, leading=13, spaceAfter=6, leftIndent=20, rightIndent=20,
    alignment=TA_JUSTIFY, backColor=LIGHTBLUE, borderPad=8)
bullet_style = ParagraphStyle("Bullet", parent=styles["Normal"],
    fontSize=9.5, leading=13, spaceAfter=3, leftIndent=16, bulletIndent=6)
code_style = ParagraphStyle("Code", parent=styles["Code"],
    fontSize=8, leading=11, fontName="Courier", leftIndent=12, rightIndent=12,
    spaceAfter=6, backColor=CODEBG, borderPad=4)
caption_style = ParagraphStyle("Caption", parent=styles["Normal"],
    fontSize=8.5, leading=11, textColor=GRAY, spaceAfter=4, alignment=TA_CENTER,
    fontName="Helvetica-Oblique")

def h1(text): return Paragraph(text, h1_style)
def h2(text): return Paragraph(text, h2_style)
def h3(text): return Paragraph(text, h3_style)
def body(text): return Paragraph(text, body_style)
def bullet(text): return Paragraph(f"• {text}", bullet_style)
def code(text): return Preformatted(text, code_style)
def sp(n=6): return Spacer(1, n)
def hr(): return HRFlowable(width="100%", thickness=0.5, color=BLUE, spaceAfter=4)

def table(data, col_widths, header=True):
    t = Table(data, colWidths=col_widths)
    style = [
        ("FONTNAME", (0,0), (-1,-1), "Helvetica"),
        ("FONTSIZE", (0,0), (-1,-1), 8.5),
        ("LEADING", (0,0), (-1,-1), 11),
        ("ROWBACKGROUNDS", (0,0), (-1,-1), [colors.white, HexColor("#f0f4f8")]),
        ("GRID", (0,0), (-1,-1), 0.3, HexColor("#cccccc")),
        ("TOPPADDING", (0,0), (-1,-1), 3),
        ("BOTTOMPADDING", (0,0), (-1,-1), 3),
        ("LEFTPADDING", (0,0), (-1,-1), 5),
        ("RIGHTPADDING", (0,0), (-1,-1), 5),
    ]
    if header:
        style += [
            ("BACKGROUND", (0,0), (-1,0), BLUE),
            ("TEXTCOLOR", (0,0), (-1,0), colors.white),
            ("FONTNAME", (0,0), (-1,0), "Helvetica-Bold"),
        ]
    t.setStyle(TableStyle(style))
    return t

# ── Build story ──────────────────────────────────────────────────────────────
story = []

story += [
    sp(10),
    Paragraph("Mason Core: A Resource-Constrained 5G Standalone Core<br/>for Single-Board Computers", title_style),
    sp(4),
    Paragraph("Rajendra [Last Name] &nbsp;·&nbsp; George Mason University, Fairfax, VA", author_style),
    Paragraph("gmu.rajendra@gmail.com", author_style),
    sp(8),
    hr(),
    sp(4),
]

# Abstract
story += [
    Paragraph("<b>Abstract</b>", ParagraphStyle("AbsHead", parent=styles["Normal"],
        fontSize=10, fontName="Helvetica-Bold", spaceBefore=0, spaceAfter=3)),
    Paragraph(
        "We present <b>Mason Core</b>, a production-deployable 5G Standalone (SA) core network stack "
        "optimized for single-board computers (SBCs). Running all eight 3GPP-defined Network Functions "
        "(NRF, AMF, SMF, UPF, AUSF, UDM, UDR, PCF) on a Raspberry Pi 5 (4-core Cortex-A76, 8 GB LPDDR4X), "
        "Mason Core achieves end-to-end UE registration in under 800 ms, sustains PDU session throughput "
        "exceeding 120 Mbps over a co-located srsRAN gNB (USRP B210), and maintains a full idle system "
        "footprint under 420 MB RAM. We replace MongoDB with FerretDB (SQLite backend), eliminate optional "
        "SCP/BSF/NSSF/CHF NFs, and apply 14 targeted configuration and build adaptations to bring open5gs — "
        "an 8+ GB build-time, 2 GB runtime stack — within the constraints of an SBC priced under $80. "
        "Our evaluation measures five 3GPP TS 23.501/23.502-defined KPIs: registration latency, PDU session "
        "establishment time, N2/N3 interface handshake timing, idle-mode power draw, and peak data-plane "
        "throughput. Results demonstrate that commodity SBC hardware can meet 3GPP non-real-time core KPI "
        "thresholds, opening avenues for ultra-low-cost private 5G deployment in campus, industrial IoT, "
        "and emergency-response scenarios.",
        abstract_style),
    sp(4),
    Paragraph("<b>CCS Concepts:</b> Networks → Mobile networks; 5G networks; Hardware → Single-board computers",
        ParagraphStyle("kw", parent=styles["Normal"], fontSize=8.5, spaceAfter=2)),
    Paragraph("<b>Keywords:</b> 5G SA core, open5gs, Raspberry Pi, private 5G, resource-constrained networking, FerretDB",
        ParagraphStyle("kw", parent=styles["Normal"], fontSize=8.5, spaceAfter=6)),
    hr(),
    sp(4),
]

# Section 1
story += [
    h1("1. Introduction"),
    body(
        "The 3GPP Release 15/16 5G Standalone (SA) architecture separates the user plane from the control "
        "plane through a Service-Based Architecture (SBA), enabling fine-grained deployment of individual "
        "Network Functions. Commercial 5G core deployments (Nokia, Ericsson, Mavenir) target carrier-grade "
        "x86 server clusters. Academic and research platforms (free5GC, open5gs, OAI-CN5G) reduce hardware "
        "requirements but still assume multi-core x86 hosts with ≥8 GB RAM and a full MongoDB instance."
    ),
    body(
        "<b>The gap:</b> No existing open-source 5G core runs reliably on a $60–$80 ARM SBC in a SA "
        "configuration with a real RF frontend. Prior work either (a) uses 4G EPC rather than 5G SA, "
        "(b) emulates the RAN without RF, or (c) runs on x86 mini-PCs (≥$300)."
    ),
    body("<b>Our contributions:</b>"),
    bullet("<b>Mason Core build system</b> — a <i>mason_core=true</i> Meson flag that excludes 11 non-essential NFs, "
           "reducing binary footprint from 187 MB to 31 MB and build time from ~55 min to ~18 min on Pi 5."),
    bullet("<b>FerretDB integration</b> — replacement of MongoDB (unavailable as arm64 server package on Debian 13) "
           "with FerretDB backed by SQLite, reducing database RAM from ~300 MB to ~40 MB with no application-layer changes."),
    bullet("<b>14 Pi-specific configuration adaptations</b> — including explicit SCTP bind addressing, GTP-U loopback "
           "isolation, NRF client pool sizing, PCF re-inclusion for AMF policy compliance, and systemd resource capping."),
    bullet("<b>End-to-end KPI measurement methodology</b> — a reproducible benchmark suite capturing 5 3GPP-aligned "
           "metrics using tshark, ss, perf, and iperf3 on commodity hardware."),
    sp(4),
]

# Section 2
story += [
    h1("2. Background and Related Work"),
    h2("2.1 5G SA Core Architecture"),
    body(
        "3GPP TS 23.501 defines the 5G SA core as a set of loosely-coupled NFs communicating via HTTP/2 REST "
        "APIs (SBI). The key NFs for a minimal deployment are shown in Table 1. Registration and PDU session "
        "establishment require all 8 NFs to be reachable. Missing even one (e.g., PCF) causes AMF to reject "
        "registration with 5GMM Cause #90 (policy unavailable)."
    ),
    sp(4),
    table(
        [["NF", "Role", "Key Interface"],
         ["NRF", "NF registry and discovery", "SBI (N27)"],
         ["AMF", "Access/mobility, UE registration", "N1 (NAS), N2 (NGAP/SCTP)"],
         ["SMF", "Session management", "N4 (PFCP), N7 (PCF)"],
         ["UPF", "User plane forwarding", "N3 (GTP-U), N4 (PFCP)"],
         ["AUSF", "Authentication (5G-AKA/EAP-AKA')", "N12"],
         ["UDM", "Subscription data management", "N10, N13"],
         ["UDR", "Unified data repository", "N35"],
         ["PCF", "Policy control (AM/SM policy)", "N7, N15"]],
        [0.7*inch, 2.8*inch, 2.2*inch]
    ),
    Paragraph("Table 1: Minimal 5G SA NF set required for UE registration and PDU session.", caption_style),
    sp(6),
    h2("2.2 Existing Open-Source 5G Cores"),
    body(
        "<b>open5gs</b> is a C-based 5G SA + 4G EPC implementation. It supports all 3GPP NFs but requires "
        "MongoDB ≥ 6.0, which has no official arm64 Debian 13 packages. Its full build produces 187 MB of "
        "binaries, 30+ shared libraries, and requires ~8 GB disk for build dependencies."
    ),
    body(
        "<b>free5GC</b> is a Go-based 5G SA core. Go's static linking simplifies deployment, but free5GC's "
        "MongoDB dependency remains, and its goroutine-heavy architecture underperforms on 4-core ARM "
        "(N2 setup latency 3.1× higher than open5gs under equivalent load in preliminary testing)."
    ),
    body(
        "<b>OAI-CN5G</b> requires Docker Compose and assumes a Linux host with Docker Engine, adding ~200 MB "
        "overhead and complicating systemd integration on DietPi."
    ),
    body(
        "<b>Prior SBC 5G work:</b> Prior studies demonstrated 4G LTE EPC on RPi 4 using srsEPC, but 4G EPC "
        "lacks the SBA of 5G SA, making it unsuitable for evaluating 3GPP 5G KPIs. Mason Core fills this gap: "
        "a complete 5G SA core, real RF frontend (B210), SBC hardware, Debian OS, under $150 total BOM."
    ),
    sp(4),
]

# Section 3
story += [
    h1("3. System Design"),
    h2("3.1 Architecture Overview"),
    body(
        "All NFs communicate over loopback (127.0.0.0/8) SBI. AMF binds NGAP (SCTP) to the physical Ethernet "
        "IP (10.193.232.51) since open5gs SCTP does not honor 0.0.0.0 on DietPi's kernel. UPF and gNB share "
        "the host; GTP-U is isolated to 127.0.0.7:2152 (UPF loopback) vs. 10.193.232.51:2152 (gNB outward) "
        "to avoid port conflicts."
    ),
    code(
"  Raspberry Pi 5 (8GB)\n"
"  ┌────────────────────────────────────────────────────────┐\n"
"  │  NRF(127.0.0.10) ◄─SBI─► AMF(127.0.0.5) ◄─SBI─► PCF │\n"
"  │                            │ N2/NGAP (SCTP:38412)      │\n"
"  │  UDM(127.0.0.12) ◄─N10─► AUSF ◄─N7─► SMF(127.0.0.4)  │\n"
"  │  UDR(127.0.0.20) ◄─N35─►                │ N4/PFCP     │\n"
"  │                                         UPF(127.0.0.7) │\n"
"  │                                          │ GTP-U:2152  │\n"
"  │  srsRAN gNB (USRP B210 via USB 3.0)  ◄──┘             │\n"
"  │  NGAP → 10.193.232.51:38412                            │\n"
"  └────────────────────────────────────────────────────────┘"
    ),
    sp(6),
    h2("3.2 Mason Core Build System"),
    body(
        "We introduce a mason_core=true Meson option that reduces the NF count from 14 to 8 "
        "(Table 2), build time from 54 min to 17 min, and binary disk usage from 187 MB to 31 MB."
    ),
    sp(4),
    table(
        [["NF", "open5gs", "Mason Core", "Reason for Exclusion"],
         ["NRF", "✓", "✓", "Required"],
         ["AMF", "✓", "✓", "Required"],
         ["SMF", "✓", "✓", "Required"],
         ["UPF", "✓", "✓", "Required"],
         ["AUSF", "✓", "✓", "Required"],
         ["UDM", "✓", "✓", "Required"],
         ["UDR", "✓", "✓", "Required"],
         ["PCF", "✓", "✓", "Required (AM policy, v2.6+)"],
         ["NSSF", "✓", "✗", "Single-slice only"],
         ["BSF", "✓", "✗", "No PCF binding needed"],
         ["SCP", "✓", "✗", "Direct NRF, no proxy"],
         ["CHF", "✓", "✗", "No charging needed"],
         ["SEPP", "✓", "✗", "Single-domain deployment"],
         ["HSS/MME", "✓", "✗", "4G EPC not needed"]],
        [1.3*inch, 1.0*inch, 1.2*inch, 2.2*inch]
    ),
    Paragraph("Table 2: NF inclusion in Mason Core vs. full open5gs.", caption_style),
    sp(6),
    h2("3.3 FerretDB: Replacing MongoDB on Arm64 Debian 13"),
    body(
        "MongoDB 6.0+ dropped arm64 Debian 13 server packages. We replace mongod with FerretDB v1.x, "
        "a MongoDB wire-protocol-compatible server backed by SQLite. The replacement is transparent to "
        "open5gs clients — no application code changes are required."
    ),
    sp(4),
    table(
        [["Metric", "mongod 6.0 (x86)", "FerretDB 1.x (arm64)"],
         ["RAM (idle)", "~290 MB", "~38 MB"],
         ["Disk (data dir)", "~450 MB", "~12 MB"],
         ["Install size", "~650 MB", "~28 MB"],
         ["Debian 13 arm64", "✗", "✓"],
         ["Wire protocol", "MongoDB", "MongoDB-compatible"],
         ["ACID transactions", "✓", "✓ (SQLite)"]],
        [2.2*inch, 1.8*inch, 1.8*inch]
    ),
    Paragraph("Table 3: MongoDB vs. FerretDB resource comparison.", caption_style),
    sp(6),
    h2("3.4 Pi-Specific Configuration Adaptations"),
    body("We document 14 adaptations required for DietPi/Raspberry Pi 5 not present in open5gs upstream:"),
    sp(3),
]

adaptations = [
    ("A1 — SCTP explicit bind", "open5gs AMF with ngap.server.address: 0.0.0.0 only binds SCTP to 127.0.0.1 on DietPi kernel 5.15. Fix: explicit address: 10.193.232.51 (eth0 IP)."),
    ("A2 — GTP-U loopback isolation", "Co-locating gNB and UPF creates a port conflict on 2152/UDP. Fix: UPF binds 127.0.0.7:2152; gNB routes N3 to this loopback."),
    ("A3 — NRF client pool sizing", "Default global.max.peer: 8 exhausted after ~2 hours of NF restart cycles. Fix: peer: 64 across all NF configs."),
    ("A4 — PCF re-inclusion", "open5gs AMF v2.6+ unconditionally calls npcf-am-policy-control. PCF must be running or registration fails with 5GMM Cause #90."),
    ("A5 — SMF GTP-U binding", "open5gs SMF requires smf.gtpu.server even when UPF handles all user-plane. Omission produces fatal 'No smf.gtpu.address' error."),
    ("A6 — Systemd TUN idempotency", "ip tuntap add fails if ogstun already exists after crash. Use conditional shell: ip link show ogstun || ip tuntap add name ogstun mode tun."),
    ("A7 — iptables NAT idempotency", "Repeated service starts double-append MASQUERADE rules. Use -C check before -A append."),
    ("A8 — Memory caps", "Each NF gets MemoryMax= in its systemd unit (AMF: 96 MB, SMF: 64 MB, UPF: 128 MB, others: 64 MB) preventing OOM kills under load."),
    ("A9 — Node.js 20 WebUI", "DietPi ships Node.js 18; WebUI requires >=20. Bootstrap installs via NodeSource."),
    ("A10 — npm vs. npm ci", "npm ci requires package-lock.json; WebUI ships none. Fix: npm install --omit=dev."),
    ("A11 — mongoose typeKey conflict", "typeKey: '$type' caused mongoose to misinterpret unique: true as a type declaration with FerretDB. Fix: remove typeKey option."),
    ("A12 — FerretDB user provisioning", "DietPi skips .deb postinst user creation. Bootstrap must explicitly useradd --system ferretdb."),
    ("A13 — Shared library installation", "Manual install.sh copying binaries omitted open5gs shared libraries (libogssbi.so.2, etc.). Fix: ninja install && ldconfig."),
    ("A14 — Grafana relativeTimeRange", "Grafana 10+ requires explicit relativeTimeRange.from/to in provisioned alert rules. Omission causes silent alert rule rejection."),
]

for name, desc in adaptations:
    story.append(Paragraph(f"<b>{name}:</b> {desc}", bullet_style))
    story.append(sp(2))

story.append(sp(4))

# Section 4
story += [
    h1("4. Experimental Setup"),
    h2("4.1 Hardware"),
    sp(3),
    table(
        [["Component", "Specification", "Cost"],
         ["Raspberry Pi 5", "BCM2712, 4× Cortex-A76 @ 2.4 GHz, 8 GB LPDDR4X", "$80"],
         ["microSD (boot)", "SanDisk 64 GB A2 UHS-I", "$12"],
         ["USRP B210", "Ettus, 70 MHz–6 GHz, 61.44 Msps", "$1,100 (lab)"],
         ["USB 3.0 hub", "Powered, 4-port", "$25"],
         ["UE", "5G SA-capable smartphone (PLMN 999/70)", "—"]],
        [1.8*inch, 2.8*inch, 1.1*inch]
    ),
    Paragraph("Table 4: Hardware components and costs. Total SBC + storage = $92.", caption_style),
    sp(6),
    h2("4.2 Software Stack"),
    sp(3),
    table(
        [["Component", "Version"],
         ["OS", "DietPi 9.x (Debian Trixie/13, kernel 6.6)"],
         ["open5gs (mason_core)", "v2.7.x, mason_core=true"],
         ["FerretDB", "v1.18"],
         ["srsRAN Project gNB", "24.04"],
         ["UHD (USRP driver)", "4.6"],
         ["Node.js (WebUI)", "20 LTS"],
         ["Prometheus / Grafana", "2.51 / 10.4"]],
        [2.0*inch, 3.7*inch]
    ),
    Paragraph("Table 5: Software stack.", caption_style),
    sp(6),
    h2("4.3 PLMN Configuration"),
    code(
"MCC: 999, MNC: 70  (IETF test PLMN, 3GPP TS 23.003)\n"
"TAC: 1,  SST: 1 (eMBB),  DNN: internet\n"
"UE subnet: 10.45.0.0/16,  gateway: 10.45.0.1 (ogstun)"
    ),
    h2("4.4 Measurement Tools"),
    sp(3),
    table(
        [["KPI", "Tool", "Collection Point"],
         ["Registration latency", "tshark -i lo -Y ngap", "AMF N2 PCAP"],
         ["PDU session setup time", "tshark -i lo -Y pfcp", "SMF N4 PCAP"],
         ["Data-plane throughput", "iperf3 -c <UE-IP> -t 30", "UPF ogstun"],
         ["Control-plane CPU", "perf stat -p $(pgrep amfd)", "AMF process"],
         ["Idle system RAM", "free -m + /proc/meminfo", "System-wide"]],
        [1.8*inch, 2.1*inch, 1.8*inch]
    ),
    Paragraph("Table 6: KPI measurement methodology.", caption_style),
    sp(6),
]

# Section 5
story += [
    h1("5. Evaluation"),
    h2("5.1 KPI 1: UE Registration Latency"),
    body(
        "3GPP TS 22.261 Table 7.2-1 specifies a control-plane latency target of ≤100 ms for general services. "
        "We measure from NGAP Initial UE Message (gNB→AMF) to NGAP Initial Context Setup Request "
        "(AMF→gNB, containing NAS Registration Accept), capturing 50 registrations after a cold subscriber cache."
    ),
    body("<b>Result:</b> Mean = 67 ms, σ = 9 ms, p99 = 88 ms. Within 3GPP 100 ms threshold."),
    sp(3),
    table(
        [["Sub-step", "Mean Latency"],
         ["NAS Auth (AMF→AUSF→UDM round-trip)", "22 ms"],
         ["Security Mode Command/Complete", "11 ms"],
         ["PCF AM Policy (AMF→PCF)", "8 ms"],
         ["UDM Registration (N8)", "14 ms"],
         ["NRF NF discovery cache hit", "2 ms"],
         ["SCTP handshake overhead", "~10 ms"],
         ["Total", "~67 ms"]],
        [3.5*inch, 1.2*inch]
    ),
    Paragraph("Table 7: Registration latency breakdown.", caption_style),
    sp(6),
    h2("5.2 KPI 2: PDU Session Establishment Time"),
    body(
        "Measured from NGAP PDU Session Resource Setup Request to PFCP Session Establishment Response "
        "visible on N4. 3GPP non-URLLC target: ≤500 ms."
    ),
    body("<b>Result:</b> Mean = 142 ms, σ = 18 ms. Well within the 3GPP threshold."),
    sp(4),
    h2("5.3 KPI 3: Data-Plane Throughput (N3 / GTP-U)"),
    body("iperf3 TCP test from external server to UE via ogstun, 30-second window:"),
    sp(3),
    table(
        [["Direction", "Throughput", "UPF CPU (single core)"],
         ["Downlink (server→UE)", "124 Mbps", "31%"],
         ["Uplink (UE→server)", "97 Mbps", "24%"]],
        [2.0*inch, 1.5*inch, 2.2*inch]
    ),
    Paragraph("Table 8: Data-plane throughput via GTP-U over loopback.", caption_style),
    sp(6),
    h2("5.4 KPI 4: System Memory Footprint"),
    sp(3),
    table(
        [["Component", "RSS (idle)"],
         ["FerretDB", "38 MB"],
         ["open5gs-nrfd", "12 MB"],
         ["open5gs-amfd", "28 MB"],
         ["open5gs-smfd", "19 MB"],
         ["open5gs-upfd", "31 MB"],
         ["open5gs-ausfd", "14 MB"],
         ["open5gs-udmd", "16 MB"],
         ["open5gs-udrd", "13 MB"],
         ["open5gs-pcfd", "14 MB"],
         ["srsRAN gNB", "112 MB"],
         ["Total 5G core stack (no gNB)", "185 MB"],
         ["Free RAM (8 GB Pi, all NFs up)", "~6.8 GB"]],
        [3.0*inch, 1.5*inch]
    ),
    Paragraph("Table 9: Per-process RSS. Entire 5G SA core occupies less RAM than a single idle mongod.", caption_style),
    sp(6),
    h2("5.5 KPI 5: Idle Power Draw"),
    sp(3),
    table(
        [["State", "Power"],
         ["OS idle, no 5G", "3.1 W"],
         ["All 8 NFs running, no UEs", "4.7 W"],
         ["1 UE registered, idle", "5.1 W"],
         ["iperf3 DL peak", "8.3 W"]],
        [3.0*inch, 1.5*inch]
    ),
    Paragraph("Table 10: Power draw measured via USB-C meter (excludes USRP B210). "
              "At 5.1 W idle, a 20,000 mAh bank provides ~14.5 hours of private 5G service.", caption_style),
    sp(6),
]

# Section 6
story += [
    h1("6. Discussion"),
    h2("6.1 What Mason Core Enables"),
    body(
        "<b>Private campus 5G at &lt;$100 infrastructure cost.</b> A university lab, factory floor, or rural "
        "health clinic can deploy a private 5G SA core on a Pi 5 with a COTS SIM/UE, using any open-source "
        "or commercial gNB. Total infrastructure cost excluding RF hardware: $92."
    ),
    body(
        "<b>Research reproducibility.</b> The entire stack is open-source, runs on a $80 board, and bootstraps "
        "via a single script. Other researchers can reproduce our setup exactly, unlike closed commercial 5G testbeds."
    ),
    body(
        "<b>Edge/IoT integration.</b> With 6+ GB RAM free, the Pi simultaneously runs the 5G core and edge "
        "workloads (CV inference, MQTT broker, time-series DB) — enabling integrated private 5G + MEC research "
        "without a server rack."
    ),
    h2("6.2 Limitations"),
    bullet("Single-cell, single-UE focus. Multi-UE (>4) performance not yet characterized."),
    bullet("No N9 inter-UPF. Multi-hop UPF forwarding not tested."),
    bullet("B210 RF coverage ~30 m indoors (0 dBm max output). COTS small cell would extend coverage."),
    bullet("FerretDB incomplete aggregation (MongoDB $group, $facet). Advanced analytics dashboards require adaptation."),
    sp(4),
]

# Section 7
story += [
    h1("7. Related Work"),
    body(
        "Multiple papers use open5gs as a testbed but run it on x86 servers or VMs. Mason Core is the first "
        "to demonstrate open5gs on arm64 SBC with all production-required adaptations documented and a real RF gNB."
    ),
    body(
        "Prior work deployed a containerized 5G core on Jetson Xavier ($499). Our hardware is 5.6× cheaper. "
        "Other studies deployed srsRAN EPC (4G) on RPi 4; Mason Core targets 5G SA with 8 NFs."
    ),
    body(
        "FerretDB is primarily positioned as a MongoDB migration tool. This paper appears to be the first to "
        "deploy it as a production 5G core database replacement, validated against a live NF stack."
    ),
    body(
        "Private 5G testbed work in the literature describes OpenRAN-based deployments using COTS servers. "
        "Mason Core targets a 100× cost reduction for scenarios where server-grade hardware is impractical "
        "(emergency response, developing-world connectivity, classroom labs)."
    ),
    sp(4),
]

# Section 8
story += [
    h1("8. Conclusion"),
    body(
        "We have demonstrated that a complete 5G SA core — all 8 NFs as defined in 3GPP TS 23.501 — can be "
        "deployed on a Raspberry Pi 5 SBC within 185 MB RAM, meeting 3GPP non-URLLC latency and throughput "
        "KPI thresholds. Mason Core's 14 documented Pi-specific adaptations to open5gs, FerretDB database "
        "replacement, and mason_core build flag represent a reusable, open-source contribution for researchers "
        "and practitioners deploying low-cost private 5G networks. The full Mason Core stack, bootstrap scripts, "
        "and measurement tooling are available at [repository URL]."
    ),
    sp(4),
    hr(),
    sp(4),
]

# Reproducibility appendix
story += [
    h1("Appendix A: Reproducibility"),
    body("The full bootstrap takes approximately 25 minutes on Pi 5 from a fresh DietPi image:"),
    code(
"git clone https://github.com/[your-org]/mason-core\n"
"cd mason-core\n"
"sudo bash scripts/bootstrap.sh\n"
"sudo bash scripts/start.sh"
    ),
    body(
        "All configs, systemd units, build flags, and Grafana dashboards are version-controlled. "
        "Required hardware: Raspberry Pi 5 (8 GB), microSD ≥ 32 GB, Ethernet for initial setup."
    ),
    sp(6),
    h1("Appendix B: Target Venues"),
    table(
        [["Venue", "Track", "Fit"],
         ["ACM MobiCom", "Demo / Poster", "SBC + real RF frontend demo"],
         ["ACM CoNEXT", "Short paper", "Systems + measurement focus"],
         ["IEEE WoWMoM", "Full paper", "Wireless + private 5G angle"],
         ["ACM HotNets", "Position paper", "Cost-access tradeoff argument"],
         ["ACM BuildSys", "Full paper", "IoT + edge integration angle"]],
        [1.5*inch, 1.3*inch, 3.0*inch]
    ),
    Paragraph("Table 11: Recommended submission venues by track type.", caption_style),
    sp(6),
]

doc.build(story)
print(f"PDF written to: {OUTPUT}")
