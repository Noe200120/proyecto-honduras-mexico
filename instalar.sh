#!/usr/bin/env bash
set -Eeuo pipefail
umask 027
trap 'echo "ERROR en línea $LINENO. Revisa los mensajes anteriores." >&2' ERR
DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
[[ $EUID == 0 ]] || { echo 'Ejecuta sudo bash instalar.sh'; exit 1; }
source /etc/os-release
[[ $ID == rocky && ${VERSION_ID%%.*} == 9 ]] || { echo 'Se requiere Rocky Linux 9.'; exit 1; }
BASE=/opt/proyecto-indicadores
SECRETS=/etc/proyecto-indicadores
# Diseñado para una VM dedicada. No sobrescribir instalaciones ajenas.
if [[ ! -f $SECRETS/instalacion ]]; then
  for svc in mariadb mosquitto nodered grafana-server; do
    if systemctl cat "$svc.service" >/dev/null 2>&1; then echo "Ya existe $svc. Usa una VM limpia."; exit 1; fi
  done
fi
for f in flows.json dashboard.json proyecto_clase.sql enviar_datos.sh honduras_mexico_1980_2025.csv config/mosquitto.conf config/dashboard.yaml config/datasource.yaml; do
  [[ -s $DIR/$f ]] || { echo "Falta $f"; exit 1; }
done
install -d -m 700 "$SECRETS"
touch "$SECRETS/instalacion"
echo '[1/8] Instalando dependencias'
dnf install -y epel-release
dnf module enable -y nodejs:22
dnf install -y nodejs npm mariadb-server mosquitto python3 openssl curl firewalld policycoreutils
cat > /etc/yum.repos.d/grafana.repo <<'REPO'
[grafana]
name=Grafana
baseurl=https://rpm.grafana.com
repo_gpgcheck=1
enabled=1
gpgcheck=1
gpgkey=https://rpm.grafana.com/gpg.key
sslverify=1
REPO
rpm --import https://rpm.grafana.com/gpg.key
dnf install -y grafana
if [[ ! -f $SECRETS/credenciales.txt ]]; then
  (umask 077; printf 'DB_NR=%s\nDB_GF=%s\nADMIN_NR=%s\nADMIN_GF=%s\n' "$(openssl rand -hex 24)" "$(openssl rand -hex 24)" "$(openssl rand -hex 16)" "$(openssl rand -hex 16)" > "$SECRETS/credenciales.txt")
