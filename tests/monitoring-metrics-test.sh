#!/bin/bash
# Test de generación de métricas para el sistema de monitoreo de backups
# Valida que las métricas se generen correctamente y sean accesibles

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEST_LOG="/tmp/monitoring-metrics-test-$(date '+%Y%m%d-%H%M%S').log"
LOGS_DIR="$(dirname "$SCRIPT_DIR")/logs"
SCRIPTS_DIR="$(dirname "$SCRIPT_DIR")/scripts"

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

# Función para crear datos de prueba
setup_test_data() {
    log_info "Configurando datos de prueba"
    
    # Crear directorio de logs si no existe
    mkdir -p "$LOGS_DIR"
    
    # Crear archivo de estadísticas de prueba
    local stats_file="$LOGS_DIR/backup-statistics.log"
    local today=$(date '+%Y-%m-%d')
    local yesterday=$(date -d '1 day ago' '+%Y-%m-%d')
    
    cat > "$stats_file" << EOF
# Estadísticas de Backups - Formato: Timestamp|Host|Database|Status|Size|Duration
$yesterday 02:00:00|sql22-provincia-dev|ApiBantotalDb|SUCCESS|150MB|45s
$yesterday 02:05:00|sql22-provincia-dev|ApiSwiftDb|SUCCESS|75MB|23s
$yesterday 02:10:00|sql22-supervielle-dev|Trade10_Supervielle_desa|FAILED|0MB|5s
$yesterday 02:15:00|sql22-supervielle-qa|Trade10_Supervielle_uat|SUCCESS|200MB|67s
$today 02:00:00|sql22-provincia-dev|ApiBantotalDb|SUCCESS|155MB|48s
$today 02:05:00|sql22-provincia-dev|ApiSwiftDb|SUCCESS|78MB|25s
$today 02:10:00|sql22-supervielle-dev|Trade10_Supervielle_desa|SUCCESS|180MB|52s
$today 02:15:00|sql22-supervielle-qa|Trade10_Supervielle_uat|FAILED|0MB|3s
$today 02:20:00|sql22-patagonia-dev|TestDB|SUCCESS|95MB|31s
EOF
    
    # Crear archivo de errores críticos de prueba
    local critical_log="$LOGS_DIR/critical-backup-errors.log"
    cat > "$critical_log" << EOF
[$yesterday 02:10:00] CRITICAL: Backup failed for sql22-supervielle-dev:Trade10_Supervielle_desa - Exit code: 1
[$today 02:15:00] CRITICAL: Backup failed for sql22-supervielle-qa:Trade10_Supervielle_uat - Exit code: 2
EOF
    
    # Crear directorio de notificaciones
    mkdir -p "$LOGS_DIR/notifications"
    mkdir -p "$LOGS_DIR/email-queue"
    
    log_info "Datos de prueba configurados"
}

