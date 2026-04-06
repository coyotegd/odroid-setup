# Odroid N2+ Satellite Hosts — Setup & Deployment Scripts

Automated setup scripts for two **Hardkernel Odroid N2+** single-board computers that serve as dedicated Docker hosts alongside a Ugreen DXP 2800 NAS.

## How This Repo Fits

This is one of three repos that document and deploy the homelab:

```
┌─────────────────────────────────────┐
│  ugreen-dxp2800-homelab             │  Early-stage NAS reference
│  (Steps 1–7: HA, NPM, HTTPS,       │  ── documents ──
│   HACS, ESPHome, sidebar)           │
└─────────────────────────────────────┘
                 │
                 ▼
┌─────────────────────────────────────┐
│  nas-ha-home-lab                    │  Full current NAS reference
│  (Steps 1–12: + Zigbee, Z-Wave,    │  ── documents ──
│   Thread/Matter, Odroids)           │  Includes Odroid compose files
└─────────────────────────────────────┘  and architecture overview
                 │
                 ▼
┌─────────────────────────────────────┐
│  odroid-setup  ◄── THIS REPO        │  Deployment scripts
│  (setup.sh scripts that run         │  ── executes ──
│   ON the Odroids themselves)        │  Runs on each Odroid to
└─────────────────────────────────────┘  bootstrap from bare Ubuntu
```

**The first two repos document the architecture.** This repo **executes** the Odroid portion — you SCP the folder to a fresh Odroid and run `setup.sh` to go from bare Ubuntu Server to a fully deployed Docker host in one shot.

The `nas-ha-home-lab` repo contains sanitized copies of the Odroid compose files and `daemon.json` for reference. This repo contains the actual deployment versions with setup automation.

---

## Directory Structure

```
odroid-setup/
├── README.md                 ← this file
├── nas-side/
│   └── setup-nfs.sh          ← run on NAS — creates media dirs + NFS export
├── odroid1/
│   ├── .env.example          ← environment variables template
│   ├── daemon.json            ← Docker engine config (SD card data-root)
│   ├── docker-compose.yml     ← all Odroid #1 services
│   └── setup.sh               ← full setup script (run on Odroid #1)
└── odroid2/
    ├── .env.example           ← environment variables template
    ├── daemon.json             ← Docker engine config (SD card data-root)
    ├── docker-compose.yml      ← all Odroid #2 services
    └── setup.sh                ← full setup script (run on Odroid #2)
```

---

## Hardware

| Detail        | Value                                          |
|---------------|-------------------------------------------------|
| Board         | Hardkernel Odroid N2+ (aarch64)                 |
| OS            | Ubuntu Server 22.04 LTS (Jammy) on eMMC         |
| Boot media    | 64GB eMMC module                                |
| Docker media  | 128GB Samsung Pro Endurance microSD (ext4)       |
| Network       | Gigabit Ethernet, static IP via DHCP reservation |

### Why a separate SD card for Docker?

The eMMC is the boot drive. Docker's image pulls, layer writes, and container logs generate significant I/O. Putting Docker's data-root on a separate SD card keeps the boot drive clean and makes it easy to wipe Docker without touching the OS.

---

## Services

### Odroid #1 — Network Core

| Service        | Port(s)              | Notes                              |
|----------------|----------------------|------------------------------------|
| AdGuard Home   | 53 (DNS), 8053 (UI)  | Disable `systemd-resolved` first   |
| Grist          | 8484                 | Self-hosted spreadsheet/database   |
| Vaultwarden    | 8001                 | Self-hosted Bitwarden              |
| Beszel Hub     | 8090                 | Server monitoring dashboard        |
| Beszel Agent   | 45876 (host network) | Reports to hub on same machine     |
| Portainer      | 9443 (HTTPS)         | Docker management UI               |

### Odroid #2 — Media Server

| Service        | Port(s)              | Notes                              |
|----------------|----------------------|------------------------------------|
| Jellyfin       | 8096                 | Media via NFS from NAS             |
| Beszel Agent   | 45876 (host network) | Reports to hub on Odroid #1        |
| Portainer      | 9443 (HTTPS)         | Docker management UI               |

---

## Quick Start

### Prerequisites

- Fresh Ubuntu Server 22.04 on each Odroid N2+ eMMC
- 128GB microSD card inserted in each Odroid
- Static IP assigned via DHCP reservation (router side)
- SSH access to each Odroid
- For Odroid #2: NFS export configured on NAS (run `nas-side/setup-nfs.sh` first)

### Deploy Odroid #1

```bash
# 1. On the NAS — edit the environment template
cd /path/to/odroid-setup/odroid1
cp .env.example .env
nano .env                    # Set YOUR_ODROID1_IP, VW_ADMIN_TOKEN, etc.

# 2. SCP the folder to the Odroid
scp -r odroid1/* YOUR_USER@YOUR_ODROID1_IP:~/

# 3. SSH to the Odroid and run setup
ssh YOUR_USER@YOUR_ODROID1_IP
chmod +x setup.sh && sudo ./setup.sh
```

### Deploy Odroid #2

