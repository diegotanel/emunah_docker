#!/bin/bash
# Test de integración con Loki para el sistema de backup
# Valida que los logs se envíen correctamente a Loki y se puedan consultar

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEST_LOG="/tmp/loki-integration-test-$(date '+%Y%m%d-%H%M%S').log"
LOKI_URL="http://localhost:3100"

# Colores para output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Función para logging
log_info() {
    echo -e "${GREEN}[INFO]${NC} $1" | tee -a "$TEST_LOG"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1" | tee -a "$TEST_LOG"
}

log_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1" | tee -a "$TEST_LOG"
}

# Función para verificar si Loki está disponible
check_loki_availability() {
    log_info "Verificando disponibilidad de Loki en $LOKI_URL"
    
    local max_attempts=30
    local attempt=1
    
    while [ $attempt -le $max_attempts ]; do
        if curl -s -f "$LOKI_URL/ready" > /dev/null 2>&1; then
            log_info "Loki está disponible (intento $attempt/$max_attempts)"
            return 0
        fi
        
        log_warning "Loki no disponible, reintentando en 2 segundos (intento $attempt/$max_attempts)"
        sleep 2
        attempt=$((attempt + 1))
    done
    
    log_error "Loki no está disponible después de $max_attempts intentos"
    return 1
}

# Función para enviar log de prueba a Loki
send_test_log() {
    local test_message="$1"
    local test_label="$2"
    local timestamp_ns=$(date +%s%N)
    
    log_info "Enviando log de prueba: $test_message"
    
    # Crear payload JSON para Loki
    local payload=$(cat << EOF
{
  "streams": [
    {
      "stream": {
        "service": "backup-test",
        "component": "integration-test",
        "level": "info",
        "test_label": "$test_label"
      },
      "values": [
        ["$timestamp_ns", "$test_message"]
      ]
    }
  ]
}
EOF
)
    
    # Enviar a Loki
    local response=$(curl -s -w "%{http_code}" -X POST \
        -H "Content-Type: application/json" \
        -d "$payload" \
        "$LOKI_URL/loki/api/v1/push")
    
    local http_code="${response: -3}"
    
    if [ "$http_code" = "204" ]; then
        log_info "Log enviado exitosamente a Loki (HTTP $http_code)"
        return 0
    else
        log_error "Error enviando log a Loki (HTTP $http_code)"
        return 1
    fi
}

# Función para consultar logs en Loki
query_loki_logs() {
    local query="$1"
    local limit="${2:-10}"
    
    log_info "Consultando logs en Loki: $query"
    
    # Construir URL de consulta
    local query_url="$LOKI_URL/loki/api/v1/query_range"
    local start_time=$(date -d '5 minutes ago' +%s%N)
    local end_time=$(date +%s%N)
    
    # Realizar consulta
    local response=$(curl -s -G "$query_url" \
        --data-urlencode "query=$query" \
        --data-urlencode "start=$start_time" \
        --data-urlencode "end=$end_time" \
        --data-urlencode "limit=$limit")
    
    if [ $? -eq 0 ]; then
        # Verificar si la respuesta contiene datos
        local result_count=$(echo "$response" | jq -r '.data.result | length' 2>/dev/null || echo "0")
        
        if [ "$result_count" -gt 0 ]; then
            log_info "Consulta exitosa: $result_count resultados encontrados"
            echo "$response" | jq -r '.data.result[].values[][]' 2>/dev/null | head -5 | while read -r line; do
                log_info "  Log encontrado: $line"
            done
            return 0
        else
            log_warning "Consulta exitosa pero sin resultados"
            return 1
        fi
    else
        log_error "Error realizando consulta a Loki"
        return 1
    fi
}

# Función para verificar logs del contenedor de backup
check_backup_container_logs() {
    log_info "Verificando logs del contenedor de backup en Loki"
    
    # Consultar logs del contenedor mssql-backup-full
    local backup_query='{container="mssql-backup-full"}'
    
    if query_loki_logs "$backup_query" 5; then
        log_info "✓ Logs del contenedor de backup encontrados en Loki"
        return 0
    else
        log_error "✗ No se encontraron logs del contenedor de backup en Loki"
        return 1
    fi
}

