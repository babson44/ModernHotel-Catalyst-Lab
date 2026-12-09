#!/usr/bin/env bash
# Installs Tomcat 9 + Java 8 on hotel-java and deploys the legacy loyalty WAR (Spring Boot 2.7, javax.*).
# Runs as root, env vars prepended:
#   LOYALTY_DB_PASSWORD_B64, LOYALTY_DB_HOST (hotel-pg.modernhotel.lab), LOYALTY_WAR (/tmp/loyalty.war)
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

: "${LOYALTY_DB_PASSWORD_B64:?required}"
LOYALTY_DB_HOST="${LOYALTY_DB_HOST:-hotel-pg.modernhotel.lab}"
LOYALTY_WAR="${LOYALTY_WAR:-/tmp/loyalty.war}"
[[ -f "${LOYALTY_WAR}" ]] || { echo "[java] ${LOYALTY_WAR} not found"; exit 1; }

echo "[java] installing OpenJDK 8 + Tomcat 9"
apt-get update -q
apt-get install -y -q openjdk-8-jdk-headless >/dev/null
apt-get install -y -q tomcat9 tomcat9-admin >/dev/null
JAVA8_HOME="/usr/lib/jvm/java-8-openjdk-$(dpkg --print-architecture)"
[[ -x "${JAVA8_HOME}/bin/java" ]] || { echo "[java] Java 8 not found at ${JAVA8_HOME}"; exit 1; }
echo "[java] JAVA_HOME=${JAVA8_HOME}"

systemctl stop tomcat9 || true
# Pin Tomcat to Java 8 (Ubuntu 22.04 default JRE may be 11/17) - this is the "legacy runtime" Catalyst should detect.
if grep -q '^#\?JAVA_HOME=' /etc/default/tomcat9; then
  sed -i "s|^#\?JAVA_HOME=.*|JAVA_HOME=${JAVA8_HOME}|" /etc/default/tomcat9
else
  echo "JAVA_HOME=${JAVA8_HOME}" >> /etc/default/tomcat9
fi
if ! grep -q 'loyalty-lab' /etc/default/tomcat9; then
  echo 'JAVA_OPTS="-Djava.awt.headless=true -Xms256m -Xmx1024m" # loyalty-lab' >> /etc/default/tomcat9
fi
# The Debian unit is sandboxed (ProtectSystem=strict); allow reading /etc/loyalty.
install -d -m 0755 /etc/systemd/system/tomcat9.service.d
cat > /etc/systemd/system/tomcat9.service.d/override.conf <<'EOF'
[Service]
ReadOnlyPaths=/etc/loyalty
EOF
systemctl daemon-reload

echo "[java] external configuration /etc/loyalty/application.properties"
install -d -m 0750 -o root -g tomcat /etc/loyalty
umask 027
{
  echo "spring.datasource.url=jdbc:postgresql://${LOYALTY_DB_HOST}:5432/loyalty"
  echo "spring.datasource.username=loyalty_app"
  echo "spring.datasource.password=$(printf '%s' "${LOYALTY_DB_PASSWORD_B64}" | base64 -d)"
  echo "spring.datasource.driver-class-name=org.postgresql.Driver"
  echo "spring.sql.init.mode=never"
} > /etc/loyalty/application.properties
chown root:tomcat /etc/loyalty/application.properties
chmod 0640 /etc/loyalty/application.properties
unset LOYALTY_DB_PASSWORD_B64
umask 022

echo "[java] deploying loyalty.war"
rm -rf /var/lib/tomcat9/webapps/loyalty /var/lib/tomcat9/webapps/loyalty.war
install -m 0644 -o tomcat -g tomcat "${LOYALTY_WAR}" /var/lib/tomcat9/webapps/loyalty.war
rm -f "${LOYALTY_WAR}"
systemctl enable tomcat9 >/dev/null
systemctl start tomcat9

echo "[java] waiting for http://localhost:8080/loyalty/actuator/health"
for i in $(seq 1 60); do
  if body="$(curl -fsS --max-time 5 http://localhost:8080/loyalty/actuator/health 2>/dev/null)"; then
    echo "[java] health: ${body}"
    break
  fi
  sleep 5
done
if [[ -z "${body:-}" ]]; then
  echo "[java] WARNING: loyalty app not healthy yet; last log lines:"
  journalctl -u tomcat9 --no-pager -n 40 || true
  tail -n 40 /var/log/tomcat9/catalina.out 2>/dev/null || true
fi
echo "[java] $(java -version 2>&1 | head -n1) / tomcat9 $(dpkg-query -W -f='${Version}' tomcat9)"
