#!/bin/bash
# Script: create-lvm-xfs.sh
# Description: Interactive wizard to create LVM volume with XFS filesystem
# Usage: sudo ./create-lvm-xfs.sh

set -euo pipefail

VGNAME="datavg1"
LVNAME="datalv1"

echo "==> Listing available disks..."
lsblk -d -o NAME,SIZE,TYPE | grep disk
echo

# Ask which disk to use
read -rp "Enter the disk name to use (e.g., sdc): " DISK
DISK="/dev/${DISK#/dev/}"
[[ -b "$DISK" ]] || { echo "❌ $DISK is not a block device."; exit 1; }
# NVMe and MMC disks name partitions with a "p" (nvme0n1 -> nvme0n1p1)
if [[ "$DISK" =~ [0-9]$ ]]; then PART="${DISK}p1"; else PART="${DISK}1"; fi
if lsblk -n -o NAME "$DISK" | tail -n +2 | grep -q .; then
  echo "❌ $DISK already has partitions; refusing to wipe it."
  exit 1
fi

echo "You selected disk: $DISK"
lsblk -d -o NAME,SIZE,TYPE | grep "$(basename $DISK)"
read -rp "Confirm? (y/n): " CONFIRM
if [[ "$CONFIRM" != "y" ]]; then
  echo "❌ Operation cancelled."
  exit 1
fi

# Ask for the mount point
read -rp "Enter the mount point directory (default: /mnt/data): " MOUNTPOINT
MOUNTPOINT=${MOUNTPOINT:-/mnt/data}

echo "==> Creating partition on $DISK..."
sudo parted -s $DISK mklabel gpt
sudo parted -s -a optimal $DISK mkpart primary 0% 100%
sudo parted -s $DISK set 1 lvm on
sudo partprobe "$DISK" 2>/dev/null || true
sudo udevadm settle 2>/dev/null || true

echo "==> Creating Physical Volume (PV)..."
sudo pvcreate $PART

echo "==> Creating Volume Group (VG)..."
sudo vgcreate $VGNAME $PART

echo "==> Creating Logical Volume (LV)..."
sudo lvcreate -n $LVNAME -l 100%FREE $VGNAME

echo "==> Formatting LV as XFS..."
sudo mkfs.xfs -f /dev/$VGNAME/$LVNAME

echo "==> Creating mount point $MOUNTPOINT..."
sudo mkdir -p $MOUNTPOINT

echo "==> Mounting the volume..."
sudo mount /dev/$VGNAME/$LVNAME $MOUNTPOINT

UUID=$(sudo blkid -s UUID -o value /dev/$VGNAME/$LVNAME)
echo "==> Adding entry to /etc/fstab..."
# nofail: if the disk is missing, the VM still boots (important in the cloud)
echo "UUID=$UUID  $MOUNTPOINT  xfs  defaults,nofail  0 0" | sudo tee -a /etc/fstab

echo "✅ LVM created and mounted successfully at $MOUNTPOINT (XFS filesystem)"