# Función para verificar métricas de Loki
check_loki_metrics() {
    log_info "Verificando métricas de Loki"
    
    local metrics_url="$LOKI_URL/metrics"
    local response=$(curl -s "$metrics_url")
    
    if [ $? -eq 0 ]; then
        # Verificar algunas métricas clave
        local ingested_lines=$(echo "$response" | grep "loki_ingester_lines_received_total" | head -1)
        local ingested_bytes=$(echo "$response" | grep "loki_ingester_bytes_received_total" | head -1)
        
        if [ -n "$ingested_lines" ] && [ -n "$ingested_bytes" ]; then
            log_info "✓ Métricas de Loki disponibles"
            log_info "  Líneas ingeridas: $ingested_lines"
            log_info "  Bytes ingeridos: $ingested_bytes"
            return 0
        else
            log_warning "Métricas de Loki disponibles pero sin datos de ingesta"
            return 1
        fi
    else
        log_error "✗ No se pudieron obtener métricas de Loki"
        return 1
    fi
}

# Función para test completo de integración
run_integration_test() {
    log_info "=== INICIANDO TEST DE INTEGRACIÓN CON LOKI ==="
    
    local test_passed=0
    local test_failed=0
    
    # Test 1: Verificar disponibilidad de Loki
    log_info "Test 1: Verificar disponibilidad de Loki"
    if check_loki_availability; then
        log_info "✓ Test 1 PASÓ"
        test_passed=$((test_passed + 1))
    else
        log_error "✗ Test 1 FALLÓ"
        test_failed=$((test_failed + 1))
    fi
    
    # Test 2: Enviar log de prueba
    log_info "Test 2: Enviar log de prueba"
    if send_test_log "Test de integración Loki - $(date)" "integration-test"; then
        log_info "✓ Test 2 PASÓ"
        test_passed=$((test_passed + 1))
    else
        log_error "✗ Test 2 FALLÓ"
        test_failed=$((test_failed + 1))
    fi
    
    # Esperar un momento para que el log se procese
    sleep 3
    
    # Test 3: Consultar log de prueba
    log_info "Test 3: Consultar log de prueba"
    if query_loki_logs '{service="backup-test"}' 5; then
        log_info "✓ Test 3 PASÓ"
        test_passed=$((test_passed + 1))
    else
        log_error "✗ Test 3 FALLÓ"
        test_failed=$((test_failed + 1))
    fi
    
    # Test 4: Verificar logs del contenedor de backup
    log_info "Test 4: Verificar logs del contenedor de backup"
    if check_backup_container_logs; then
        log_info "✓ Test 4 PASÓ"
        test_passed=$((test_passed + 1))
    else
        log_error "✗ Test 4 FALLÓ"
        test_failed=$((test_failed + 1))
    fi
    
    # Test 5: Verificar métricas
    log_info "Test 5: Verificar métricas de Loki"
    if check_loki_metrics; then
        log_info "✓ Test 5 PASÓ"
        test_passed=$((test_passed + 1))
    else
        log_error "✗ Test 5 FALLÓ"
        test_failed=$((test_failed + 1))
    fi
    
    # Resumen
    log_info "=== RESUMEN DEL TEST DE INTEGRACIÓN ==="
    log_info "Tests pasados: $test_passed"
    log_info "Tests fallidos: $test_failed"
    log_info "Total: $((test_passed + test_failed))"
    
    if [ $test_failed -eq 0 ]; then
        log_info "🎉 TODOS LOS TESTS PASARON"
        return 0
    else
        log_error "❌ $test_failed TESTS FALLARON"
        return 1
    fi
}

# Verificar dependencias
check_dependencies() {
    local missing_deps=0
    
    if ! command -v curl > /dev/null 2>&1; then
        log_error "curl no está instalado"
        missing_deps=$((missing_deps + 1))
    fi
    
    if ! command -v jq > /dev/null 2>&1; then
        log_error "jq no está instalado"
        missing_deps=$((missing_deps + 1))
    fi
    
    if [ $missing_deps -gt 0 ]; then
        log_error "Faltan $missing_deps dependencias. Instale curl y jq para ejecutar este test."
        return 1
    fi
    
    return 0
}

# Función principal
main() {
    echo "Test de Integración con Loki - Sistema de Backup SQL Servers"
    echo "============================================================"
    
    # Verificar dependencias
    if ! check_dependencies; then
        exit 1
    fi
    
    # Ejecutar test de integración
    if run_integration_test; then
        log_info "Test de integración completado exitosamente"
        exit 0
    else
        log_error "Test de integración falló"
        exit 1
    fi
}

# Ejecutar si es llamado directamente
if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
    main "$@"
fi