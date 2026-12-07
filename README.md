# Honduras vs México — Grupo N.º 6

Proyecto de Programación para Sistemas Abiertos I (UTH). Rocky Linux 9, Bash, MQTT, Node-RED, MariaDB y Grafana. Integrantes: Noe Andres Rivera Sagastume y Yadhira Alibeth Arriaga Ferrera.

## Instalación
En Rocky Linux 9 con Internet y acceso administrativo, desde la carpeta del repositorio:

```bash
sudo bash instalar.sh --analizar
sudo bash instalar.sh
```
El análisis no modifica el sistema. Se instalan dependencias faltantes y se reutilizan servicios convencionales compatibles; Node-RED puede usar una instancia separada en 1881, MQTT un broker separado en 18883, MariaDB una base separada y Grafana una fuente y dashboard independientes. Grafana existente se reinicia brevemente; conserva su cuenta habitual. Respaldar antes de instalar y probar en una VM. No admite todas las configuraciones personalizadas. En caso de error parcial revisar los servicios antes de repetir.

## Datos
Tres CSV, 1980–2025: indicadores (92 filas), población departamental Honduras (828 filas, 234 con valores de proyecciones 2013–2025 del INE), salud UHC Honduras y México (92 filas, 48 con valores Banco Mundial/OMS). Los vacíos representan información no disponible en las fuentes utilizadas; no son ceros. No se incorporaron censos anteriores al 2013. Las proyecciones departamentales y población nacional del CSV original pueden diferir por fuente/metodología.

Bash publica en tres temas MQTT, un flujo Node-RED valida y almacena en tres tablas. Grafana tiene 16 paneles y selectores de país y año departamental. El archivo dashboard.json Classic es el utilizado por el instalador; dashboard_v2.json es el respaldo original de la exportación, sin las correcciones posteriores del Classic.

## Acceso y comprobación
El instalador imprime direcciones de acceso; Grafana normalmente usa 3000 y Node-RED 1880 o 1881. Credenciales nuevas: `sudo cat /etc/proyecto-indicadores/credenciales.txt` (no compartir). El instalador verifica conteos de las tres tablas: 92, 828, 92. Validar gráficas y filtros en navegador. La instalación integral de esta revisión requiere prueba real en Rocky Linux.

Fuentes: https://data.worldbank.org/ ; https://hdr.undp.org/ ; https://www.trabajo.gob.hn/areamodulodemofragico/ ; https://data.worldbank.org/indicator/SH_UHC_SCI .
