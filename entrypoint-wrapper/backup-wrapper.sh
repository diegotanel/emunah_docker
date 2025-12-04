#!/bin/bash
set -e

LOG_TAG="[BACKUP-WRAPPER]"

echo "$LOG_TAG Iniciando wrapper de backup..."

# Ruta del script original del contenedor
ORIGINAL_SCRIPT="/assets/functions/backup.sh"

if [ ! -f "$ORIGINAL_SCRIPT" ]; then
    echo "$LOG_TAG ERROR: No se encuentra $ORIGINAL_SCRIPT"
    export RESULT="fail"
    exit 1
fi

echo "$LOG_TAG Ejecutando backup FULL..."

# Ejecutar el script original y capturar salida + exit code
OUTPUT="$($ORIGINAL_SCRIPT 2>&1)"
STATUS=$?

echo "$OUTPUT"

# Evaluar resultado
if [ $STATUS -eq 0 ]; then
    echo "$LOG_TAG Backup finalizado correctamente."
    export RESULT="success"
else
    echo "$LOG_TAG ERROR: El backup terminó con errores (exit code $STATUS)."
    export RESULT="fail"
fi

# Exportar RESULT a un archivo para que cron pueda leerlo
mkdir -p /run/db-backup
echo "$RESULT" > /run/db-backup/last_result

echo "$LOG_TAG RESULT=$RESULT"
exit $STATUS
