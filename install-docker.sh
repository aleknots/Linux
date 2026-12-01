#!/usr/bin/env bash
# Script: install-docker.sh
# Description: Installs Docker Engine, Buildx and the Compose plugin on Ubuntu or Debian
#              from Docker's official repository.
# Usage: ./install-docker.sh   (uses sudo; run as your normal user so it joins the docker group)

set -euo pipefail

# shellcheck source=/dev/null
. /etc/os-release
case "${ID}" in
  ubuntu|debian) DISTRO="${ID}" ;;
  *) echo "Unsupported distro: ${ID}. Use Ubuntu or Debian." >&2; exit 1 ;;
esac
CODENAME="${VERSION_CODENAME}"
TARGET_USER="${SUDO_USER:-${USER:-$(id -un)}}"

echo "==> Updating packages..."
sudo apt-get update -y
sudo DEBIAN_FRONTEND=noninteractive apt-get upgrade -y

echo "==> Removing distro packages that conflict with Docker CE..."
for pkg in docker.io docker-doc docker-compose docker-compose-v2 podman-docker containerd runc; do
  sudo apt-get remove -y "$pkg" >/dev/null 2>&1 || true
done

echo "==> Installing prerequisites..."
sudo apt-get install -y ca-certificates curl

echo "==> Adding Docker's GPG key and repository (${DISTRO} ${CODENAME})..."
sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL "https://download.docker.com/linux/${DISTRO}/gpg" -o /etc/apt/keyrings/docker.asc
sudo chmod a+r /etc/apt/keyrings/docker.asc
sudo tee /etc/apt/sources.list.d/docker.sources >/dev/null <<EOF
Types: deb
URIs: https://download.docker.com/linux/${DISTRO}
Suites: ${CODENAME}
Components: stable
Architectures: $(dpkg --print-architecture)
Signed-By: /etc/apt/keyrings/docker.asc
EOF
sudo rm -f /etc/apt/sources.list.d/docker.list   # old one-line format, if present

echo "==> Installing Docker Engine, CLI, containerd, Buildx and Compose..."
sudo apt-get update -y
sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

echo "==> Adding ${TARGET_USER} to the docker group..."
sudo usermod -aG docker "$TARGET_USER"

if [[ -d /run/systemd/system ]]; then
  sudo systemctl enable --now docker
else
  echo "(no systemd here: start the daemon with 'sudo service docker start')"
fi

echo "====================================================="
echo "✅ Docker installed: $(docker --version)"
echo "ℹ️  Log out and back in (or run 'newgrp docker') to use docker without sudo."
echo "🔍 Test it with: docker run --rm hello-world"
echo "====================================================="
