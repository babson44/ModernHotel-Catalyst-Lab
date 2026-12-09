#!/usr/bin/env bash
# Base configuration of an Ubuntu lab guest. Runs as root (host: ssh ... 'sudo bash -s'), env vars prepended:
#   LAB_ADMIN_USER, LAB_ADMIN_PASSWORD_B64, LAB_DOMAIN
# Sets the admin password (Azure Catalyst appliance discovery uses username/password over SSH), enables password
# SSH auth for the lab network, makes sure Hyper-V integration services are present and the guest is IPv4-only.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

: "${LAB_ADMIN_USER:?LAB_ADMIN_USER is required}"
: "${LAB_ADMIN_PASSWORD_B64:?LAB_ADMIN_PASSWORD_B64 is required}"
LAB_DOMAIN="${LAB_DOMAIN:-modernhotel.lab}"

echo "[init] password for ${LAB_ADMIN_USER}"
printf '%s:%s\n' "${LAB_ADMIN_USER}" "$(printf '%s' "${LAB_ADMIN_PASSWORD_B64}" | base64 -d)" | chpasswd
unset LAB_ADMIN_PASSWORD_B64

echo "[init] sshd: password authentication (lab-internal NAT network only)"
install -d -m 0755 /etc/ssh/sshd_config.d
cat > /etc/ssh/sshd_config.d/01-lab.conf <<'EOF'
# ModernHotel Catalyst Lab: the Azure Migrate/Catalyst appliance discovers Linux servers with username/password.
PasswordAuthentication yes
KbdInteractiveAuthentication no
PermitRootLogin no
EOF
# cloud images ship 50-cloud-init.conf with PasswordAuthentication no; first match wins, 01-lab.conf sorts first.
systemctl enable ssh >/dev/null 2>&1 || true
systemctl restart ssh

echo "[init] Hyper-V integration services"
apt-get update -q
apt-get install -y -q linux-cloud-tools-virtual linux-tools-virtual hyperv-daemons >/dev/null 2>&1 \
  || apt-get install -y -q "linux-cloud-tools-$(uname -r)" >/dev/null 2>&1 \
  || echo "[init] WARNING: could not install Hyper-V daemons (KVP/IP reporting may be missing)"
for svc in hv-kvp-daemon hv-vss-daemon hv-fcopy-daemon; do
  systemctl enable --now "${svc}" >/dev/null 2>&1 || true
done

echo "[init] IPv4 only"
cat > /etc/sysctl.d/90-lab-ipv4only.conf <<'EOF'
net.ipv6.conf.all.disable_ipv6 = 1
net.ipv6.conf.default.disable_ipv6 = 1
net.ipv6.conf.lo.disable_ipv6 = 1
EOF
sysctl --system >/dev/null

echo "[init] search domain ${LAB_DOMAIN}, UTC, chrony"
timedatectl set-timezone UTC || true
apt-get install -y -q chrony >/dev/null 2>&1 || true
# Discovery/dependency analysis tools used by the appliance (netstat, ls, etc. are present; add net-tools for older checks)
apt-get install -y -q net-tools >/dev/null 2>&1 || true

# Migration readiness: no swap file on the OS disk is required; keep defaults. Make sure the Azure Linux agent is NOT
# pre-installed (Azure Catalyst installs/handles it during migration).
echo "[init] $(hostname -f 2>/dev/null || hostname) ready: $(. /etc/os-release && echo "${PRETTY_NAME}"), kernel $(uname -r)"
