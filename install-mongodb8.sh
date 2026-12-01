#!/usr/bin/env bash
# Script: install-mongodb8.sh
# Description: Installs MongoDB 8.x Community Edition with authentication
# Usage (Interactive): sudo ./install-mongodb8.sh
# Usage (Non-interactive):
#   sudo ADMIN_USER=admin ADMIN_PWD='Admin#Strong2025' \
#        APP_DB=live APP_USER=live APP_PWD='Live#Strong2025' \
#        ./install-mongodb8.sh

set -euo pipefail

# =========================
# Settings
# =========================
MONGO_KEYRING="/usr/share/keyrings/mongodb-server-8.0.gpg"
MONGO_LIST="/etc/apt/sources.list.d/mongodb-org-8.0.list"
MONGO_CONF="/etc/mongod.conf"
DATA_DIR="/data"
LOG_FILE="${DATA_DIR}/mongod.log"
DIST_CODENAME="$(. /etc/os-release && echo "${UBUNTU_CODENAME:-}")"

# Admin user (root)
ADMIN_USER="${ADMIN_USER:-admin}"
ADMIN_PWD="${ADMIN_PWD:-}"   # set via env var or you will be securely prompted

# App user / DB (defaults to 'live')
APP_DB="${APP_DB:-live}"
APP_USER="${APP_USER:-live}"
APP_PWD="${APP_PWD:-}"       # set via env var or you will be securely prompted

# =========================
# Helpers
# =========================
log() { echo -e "[INFO] $*"; }
err() { echo -e "[ERROR] $*" >&2; }
need_root() { if [[ $EUID -ne 0 ]]; then err "Run as root (e.g., sudo $0)"; exit 1; fi; }

wait_mongod() {
  # wait until mongod responds to ping
  for _ in {1..30}; do
    if mongosh --quiet --eval 'db.runCommand({ ping: 1 })' >/dev/null 2>&1; then
      return 0
    fi
    sleep 1
  done
  return 1
}

create_admin_user() {
  if [[ -z "${ADMIN_PWD}" ]]; then
    read -r -s -p "Set MongoDB admin password (${ADMIN_USER}): " ADMIN_PWD
    echo
  fi
  log "Creating admin user if missing..."
  ADMIN_USER="${ADMIN_USER}" ADMIN_PWD="${ADMIN_PWD}" mongosh --quiet <<'JS'
const user = process.env.ADMIN_USER || "admin";
const pwd  = process.env.ADMIN_PWD;
const dbAdmin = db.getSiblingDB('admin');
const u = dbAdmin.getUser(user);
if (!u) {
  if (!pwd) {
    const pw = passwordPrompt();
    dbAdmin.createUser({ user, pwd: pw, roles: [{ role: "root", db: "admin" }] });
  } else {
    dbAdmin.createUser({ user, pwd, roles: [{ role: "root", db: "admin" }] });
  }
  print(">> Admin user created:", user);
} else {
  print(">> Admin user already exists:", user);
}
JS
}

create_app_user() {
  if [[ -z "${APP_PWD}" ]]; then
    read -r -s -p "Set password for app user (${APP_USER} on DB ${APP_DB}): " APP_PWD
    echo
  fi
  log "Ensuring app user '${APP_USER}' on DB '${APP_DB}' has roles: dbOwner@${APP_DB}, clusterMonitor@admin ..."
  APP_DB="${APP_DB}" APP_USER="${APP_USER}" APP_PWD="${APP_PWD}" mongosh --quiet <<'JS'
const dbName = process.env.APP_DB  || "live";
const user   = process.env.APP_USER|| "live";
const pwd    = process.env.APP_PWD;

const expectedRoles = [
  { role: "dbOwner",        db: dbName },
  { role: "clusterMonitor", db: "admin" },
];

const dbApp = db.getSiblingDB(dbName);
const u = dbApp.getUser(user);

function sameRoles(a, b) {
  if (!Array.isArray(a) || !Array.isArray(b)) return false;
  const norm = arr => arr.map(r => `${r.role}@${r.db}`).sort().join("|");
  return norm(a) === norm(b);
}

if (!u) {
  // create user with expected roles
  const payload = { user, roles: expectedRoles };
  payload.pwd = pwd || passwordPrompt();
  dbApp.createUser(payload);
  print(">> App user created:", user, "roles:", expectedRoles);
} else {
  const current = (u.roles || []).map(r => ({ role: r.role, db: r.db }));
  if (!sameRoles(current, expectedRoles)) {
    dbApp.updateUser(user, { roles: expectedRoles });
    print(">> App user roles updated:", user, "roles:", expectedRoles);
  } else {
    print(">> App user already has expected roles:", user);
  }
}
JS
  # Note: The database is materialized on first write; roles are valid immediately.
}