fi
source "$SECRETS/credenciales.txt"
install -d -m 755 "$BASE"
install -m 644 "$DIR/honduras_mexico_1980_2025.csv" "$BASE/"
install -m 755 "$DIR/enviar_datos.sh" "$BASE/"
echo '[2/8] Configurando MariaDB'
cat > /etc/my.cnf.d/proyecto-local.cnf <<'SQLCONF'
[mysqld]
bind-address=127.0.0.1
SQLCONF
systemctl enable --now mariadb
systemctl restart mariadb
mariadb < "$DIR/proyecto_clase.sql"
mariadb <<SQL
CREATE USER IF NOT EXISTS 'nodered_proyecto'@'127.0.0.1' IDENTIFIED BY '$DB_NR';
ALTER USER 'nodered_proyecto'@'127.0.0.1' IDENTIFIED BY '$DB_NR';
GRANT SELECT, INSERT, UPDATE ON proyecto_clase.* TO 'nodered_proyecto'@'127.0.0.1';
CREATE USER IF NOT EXISTS 'grafana_proyecto'@'127.0.0.1' IDENTIFIED BY '$DB_GF';
ALTER USER 'grafana_proyecto'@'127.0.0.1' IDENTIFIED BY '$DB_GF';
GRANT SELECT ON proyecto_clase.* TO 'grafana_proyecto'@'127.0.0.1';
SQL
echo '[3/8] Configurando MQTT local'
install -d -m 755 /etc/mosquitto
install -o root -g mosquitto -m 640 "$DIR/config/mosquitto.conf" /etc/mosquitto/mosquitto.conf
install -d /etc/systemd/system/mosquitto.service.d
cat > /etc/systemd/system/mosquitto.service.d/proyecto.conf <<'UNIT'
[Service]
WatchdogSec=0
Restart=on-failure
RestartSec=5s
UNIT
restorecon -R /etc/mosquitto
systemctl daemon-reload
systemctl reset-failed mosquitto || true
systemctl enable --now mosquitto
systemctl restart mosquitto
echo '[4/8] Instalando Node-RED'
id proyecto-nr >/dev/null 2>&1 || useradd --system --home-dir "$BASE/nodered" --shell /sbin/nologin proyecto-nr
NR=$BASE/nodered
install -d -o proyecto-nr -g proyecto-nr -m 750 "$NR"
runuser -u proyecto-nr -- npm --prefix "$NR" --cache "$NR/.npm" install --omit=dev node-red@4 node-red-node-mysql@3.0.3 bcryptjs@3
install -o proyecto-nr -g proyecto-nr -m 640 "$DIR/flows.json" "$NR/flows.json"
HASH=$(printf '%s' "$ADMIN_NR" | node -e 'const fs=require("fs");const b=require(process.argv[1]);console.log(b.hashSync(fs.readFileSync(0,"utf8"),12))' "$NR/node_modules/bcryptjs")
# Credenciales iniciales locales, protegidas por permisos; no se publican.
(umask 077; cat > "$NR/flows_cred.json" <<JSON
{"3bf31a96e250d736":{"user":"nodered_proyecto","password":"$DB_NR"}}
JSON
cat > "$NR/settings.js" <<JS
module.exports={flowFile:'flows.json',uiPort:1880,uiHost:'0.0.0.0',credentialSecret:false,adminAuth:{type:'credentials',users:[{username:'admin',password:'$HASH',permissions:'*'}]}};
JS
)
chown proyecto-nr:proyecto-nr "$NR/flows_cred.json" "$NR/settings.js"
chmod 600 "$NR/flows_cred.json" "$NR/settings.js"
cat > /etc/systemd/system/nodered.service <<UNIT
[Unit]
Description=Node-RED Proyecto Indicadores
After=network.target mariadb.service mosquitto.service
Requires=mariadb.service mosquitto.service
[Service]
Type=simple
User=proyecto-nr
Group=proyecto-nr
WorkingDirectory=$NR
ExecStart=/usr/bin/node $NR/node_modules/node-red/red.js --userDir $NR --settings $NR/settings.js
Restart=on-failure
RestartSec=5
[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
systemctl enable --now nodered
systemctl restart nodered
echo '[5/8] Cargando registros por Bash y MQTT'
EXPECTED=$(python3 - "$BASE/honduras_mexico_1980_2025.csv" <<'PY'
import csv,sys
with open(sys.argv[1],encoding='utf-8-sig') as f: print(sum(1 for _ in csv.DictReader(f)))
PY
)
TOTAL=0
for intento in 1 2 3; do
  for j in {1..60}; do
    if curl -fsS -o /dev/null http://127.0.0.1:1880/; then break; fi
    sleep 2
  done
  sleep 5
  bash "$BASE/enviar_datos.sh"
  for j in {1..20}; do
    TOTAL=$(mariadb -Nse 'SELECT COUNT(*) FROM proyecto_clase.indicadores')
    [[ $TOTAL == "$EXPECTED" ]] && break 2
    sleep 1
  done
done
[[ $TOTAL == "$EXPECTED" ]] || { echo "Solo $TOTAL de $EXPECTED registros; revisa journalctl -u nodered"; exit 1; }
echo "[OK] $TOTAL registros en MariaDB"
echo '[6/8] Aprovisionando Grafana'
install -d -o root -g grafana -m 750 /var/lib/grafana/proyecto-dashboards
install -o root -g grafana -m 640 "$DIR/dashboard.json" /var/lib/grafana/proyecto-dashboards/dashboard.json
install -d /etc/grafana/provisioning/{datasources,dashboards}
install -o root -g grafana -m 640 "$DIR/config/dashboard.yaml" /etc/grafana/provisioning/dashboards/proyecto.yaml
sed "s/__DB_PASSWORD__/$DB_GF/" "$DIR/config/datasource.yaml" > /etc/grafana/provisioning/datasources/proyecto.yaml
chown root:grafana /etc/grafana/provisioning/datasources/proyecto.yaml
chmod 640 /etc/grafana/provisioning/datasources/proyecto.yaml
install -d /etc/systemd/system/grafana-server.service.d
(umask 077; printf 'GF_SECURITY_ADMIN_PASSWORD=%s\nGF_USERS_ALLOW_SIGN_UP=false\n' "$ADMIN_GF" > "$SECRETS/grafana.env")
cat > /etc/systemd/system/grafana-server.service.d/proyecto.conf <<UNIT
[Service]
EnvironmentFile=$SECRETS/grafana.env
UNIT
restorecon -R /etc/grafana /var/lib/grafana
systemctl daemon-reload
systemctl enable --now grafana-server
systemctl restart grafana-server
echo '[7/8] Verificando Grafana y habilitando acceso web'
for j in {1..60}; do
 if curl -fsS http://127.0.0.1:3000/api/health >/dev/null; then break; fi
 sleep 2
done
curl -fsS http://127.0.0.1:3000/api/health
curl -fsS -u "admin:$ADMIN_GF" http://127.0.0.1:3000/api/datasources/uid/ag5y35n9soem8c/health
curl -fsS -u "admin:$ADMIN_GF" http://127.0.0.1:3000/api/dashboards/uid/admhbz9 >/dev/null
systemctl enable --now firewalld
firewall-cmd --permanent --add-port=1880/tcp
firewall-cmd --permanent --add-port=3000/tcp
firewall-cmd --reload
echo '[8/8] Verificación final'
for svc in mariadb mosquitto nodered grafana-server; do systemctl is-active "$svc"; systemctl is-enabled "$svc"; done
mariadb -e 'SELECT pais, COUNT(*) AS registros FROM proyecto_clase.indicadores GROUP BY pais;'
IP=$(hostname -I | awk '{print $1}')
printf '\nINSTALACION COMPLETADA\nGrafana: http://%s:3000/d/admhbz9\nNode-RED: http://%s:1880\nUsuario de ambos: admin\nConsulta claves con sudo cat %s/credenciales.txt (ADMIN_GF y ADMIN_NR).\n' "$IP" "$IP" "$SECRETS"
