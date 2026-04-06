#!/usr/bin/env bash
# =============================================================================
# Odroid #1 (Network Core) — Full Setup Script
# =============================================================================
# Run on Odroid #1 after fresh Ubuntu Server 22.04 on eMMC.
# IP is assigned via DHCP reservation on your router (not netplan).
#
# Before running:
#   1. SCP the odroid1/ folder from the NAS to ~/
#      scp -r YOUR_USER@YOUR_NAS_IP:/volume1/repos/odroid-setup/odroid1/* ~/
#   2. Review and edit .env (especially VW_ADMIN_TOKEN)
#
# Usage:  chmod +x setup.sh && sudo ./setup.sh
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
USER_HOME="/home/YOUR_USER"

echo "============================================"
echo " Odroid #1 (Network Core) Setup"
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

# Detect the SD card — on Odroid N2+ eMMC is mmcblk0, SD is mmcblk1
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

# Check if already mounted (idempotent re-run)
if mountpoint -q /mnt/docker 2>/dev/null; then
    echo "/mnt/docker is already mounted — skipping partition/format."
else
    echo "Partitioning and formatting $SD_DEV..."
    parted -s "$SD_DEV" mklabel gpt
    parted -s "$SD_DEV" mkpart primary ext4 0% 100%

    # Wait for partition to appear
    sleep 2
    partprobe "$SD_DEV"
    sleep 1

    SD_PART="${SD_DEV}p1"
    if [ ! -b "$SD_PART" ]; then
        echo "ERROR: Partition $SD_PART not found after partitioning."
        exit 1
    fi

    mkfs.ext4 -F -m1 "$SD_PART"

    # Mount
    mkdir -p /mnt/docker
    SD_UUID=$(blkid -s UUID -o value "$SD_PART")

    # Add to fstab if not already there
    if ! grep -q "$SD_UUID" /etc/fstab; then
        echo "UUID=$SD_UUID /mnt/docker ext4 defaults,noatime,commit=60 0 2" >> /etc/fstab
    fi

    mount /mnt/docker
    echo "SD card mounted at /mnt/docker (UUID=$SD_UUID)"
fi

# Create appdata directories
mkdir -p /mnt/docker/appdata/{adguard/{work,conf},grist/persist,vaultwarden/data,beszel/data,portainer/data}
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

# Add your user to docker group
usermod -aG docker YOUR_USER 2>/dev/null || true

# -----------------------------------------------
# PHASE 4: Configure Docker to use SD card
# -----------------------------------------------
echo ""
echo "--- Phase 4: Configure Docker data-root ---"

systemctl stop docker 2>/dev/null || true

# Install daemon.json
cp "$SCRIPT_DIR/daemon.json" /etc/docker/daemon.json
echo "Installed /etc/docker/daemon.json"

systemctl start docker
systemctl enable docker

# Verify
DOCKER_ROOT=$(docker info 2>/dev/null | grep "Docker Root Dir" | awk '{print $NF}')
if [ "$DOCKER_ROOT" = "/mnt/docker" ]; then
    echo "Docker data-root confirmed: /mnt/docker"
else
    echo "WARNING: Docker Root Dir is '$DOCKER_ROOT' — expected /mnt/docker"
fi

# -----------------------------------------------
# PHASE 5: Deploy services
# -----------------------------------------------
echo ""
echo "--- Phase 5: Deploy services ---"

# Ensure compose files are in place
if [ ! -f "$USER_HOME/docker-compose.yml" ]; then
    echo "ERROR: docker-compose.yml not found in $USER_HOME"
    echo "SCP it from the NAS first:"
    echo "  scp YOUR_USER@YOUR_NAS_IP:/volume1/repos/odroid-setup/odroid1/docker-compose.yml ~/"
    exit 1
fi

if [ ! -f "$USER_HOME/.env" ]; then
    echo "ERROR: .env not found in $USER_HOME"
    echo "SCP it from the NAS first:"
    echo "  scp YOUR_USER@YOUR_NAS_IP:/volume1/repos/odroid-setup/odroid1/.env ~/"
    exit 1
fi

cd "$USER_HOME"
# Pull images first (can take a while on first run)
sudo -u YOUR_USER docker compose pull
sudo -u YOUR_USER docker compose up -d

echo ""
echo "============================================"
echo " Odroid #1 Setup Complete!"
echo "============================================"
echo ""
echo " Services:"
echo "   AdGuard Home setup:  http://YOUR_ODROID1_IP:3000  (first-time only)"
echo "   AdGuard Home admin:  http://YOUR_ODROID1_IP:8053  (after setup)"
echo "   Grist:               http://YOUR_ODROID1_IP:8484"
echo "   Vaultwarden:         http://YOUR_ODROID1_IP:8001"
echo "   Beszel hub:          http://YOUR_ODROID1_IP:8090"
echo "   Portainer:           https://YOUR_ODROID1_IP:9443"
echo ""
echo " Next steps:"
echo "   1. Complete AdGuard Home setup at :3000"
echo "   2. In your router, set primary DNS to YOUR_ODROID1_IP"
echo "   3. Create Vaultwarden account, then set VW_SIGNUPS_ALLOWED=false in .env"
echo "   4. Log into Beszel hub at :8090, create admin, generate agent keys"
echo "   5. Paste Odroid #1 agent key into .env as BESZEL_KEY_ODROID1"
echo "   6. Run: docker compose up -d  (to restart agent with key)"
echo ""
echo " NOTE: Log out and back in for docker group membership to take effect."
echo "============================================"
