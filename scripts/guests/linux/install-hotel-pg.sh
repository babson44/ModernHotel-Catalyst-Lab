#!/usr/bin/env bash
# Installs PostgreSQL 14 on hotel-pg and creates the loyalty database. Runs as root, env vars prepended:
#   LOYALTY_DB_PASSWORD_B64, LAB_SUBNET (e.g. 192.168.10.0/24), LOYALTY_SQL (path to loyalty-db-postgres.sql)
#   LAB_ADMIN_PASSWORD_B64 (optional) - creates the catalyst_discovery role for the Azure Catalyst appliance
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

: "${LOYALTY_DB_PASSWORD_B64:?required}"
LAB_SUBNET="${LAB_SUBNET:-192.168.10.0/24}"
LOYALTY_SQL="${LOYALTY_SQL:-/tmp/loyalty-db-postgres.sql}"
PG_VER=14
LOYALTY_DB_PASSWORD="$(printf '%s' "${LOYALTY_DB_PASSWORD_B64}" | base64 -d)"
unset LOYALTY_DB_PASSWORD_B64

echo "[pg] installing postgresql-${PG_VER}"
apt-get update -q
apt-get install -y -q "postgresql-${PG_VER}" postgresql-client-${PG_VER} >/dev/null

CONF_DIR="/etc/postgresql/${PG_VER}/main"
echo "[pg] listen on all interfaces, scram-sha-256 for ${LAB_SUBNET}"
cat > "${CONF_DIR}/conf.d/90-lab.conf" <<EOF
listen_addresses = '*'
password_encryption = 'scram-sha-256'
max_connections = 100
EOF
if ! grep -q "lab-subnet" "${CONF_DIR}/pg_hba.conf"; then
  cat >> "${CONF_DIR}/pg_hba.conf" <<EOF
# lab-subnet: apps and the Azure Catalyst appliance on the lab NAT network
host    all             all             ${LAB_SUBNET}           scram-sha-256
EOF
fi
systemctl enable postgresql >/dev/null
systemctl restart postgresql
for i in $(seq 1 30); do
  sudo -u postgres pg_isready -q && break
  sleep 2
done

echo "[pg] role loyalty_app + database loyalty"
# Password is set through a psql variable on stdin, never on the command line (ps output). Alphanumeric by design.
sudo -u postgres psql -v ON_ERROR_STOP=1 -q <<SQL
\set pw '${LOYALTY_DB_PASSWORD}'
SELECT format('CREATE ROLE loyalty_app LOGIN PASSWORD %L', :'pw') WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'loyalty_app')\gexec
SELECT format('ALTER ROLE loyalty_app LOGIN PASSWORD %L', :'pw')\gexec
SELECT 'CREATE DATABASE loyalty OWNER loyalty_app' WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = 'loyalty')\gexec
SQL

if [[ -f "${LOYALTY_SQL}" ]]; then
  echo "[pg] loading ${LOYALTY_SQL} as loyalty_app"
  PGPASSWORD="${LOYALTY_DB_PASSWORD}" psql -h 127.0.0.1 -U loyalty_app -d loyalty -v ON_ERROR_STOP=1 -q -f "${LOYALTY_SQL}"
  rm -f "${LOYALTY_SQL}"
else
  echo "[pg] WARNING: ${LOYALTY_SQL} not found - database is empty"
fi
unset LOYALTY_DB_PASSWORD

# Least-privilege login for the Azure Catalyst appliance (PostgreSQL discovery + assessment, preview).
# Uses the lab admin password so the appliance credential is the same password as everything else.
if [[ -n "${LAB_ADMIN_PASSWORD_B64:-}" ]]; then
  echo "[pg] role catalyst_discovery (Azure Catalyst appliance)"
  DISC_PW="$(printf '%s' "${LAB_ADMIN_PASSWORD_B64}" | base64 -d)"
  unset LAB_ADMIN_PASSWORD_B64
  # psql single-quoted \set values: backslash and single quote must be escaped.
  bs='\'; q="'"
  DISC_PW="${DISC_PW//"$bs"/"$bs$bs"}"
  DISC_PW="${DISC_PW//"$q"/"$q$q"}"
  sudo -u postgres psql -v ON_ERROR_STOP=1 -q <<SQL
\set pw '${DISC_PW}'
SELECT format('CREATE ROLE catalyst_discovery LOGIN PASSWORD %L', :'pw') WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'catalyst_discovery')\gexec
SELECT format('ALTER ROLE catalyst_discovery LOGIN PASSWORD %L', :'pw')\gexec
GRANT pg_read_all_settings, pg_read_all_stats, pg_monitor TO catalyst_discovery;
GRANT CONNECT ON DATABASE postgres, loyalty TO catalyst_discovery;
SQL
  sudo -u postgres psql -v ON_ERROR_STOP=1 -q -d loyalty -c "GRANT USAGE ON SCHEMA public TO catalyst_discovery;"
  unset DISC_PW
fi

if command -v ufw >/dev/null && ufw status | grep -q "Status: active"; then
  ufw allow from "${LAB_SUBNET}" to any port 5432 proto tcp
fi

echo "[pg] $(sudo -u postgres psql -tAc 'SELECT version()' | head -n1)"
echo "[pg] tables in loyalty: $(sudo -u postgres psql -d loyalty -tAc "SELECT count(*) FROM information_schema.tables WHERE table_schema='public'")"
