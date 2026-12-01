#!/usr/bin/env bash
# Script: create-swap.sh
# Description: Creates swap of a chosen size.
#   - Azure VMs (walinuxagent present): swap on the temporary resource disk via /etc/waagent.conf
#   - Any other Linux: a swap file (default /swapfile) registered in /etc/fstab
# Usage: sudo ./create-swap.sh                 (asks the size in MB)
#        sudo SWAP_SIZE=4096 ./create-swap.sh  (non-interactive)
#        sudo SWAP_FILE=/data/swapfile ./create-swap.sh

set -euo pipefail

if [[ $EUID -ne 0 ]]; then
  echo "Run as root (sudo $0)." >&2
  exit 1
fi

WAAGENT_CONF="/etc/waagent.conf"
SWAP_FILE="${SWAP_FILE:-/swapfile}"
SWAP_SIZE="${SWAP_SIZE:-}"

if [[ -z "$SWAP_SIZE" ]]; then
  read -rp "Enter swap size in MB (e.g., 4096 for 4 GB / 8192 for 8 GB): " SWAP_SIZE
fi
if [[ ! "$SWAP_SIZE" =~ ^[0-9]+$ ]] || (( SWAP_SIZE < 64 )); then
  echo "❌ Invalid value. Provide an integer in MB (minimum 64)." >&2
  exit 1
fi

if [[ -f "$WAAGENT_CONF" ]]; then
  echo "➡️  Azure VM detected: swap on the resource disk (${SWAP_SIZE} MB) via ${WAAGENT_CONF}"
  cp -p "$WAAGENT_CONF" "${WAAGENT_CONF}.bak.$(date +%F_%H-%M-%S)"
  for kv in "ResourceDisk.Format=y" "ResourceDisk.EnableSwap=y" "ResourceDisk.SwapSizeMB=${SWAP_SIZE}"; do
    key="${kv%%=*}"
    if grep -q "^${key}=" "$WAAGENT_CONF"; then
      sed -i "s|^${key}=.*|${kv}|" "$WAAGENT_CONF"
    else
      echo "$kv" >> "$WAAGENT_CONF"
    fi
  done
  # Ubuntu calls the unit walinuxagent; RHEL/Oracle Linux call it waagent
  systemctl restart walinuxagent 2>/dev/null || systemctl restart waagent
  echo "✅ Configured. The agent creates the swap on the resource disk; check with: swapon --show"
  exit 0
fi

echo "➡️  Creating swap file ${SWAP_FILE} with ${SWAP_SIZE} MB"
if swapon --show=NAME --noheadings | grep -qx "$SWAP_FILE"; then
  swapoff "$SWAP_FILE"
fi
rm -f "$SWAP_FILE"
# fallocate is fast but not supported for swap on every filesystem (e.g. XFS reflink, btrfs): fall back to dd
if ! fallocate -l "${SWAP_SIZE}M" "$SWAP_FILE" 2>/dev/null; then
  dd if=/dev/zero of="$SWAP_FILE" bs=1M count="$SWAP_SIZE" status=progress
fi
chmod 600 "$SWAP_FILE"
mkswap "$SWAP_FILE" >/dev/null
swapon "$SWAP_FILE"

if ! grep -qE "^[^#]*[[:space:]]?${SWAP_FILE}[[:space:]]+none[[:space:]]+swap" /etc/fstab; then
  cp -p /etc/fstab "/etc/fstab.bak.$(date +%F_%H-%M-%S)"
  echo "${SWAP_FILE} none swap sw 0 0" >> /etc/fstab
fi

swapon --show
echo "✅ Swap active and persisted in /etc/fstab."
