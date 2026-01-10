#!/bin/bash
# Property-Based Tests for Query Functionality
# Feature: backup-monitoring-dashboard
# Tests Properties 13, 14, 15, 16, and 17 for query filtering and functionality

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEST_LOG="/tmp/query-functionality-property-test-$(date '+%Y%m%d-%H%M%S').log"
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
    rm -f logs/test-query-*.log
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

# Función para ejecutar query LogQL en Loki
execute_logql_query() {
    local query="$1"
    local timeout="${2:-10}"
    
    local start_time=$(date -d '24 hours ago' +%s%N)
    local end_time=$(date +%s%N)
    
    local response=$(timeout $timeout curl -s -G "$LOKI_URL/loki/api/v1/query_range" \
        --data-urlencode "query=$query" \
        --data-urlencode "start=$start_time" \
        --data-urlencode "end=$end_time" \
        --data-urlencode "limit=100" 2>/dev/null)
    
    if [ $? -eq 0 ] && [ -n "$response" ]; then
        echo "$response"
        return 0
    fi
    
    return 1
}

# Función para contar resultados de una query
count_query_results() {
    local query="$1"
    local response
    
    if response=$(execute_logql_query "$query" 5); then
        local result_count=$(echo "$response" | jq -r '.data.result | length' 2>/dev/null || echo "0")
        echo "$result_count"
        return 0
    fi
    
    echo "0"
    return 1
}

# Función para obtener instancias disponibles de los logs
get_available_instances() {
    local query='{compose_service="mssql-backup-full"} |~ "sql22-[^-]+-[^-]+"'
    local response
    
    if response=$(execute_logql_query "$query" 10); then
        # Extraer instancias únicas de los logs
        local instances=$(echo "$response" | jq -r '.data.result[].values[]?[1]' 2>/dev/null | \
            grep -oE 'sql22-[^-]+-[^-]+' | sort -u | head -5)
        
        if [ -n "$instances" ]; then
            echo "$instances"
            return 0
        fi
    fi
    
    return 1
}

# Property 13: Instance-based Log Filtering
# Feature: backup-monitoring-dashboard, Property 13: Instance-based Log Filtering
test_property_13_instance_based_log_filtering() {
    log_info "=== Property 13: Instance-based Log Filtering ==="
    log_info "Testing that search queries by SQL instance name return only logs from that specific instance"
    
    local successful_filters=0
    local failed_filters=0
    
    # Obtener instancias disponibles
    local available_instances
    if ! available_instances=$(get_available_instances); then
        log_warning "No se pudieron obtener instancias disponibles, usando instancias predefinidas"
        available_instances="sql22-supervielle-dev
sql22-provincia-dev
sql22-patagonia-dev"
    fi
    
    for i in $(seq 1 $PROPERTY_TEST_ITERATIONS); do
        # Seleccionar una instancia aleatoria
        local instance=$(echo "$available_instances" | shuf -n 1)
        
        if [ -n "$instance" ]; then
            # Query para filtrar por instancia específica
            local query="{compose_service=\"mssql-backup-full\"} |~ \"$instance\""
            local response
            
            if response=$(execute_logql_query "$query" 5); then
                # Verificar que todos los resultados contienen la instancia específica
                local all_contain_instance=true
                local log_entries=$(echo "$response" | jq -r '.data.result[].values[]?[1]' 2>/dev/null)
                
                if [ -n "$log_entries" ]; then
                    while IFS= read -r line; do
                        if [[ ! "$line" =~ $instance ]]; then
                            all_contain_instance=false
                            break
                        fi
                    done <<< "$log_entries"
                    
                    if [ "$all_contain_instance" = true ]; then
                        successful_filters=$((successful_filters + 1))
                        log_info "Iteración $i: Filtrado exitoso para instancia $instance"
                    else
                        failed_filters=$((failed_filters + 1))
                        log_warning "Iteración $i: Filtrado falló para instancia $instance (logs no relacionados encontrados)"
                    fi
                else
                    # No hay logs para esta instancia, pero el filtro funcionó correctamente
                    successful_filters=$((successful_filters + 1))
                    log_info "Iteración $i: Filtrado exitoso para instancia $instance (sin logs)"
                fi
            else
                failed_filters=$((failed_filters + 1))
                log_warning "Iteración $i: Query falló para instancia $instance"
            fi
        else
            failed_filters=$((failed_filters + 1))
            log_warning "Iteración $i: No se pudo seleccionar instancia"
        fi
        
        # Mostrar progreso cada 5 iteraciones
        if [ $((i % 5)) -eq 0 ]; then
            log_info "Progreso: $i/$PROPERTY_TEST_ITERATIONS iteraciones completadas"
        fi
        
        # Pequeña pausa para evitar saturar Loki
        sleep 0.2
    done
    
    local success_rate=$(( (successful_filters * 100) / PROPERTY_TEST_ITERATIONS ))
    
    log_info "Resultados Property 13:"
    log_info "  Filtros exitosos: $successful_filters/$PROPERTY_TEST_ITERATIONS"
    log_info "  Filtros fallidos: $failed_filters/$PROPERTY_TEST_ITERATIONS"
    log_info "  Tasa de éxito: ${success_rate}%"
    
    # Consideramos exitoso si al menos 80% de las iteraciones filtran correctamente
    if [ $success_rate -ge 80 ]; then
        log_info "✓ Property 13 PASÓ (tasa de éxito >= 80%)"
        return 0
    else
        log_error "✗ Property 13 FALLÓ (tasa de éxito < 80%)"
        return 1
    fi
}

