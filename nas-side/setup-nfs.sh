#!/usr/bin/env bash
# =============================================================================
# NAS-side: Create media folder structure + configure NFS export
# =============================================================================
# Run on the UGREEN NAS (as root/sudo).
# This creates the media directory tree and enables NFS sharing to your LAN.
#
# Usage:  chmod +x setup-nfs.sh && sudo ./setup-nfs.sh
# =============================================================================
set -euo pipefail

MEDIA_ROOT="/volume1/Media"
LAN_SUBNET="YOUR_LAN_SUBNET"    # e.g. 192.168.1.0/24

echo "============================================"
echo " NAS: Media Folders + NFS Export Setup"
echo "============================================"

# -----------------------------------------------
# Create media folder structure
# -----------------------------------------------
echo ""
echo "--- Creating media folder structure ---"

mkdir -p "$MEDIA_ROOT"/{movies,tv,music}

# Set permissions — readable by all LAN users
chmod -R 755 "$MEDIA_ROOT"
# Ownership: keep as current user or set to a shared group
# chown -R YOUR_USER:admin \"$MEDIA_ROOT\"

echo "Created:"
echo "  $MEDIA_ROOT/movies/"
echo "  $MEDIA_ROOT/tv/"
echo "  $MEDIA_ROOT/music/"

# -----------------------------------------------
# Install and enable NFS server
# -----------------------------------------------
echo ""
echo "--- Configuring NFS export ---"

# Check if nfs-kernel-server is available
if ! command -v exportfs &>/dev/null; then
    echo "Installing NFS server..."
    apt update && apt install -y nfs-kernel-server
fi

# Add export if not already present
EXPORT_LINE="$MEDIA_ROOT ${LAN_SUBNET}(ro,sync,no_subtree_check,no_root_squash)"

if grep -qF "$MEDIA_ROOT" /etc/exports 2>/dev/null; then
    echo "NFS export for $MEDIA_ROOT already exists in /etc/exports — skipping."
else
    echo "$EXPORT_LINE" >> /etc/exports
    echo "Added to /etc/exports:"
    echo "  $EXPORT_LINE"
fi

# Reload exports
exportfs -ra
echo "NFS exports reloaded."

# Enable and start NFS server
systemctl enable nfs-kernel-server 2>/dev/null || true
systemctl restart nfs-kernel-server 2>/dev/null || true

echo ""
echo "--- Verify ---"
exportfs -v
echo ""
echo "============================================"
echo " NFS export ready."
echo " Odroid #2 can now mount: YOUR_NAS_IP:$MEDIA_ROOT"
echo "============================================"