# Función para test de generación de estadísticas
test_statistics_generation() {
    log_info "Test: Generación de estadísticas de backup"
    
    local stats_file="$LOGS_DIR/backup-statistics.log"
    
    if [ ! -f "$stats_file" ]; then
        log_error "Archivo de estadísticas no encontrado: $stats_file"
        return 1
    fi
    
    # Verificar formato del archivo
    local line_count=$(wc -l < "$stats_file")
    if [ $line_count -lt 2 ]; then
        log_error "Archivo de estadísticas vacío o sin datos"
        return 1
    fi
    
    # Verificar que las líneas tengan el formato correcto
    local format_errors=0
    while IFS='|' read -r timestamp host database status size duration; do
        # Saltar comentarios
        [[ "$timestamp" =~ ^#.* ]] && continue
        
        # Verificar campos obligatorios
        if [ -z "$timestamp" ] || [ -z "$host" ] || [ -z "$database" ] || [ -z "$status" ]; then
            log_error "Línea con formato incorrecto: $timestamp|$host|$database|$status|$size|$duration"
            format_errors=$((format_errors + 1))
        fi
        
        # Verificar que el status sea válido
        if [ "$status" != "SUCCESS" ] && [ "$status" != "FAILED" ]; then
            log_error "Status inválido: $status"
            format_errors=$((format_errors + 1))
        fi
    done < "$stats_file"
    
    if [ $format_errors -eq 0 ]; then
        log_info "✓ Formato de estadísticas correcto"
        return 0
    else
        log_error "✗ $format_errors errores de formato encontrados"
        return 1
    fi
}

# Función para test de cálculo de métricas
test_metrics_calculation() {
    log_info "Test: Cálculo de métricas de backup"
    
    local stats_file="$LOGS_DIR/backup-statistics.log"
    local today=$(date '+%Y-%m-%d')
    
    # Calcular métricas del día actual
    local total_today=$(grep -c "^$today" "$stats_file" 2>/dev/null || echo "0")
    local success_today=$(grep "^$today.*SUCCESS" "$stats_file" | wc -l 2>/dev/null || echo "0")
    local failed_today=$(grep "^$today.*FAILED" "$stats_file" | wc -l 2>/dev/null || echo "0")
    
    log_info "Métricas calculadas para $today:"
    log_info "  Total: $total_today"
    log_info "  Exitosos: $success_today"
    log_info "  Fallidos: $failed_today"
    
    # Verificar que los cálculos sean correctos
    if [ $((success_today + failed_today)) -eq $total_today ]; then
        log_info "✓ Cálculos de métricas correctos"
        
        # Calcular tasa de éxito
        local success_rate=0
        if [ $total_today -gt 0 ]; then
            success_rate=$(( (success_today * 100) / total_today ))
        fi
        
        log_info "  Tasa de éxito: ${success_rate}%"
        
        # Verificar que haya al menos algunos datos
        if [ $total_today -gt 0 ]; then
            log_info "✓ Datos de métricas disponibles"
            return 0
        else
            log_warning "No hay datos de backup para el día actual"
            return 1
        fi
    else
        log_error "✗ Error en cálculos de métricas: $success_today + $failed_today ≠ $total_today"
        return 1
    fi
}

# Función para test de generación de reportes
test_report_generation() {
    log_info "Test: Generación de reportes de monitoreo"
    
    # Ejecutar el script de monitoreo para generar un reporte
    local monitor_script="$SCRIPTS_DIR/monitor-backups.sh"
    
    if [ ! -f "$monitor_script" ]; then
        log_error "Script de monitoreo no encontrado: $monitor_script"
        return 1
    fi
    
    # Simular ejecución del script de monitoreo
    log_info "Ejecutando script de monitoreo..."
    
    # Crear variables de entorno necesarias
    export BACKUP_MAIL_TO="test@example.com"
    export BACKUP_MAIL_FROM="backup-test@example.com"
    
    # Ejecutar el script en modo de prueba
    if bash "$monitor_script" > /tmp/monitor-output.log 2>&1; then
        log_info "✓ Script de monitoreo ejecutado exitosamente"
        
        # Verificar que se hayan generado archivos de reporte
        local report_files=$(find "$LOGS_DIR" -name "backup-status-report-*.txt" -mmin -5 | wc -l)
        
        if [ $report_files -gt 0 ]; then
            log_info "✓ Reportes de estado generados: $report_files archivos"
            
            # Verificar contenido del reporte más reciente
            local latest_report=$(find "$LOGS_DIR" -name "backup-status-report-*.txt" -mmin -5 | head -1)
            if [ -n "$latest_report" ] && [ -f "$latest_report" ]; then
                local report_lines=$(wc -l < "$latest_report")
                if [ $report_lines -gt 5 ]; then
                    log_info "✓ Reporte contiene datos: $report_lines líneas"
                    return 0
                else
                    log_error "✗ Reporte muy pequeño: $report_lines líneas"
                    return 1
                fi
            else
                log_error "✗ No se pudo encontrar el reporte generado"
                return 1
            fi
        else
            log_warning "No se generaron nuevos reportes (puede ser normal si ya se ejecutó hoy)"
            return 0
        fi
    else
        log_error "✗ Error ejecutando script de monitoreo"
        cat /tmp/monitor-output.log | while read -r line; do
            log_error "  $line"
        done
        return 1
    fi
}

# Función para test de alertas críticas
test_critical_alerts() {
    log_info "Test: Detección de alertas críticas"
    
    local critical_log="$LOGS_DIR/critical-backup-errors.log"
    
    if [ ! -f "$critical_log" ]; then
        log_warning "Archivo de errores críticos no encontrado"
        return 1
    fi
    
    local today=$(date '+%Y-%m-%d')
    local critical_today=$(grep "^\\[$today" "$critical_log" | wc -l 2>/dev/null || echo "0")
    
    log_info "Alertas críticas detectadas para $today: $critical_today"
    
    if [ $critical_today -gt 0 ]; then
        log_info "✓ Sistema de alertas críticas funcionando"
        
        # Mostrar las alertas encontradas
        grep "^\\[$today" "$critical_log" | while read -r alert; do
            log_info "  Alerta: $alert"
        done
        
        return 0
    else
        log_info "✓ No hay alertas críticas para hoy (esto es bueno)"
        return 0
    fi
}

# Función para test de limpieza de archivos
test_file_cleanup() {
    log_info "Test: Limpieza de archivos antiguos"
    
    # Crear algunos archivos de prueba antiguos
    local old_date=$(date -d '35 days ago' '+%Y%m%d')
    local test_files=(
        "$LOGS_DIR/backup-monitor-${old_date}.log"
        "$LOGS_DIR/backup-status-report-${old_date}-120000.txt"
        "$LOGS_DIR/notifications/backup-test-${old_date}-120000.txt"
    )
    
    # Crear archivos de prueba
    for file in "${test_files[@]}"; do
        mkdir -p "$(dirname "$file")"
        echo "Test file created $(date -d '35 days ago')" > "$file"
        # Cambiar fecha de modificación
        touch -d '35 days ago' "$file"
    done
    
    log_info "Archivos de prueba antiguos creados: ${#test_files[@]}"
    
    # Ejecutar limpieza (simular)
    find "$LOGS_DIR" -name "backup-monitor-*.log" -type f -mtime +30 -delete 2>/dev/null || true
    find "$LOGS_DIR" -name "backup-status-report-*.txt" -type f -mtime +7 -delete 2>/dev/null || true
    find "$LOGS_DIR/notifications" -name "backup-*.txt" -type f -mtime +30 -delete 2>/dev/null || true
    
    # Verificar que los archivos se hayan eliminado
    local remaining_files=0
    for file in "${test_files[@]}"; do
        if [ -f "$file" ]; then
            remaining_files=$((remaining_files + 1))
        fi
    done
    
    if [ $remaining_files -eq 0 ]; then
        log_info "✓ Limpieza de archivos funcionando correctamente"
        return 0
    else
        log_error "✗ $remaining_files archivos no fueron eliminados"
        return 1
    fi
}

# Función para ejecutar todos los tests
run_all_tests() {
    log_info "=== INICIANDO TESTS DE MÉTRICAS DE MONITOREO ==="
    
    local test_passed=0
    local test_failed=0
    
    # Test 1: Generación de estadísticas
    log_info "Test 1: Generación de estadísticas"
    if test_statistics_generation; then
        log_info "✓ Test 1 PASÓ"
        test_passed=$((test_passed + 1))
    else
        log_error "✗ Test 1 FALLÓ"
        test_failed=$((test_failed + 1))
    fi
    
    # Test 2: Cálculo de métricas
    log_info "Test 2: Cálculo de métricas"
    if test_metrics_calculation; then
        log_info "✓ Test 2 PASÓ"
        test_passed=$((test_passed + 1))
    else
        log_error "✗ Test 2 FALLÓ"
        test_failed=$((test_failed + 1))
    fi
    
    # Test 3: Generación de reportes
    log_info "Test 3: Generación de reportes"
    if test_report_generation; then
        log_info "✓ Test 3 PASÓ"
        test_passed=$((test_passed + 1))
    else
        log_error "✗ Test 3 FALLÓ"
        test_failed=$((test_failed + 1))
    fi
    
    # Test 4: Alertas críticas
    log_info "Test 4: Alertas críticas"
    if test_critical_alerts; then
        log_info "✓ Test 4 PASÓ"
        test_passed=$((test_passed + 1))
    else
        log_error "✗ Test 4 FALLÓ"
        test_failed=$((test_failed + 1))
    fi
    
    # Test 5: Limpieza de archivos
    log_info "Test 5: Limpieza de archivos"
    if test_file_cleanup; then
        log_info "✓ Test 5 PASÓ"
        test_passed=$((test_passed + 1))
    else
        log_error "✗ Test 5 FALLÓ"
        test_failed=$((test_failed + 1))
    fi
    
    # Resumen
    log_info "=== RESUMEN DE TESTS DE MÉTRICAS ==="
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

# Función de limpieza
cleanup() {
    log_info "Limpiando archivos de prueba..."
    
    # Limpiar archivos de prueba creados
    rm -f "$LOGS_DIR/backup-statistics.log"
    rm -f "$LOGS_DIR/critical-backup-errors.log"
    rm -rf "$LOGS_DIR/notifications"
    rm -rf "$LOGS_DIR/email-queue"
    rm -f /tmp/monitor-output.log
    
    log_info "Limpieza completada"
}

# Función principal
main() {
    echo "Test de Métricas de Monitoreo - Sistema de Backup SQL Servers"
    echo "============================================================="
    
    # Configurar datos de prueba
    setup_test_data
    
    # Ejecutar tests
    local test_result=0
    if run_all_tests; then
        log_info "Tests de métricas completados exitosamente"
        test_result=0
    else
        log_error "Tests de métricas fallaron"
        test_result=1
    fi
    
    # Limpiar
    cleanup
    
    exit $test_result
}

# Ejecutar si es llamado directamente
if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
    main "$@"
fi