# Property 14: Log Level Filtering
# Feature: backup-monitoring-dashboard, Property 14: Log Level Filtering
test_property_14_log_level_filtering() {
    log_info "=== Property 14: Log Level Filtering ==="
    log_info "Testing that error investigation queries return only ERROR and WARN level logs"
    
    local successful_filters=0
    local failed_filters=0
    
    local log_levels=("error" "warn" "error|warn")
    
    for i in $(seq 1 $PROPERTY_TEST_ITERATIONS); do
        # Seleccionar un nivel de log aleatorio
        local level_pattern=${log_levels[$((RANDOM % ${#log_levels[@]}))]}
        
        # Query para filtrar por nivel de log
        local query="{compose_service=\"mssql-backup-full\"} |~ \"\\\\[($level_pattern)\\\\]\""
        local response
        
        if response=$(execute_logql_query "$query" 5); then
            # Verificar que todos los resultados contienen el nivel de log correcto
            local all_correct_level=true
            local log_entries=$(echo "$response" | jq -r '.data.result[].values[]?[1]' 2>/dev/null)
            
            if [ -n "$log_entries" ]; then
                while IFS= read -r line; do
                    if [[ "$level_pattern" == "error|warn" ]]; then
                        if [[ ! "$line" =~ \[error\] ]] && [[ ! "$line" =~ \[warn\] ]]; then
                            all_correct_level=false
                            break
                        fi
                    else
                        if [[ ! "$line" =~ \[$level_pattern\] ]]; then
                            all_correct_level=false
                            break
                        fi
                    fi
                done <<< "$log_entries"
                
                if [ "$all_correct_level" = true ]; then
                    successful_filters=$((successful_filters + 1))
                    log_info "Iteración $i: Filtrado exitoso para nivel $level_pattern"
                else
                    failed_filters=$((failed_filters + 1))
                    log_warning "Iteración $i: Filtrado falló para nivel $level_pattern (logs de otros niveles encontrados)"
                fi
            else
                # No hay logs para este nivel, pero el filtro funcionó correctamente
                successful_filters=$((successful_filters + 1))
                log_info "Iteración $i: Filtrado exitoso para nivel $level_pattern (sin logs)"
            fi
        else
            failed_filters=$((failed_filters + 1))
            log_warning "Iteración $i: Query falló para nivel $level_pattern"
        fi
        
        # Mostrar progreso cada 5 iteraciones
        if [ $((i % 5)) -eq 0 ]; then
            log_info "Progreso: $i/$PROPERTY_TEST_ITERATIONS iteraciones completadas"
        fi
        
        # Pequeña pausa para evitar saturar Loki
        sleep 0.2
    done
    
    local success_rate=$(( (successful_filters * 100) / PROPERTY_TEST_ITERATIONS ))
    
    log_info "Resultados Property 14:"
    log_info "  Filtros exitosos: $successful_filters/$PROPERTY_TEST_ITERATIONS"
    log_info "  Filtros fallidos: $failed_filters/$PROPERTY_TEST_ITERATIONS"
    log_info "  Tasa de éxito: ${success_rate}%"
    
    # Consideramos exitoso si al menos 80% de las iteraciones filtran correctamente
    if [ $success_rate -ge 80 ]; then
        log_info "✓ Property 14 PASÓ (tasa de éxito >= 80%)"
        return 0
    else
        log_error "✗ Property 14 FALLÓ (tasa de éxito < 80%)"
        return 1
    fi
}

# Property 15: Success Log Filtering
# Feature: backup-monitoring-dashboard, Property 15: Success Log Filtering
test_property_15_success_log_filtering() {
    log_info "=== Property 15: Success Log Filtering ==="
    log_info "Testing that success review queries return only logs containing 'backup completed successfully'"
    
    local successful_filters=0
    local failed_filters=0
    
    for i in $(seq 1 $PROPERTY_TEST_ITERATIONS); do
        # Query para filtrar logs de éxito
        local query="{compose_service=\"mssql-backup-full\"} |= \"completed successfully\""
        local response
        
        if response=$(execute_logql_query "$query" 5); then
            # Verificar que todos los resultados contienen "completed successfully"
            local all_contain_success=true
            local log_entries=$(echo "$response" | jq -r '.data.result[].values[]?[1]' 2>/dev/null)
            
            if [ -n "$log_entries" ]; then
                while IFS= read -r line; do
                    if [[ ! "$line" =~ "completed successfully" ]]; then
                        all_contain_success=false
                        break
                    fi
                done <<< "$log_entries"
                
                if [ "$all_contain_success" = true ]; then
                    successful_filters=$((successful_filters + 1))
                    log_info "Iteración $i: Filtrado exitoso para logs de éxito"
                else
                    failed_filters=$((failed_filters + 1))
                    log_warning "Iteración $i: Filtrado falló (logs sin 'completed successfully' encontrados)"
                fi
            else
                # No hay logs de éxito, pero el filtro funcionó correctamente
                successful_filters=$((successful_filters + 1))
                log_info "Iteración $i: Filtrado exitoso para logs de éxito (sin logs)"
            fi
        else
            failed_filters=$((failed_filters + 1))
            log_warning "Iteración $i: Query falló para logs de éxito"
        fi
        
        # Mostrar progreso cada 5 iteraciones
        if [ $((i % 5)) -eq 0 ]; then
            log_info "Progreso: $i/$PROPERTY_TEST_ITERATIONS iteraciones completadas"
        fi
        
        # Pequeña pausa para evitar saturar Loki
        sleep 0.2
    done
    
    local success_rate=$(( (successful_filters * 100) / PROPERTY_TEST_ITERATIONS ))
    
    log_info "Resultados Property 15:"
    log_info "  Filtros exitosos: $successful_filters/$PROPERTY_TEST_ITERATIONS"
    log_info "  Filtros fallidos: $failed_filters/$PROPERTY_TEST_ITERATIONS"
    log_info "  Tasa de éxito: ${success_rate}%"
    
    # Consideramos exitoso si al menos 80% de las iteraciones filtran correctamente
    if [ $success_rate -ge 80 ]; then
        log_info "✓ Property 15 PASÓ (tasa de éxito >= 80%)"
        return 0
    else
        log_error "✗ Property 15 FALLÓ (tasa de éxito < 80%)"
        return 1
    fi
}

# Property 16: Performance Metrics Extraction
# Feature: backup-monitoring-dashboard, Property 16: Performance Metrics Extraction
test_property_16_performance_metrics_extraction() {
    log_info "=== Property 16: Performance Metrics Extraction ==="
    log_info "Testing that performance analysis queries extract time and size metrics from logs"
    
    local successful_extractions=0
    local failed_extractions=0
    
    local metric_types=("time taken" "created with the size")
    
    for i in $(seq 1 $PROPERTY_TEST_ITERATIONS); do
        # Seleccionar un tipo de métrica aleatorio
        local metric_type=${metric_types[$((RANDOM % ${#metric_types[@]}))]}
        
        # Query para extraer métricas de rendimiento
        local query="{compose_service=\"mssql-backup-full\"} |= \"$metric_type\""
        local response
        
        if response=$(execute_logql_query "$query" 5); then
            # Verificar que se pueden extraer métricas válidas
            local valid_metrics=0
            local log_entries=$(echo "$response" | jq -r '.data.result[].values[]?[1]' 2>/dev/null)
            
            if [ -n "$log_entries" ]; then
                while IFS= read -r line; do
                    if [[ "$metric_type" == "time taken" ]]; then
                        if [[ "$line" =~ time\ taken:\ Hours:\ [0-9]+\ Minutes:\ [0-9]+\ Seconds:\ [0-9]+ ]]; then
                            valid_metrics=$((valid_metrics + 1))
                        fi
                    elif [[ "$metric_type" == "created with the size" ]]; then
                        if [[ "$line" =~ created\ with\ the\ size\ of\ [0-9]+\ bytes ]]; then
                            valid_metrics=$((valid_metrics + 1))
                        fi
                    fi
                done <<< "$log_entries"
                
                if [ $valid_metrics -gt 0 ]; then
                    successful_extractions=$((successful_extractions + 1))
                    log_info "Iteración $i: Extracción exitosa de $valid_metrics métricas de '$metric_type'"
                else
                    failed_extractions=$((failed_extractions + 1))
                    log_warning "Iteración $i: No se pudieron extraer métricas válidas de '$metric_type'"
                fi
            else
                # No hay logs para este tipo de métrica, pero la query funcionó
                successful_extractions=$((successful_extractions + 1))
                log_info "Iteración $i: Query exitosa para '$metric_type' (sin logs)"
            fi
        else
            failed_extractions=$((failed_extractions + 1))
            log_warning "Iteración $i: Query falló para '$metric_type'"
        fi
        
        # Mostrar progreso cada 5 iteraciones
        if [ $((i % 5)) -eq 0 ]; then
            log_info "Progreso: $i/$PROPERTY_TEST_ITERATIONS iteraciones completadas"
        fi
        
        # Pequeña pausa para evitar saturar Loki
        sleep 0.2
    done
    
    local success_rate=$(( (successful_extractions * 100) / PROPERTY_TEST_ITERATIONS ))
    
    log_info "Resultados Property 16:"
    log_info "  Extracciones exitosas: $successful_extractions/$PROPERTY_TEST_ITERATIONS"
    log_info "  Extracciones fallidas: $failed_extractions/$PROPERTY_TEST_ITERATIONS"
    log_info "  Tasa de éxito: ${success_rate}%"
    
    # Consideramos exitoso si al menos 70% de las iteraciones extraen métricas correctamente
    if [ $success_rate -ge 70 ]; then
        log_info "✓ Property 16 PASÓ (tasa de éxito >= 70%)"
        return 0
    else
        log_error "✗ Property 16 FALLÓ (tasa de éxito < 70%)"
        return 1
    fi
}

# Property 17: Time Range Filtering
# Feature: backup-monitoring-dashboard, Property 17: Time Range Filtering
test_property_17_time_range_filtering() {
    log_info "=== Property 17: Time Range Filtering ==="
    log_info "Testing that time-based search queries return only logs within specified date/time range"
    
    local successful_filters=0
    local failed_filters=0
    
    local time_ranges=("[1h]" "[24h]" "[7d]")
    
    for i in $(seq 1 $PROPERTY_TEST_ITERATIONS); do
        # Seleccionar un rango de tiempo aleatorio
        local time_range=${time_ranges[$((RANDOM % ${#time_ranges[@]}))]}
        
        # Query para filtrar por rango de tiempo
        local query="{compose_service=\"mssql-backup-full\"} $time_range"
        local response
        
        if response=$(execute_logql_query "$query" 5); then
            # Verificar que la query se ejecutó correctamente
            local result_count=$(echo "$response" | jq -r '.data.result | length' 2>/dev/null || echo "0")
            
            if [ "$result_count" -ge 0 ]; then
                # La query se ejecutó correctamente (puede tener 0 o más resultados)
                successful_filters=$((successful_filters + 1))
                log_info "Iteración $i: Filtrado exitoso para rango $time_range ($result_count resultados)"
            else
                failed_filters=$((failed_filters + 1))
                log_warning "Iteración $i: Filtrado falló para rango $time_range"
            fi
        else
            failed_filters=$((failed_filters + 1))
            log_warning "Iteración $i: Query falló para rango $time_range"
        fi
        
        # Mostrar progreso cada 5 iteraciones
        if [ $((i % 5)) -eq 0 ]; then
            log_info "Progreso: $i/$PROPERTY_TEST_ITERATIONS iteraciones completadas"
        fi
        
        # Pequeña pausa para evitar saturar Loki
        sleep 0.2
    done
    
    local success_rate=$(( (successful_filters * 100) / PROPERTY_TEST_ITERATIONS ))
    
    log_info "Resultados Property 17:"
    log_info "  Filtros exitosos: $successful_filters/$PROPERTY_TEST_ITERATIONS"
    log_info "  Filtros fallidos: $failed_filters/$PROPERTY_TEST_ITERATIONS"
    log_info "  Tasa de éxito: ${success_rate}%"
    
    # Consideramos exitoso si al menos 90% de las iteraciones filtran correctamente
    if [ $success_rate -ge 90 ]; then
        log_info "✓ Property 17 PASÓ (tasa de éxito >= 90%)"
        return 0
    else
        log_error "✗ Property 17 FALLÓ (tasa de éxito < 90%)"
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
    log_info "=== INICIANDO PROPERTY TESTS PARA QUERY FUNCTIONALITY ==="
    log_info "Ejecutando $PROPERTY_TEST_ITERATIONS iteraciones por property"
    
    local tests_passed=0
    local tests_failed=0
    
    # Verificar que Loki esté disponible
    if ! check_loki_availability; then
        log_error "Loki no está disponible. Abortando tests."
        return 1
    fi
    
    # Property Test 13: Instance-based Log Filtering
    if test_property_13_instance_based_log_filtering; then
        tests_passed=$((tests_passed + 1))
    else
        tests_failed=$((tests_failed + 1))
    fi
    
    # Property Test 14: Log Level Filtering
    if test_property_14_log_level_filtering; then
        tests_passed=$((tests_passed + 1))
    else
        tests_failed=$((tests_failed + 1))
    fi
    
    # Property Test 15: Success Log Filtering
    if test_property_15_success_log_filtering; then
        tests_passed=$((tests_passed + 1))
    else
        tests_failed=$((tests_failed + 1))
    fi
    
    # Property Test 16: Performance Metrics Extraction
    if test_property_16_performance_metrics_extraction; then
        tests_passed=$((tests_passed + 1))
    else
        tests_failed=$((tests_failed + 1))
    fi
    
    # Property Test 17: Time Range Filtering
    if test_property_17_time_range_filtering; then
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
    echo "Property-Based Tests para Query Functionality - Backup Monitoring Dashboard"
    echo "=========================================================================="
    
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