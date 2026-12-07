#!/bin/bash

set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"

enviar_csv() {

    local archivo="$1"
    local topico="$2"
    local contador=0
    local temporal

    temporal=$(mktemp)

    if ! python3 - "$archivo" > "$temporal" <<'PY'
import csv
import json
import sys

with open(sys.argv[1], encoding="utf-8-sig") as archivo:
    for fila in csv.DictReader(archivo):
        datos = {
            k: v if v != "" else None
            for k, v in fila.items()
        }

        print(json.dumps(datos, ensure_ascii=False))
PY
    then
        rm -f "$temporal"
        return 1
    fi

    while IFS= read -r registro
    do

        if ! mosquitto_pub \
            -h 127.0.0.1 \
            -p 1883 \
            -t "$topico" \
            -q 1 \
            -m "$registro"
        then
            rm -f "$temporal"
            return 1
        fi

        contador=$((contador + 1))

        echo "Registro $contador enviado a $topico"

        sleep 0.1

    done < "$temporal"

    rm -f "$temporal"

    echo "Total enviados: $contador"
}

echo "Iniciando envio de datos adicionales"

enviar_csv \
    "$DIR/poblacion_departamentos_1980_2025.csv" \
    "proyecto/poblacion"

enviar_csv \
    "$DIR/cobertura_salud_1980_2025.csv" \
    "proyecto/salud"

echo "Envio finalizado correctamente"
