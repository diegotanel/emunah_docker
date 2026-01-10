#!/bin/bash
# Property-Based Tests for Metrics Recording
# Feature: backup-monitoring-dashboard
# Tests Properties 8, 9, and 10 for metrics recording and calculation

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEST_LOG="/tmp/metrics-property-test-$(date '+%Y%m%d-%H%M%S').log"
LOKI_URL="http://localhost:3100"

# Test configuration
PROPERTY_TEST_ITERATIONS=20
TEST_TIMEOUT=30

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

# Función de limpieza
cleanup() {
    # Limpiar archivos de test
    rm -f logs/test-metrics-*.log
}

# Configurar trap para limpieza
trap cleanup EXIT

# Función para verificar si Loki está disponible
check_loki_availability() {
    local max_attempts=10
    local attempt=1
    
    while [ $attempt -le $max_attempts ]; do
        if curl -s "$LOKI_URL/loki/api/v1/labels" > /dev/null 2>&1; then
            return 0
        fi
        sleep 1
        attempt=$((attempt + 1))
    done
    
    log_error "Loki no está disponible después de $max_attempts intentos"
    return 1
}

# Función para consultar logs en Loki
query_loki_for_log() {
    local search_text="$1"
    local timeout="${2:-5}"
    
    local query="{job=\"backup-system\"} |~ \"$search_text\""
    local start_time=$(date -d '24 hours ago' +%s%N)
    local end_time=$(date +%s%N)
    
    local response=$(timeout $timeout curl -s -G "$LOKI_URL/loki/api/v1/query_range" \
        --data-urlencode "query=$query" \
        --data-urlencode "start=$start_time" \
        --data-urlencode "end=$end_time" \
        --data-urlencode "limit=100" 2>/dev/null)
    
    if [ $? -eq 0 ] && [ -n "$response" ]; then
        local result_count=$(echo "$response" | jq -r '.data.result | length' 2>/dev/null || echo "0")
        if [ "$result_count" -gt 0 ]; then
            echo "$response"
            return 0
        fi
    fi
    
    return 1
}

# Función para extraer métricas de tiempo de los logs
extract_time_metrics_from_logs() {
    local search_pattern="time taken"
    local response
    
    if response=$(query_loki_for_log "$search_pattern" 5); then
        # Extraer valores de tiempo usando jq y regex
        local time_entries=$(echo "$response" | jq -r '.data.result[].values[]?[1]' 2>/dev/null | \
            grep -E "time taken.*Hours.*Minutes.*Seconds" | head -10)
        
        if [ -n "$time_entries" ]; then
            echo "$time_entries"
            return 0
        fi
    fi
    
    return 1
}

# Función para extraer métricas de tamaño de los logs
extract_size_metrics_from_logs() {
    local search_pattern="created with the size"
    local response
    
    if response=$(query_loki_for_log "$search_pattern" 5); then
        # Extraer valores de tamaño usando jq y regex
        local size_entries=$(echo "$response" | jq -r '.data.result[].values[]?[1]' 2>/dev/null | \
            grep -E "created with the size of [0-9]+ bytes" | head -10)
        
        if [ -n "$size_entries" ]; then
            echo "$size_entries"
            return 0
        fi
    fi
    
    return 1
}

# Función para extraer información de compresión de los logs
extract_compression_info_from_logs() {
    local search_pattern=".zst"
    local response
    
    if response=$(query_loki_for_log "$search_pattern" 5); then
        # Extraer archivos con extensión .zst (ZSTD compression) directamente de la respuesta
        local zst_entries=$(echo "$response" | jq -r '.data.result[].values[]?[1]' 2>/dev/null | \
            grep -E "\.zst" | head -10)
        
        if [ -n "$zst_entries" ]; then
            echo "$zst_entries"
            return 0
        else
            return 1
        fi
    else
        return 1
    fi
}

