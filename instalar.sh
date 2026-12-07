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
# Detectar instalaciones existentes antes de modificar el sistema.
unit_exists() { systemctl cat "$1.service" >/dev/null 2>&1; }
port_used() { [[ -n $(ss -H -ltn "sport = :$1") ]]; }
fail() { echo "ERROR: $*" >&2; exit 1; }
echo '=== Análisis de la instalación ==='
for svc in mariadb mosquitto nodered grafana-server; do
  if unit_exists "$svc"; then
    estado=$(systemctl is-active "$svc" 2>/dev/null || true)
    echo "[DETECTADO] $svc ($estado)"
  elif [[ $svc == nodered ]] && command -v node-red >/dev/null; then
    echo '[DETECTADO] Node-RED disponible como comando'
  else echo "[FALTA] $svc"; fi
done
for cmd in node npm python3 openssl curl mosquitto_pub mosquitto_sub; do
  if command -v "$cmd" >/dev/null; then echo "[DETECTADO] $cmd"; else echo "[FALTA] $cmd"; fi
done
if command -v node >/dev/null; then node --version; fi
if [[ ${1:-} == --analizar ]]; then echo 'Análisis finalizado. No se instaló ni modificó nada.'; exit 0; fi
[[ $# == 0 ]] || fail 'Uso: bash instalar.sh [--analizar]'
command -v ss >/dev/null || dnf install -y iproute
# Guardar decisiones para que una segunda ejecución no cambie de instancia.
install -d -m 700 "$SECRETS"
if [[ ! -f $SECRETS/modo.env || ! -f $SECRETS/instalacion ]]; then
  DB_EXIST=0; MQ_EXIST=0; GF_EXIST=0; NR_EXIST=0
  if [[ ! -f $SECRETS/instalacion ]]; then
    if unit_exists mariadb; then DB_EXIST=1; fi
    if unit_exists mosquitto; then MQ_EXIST=1; fi
    if unit_exists grafana-server; then GF_EXIST=1; fi
    if unit_exists nodered || command -v node-red >/dev/null || port_used 1880; then NR_EXIST=1; fi
  fi
  NR_PORT=1880; NR_SERVICE=nodered
  if [[ $NR_EXIST == 1 ]]; then NR_PORT=1881; NR_SERVICE=proyecto-nodered; fi
  MQ_PORT=1883; MQ_SERVICE=mosquitto
  if [[ $MQ_EXIST == 1 ]]; then MQ_PORT=18883; MQ_SERVICE=proyecto-mosquitto; fi
  DB_NAME=proyecto_clase; GF_UID=ag5y35n9soem8c; DASH_UID=admhbz9; GF_NAME=mysql
  if [[ $DB_EXIST == 1 ]]; then DB_NAME=proyecto_indicadores_auto; fi
  if [[ $GF_EXIST == 1 ]]; then
    # Identificadores únicos: no sustituir dashboards ni fuentes de datos ajenos.
    suffix=$(cut -c1-12 /proc/sys/kernel/random/uuid | tr -d '-')
    GF_UID=hnmx-ds-$suffix; DASH_UID=hnmx-dash-$suffix; GF_NAME=MySQL-HNMX-$suffix
  fi
  (umask 077; for v in DB_EXIST MQ_EXIST GF_EXIST NR_EXIST NR_PORT NR_SERVICE MQ_PORT MQ_SERVICE DB_NAME GF_UID DASH_UID GF_NAME; do printf '%s=%s\n' "$v" "${!v}"; done > "$SECRETS/modo.env")
fi
source "$SECRETS/modo.env"
GF_DIR=/var/lib/grafana/proyecto-dashboards; GF_FILE=proyecto.yaml
if [[ $GF_EXIST == 1 ]]; then GF_DIR=/var/lib/grafana/hnmx-auto-dashboards; GF_FILE=hnmx-auto.yaml; fi
if [[ $GF_EXIST == 1 && ! -f $SECRETS/instalacion ]]; then
  for path in "$GF_DIR" "/etc/grafana/provisioning/dashboards/$GF_FILE" "/etc/grafana/provisioning/datasources/$GF_FILE"; do
    [[ ! -e $path ]] || fail "Ya existe $path; no se sobrescribirá."
  done
fi
MQ_PREFIX=proyecto
if [[ $MQ_EXIST == 1 ]]; then MQ_PREFIX=hnmx-auto; fi
MQ_TOPIC=$MQ_PREFIX/indicadores
if [[ ! -f $SECRETS/instalacion ]]; then
  [[ ! -e $BASE ]] || fail "Ya existe $BASE; se evita sobrescribirlo."
  if [[ $NR_EXIST == 1 ]] && unit_exists "$NR_SERVICE"; then fail "Ya existe $NR_SERVICE; no se sobrescribirá."; fi
  if [[ $MQ_EXIST == 1 ]] && unit_exists proyecto-mosquitto; then fail 'Ya existe proyecto-mosquitto; no se sobrescribirá.'; fi
fi
if ! unit_exists "$NR_SERVICE" && port_used "$NR_PORT"; then fail "Puerto $NR_PORT ocupado; no se modificó Node-RED existente."; fi
if [[ $MQ_EXIST == 0 ]] && ! unit_exists mosquitto && port_used 1883; then fail "Puerto MQTT 1883 ocupado por una aplicación no reconocida."; fi
if ! unit_exists mariadb && port_used 3306; then fail 'Puerto 3306 ocupado por otra base de datos.'; fi
if ! unit_exists grafana-server && port_used 3000; then fail 'Puerto 3000 ocupado por otra aplicación.'; fi
if command -v node >/dev/null; then
  major=$(node -p 'process.versions.node.split(".")[0]')
  (( major >= 18 )) || fail 'Node.js existente es anterior a 18; no se actualizará automáticamente.'
  if (( major < 22 )); then echo '[AVISO] Node.js antiguo; se usará Node-RED 4, se recomienda actualizar Node.js por separado.'; fi
fi
if [[ $DB_EXIST == 1 ]]; then
  command -v mariadb >/dev/null || dnf install -y mariadb
  systemctl is-active --quiet mariadb || systemctl start mariadb
  mariadb -Nse 'SELECT 1' >/dev/null || fail 'MariaDB existente requiere acceso administrativo local.'
  if [[ ! -f $SECRETS/instalacion ]] && [[ $(mariadb -Nse "SELECT COUNT(*) FROM information_schema.SCHEMATA WHERE SCHEMA_NAME='$DB_NAME'") != 0 ]]; then fail "Base $DB_NAME ya existe; se evita sobrescribirla."; fi
  if [[ ! -f $SECRETS/instalacion ]] && [[ $(mariadb -Nse "SELECT COUNT(*) FROM mysql.user WHERE User IN ('hnmx_auto_nr','hnmx_auto_gf')") != 0 ]]; then fail 'Ya existen usuarios SQL reservados para este proyecto.'; fi
fi
for f in flows.json dashboard.json proyecto_clase.sql enviar_datos.sh enviar_adicionales.sh honduras_mexico_1980_2025.csv poblacion_departamentos_1980_2025.csv cobertura_salud_1980_2025.csv config/mosquitto.conf config/dashboard.yaml config/datasource.yaml; do
  [[ -s $DIR/$f ]] || { echo "Falta $f"; exit 1; }
done
install -d -m 700 "$SECRETS"

echo '[1/8] Instalando dependencias'
pkg() { if rpm -q "$1" >/dev/null 2>&1; then echo "[OK] $1 ya instalado"; else dnf install -y "$1"; fi; }
for p in python3 openssl curl policycoreutils iproute; do pkg "$p"; done
if ! command -v node >/dev/null; then dnf module enable -y nodejs:22; pkg nodejs; fi
command -v npm >/dev/null || pkg npm
if ! unit_exists mariadb; then pkg mariadb-server; fi
if ! command -v mosquitto_pub >/dev/null || ! command -v mosquitto_sub >/dev/null || ! command -v mosquitto >/dev/null; then pkg epel-release; pkg mosquitto; fi
if ! unit_exists grafana-server; then
  if [[ ! -e /etc/yum.repos.d/grafana.repo ]]; then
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
  fi
  rpm --import https://rpm.grafana.com/gpg.key
  pkg grafana
fi
if [[ $GF_EXIST == 1 ]]; then
  echo "[AVISO] Se reiniciará Grafana brevemente para cargar únicamente los archivos del proyecto."
  systemctl is-active --quiet grafana-server || systemctl start grafana-server
  for j in {1..30}; do curl -fsS http://127.0.0.1:3000/api/health >/dev/null 2>&1 && break; sleep 2; done
  curl -fsS http://127.0.0.1:3000/api/health >/dev/null || fail 'Grafana existente no responde en el puerto local 3000 (instalación no estándar).'
fi
# Reutilizar MQTT si permite publicar y recibir localmente sin credenciales.
if [[ $MQ_EXIST == 1 && ! -f $SECRETS/instalacion ]]; then
  systemctl is-active --quiet mosquitto || systemctl start mosquitto || true
  token="prueba-$(openssl rand -hex 8)"
  testtopic="hnmx-auto/prueba/$token"
  probe=$(mktemp)
  mosquitto_sub -h 127.0.0.1 -p 1883 -t "$testtopic" -C 1 -W 4 > "$probe" 2>/dev/null &
  subpid=$!; sleep 1
  if mosquitto_pub -h 127.0.0.1 -p 1883 -t "$testtopic" -q 1 -m "$token" >/dev/null 2>&1 && wait "$subpid" && grep -Fxq "$token" "$probe"; then
    MQ_PORT=1883; MQ_SERVICE=mosquitto
    echo '[OK] MQTT existente reutilizado'
  else
    kill "$subpid" 2>/dev/null || true; wait "$subpid" 2>/dev/null || true
    MQ_PORT=18883; MQ_SERVICE=proyecto-mosquitto
    echo '[INFO] MQTT existente no permite acceso local anónimo; se usará un broker local separado.'
  fi
  rm -f "$probe"
  sed -i -e "s/^MQ_PORT=.*/MQ_PORT=$MQ_PORT/" -e "s/^MQ_SERVICE=.*/MQ_SERVICE=$MQ_SERVICE/" "$SECRETS/modo.env"
fi
if [[ $MQ_SERVICE == proyecto-mosquitto ]] && ! unit_exists "$MQ_SERVICE" && port_used "$MQ_PORT"; then fail "Puerto $MQ_PORT ocupado."; fi
if [[ ! -f $SECRETS/credenciales.txt ]]; then
  (umask 077; printf 'DB_NR=%s\nDB_GF=%s\nADMIN_NR=%s\nADMIN_GF=%s\n' "$(openssl rand -hex 24)" "$(openssl rand -hex 24)" "$(openssl rand -hex 16)" "$(openssl rand -hex 16)" > "$SECRETS/credenciales.txt")
fi
source "$SECRETS/credenciales.txt"
NR_DB_USER=nodered_proyecto; GF_DB_USER=grafana_proyecto
if [[ $DB_EXIST == 1 ]]; then NR_DB_USER=hnmx_auto_nr; GF_DB_USER=hnmx_auto_gf; fi
install -d -m 755 "$BASE"
install -m 644 "$DIR/honduras_mexico_1980_2025.csv" "$BASE/"
install -m 755 "$DIR/enviar_datos.sh" "$BASE/"
for f in poblacion_departamentos_1980_2025.csv cobertura_salud_1980_2025.csv; do install -m 644 "$DIR/$f" "$BASE/"; done
install -m 755 "$DIR/enviar_adicionales.sh" "$BASE/"
touch "$SECRETS/instalacion"
echo '[2/8] Configurando MariaDB'
if [[ $DB_EXIST == 0 ]]; then
cat > /etc/my.cnf.d/proyecto-local.cnf <<'SQLCONF'
[mysqld]
bind-address=127.0.0.1
SQLCONF
systemctl enable --now mariadb
systemctl restart mariadb
else
  systemctl is-active --quiet mariadb || systemctl start mariadb
fi
sed "s/\`proyecto_clase\`/\`$DB_NAME\`/g" "$DIR/proyecto_clase.sql" | mariadb
mariadb <<SQL
CREATE USER IF NOT EXISTS '$NR_DB_USER'@'127.0.0.1' IDENTIFIED BY '$DB_NR';
ALTER USER '$NR_DB_USER'@'127.0.0.1' IDENTIFIED BY '$DB_NR';
GRANT SELECT, INSERT, UPDATE ON $DB_NAME.* TO '$NR_DB_USER'@'127.0.0.1';
CREATE USER IF NOT EXISTS '$GF_DB_USER'@'127.0.0.1' IDENTIFIED BY '$DB_GF';
ALTER USER '$GF_DB_USER'@'127.0.0.1' IDENTIFIED BY '$DB_GF';
GRANT SELECT ON $DB_NAME.* TO '$GF_DB_USER'@'127.0.0.1';
SQL
MYSQL_PWD="$DB_NR" mariadb -h 127.0.0.1 -u "$NR_DB_USER" "$DB_NAME" -Nse 'SELECT 1' >/dev/null || fail 'MariaDB no permite conexiones TCP locales; no se modificará su configuración existente.'
echo '[3/8] Configurando MQTT local' 
if [[ $MQ_EXIST == 0 ]]; then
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
elif [[ $MQ_SERVICE == proyecto-mosquitto ]]; then
  install -d -m 755 /etc/mosquitto
  printf 'listener %s 127.0.0.1\nallow_anonymous true\npersistence false\n' "$MQ_PORT" > /etc/mosquitto/proyecto-indicadores.conf
  chown root:mosquitto /etc/mosquitto/proyecto-indicadores.conf
  chmod 640 /etc/mosquitto/proyecto-indicadores.conf
  cat > /etc/systemd/system/proyecto-mosquitto.service <<UNIT
[Unit]
Description=MQTT local Proyecto Indicadores
After=network.target
[Service]
User=mosquitto
ExecStart=$(command -v mosquitto) -c /etc/mosquitto/proyecto-indicadores.conf
Restart=on-failure
[Install]
WantedBy=multi-user.target
UNIT
  systemctl daemon-reload
  restorecon -R /etc/mosquitto
  systemctl enable --now "$MQ_SERVICE"
else
  systemctl is-active --quiet mosquitto || systemctl start mosquitto
fi
echo '[4/8] Preparando Node-RED'
id proyecto-nr >/dev/null 2>&1 || useradd --system --home-dir "$BASE/nodered" --shell /sbin/nologin proyecto-nr
NR=$BASE/nodered
install -d -o proyecto-nr -g proyecto-nr -m 750 "$NR"
NR_ENTRY=$NR/node_modules/node-red/red.js
if [[ $NR_EXIST == 1 ]] && command -v node-red >/dev/null; then
  candidate=$(readlink -f "$(command -v node-red)")
  if [[ $candidate == */red.js ]] && runuser -u proyecto-nr -- test -r "$candidate"; then
    version=$(node -p 'require(process.argv[1]).version.split(".")[0]' "$(dirname "$candidate")/package.json" 2>/dev/null || echo 0)
    if [[ $version =~ ^[0-9]+$ ]] && (( version == 4 || (version == 5 && $(node -p 'Number(process.versions.node.split(".")[0])') >= 22) )); then NR_ENTRY=$candidate; fi
  fi
fi
if [[ $NR_ENTRY != "$NR/node_modules/node-red/red.js" ]]; then echo "[OK] Reutilizando Node-RED: $NR_ENTRY"; fi
if [[ $NR_ENTRY == "$NR/node_modules/node-red/red.js" && ! -f $NR_ENTRY ]]; then
  runuser -u proyecto-nr -- npm --prefix "$NR" --cache "$NR/.npm" install --omit=dev node-red@4
fi
if [[ ! -d $NR/node_modules/node-red-node-mysql || ! -d $NR/node_modules/bcryptjs ]]; then
  runuser -u proyecto-nr -- npm --prefix "$NR" --cache "$NR/.npm" install --omit=dev node-red-node-mysql@3.0.3 bcryptjs@3
fi
if [[ -f $NR/flows.json ]]; then cp -p "$NR/flows.json" "$SECRETS/flows-respaldo.json"; fi
python3 - "$DIR/flows.json" "$NR/flows.json" "$MQ_PORT" "$DB_NAME" "$MQ_PREFIX" <<'PYFLOW'
import json,sys
src,dst,port,db,prefix=sys.argv[1:]
data=json.load(open(src))
for n in data:
    if n.get('type')=='mqtt-broker': n['port']=int(port)
    if n.get('type')=='mqtt in': n['topic']=prefix+'/+'
    if n.get('type')=='function': n['func']=n['func'].replace('proyecto/',prefix+'/')
    if n.get('type')=='MySQLdatabase': n['db']=db
with open(dst,'w') as f: json.dump(data,f,indent=2)
PYFLOW
chown proyecto-nr:proyecto-nr "$NR/flows.json"
chmod 640 "$NR/flows.json"
HASH=$(printf '%s' "$ADMIN_NR" | node -e 'const fs=require("fs");const b=require(process.argv[1]);console.log(b.hashSync(fs.readFileSync(0,"utf8"),12))' "$NR/node_modules/bcryptjs")
# Credenciales iniciales locales, protegidas por permisos; no se publican.
(umask 077; cat > "$NR/flows_cred.json" <<JSON
{"3bf31a96e250d736":{"user":"$NR_DB_USER","password":"$DB_NR"}}
JSON
cat > "$NR/settings.js" <<JS
module.exports={flowFile:'flows.json',uiPort:$NR_PORT,uiHost:'0.0.0.0',credentialSecret:false,adminAuth:{type:'credentials',users:[{username:'admin',password:'$HASH',permissions:'*'}]}};
JS
)
chown proyecto-nr:proyecto-nr "$NR/flows_cred.json" "$NR/settings.js"
chmod 600 "$NR/flows_cred.json" "$NR/settings.js"
cat > /etc/systemd/system/$NR_SERVICE.service <<UNIT
[Unit]
Description=Node-RED Proyecto Indicadores
After=network.target mariadb.service $MQ_SERVICE.service
Requires=mariadb.service $MQ_SERVICE.service
[Service]
Type=simple
User=proyecto-nr
Group=proyecto-nr
WorkingDirectory=$NR
ExecStart=$(command -v node) $NR_ENTRY --userDir $NR --settings $NR/settings.js
Restart=on-failure
RestartSec=5
[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
systemctl enable --now "$NR_SERVICE"
systemctl restart "$NR_SERVICE"
echo '[5/8] Cargando registros por Bash y MQTT'
for script in enviar_datos.sh enviar_adicionales.sh; do
  sed -e "s/-p 1883/-p $MQ_PORT/g" -e "s|proyecto/|$MQ_PREFIX/|g" "$DIR/$script" > "$BASE/$script"
done
# Esperar al editor y después a las conexiones MQTT/SQL.
for j in {1..60}; do
  if curl -fsS -o /dev/null "http://127.0.0.1:$NR_PORT/"; then break; fi
  sleep 2
done
sleep 5
verificar_datos() {
  local tabla archivo esperado total
  for par in 'indicadores:honduras_mexico_1980_2025.csv' 'poblacion_departamentos:poblacion_departamentos_1980_2025.csv' 'cobertura_salud:cobertura_salud_1980_2025.csv'; do
    tabla=${par%%:*}; archivo=${par#*:}
    esperado=$(python3 -c 'import csv,sys; print(sum(1 for _ in csv.DictReader(open(sys.argv[1],encoding="utf-8-sig"))))' "$BASE/$archivo")
    total=$(mariadb -Nse "SELECT COUNT(*) FROM $DB_NAME.$tabla")
    [[ $total == "$esperado" ]] || return 1
  done
}
OK=0
for intento in 1 2 3; do
  bash "$BASE/enviar_datos.sh"
  bash "$BASE/enviar_adicionales.sh"
  for j in {1..30}; do
    if verificar_datos; then OK=1; break 2; fi
    sleep 2
  done
done
[[ $OK == 1 ]] || fail "Carga incompleta; revisa journalctl -u $NR_SERVICE"
echo '[OK] Conteos de los tres CSV verificados'
echo '[6/8] Aprovisionando Grafana'
if [[ -f $GF_DIR/dashboard.json ]]; then cp -p "$GF_DIR/dashboard.json" "$SECRETS/dashboard-respaldo.json"; fi
install -d -o root -g grafana -m 750 "$GF_DIR"
python3 - "$DIR/dashboard.json" "$GF_DIR/dashboard.json" "$GF_UID" "$DASH_UID" "$GF_NAME" "$DB_NAME" <<'PYDASH'
import json,sys
src,dst,uid,dash,name,db=sys.argv[1:]
data=json.load(open(src))
def fix(x):
    if isinstance(x,dict):
        for k,v in list(x.items()):
            if isinstance(v,str):
                x[k]=v.replace('${DS_MYSQL}',uid).replace('ag5y35n9soem8c',uid).replace("$__timeFilter(CAST(CONCAT(anio, '-01-01') AS DATETIME))", "CAST(CONCAT(anio, '-01-01') AS DATETIME) BETWEEN $__timeFrom() AND $__timeTo()")
                if k=='datasource' and v=='mysql': x[k]=name
                if k=='dataset' and v=='proyecto_clase': x[k]=db
            else: fix(v)
    elif isinstance(x,list):
        for v in x: fix(v)
fix(data)
data.pop('__inputs',None)
data['uid']=dash; data['id']=None
with open(dst,'w') as f: json.dump(data,f,indent=2,ensure_ascii=False)
PYDASH
chown root:grafana "$GF_DIR/dashboard.json"
chmod 640 "$GF_DIR/dashboard.json"
install -d /etc/grafana/provisioning/{datasources,dashboards}
GF_PROVIDER=indicadores
if [[ $GF_EXIST == 1 ]]; then GF_PROVIDER=hnmx-indicadores-auto; fi
sed -e "s|/var/lib/grafana/proyecto-dashboards|$GF_DIR|" -e "s/name: indicadores/name: $GF_PROVIDER/" "$DIR/config/dashboard.yaml" > "/etc/grafana/provisioning/dashboards/$GF_FILE"
chown root:grafana "/etc/grafana/provisioning/dashboards/$GF_FILE"
chmod 640 "/etc/grafana/provisioning/dashboards/$GF_FILE"
GF_DEFAULT=true
if [[ $GF_EXIST == 1 ]]; then GF_DEFAULT=false; fi
sed -e "s/__DB_PASSWORD__/$DB_GF/" -e "s/ag5y35n9soem8c/$GF_UID/" -e "s/name: mysql/name: $GF_NAME/" -e "s/database: proyecto_clase/database: $DB_NAME/" -e "s/user: grafana_proyecto/user: $GF_DB_USER/" -e "s/isDefault: true/isDefault: $GF_DEFAULT/" "$DIR/config/datasource.yaml" > "/etc/grafana/provisioning/datasources/$GF_FILE"
chown root:grafana "/etc/grafana/provisioning/datasources/$GF_FILE"
chmod 640 "/etc/grafana/provisioning/datasources/$GF_FILE"
if [[ $GF_EXIST == 0 ]]; then
install -d /etc/systemd/system/grafana-server.service.d
(umask 077; printf 'GF_SECURITY_ADMIN_PASSWORD=%s\nGF_USERS_ALLOW_SIGN_UP=false\n' "$ADMIN_GF" > "$SECRETS/grafana.env")
cat > /etc/systemd/system/grafana-server.service.d/proyecto.conf <<UNIT
[Service]
EnvironmentFile=$SECRETS/grafana.env
UNIT
fi
restorecon -R /etc/grafana /var/lib/grafana
systemctl daemon-reload
if [[ $GF_EXIST == 0 ]]; then systemctl enable --now grafana-server; fi
echo "Cargando configuración del proyecto en Grafana (reinicio del servicio)"
systemctl restart grafana-server
echo '[7/8] Verificando Grafana y habilitando acceso web'
for j in {1..60}; do
 if curl -fsS http://127.0.0.1:3000/api/health >/dev/null; then break; fi
 sleep 2
done
curl -fsS http://127.0.0.1:3000/api/health
if [[ $GF_EXIST == 0 ]]; then
  curl -fsS -u "admin:$ADMIN_GF" "http://127.0.0.1:3000/api/datasources/uid/$GF_UID/health"
  curl -fsS -u "admin:$ADMIN_GF" "http://127.0.0.1:3000/api/dashboards/uid/$DASH_UID" >/dev/null
else
  # Verificar la importación sin utilizar ni cambiar contraseñas ajenas.
  if [[ -r /var/lib/grafana/grafana.db ]]; then
    python3 - "$DASH_UID" "$GF_UID" <<'PYVERIFY'
import sqlite3,sys
try:
    c=sqlite3.connect('file:/var/lib/grafana/grafana.db?mode=ro',uri=True)
    dash=c.execute('SELECT 1 FROM dashboard WHERE uid=? AND org_id=1',(sys.argv[1],)).fetchone()
    ds=c.execute('SELECT 1 FROM data_source WHERE uid=? AND org_id=1',(sys.argv[2],)).fetchone()
    if dash and ds: print('[OK] Dashboard y fuente de datos registrados en Grafana')
    else: print('[AVISO] No se confirmó la importación en SQLite; comprueba el dashboard en el navegador.')
except sqlite3.Error as e:
    print('[AVISO] No se pudo verificar el dashboard mediante SQLite:',e)
PYVERIFY
  fi
  echo 'Grafana existente: verifica las gráficas con tus credenciales habituales.' 
fi
if [[ $DB_EXIST == 0 && $GF_EXIST == 0 && $NR_EXIST == 0 && $MQ_EXIST == 0 ]]; then pkg firewalld; systemctl enable --now firewalld; fi
if systemctl is-active --quiet firewalld; then
  firewall-cmd --permanent --add-port="$NR_PORT/tcp"
  if [[ $GF_EXIST == 0 ]]; then firewall-cmd --permanent --add-port=3000/tcp; fi
  firewall-cmd --reload
fi
echo '[8/8] Verificación final'
for svc in mariadb "$MQ_SERVICE" "$NR_SERVICE" grafana-server; do systemctl is-active "$svc"; done
mariadb -e "SELECT pais, COUNT(*) AS registros FROM $DB_NAME.indicadores GROUP BY pais; SELECT COUNT(*) AS departamentos, COUNT(poblacion) AS disponibles FROM $DB_NAME.poblacion_departamentos; SELECT COUNT(*) AS salud, COUNT(indice_uhc) AS disponibles FROM $DB_NAME.cobertura_salud;"
touch "$SECRETS/instalacion"
IP=$(hostname -I | awk '{print $1}')
printf '\nINSTALACION COMPLETADA\nGrafana: http://%s:3000/d/%s\nNode-RED: http://%s:%s\nCredenciales del proyecto: sudo cat %s/credenciales.txt\n' "$IP" "$DASH_UID" "$IP" "$NR_PORT" "$SECRETS"
if [[ $GF_EXIST == 1 ]]; then echo 'Grafana: conserva tu usuario y contraseña anteriores. Confirma el dashboard con tu sesión.'; fi
if [[ $NR_EXIST == 1 ]]; then echo 'Node-RED anterior intacto; proyecto en instancia separada.'; fi