```bash
# 0. On the NAS — set up NFS export (one-time)
sudo ./nas-side/setup-nfs.sh

# 1. Edit the environment template
cd /path/to/odroid-setup/odroid2
cp .env.example .env
nano .env                    # Set YOUR_ODROID2_IP, NAS_IP, etc.

# 2. SCP to Odroid #2
scp -r odroid2/* YOUR_USER@YOUR_ODROID2_IP:~/

# 3. SSH and run
ssh YOUR_USER@YOUR_ODROID2_IP
chmod +x setup.sh && sudo ./setup.sh
```

---

## What setup.sh Does

Both scripts follow the same phase structure. Odroid #2 has an extra NFS phase.

### Odroid #1 Phases

| Phase | What it does |
|-------|-------------|
| 1. System update | `apt update && apt upgrade` |
| 2. Prepare SD card | Detects SD (`mmcblk1`), partitions GPT, formats ext4, mounts at `/mnt/docker`, adds to fstab, creates appdata dirs |
| 3. Install Docker | Adds Docker's official APT repo, installs Docker CE + Compose plugin, adds user to docker group |
| 4. Configure Docker | Stops Docker, copies `daemon.json` (sets data-root to `/mnt/docker`), restarts, verifies |
| 5. Deploy services | Runs `docker compose pull && docker compose up -d` from the user's home directory |

### Odroid #2 Phases

| Phase | What it does |
|-------|-------------|
| 1–4 | Same as Odroid #1 |
| 5. NFS mount | Installs `nfs-common`, creates `/mnt/nas_media`, adds NFS mount to fstab (systemd automount), tests mount |
| 6. Deploy services | Same as Odroid #1 phase 5 |

### Idempotent Design

The scripts are safe to re-run:
- SD card partitioning is skipped if `/mnt/docker` is already mounted
- Docker install is skipped if `docker` command exists
- fstab entries are checked before appending
- `usermod -aG docker` is a no-op if already in group

---

## Post-Setup Checklist

### Odroid #1

- [ ] Complete AdGuard Home initial setup at `http://YOUR_ODROID1_IP:3000` (one-time wizard)
- [ ] Set your router's primary DNS to `YOUR_ODROID1_IP`
- [ ] Create Vaultwarden account at `http://YOUR_ODROID1_IP:8001`
- [ ] Set `VW_SIGNUPS_ALLOWED=false` in `.env`, then `docker compose up -d`
- [ ] Log into Beszel hub at `http://YOUR_ODROID1_IP:8090`, create admin account
- [ ] Generate Beszel agent key for Odroid #1 → paste into `.env` as `BESZEL_KEY_ODROID1` → `docker compose up -d`
- [ ] Generate Beszel agent key for Odroid #2 → save for Odroid #2 setup

### Odroid #2

- [ ] Complete Jellyfin setup wizard at `http://YOUR_ODROID2_IP:8096`
- [ ] Add media libraries: `/media/movies`, `/media/tv`, `/media/music`
- [ ] Paste Beszel agent key into `.env` as `BESZEL_KEY_ODROID2` → `docker compose up -d`
- [ ] Verify NFS media is visible: `ls /mnt/nas_media/`

### NAS-Side (Home Assistant)

- [ ] Add sidebar panels for Odroid services (see `nas-ha-home-lab` repo for `panel_custom` config)
- [ ] Add Beszel agent for the NAS itself in the Beszel hub

---

## NAS-Side NFS Setup

`nas-side/setup-nfs.sh` runs on the **NAS** (not the Odroids). It:

1. Creates `/volume1/Media/{movies,tv,music}/`
2. Installs `nfs-kernel-server` if missing
3. Adds a read-only NFS export for your LAN subnet
4. Reloads exports and enables the NFS service

Run this **before** deploying Odroid #2 — the Jellyfin container expects NFS media at `/mnt/nas_media/`.

---

## Docker Engine Config

Both Odroids use the same `daemon.json`:

```json
{
  "data-root": "/mnt/docker",
  "log-driver": "json-file",
  "log-opts": {
    "max-size": "10m",
    "max-file": "3"
  }
}
```

- **data-root**: All Docker data lives on the SD card, not the eMMC boot drive
- **log rotation**: Prevents log files from consuming the SD card

---

## Troubleshooting

| Problem | Solution |
|---------|----------|
| `No SD card detected` | Insert microSD, verify with `lsblk`. eMMC is `mmcblk0`, SD is `mmcblk1` |
| Docker Root Dir wrong after setup | Check `/etc/docker/daemon.json` exists, restart Docker: `sudo systemctl restart docker` |
| NFS mount fails on Odroid #2 | Run `nas-side/setup-nfs.sh` on NAS first. Verify: `showmount -e YOUR_NAS_IP` |
| AdGuard port 53 conflict | Disable systemd-resolved: `sudo systemctl disable --now systemd-resolved` |
| `docker compose` not found | Install Docker from official repo (not `docker.io` snap). The setup script handles this |
| Services start but can't reach them | Log out and back in for docker group membership, or use `sudo docker compose` |

---

## License

This project is provided as-is for reference purposes. Use at your own risk.