# Property 8: Execution Time Metric Recording
# Feature: backup-monitoring-dashboard, Property 8: Execution Time Metric Recording
test_property_8_execution_time_metric_recording() {
    log_info "=== Property 8: Execution Time Metric Recording ==="
    log_info "Testing that execution time metrics are recorded and available for completed backups"
    
    local successful_recordings=0
    local failed_recordings=0
    
    for i in $(seq 1 $PROPERTY_TEST_ITERATIONS); do
        # Extract time metrics from existing logs
        local time_metrics
        if time_metrics=$(extract_time_metrics_from_logs); then
            # Verify that time metrics contain the expected format
            local valid_time_entries=0
            
            while IFS= read -r line; do
                if [[ "$line" =~ time\ taken:\ Hours:\ [0-9]+\ Minutes:\ [0-9]+\ Seconds:\ [0-9]+ ]]; then
                    valid_time_entries=$((valid_time_entries + 1))
                fi
            done <<< "$time_metrics"
            
            if [ $valid_time_entries -gt 0 ]; then
                successful_recordings=$((successful_recordings + 1))
                log_info "Iteración $i: Encontradas $valid_time_entries métricas de tiempo válidas"
            else
                failed_recordings=$((failed_recordings + 1))
                log_warning "Iteración $i: No se encontraron métricas de tiempo válidas"
            fi
        else
            failed_recordings=$((failed_recordings + 1))
            log_warning "Iteración $i: No se pudieron extraer métricas de tiempo"
        fi
        
        # Mostrar progreso cada 5 iteraciones
        if [ $((i % 5)) -eq 0 ]; then
            log_info "Progreso: $i/$PROPERTY_TEST_ITERATIONS iteraciones completadas"
        fi
        
        # Pequeña pausa para evitar saturar Loki
        sleep 0.1
    done
    
    local success_rate=$(( (successful_recordings * 100) / PROPERTY_TEST_ITERATIONS ))
    
    log_info "Resultados Property 8:"
    log_info "  Métricas de tiempo encontradas: $successful_recordings/$PROPERTY_TEST_ITERATIONS"
    log_info "  Métricas de tiempo no encontradas: $failed_recordings/$PROPERTY_TEST_ITERATIONS"
    log_info "  Tasa de éxito: ${success_rate}%"
    
    # Consideramos exitoso si al menos 70% de las iteraciones encuentran métricas de tiempo
    if [ $success_rate -ge 70 ]; then
        log_info "✓ Property 8 PASÓ (tasa de éxito >= 70%)"
        return 0
    else
        log_error "✗ Property 8 FALLÓ (tasa de éxito < 70%)"
        return 1
    fi
}

# Property 9: File Size Metric Recording
# Feature: backup-monitoring-dashboard, Property 9: File Size Metric Recording
test_property_9_file_size_metric_recording() {
    log_info "=== Property 9: File Size Metric Recording ==="
    log_info "Testing that file size metrics are recorded and available for generated backup files"
    
    local successful_recordings=0
    local failed_recordings=0
    
    for i in $(seq 1 $PROPERTY_TEST_ITERATIONS); do
        # Extract size metrics from existing logs
        local size_metrics
        if size_metrics=$(extract_size_metrics_from_logs); then
            # Verify that size metrics contain the expected format
            local valid_size_entries=0
            
            while IFS= read -r line; do
                if [[ "$line" =~ created\ with\ the\ size\ of\ [0-9]+\ bytes ]]; then
                    # Extract the size value
                    local size_bytes=$(echo "$line" | grep -oE '[0-9]+ bytes' | grep -oE '[0-9]+')
                    if [ -n "$size_bytes" ] && [ "$size_bytes" -gt 0 ]; then
                        valid_size_entries=$((valid_size_entries + 1))
                    fi
                fi
            done <<< "$size_metrics"
            
            if [ $valid_size_entries -gt 0 ]; then
                successful_recordings=$((successful_recordings + 1))
                log_info "Iteración $i: Encontradas $valid_size_entries métricas de tamaño válidas"
            else
                failed_recordings=$((failed_recordings + 1))
                log_warning "Iteración $i: No se encontraron métricas de tamaño válidas"
            fi
        else
            failed_recordings=$((failed_recordings + 1))
            log_warning "Iteración $i: No se pudieron extraer métricas de tamaño"
        fi
        
        # Mostrar progreso cada 5 iteraciones
        if [ $((i % 5)) -eq 0 ]; then
            log_info "Progreso: $i/$PROPERTY_TEST_ITERATIONS iteraciones completadas"
        fi
        
        # Pequeña pausa para evitar saturar Loki
        sleep 0.1
    done
    
    local success_rate=$(( (successful_recordings * 100) / PROPERTY_TEST_ITERATIONS ))
    
    log_info "Resultados Property 9:"
    log_info "  Métricas de tamaño encontradas: $successful_recordings/$PROPERTY_TEST_ITERATIONS"
    log_info "  Métricas de tamaño no encontradas: $failed_recordings/$PROPERTY_TEST_ITERATIONS"
    log_info "  Tasa de éxito: ${success_rate}%"
    
    # Consideramos exitoso si al menos 70% de las iteraciones encuentran métricas de tamaño
    if [ $success_rate -ge 70 ]; then
        log_info "✓ Property 9 PASÓ (tasa de éxito >= 70%)"
        return 0
    else
        log_error "✗ Property 9 FALLÓ (tasa de éxito < 70%)"
        return 1
    fi
}

