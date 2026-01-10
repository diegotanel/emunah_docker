#!/bin/bash
set -e

echo "=== CUSTOM SQL SERVER ENTRYPOINT (Optimizado + Backups) ==="

LOG_FILE="/var/opt/mssql/init.log"

echo "==== Inicio del wrapper: $(date) ====" | tee -a "$LOG_FILE"

# -------------------------------------------
# 0. FIX PERMISOS BACKUPS (ANTES DE SQL)
# -------------------------------------------
echo "[INFO] Preparando /tmp/backups..." | tee -a "$LOG_FILE"

mkdir -p /tmp/backups
chown -R mssql:mssql /tmp/backups
chmod -R 775 /tmp/backups

echo "[INFO] Permisos /tmp/backups:" | tee -a "$LOG_FILE"
ls -ld /tmp/backups | tee -a "$LOG_FILE"

# -------------------------------------------
# 1. Detectar primer arranque
# -------------------------------------------
FIRST_RUN=0
if [ ! -f "/var/opt/mssql/.db_initialized" ]; then
    FIRST_RUN=1
    echo "[INFO] Primer arranque detectado" | tee -a "$LOG_FILE"
else
    echo "[INFO] Arranque normal (no es la primera vez)" | tee -a "$LOG_FILE"
fi

# -------------------------------------------
# 2. Iniciar SQL Server (background)
# -------------------------------------------
echo "[INFO] Iniciando SQL Server..." | tee -a "$LOG_FILE"
/opt/mssql/bin/sqlservr &
SQL_PID=$!

# -------------------------------------------
# 3. Esperar a que SQL Server esté listo
# -------------------------------------------
wait_for_sql() {

    echo "[INFO] Esperando que SQL esté listo..." | tee -a "$LOG_FILE"

    for i in {1..200}; do  # ~400 segundos
        if /opt/mssql-tools18/bin/sqlcmd \
            -S localhost \
            -U sa \
            -P "$MSSQL_SA_PASSWORD" \
            -C \
            -Q "SELECT 1;" &>/dev/null; then

            echo "[OK] SQL Server respondió correctamente" | tee -a "$LOG_FILE"
            return 0
        fi

        if (( i % 10 == 0 )); then
            echo "[INFO] SQL no listo aún... (${i}s)" | tee -a "$LOG_FILE"
        fi

        sleep 2
    done

    echo "[ERROR] SQL Server NO terminó de inicializar" | tee -a "$LOG_FILE"
    kill $SQL_PID
    exit 1
}

wait_for_sql

# -------------------------------------------
# 4. Ejecutar scripts solo en primer arranque
# -------------------------------------------
if [ $FIRST_RUN -eq 1 ]; then

    if [ -d "/init-scripts" ]; then
        echo "[INFO] Ejecutando scripts de inicialización..." | tee -a "$LOG_FILE"

        for sql_file in /init-scripts/*.sql; do
            [ -f "$sql_file" ] || continue

            echo "   -> Ejecutando $(basename "$sql_file")" | tee -a "$LOG_FILE"

            if /opt/mssql-tools18/bin/sqlcmd \
                -C \
                -S localhost \
                -U sa \
                -P "$MSSQL_SA_PASSWORD" \
                -v EMUNAH_USER="$(printf '%s' "$EMUNAH_USER")" \
                   EMUNAH_PASSWORD="$(printf '%s' "$EMUNAH_PASSWORD")" \
                -i "$sql_file"; then

                echo "      ✔ OK" | tee -a "$LOG_FILE"
            else
                echo "      ❌ ERROR ejecutando $(basename "$sql_file")" | tee -a "$LOG_FILE"
            fi
        done
    else
        echo "[WARN] No existe /init-scripts, nada para ejecutar" | tee -a "$LOG_FILE"
    fi

    touch /var/opt/mssql/.db_initialized
    echo "[INFO] Marcado primer arranque como completado" | tee -a "$LOG_FILE"
else
    echo "[INFO] No se ejecutan scripts (no es primer arranque)" | tee -a "$LOG_FILE"
fi

# -------------------------------------------
# 5. Mantener SQL corriendo
# -------------------------------------------
wait $SQL_PID

