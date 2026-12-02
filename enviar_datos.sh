#!/bin/bash

set -euo pipefail

DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ARCHIVO="${1:-$DIR/honduras_mexico_1980_2025.csv}"
TEMP=$(mktemp)
trap 'rm -f "$TEMP"' EXIT

echo "Iniciando envio de indicadores..."

python3 - "$ARCHIVO" <<'PY' > "$TEMP"
import csv
import json
import sys

with open(sys.argv[1], encoding="utf-8-sig", newline="") as archivo:
    lector = csv.DictReader(archivo)
    for fila in lector:
        datos = {k: v if v != "" else None for k, v in fila.items()}
        print(json.dumps(datos, ensure_ascii=False))
PY

contador=0

while IFS= read -r registro
do
    mosquitto_pub -h 127.0.0.1 -p 1883 -t "proyecto/indicadores" -q 1 -m "$registro"
    contador=$((contador + 1))
    echo "Registro $contador enviado correctamente"
    sleep 0.1
done < "$TEMP"

echo "Total de registros enviados: $contador"
echo "Envio finalizado correctamente"