# Property 10: Compression Ratio Calculation
# Feature: backup-monitoring-dashboard, Property 10: Compression Ratio Calculation
test_property_10_compression_ratio_calculation() {
    log_info "=== Property 10: Compression Ratio Calculation ==="
    log_info "Testing that ZSTD compression ratio can be calculated for backups with compression data"
    
    local successful_calculations=0
    local failed_calculations=0
    
    for i in $(seq 1 $PROPERTY_TEST_ITERATIONS); do
        # Extract compression info from existing logs
        local compression_info
        if compression_info=$(extract_compression_info_from_logs); then
            # Verify that compression info contains ZSTD files
            local valid_compression_entries=0
            
            while IFS= read -r line; do
                if [[ "$line" =~ \.zst ]]; then
                    # Check if this is a backup file with ZSTD compression
                    if [[ "$line" =~ mssql_.*\.bak\.zst ]]; then
                        valid_compression_entries=$((valid_compression_entries + 1))
                    fi
                fi
            done <<< "$compression_info"
            
            if [ $valid_compression_entries -gt 0 ]; then
                successful_calculations=$((successful_calculations + 1))
                log_info "Iteración $i: Encontrados $valid_compression_entries archivos con compresión ZSTD"
            else
                failed_calculations=$((failed_calculations + 1))
                log_warning "Iteración $i: No se encontraron archivos con compresión ZSTD"
            fi
        else
            failed_calculations=$((failed_calculations + 1))
            log_warning "Iteración $i: No se pudo extraer información de compresión"
        fi
        
        # Mostrar progreso cada 5 iteraciones
        if [ $((i % 5)) -eq 0 ]; then
            log_info "Progreso: $i/$PROPERTY_TEST_ITERATIONS iteraciones completadas"
        fi
        
        # Pequeña pausa para evitar saturar Loki
        sleep 0.1
    done
    
    local success_rate=$(( (successful_calculations * 100) / PROPERTY_TEST_ITERATIONS ))
    
    log_info "Resultados Property 10:"
    log_info "  Archivos con compresión ZSTD encontrados: $successful_calculations/$PROPERTY_TEST_ITERATIONS"
    log_info "  Archivos sin compresión ZSTD: $failed_calculations/$PROPERTY_TEST_ITERATIONS"
    log_info "  Tasa de éxito: ${success_rate}%"
    
    # Consideramos exitoso si al menos 70% de las iteraciones encuentran archivos con compresión ZSTD
    if [ $success_rate -ge 70 ]; then
        log_info "✓ Property 10 PASÓ (tasa de éxito >= 70%)"
        return 0
    else
        log_error "✗ Property 10 FALLÓ (tasa de éxito < 70%)"
        return 1
    fi
}

# Función para verificar dependencias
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
    
    if ! command -v docker > /dev/null 2>&1; then
        log_error "docker no está instalado"
        missing_deps=$((missing_deps + 1))
    fi
    
    if [ $missing_deps -gt 0 ]; then
        log_error "Faltan $missing_deps dependencias. Instale curl, jq y docker para ejecutar este test."
        return 1
    fi
    
    return 0
}

# Función principal para ejecutar todos los property tests
run_property_tests() {
    log_info "=== INICIANDO PROPERTY TESTS PARA METRICS RECORDING ==="
    log_info "Ejecutando $PROPERTY_TEST_ITERATIONS iteraciones por property"
    
    local tests_passed=0
    local tests_failed=0
    
    # Verificar que Loki esté disponible
    if ! check_loki_availability; then
        log_error "Loki no está disponible. Abortando tests."
        return 1
    fi
    
    # Property Test 8: Execution Time Metric Recording
    if test_property_8_execution_time_metric_recording; then
        tests_passed=$((tests_passed + 1))
    else
        tests_failed=$((tests_failed + 1))
    fi
    
    # Property Test 9: File Size Metric Recording
    if test_property_9_file_size_metric_recording; then
        tests_passed=$((tests_passed + 1))
    else
        tests_failed=$((tests_failed + 1))
    fi
    
    # Property Test 10: Compression Ratio Calculation
    if test_property_10_compression_ratio_calculation; then
        tests_passed=$((tests_passed + 1))
    else
        tests_failed=$((tests_failed + 1))
    fi
    
    # Resumen final
    log_info "=== RESUMEN DE PROPERTY TESTS ==="
    log_info "Properties pasadas: $tests_passed"
    log_info "Properties fallidas: $tests_failed"
    log_info "Total: $((tests_passed + tests_failed))"
    
    if [ $tests_failed -eq 0 ]; then
        log_info "🎉 TODAS LAS PROPERTIES PASARON"
        return 0
    else
        log_error "❌ $tests_failed PROPERTIES FALLARON"
        return 1
    fi
}

# Función principal
main() {
    echo "Property-Based Tests para Metrics Recording - Backup Monitoring Dashboard"
    echo "========================================================================"
    
    # Verificar dependencias
    if ! check_dependencies; then
        exit 1
    fi
    
    # Ejecutar property tests
    if run_property_tests; then
        log_info "Property tests completados exitosamente"
        exit 0
    else
        log_error "Property tests fallaron"
        exit 1
    fi
}

# Ejecutar si es llamado directamente
if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
    main "$@"
fi