#!/usr/bin/env bash
# =============================================================================
# Odroid #2 (Media Server) — Full Setup Script
# =============================================================================
# Run on Odroid #2 after fresh Ubuntu Server 22.04 on eMMC.
# IP is assigned via DHCP reservation on your router (not netplan).
#
# Before running:
#   1. SCP the odroid2/ folder from the NAS to ~/
#      scp -r YOUR_USER@YOUR_NAS_IP:/volume1/repos/odroid-setup/odroid2/* ~/
#   2. Review and edit .env (especially BESZEL_KEY_ODROID2)
#   3. Ensure NFS export is configured on the NAS (see nas-side/setup-nfs.sh)
#
# Usage:  chmod +x setup.sh && sudo ./setup.sh
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
USER_HOME="/home/YOUR_USER"
NAS_IP="YOUR_NAS_IP"

echo "============================================"
echo " Odroid #2 (Media Server) Setup"
echo "============================================"

# -----------------------------------------------
# PHASE 1: System update
# -----------------------------------------------
echo ""
echo "--- Phase 1: System update ---"
apt update && apt upgrade -y

# -----------------------------------------------
# PHASE 2: Prepare SD card for Docker storage
# -----------------------------------------------
echo ""
echo "--- Phase 2: Prepare SD card ---"

SD_DEV=""
for dev in /dev/mmcblk1 /dev/mmcblk2; do
    if [ -b "$dev" ]; then
        SD_DEV="$dev"
        break
    fi
done

if [ -z "$SD_DEV" ]; then
    echo "ERROR: No SD card detected. Insert the 128GB SD card and re-run."
    exit 1
fi

echo "Found SD card at: $SD_DEV"

if mountpoint -q /mnt/docker 2>/dev/null; then
    echo "/mnt/docker is already mounted — skipping partition/format."
else
    echo "Partitioning and formatting $SD_DEV..."
    parted -s "$SD_DEV" mklabel gpt
    parted -s "$SD_DEV" mkpart primary ext4 0% 100%

    sleep 2
    partprobe "$SD_DEV"
    sleep 1

    SD_PART="${SD_DEV}p1"
    if [ ! -b "$SD_PART" ]; then
        echo "ERROR: Partition $SD_PART not found after partitioning."
        exit 1
    fi

    mkfs.ext4 -F -m1 "$SD_PART"

    mkdir -p /mnt/docker
    SD_UUID=$(blkid -s UUID -o value "$SD_PART")

    if ! grep -q "$SD_UUID" /etc/fstab; then
        echo "UUID=$SD_UUID /mnt/docker ext4 defaults,noatime,commit=60 0 2" >> /etc/fstab
    fi

    mount /mnt/docker
    echo "SD card mounted at /mnt/docker (UUID=$SD_UUID)"
fi

# Create appdata directories
mkdir -p /mnt/docker/appdata/{jellyfin/{config,cache},portainer/data}
chown -R 1000:1000 /mnt/docker/appdata

echo "Appdata directories created."
df -h /mnt/docker

# -----------------------------------------------
# PHASE 3: Install Docker Engine + Compose
# -----------------------------------------------
echo ""
echo "--- Phase 3: Install Docker ---"

if command -v docker &>/dev/null; then
    echo "Docker is already installed — skipping."
else
    apt install -y ca-certificates curl
    install -m 0755 -d /etc/apt/keyrings
    curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
    chmod a+r /etc/apt/keyrings/docker.asc
    echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | tee /etc/apt/sources.list.d/docker.list > /dev/null
    apt update
    apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
fi

usermod -aG docker YOUR_USER 2>/dev/null || true

# -----------------------------------------------
# PHASE 4: Configure Docker to use SD card
# -----------------------------------------------
echo ""
echo "--- Phase 4: Configure Docker data-root ---"

systemctl stop docker 2>/dev/null || true
cp "$SCRIPT_DIR/daemon.json" /etc/docker/daemon.json
echo "Installed /etc/docker/daemon.json"

systemctl start docker
systemctl enable docker

DOCKER_ROOT=$(docker info 2>/dev/null | grep "Docker Root Dir" | awk '{print $NF}')
if [ "$DOCKER_ROOT" = "/mnt/docker" ]; then
    echo "Docker data-root confirmed: /mnt/docker"
else
    echo "WARNING: Docker Root Dir is '$DOCKER_ROOT' — expected /mnt/docker"
fi

# -----------------------------------------------
# PHASE 5: Set up NFS mount for NAS media
# -----------------------------------------------
echo ""
echo "--- Phase 5: NFS mount for NAS media ---"

apt install -y nfs-common

mkdir -p /mnt/nas_media

# Add NFS mount to fstab if not already there
if ! grep -q "nas_media" /etc/fstab; then
    echo "${NAS_IP}:/volume1/Media /mnt/nas_media nfs4 soft,timeo=100,_netdev,noauto,x-systemd.automount,ro 0 0" >> /etc/fstab
    systemctl daemon-reload
    echo "NFS fstab entry added."
fi

# Test the mount
if mount /mnt/nas_media 2>/dev/null; then
    echo "NFS mount successful:"
    ls /mnt/nas_media/ 2>/dev/null || echo "  (empty — add media to NAS /volume1/Media/)"
else
    echo "WARNING: NFS mount failed. Ensure NFS export is configured on NAS."
    echo "  Run setup-nfs.sh on the NAS first, then retry: sudo mount /mnt/nas_media"
    echo "  Continuing with setup (Jellyfin will start but media dirs will be empty)..."
fi

# -----------------------------------------------
# PHASE 6: Deploy services
# -----------------------------------------------
echo ""
echo "--- Phase 6: Deploy services ---"

if [ ! -f "$USER_HOME/docker-compose.yml" ]; then
    echo "ERROR: docker-compose.yml not found in $USER_HOME"
    echo "SCP it from the NAS first:"
    echo "  scp YOUR_USER@YOUR_NAS_IP:/volume1/repos/odroid-setup/odroid2/docker-compose.yml ~/"
    exit 1
fi

if [ ! -f "$USER_HOME/.env" ]; then
    echo "ERROR: .env not found in $USER_HOME"
    exit 1
fi

cd "$USER_HOME"
sudo -u YOUR_USER docker compose pull
sudo -u YOUR_USER docker compose up -d

echo ""
echo "============================================"
echo " Odroid #2 Setup Complete!"
echo "============================================"
echo ""
echo " Services:"
echo "   Jellyfin:    http://YOUR_ODROID2_IP:8096"
echo "   Portainer:   https://YOUR_ODROID2_IP:9443"
echo ""
echo " Next steps:"
echo "   1. Complete Jellyfin setup wizard at :8096"
echo "   2. Add media libraries pointing to /media/movies, /media/tv, /media/music"
echo "   3. In Beszel hub (http://YOUR_ODROID1_IP:8090):"
echo "      - Add system: name='Odroid-N2P-Media', host=YOUR_ODROID2_IP, port=45876"
echo "      - Copy the KEY, paste into .env as BESZEL_KEY_ODROID2"
echo "      - Run: docker compose up -d"
echo ""
echo " NAS media mount: /mnt/nas_media → YOUR_NAS_IP:/volume1/Media"
echo "   (auto-mounts on access via systemd)"
echo ""
echo " NOTE: Log out and back in for docker group membership to take effect."
echo "============================================"