# =========================
# Start
# =========================
need_root
# MongoDB 8.0 publishes packages for Ubuntu 22.04 (jammy) and 24.04 (noble)
case "${DIST_CODENAME}" in
  jammy|noble) ;;
  *) err "MongoDB 8.0 supports Ubuntu 22.04 (jammy) and 24.04 (noble). Detected: ${DIST_CODENAME:-unknown}"; exit 1 ;;
esac

log "Installing prerequisites..."
apt-get update -y
apt-get install -y curl gnupg ca-certificates lsb-release

log "Configuring MongoDB 8 GPG key..."
install -d -m 0755 /usr/share/keyrings
rm -f "${MONGO_KEYRING}" || true
curl -fsSL https://pgp.mongodb.com/server-8.0.asc | gpg --dearmor -o "${MONGO_KEYRING}"
chmod 0644 "${MONGO_KEYRING}"

log "Registering MongoDB 8 APT repo..."
cat > "${MONGO_LIST}" <<EOF
deb [arch=amd64,arm64 signed-by=${MONGO_KEYRING}] https://repo.mongodb.org/apt/ubuntu ${DIST_CODENAME}/mongodb-org/8.0 multiverse
EOF

log "Updating APT indexes..."
apt-get update -y

log "Installing mongodb-org..."
DEBIAN_FRONTEND=noninteractive apt-get install -y mongodb-org

log "Stopping service if running..."
systemctl stop mongod || true

log "Creating ${DATA_DIR} and adjusting permissions..."
mkdir -p "${DATA_DIR}"
chown -R mongodb:mongodb "${DATA_DIR}"
chmod 0700 "${DATA_DIR}"

# Backup current conf once per run
if [[ -f "${MONGO_CONF}" ]]; then
  cp -a "${MONGO_CONF}" "${MONGO_CONF}.bak-$(date +%F-%H%M%S)"
  log "Backup of mongod.conf created."
fi

# ---------- Phase 1: start local only (no auth) to create users ----------
log "Writing Phase 1 config (bind 127.0.0.1, no auth) to ${MONGO_CONF}..."
cat > "${MONGO_CONF}" <<'YAML'
storage:
  dbPath: /data

systemLog:
  destination: file
  logAppend: true
  path: /data/mongod.log

net:
  port: 27017
  bindIp: 127.0.0.1

processManagement:
  timeZoneInfo: /usr/share/zoneinfo
YAML

chmod 0644 "${MONGO_CONF}"
chown root:root "${MONGO_CONF}"

# ensure log file exists and is owned by mongodb
touch "${LOG_FILE}" || true
chown mongodb:mongodb "${LOG_FILE}" || true

log "Starting mongod (Phase 1)..."
systemctl daemon-reload
systemctl enable mongod
systemctl start mongod

log "Waiting for mongod to respond..."
if ! wait_mongod; then
  err "mongod did not respond; check logs: journalctl -u mongod -n 100"
  exit 1
fi

create_admin_user
create_app_user

# ---------- Phase 2: enable auth and bind to 0.0.0.0 ----------
log "Writing Phase 2 config (auth ON, bind 0.0.0.0) to ${MONGO_CONF}..."
cat > "${MONGO_CONF}" <<'YAML'
storage:
  dbPath: /data

systemLog:
  destination: file
  logAppend: true
  path: /data/mongod.log

net:
  port: 27017
  bindIp: 0.0.0.0

security:
  authorization: enabled

processManagement:
  timeZoneInfo: /usr/share/zoneinfo
YAML

chmod 0644 "${MONGO_CONF}"
chown root:root "${MONGO_CONF}"

log "Restarting mongod (Phase 2)..."
systemctl restart mongod

log "Service status:"
systemctl --no-pager --full status mongod || true

echo
log "Local auth test commands:"
echo "  # Admin:"
echo "  mongosh \"mongodb://${ADMIN_USER}:<ADMIN_PASSWORD>@127.0.0.1:27017/admin\" --eval \"db.runCommand({ connectionStatus: 1 }).ok\""
echo "  # App user (dbOwner@${APP_DB}, clusterMonitor@admin):"
echo "  mongosh \"mongodb://${APP_USER}:<APP_PASSWORD>@127.0.0.1:27017/${APP_DB}\" --eval \"db.runCommand({ connectionStatus: 1 }).ok\""
echo
log "Summary:"
echo "  - dbPath: ${DATA_DIR} (owner: mongodb:mongodb, mode 0700)"
echo "  - log:    ${LOG_FILE}"
echo "  - conf:   ${MONGO_CONF}"
echo "  - bind:   0.0.0.0:27017 (restrict via firewall/NSG as needed)"
echo "  - admin:  user '${ADMIN_USER}' ensured (roles: root@admin)"
echo "  - app:    user '${APP_USER}' ensured (roles: dbOwner@${APP_DB}, clusterMonitor@admin)"
echo
log "Done."
