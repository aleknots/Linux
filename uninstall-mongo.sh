#!/usr/bin/env bash
# Script: uninstall-mongo.sh
# Description: Completely removes MongoDB (packages, repo, key, data and logs)
# Usage: sudo ./uninstall-mongo.sh            (asks for confirmation)
#        sudo ./uninstall-mongo.sh --yes      (no prompt)
# Env:   DATA_DIR (default: dbPath from /etc/mongod.conf, else /var/lib/mongodb)
# Warning: This deletes ALL MongoDB data. Take a backup first (mongodump).

set -euo pipefail

if [[ $EUID -ne 0 ]]; then
  echo "This script must be run as root. Please use sudo." >&2
  exit 1
fi

CONF="/etc/mongod.conf"
DATA_DIR="${DATA_DIR:-}"
if [[ -z "$DATA_DIR" && -f "$CONF" ]]; then
  DATA_DIR="$(awk '/dbPath:/ {print $2; exit}' "$CONF")"
fi
DATA_DIR="${DATA_DIR:-/var/lib/mongodb}"

echo "This will remove MongoDB packages, its APT repository and key, ${CONF},"
echo "the data directory ${DATA_DIR} and /var/log/mongodb."
if [[ "${1:-}" != "--yes" ]]; then
  read -rp "Type 'yes' to continue: " ANSWER
  [[ "$ANSWER" == "yes" ]] || { echo "Cancelled."; exit 1; }
fi

echo "==> Stopping and disabling mongod..."
systemctl stop mongod 2>/dev/null || true
systemctl disable mongod 2>/dev/null || true

echo "==> Purging MongoDB packages..."
mapfile -t PKGS < <(dpkg-query -W -f='${Package}\n' 'mongodb-org*' 'mongodb-mongosh*' 'mongodb-database-tools' 2>/dev/null || true)
if (( ${#PKGS[@]} > 0 )); then
  DEBIAN_FRONTEND=noninteractive apt-get purge -y "${PKGS[@]}"
  apt-get autoremove -y
else
  echo "    no MongoDB packages installed"
fi

echo "==> Removing repository, key, config, data and logs..."
rm -f /etc/apt/sources.list.d/mongodb-org-*.list /usr/share/keyrings/mongodb-server-*.gpg
rm -f "$CONF" "$CONF".bak-*
if [[ "$DATA_DIR" == "/" || -z "$DATA_DIR" ]]; then
  echo "Refusing to delete DATA_DIR='$DATA_DIR'" >&2
  exit 1
fi
rm -rf "$DATA_DIR" /var/log/mongodb /tmp/mongodb-*.sock

apt-get update -qq || true
echo "✅ MongoDB removed."
