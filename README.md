# Honduras vs México — Indicadores socioeconómicos (1980–2025)

Proyecto de clase: Bash scripting, MQTT (Mosquitto), Node-RED, MariaDB y Grafana.

## Instalación automática

Requisitos: máquina virtual **Rocky Linux 9 actualizada y limpia**, acceso a internet durante la instalación, usuario con sudo, 2 vCPU, preferiblemente 3–4 GB de RAM y 25 GB de disco. No ejecutar sobre la VM original ni sobre servidores con otros servicios de este tipo instalados. El instalador crea servicios y configuración de firewall en una VM dedicada.

Subir todos los archivos de esta carpeta (incluida `config/`) al repositorio de GitHub. En la nueva VM ejecutar:

```bash
sudo dnf install -y git
git clone https://github.com/TU_USUARIO/proyecto-honduras-mexico.git
cd proyecto-honduras-mexico
sudo bash instalar.sh
```

Sustituir TU_USUARIO por el propietario real del repositorio. Git descarga el CSV y las configuraciones junto al instalador; el instalador descarga los paquetes y módulos necesarios, inicia los servicios, carga el CSV mediante MQTT/Node-RED, verifica el número de filas y aprovisiona el dashboard. No requiere importar manualmente los flujos o los paneles.

## Acceso

Ejecutar `hostname -I` para conocer la IP accesible desde Windows. Grafana: `http://IP:3000/d/admhbz9`. Node-RED: `http://IP:1880`. Ambos usan el usuario `admin`, con contraseñas distintas generadas durante la instalación:

```bash
sudo cat /etc/proyecto-indicadores/credenciales.txt
```

`ADMIN_GF` es Grafana y `ADMIN_NR` es Node-RED. No compartir ni publicar este archivo. Las contraseñas de bases de datos son otras dos claves generadas localmente. El editor y Grafana usan HTTP: utilizar solamente una red de laboratorio confiable; para exposición pública configurar HTTPS y controles de acceso adicionales. MQTT y MariaDB escuchan en loopback; no se abren sus puertos al exterior. Mosquitto permite clientes locales anónimos. Las credenciales iniciales de Node-RED se guardan en texto en un archivo local de modo 600 (no cifrado); no copiar ese archivo al repositorio.

## Prueba de aceptación

```bash
sudo systemctl is-active mariadb mosquitto nodered grafana-server
sudo systemctl is-enabled mariadb mosquitto nodered grafana-server
sudo mariadb -e 'SELECT pais,COUNT(*) AS total FROM proyecto_clase.indicadores GROUP BY pais;'
```

Se esperan cuatro servicios activos/habilitados y 46 registros de cada país. Abrir Grafana, verificar los 12 paneles y probar All, Honduras y Mexico. Las cuatro tarjetas y composición del PIB se refieren a 2025; las series históricas respetan el intervalo seleccionado y el selector de país. Las tarjetas superiores permanecen como referencia fija. Salud muestra el último dato disponible del intervalo, no necesariamente del mismo año para ambos países. Los valores faltantes se conservan como NULL. Los datos se presentan tal como fueron proporcionados en el CSV; no se verificó su procedencia externa.

## Demostración de Bash

```bash
sudo bash /opt/proyecto-indicadores/enviar_datos.sh
sudo mariadb -e 'SELECT COUNT(*) FROM proyecto_clase.indicadores;'
```

El flujo realiza INSERT con actualización por clave primaria (año, código de país). Se esperan 92 registros sin duplicación. El script de envío utiliza Python 3 para interpretar CSV y generar JSON, y Bash para recorrer y transmitir registros con mosquitto_pub. No se importa directamente el CSV en SQL.

## Archivos

- `instalar.sh`: instalador para Rocky Linux 9.
- `enviar_datos.sh`: envío MQTT, independiente del directorio actual.
- `flows.json`: flujo exportado, con conversión JSON explícita.
- `dashboard.json`: dashboard clásico adaptado para instalación.
- `dashboard_v2.json`: copia original de referencia (no utilizada por el instalador).
- `proyecto_clase.sql`: esquema sin borrado de tabla.
- `config/`: plantillas de configuración sin contraseñas reales.
- `.gitignore`: exclusiones de archivos locales sensibles.

## Diagnóstico y limitaciones

Si la instalación falla, revisar el mensaje y `sudo journalctl -u nodered -u mosquitto -u grafana-server -n 80 --no-pager`. El instalador conserva las claves generadas y puede repetirse en su VM dedicada; vuelve a desplegar las configuraciones del repositorio y puede reemplazar cambios manuales del flujo/dashboard. No borra la tabla de indicadores. La excepción del Watchdog de Mosquitto se conserva por el fallo observado en el laboratorio; systemd todavía reinicia el proceso si falla, pero no supervisa su respuesta mediante Watchdog. Node-RED 4 con Node.js 22 y MySQL 3.0.3 son las versiones objetivo; Grafana y los paquetes RPM se descargan del repositorio disponible. Si se desea reproducibilidad exacta, fijar versiones tras la prueba real. La sintaxis y datos se comprobaron fuera de Rocky Linux; la instalación integral requiere una VM real.

Documentación: https://nodered.org/docs/user-guide/runtime/configuration ; https://grafana.com/docs/grafana/latest/administration/provisioning/
