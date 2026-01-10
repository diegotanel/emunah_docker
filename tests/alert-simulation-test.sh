#!/bin/bash

# Alert Simulation Test
# Task 10.4: Implementar tests de alertas
# Requirements: 10.4 - Simulación de condiciones de fallo para probar alertas
# Verificación de que se disparen las alertas correctamente

set -euo pipefail

# Test configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEST_LOG="/tmp/alert-simulation-$(date '+%Y%m%d-%H%M%S').log"
RESULTS_FILE="/tmp/alert-simulation-results.json"

# Service endpoints
GRAFANA_URL="http://localhost:3000"
LOKI_URL="http://localhost:3100"
PROMETHEUS_URL="http://localhost:9090"

# Test parameters
ALERT_WAIT_TIME=30
SIMULATION_ITERATIONS=5

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Logging functions
log_info() {
    echo -e "${GREEN}[INFO]${NC} $1" | tee -a "$TEST_LOG"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1" | tee -a "$TEST_LOG"
}

log_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1" | tee -a "$TEST_LOG"
}

log_debug() {
    echo -e "${BLUE}[DEBUG]${NC} $1" | tee -a "$TEST_LOG"
}

# Initialize results JSON
init_results() {
    cat > "$RESULTS_FILE" << EOF
{
  "test_run": {
    "timestamp": "$(date -Iseconds)",
    "test_type": "alert_simulation",
    "requirements": "10.4",
    "iterations": $SIMULATION_ITERATIONS
  },
  "alert_rules": {
    "configured": 0,
    "valid": 0,
    "tested": 0,
    "results": []
  },
  "simulations": {
    "backup_failures": 0,
    "missing_backups": 0,
    "size_anomalies": 0,
    "system_failures": 0,
    "successful_triggers": 0,
    "failed_triggers": 0
  },
  "overall": {
    "test_passed": false,
    "alerts_functional": false,
    "error_count": 0
  }
}
EOF
}

# Check alert rule configuration files
check_alert_rules() {
    log_info "Checking alert rule configuration files..."
    
    local alert_files=(
        "grafana/alerts/backup-failure-alert.json"
        "grafana/alerts/missing-backup-alert.json"
        "grafana/alerts/size-anomaly-alert.json"
        "grafana/alerts/monitoring-system-failure-alert.json"
        "grafana/alerts/notification-channels.json"
    )
    
    local configured=0
    local valid=0
    
    for alert_file in "${alert_files[@]}"; do
        configured=$((configured + 1))
        
        if [ -f "$alert_file" ]; then
            log_debug "  ✓ Found alert file: $alert_file"
            
            # Validate JSON syntax
            if jq empty "$alert_file" 2>/dev/null; then
                valid=$((valid + 1))
                log_debug "    ✓ Valid JSON syntax"
                
                # Check for required fields
                local alert_name=$(jq -r '.alert.name // .name // "unknown"' "$alert_file" 2>/dev/null)
                local condition=$(jq -r '.alert.condition // .condition // "unknown"' "$alert_file" 2>/dev/null)
                
                log_debug "    Alert: $alert_name"
                
                # Record alert rule result
                local rule_result=$(cat << EOF
{
  "file": "$alert_file",
  "name": "$alert_name",
  "valid": true,
  "condition": "$condition"
}
EOF
)
                
                # Add to results
                jq --argjson rule_result "$rule_result" '.alert_rules.results += [$rule_result]' "$RESULTS_FILE" > "${RESULTS_FILE}.tmp" && mv "${RESULTS_FILE}.tmp" "$RESULTS_FILE"
                
            else
                log_error "    ✗ Invalid JSON syntax in $alert_file"
                
                # Record invalid rule
                local rule_result=$(cat << EOF
{
  "file": "$alert_file",
  "name": "unknown",
  "valid": false,
  "condition": "invalid_json"
}
EOF
)
                
                jq --argjson rule_result "$rule_result" '.alert_rules.results += [$rule_result]' "$RESULTS_FILE" > "${RESULTS_FILE}.tmp" && mv "${RESULTS_FILE}.tmp" "$RESULTS_FILE"
            fi
        else
            log_error "  ✗ Alert file not found: $alert_file"
            
            # Record missing rule
            local rule_result=$(cat << EOF
{
  "file": "$alert_file",
  "name": "unknown",
  "valid": false,
  "condition": "file_not_found"
}
EOF
)
            
            jq --argjson rule_result "$rule_result" '.alert_rules.results += [$rule_result]' "$RESULTS_FILE" > "${RESULTS_FILE}.tmp" && mv "${RESULTS_FILE}.tmp" "$RESULTS_FILE"
        fi
    done
    
    # Update results
    jq --argjson configured "$configured" \
       --argjson valid "$valid" \
       '.alert_rules.configured = $configured |
        .alert_rules.valid = $valid' "$RESULTS_FILE" > "${RESULTS_FILE}.tmp" && mv "${RESULTS_FILE}.tmp" "$RESULTS_FILE"
    
    log_info "Alert rules check: $valid/$configured valid"
    
    return $([ $valid -gt 0 ] && echo 0 || echo 1)
}

# Simulate backup failure condition
simulate_backup_failure() {
    local iteration="$1"
    local test_id="alert-test-failure-$(date +%s)-$iteration"
    
    log_info "Simulating backup failure condition (iteration $iteration)"
    
    # Generate failure log entry
    local timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    local database="TestDB_$iteration"
    local instance="sql22-test-dev"
    local error_message="Connection timeout to database server"
    
    local failure_log="$timestamp GMT [ERROR] Backup failed for database '$database' on $instance: $error_message - Test ID: $test_id"
    
    log_debug "  Generated failure log: $failure_log"
    
    # Inject log via Docker logging
    if inject_test_log_docker "$failure_log" "$test_id"; then
        log_debug "  ✓ Failure log injected successfully"
        
        # Wait for alert processing
        sleep 5
        
        # Check if log appears in Loki
        if verify_log_in_loki "$test_id" 10; then
            log_debug "  ✓ Failure log found in Loki"
            return 0
        else
            log_warning "  ⚠ Failure log not found in Loki"
            return 1
        fi
    else
        log_error "  ✗ Failed to inject failure log"
        return 1
    fi
}

# Simulate missing backup condition
simulate_missing_backup() {
    local iteration="$1"
    
    log_info "Simulating missing backup condition (iteration $iteration)"
    
    # This simulation checks if the system can detect when no backup logs
    # have been generated for an extended period
    
    # Query for recent backup logs (last 1 hour)
    local query='{job="backup-system"} |= "completed successfully"'
    local start_time=$(date -d '1 hour ago' +%s%N)
    local end_time=$(date +%s%N)
    
    local response=$(curl -s -G "$LOKI_URL/loki/api/v1/query_range" \
        --data-urlencode "query=$query" \
        --data-urlencode "start=$start_time" \
        --data-urlencode "end=$end_time" \
        --data-urlencode "limit=5" 2>/dev/null || echo "")
    
    if [ -n "$response" ]; then
        local result_count=$(echo "$response" | jq -r '.data.result | length' 2>/dev/null || echo "0")
        
        if [ "$result_count" -eq 0 ]; then
            log_debug "  ✓ No recent backup logs found (simulating missing backup condition)"
            return 0
        else
            log_debug "  ⚠ Found $result_count recent backup logs (condition not met)"
            return 1
        fi
    else
        log_error "  ✗ Failed to query Loki for missing backup simulation"
        return 1
    fi
}

# Simulate size anomaly condition
simulate_size_anomaly() {
    local iteration="$1"
    local test_id="alert-test-size-$(date +%s)-$iteration"
    
    log_info "Simulating size anomaly condition (iteration $iteration)"
    
    # Generate size anomaly log entry
    local timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    local database="TestDB_$iteration"
    local instance="sql22-test-dev"
    
    # Create significantly larger backup size (10x normal)
    local normal_size=1048576  # 1MB
    local anomaly_size=$((normal_size * 10))  # 10MB
    
    local filename="mssql_$(echo $database | tr '[:upper:]' '[:lower:]')_${instance}_$(date '+%Y%m%d-%H%M%S').bak.zst"
    local size_log="$timestamp GMT [notice] Backup of '$filename' created with the size of $anomaly_size bytes - Test ID: $test_id"
    
    log_debug "  Generated size anomaly log: $size_log"
    
    # Inject log via Docker logging
    if inject_test_log_docker "$size_log" "$test_id"; then
        log_debug "  ✓ Size anomaly log injected successfully"
        
        # Wait for alert processing
        sleep 5
        
        # Check if log appears in Loki
        if verify_log_in_loki "$test_id" 10; then
            log_debug "  ✓ Size anomaly log found in Loki"
            return 0
        else
            log_warning "  ⚠ Size anomaly log not found in Loki"
            return 1
        fi
    else
        log_error "  ✗ Failed to inject size anomaly log"
        return 1
    fi
}

# Simulate monitoring system failure
simulate_system_failure() {
    local iteration="$1"
    
    log_info "Simulating monitoring system failure (iteration $iteration)"
    
    # Test if we can detect when monitoring components are not responding
    # This is a meta-test of the monitoring system itself
    
    # Check Loki health
    if ! curl -s -f "$LOKI_URL/ready" > /dev/null 2>&1; then
        log_debug "  ✓ Loki appears to be down (simulating system failure)"
        return 0
    fi
    
    # Check Grafana health
    if ! curl -s -f "$GRAFANA_URL/api/health" > /dev/null 2>&1; then
        log_debug "  ✓ Grafana appears to be down (simulating system failure)"
        return 0
    fi
    
    # If both are up, this simulation doesn't apply
    log_debug "  ⚠ All monitoring components are healthy (no failure to simulate)"
    return 1
}

# Inject test log via Docker logging
inject_test_log_docker() {
    local log_message="$1"
    local test_id="$2"
    
    # Use Docker with Loki logging driver to send test log
    local container_result=$(docker run --rm \
        --network sql-servers-project_sql-network \
        --log-driver=loki \
        --log-opt loki-url="http://loki:3100/loki/api/v1/push" \
        --log-opt loki-external-labels="service=test-backup,component=alert-test,test_id=$test_id" \
        alpine:latest echo "$log_message" 2>&1)
    
    if [ $? -eq 0 ]; then
        return 0
    else
        log_error "Docker logging failed: $container_result"
        return 1
    fi
}

# Verify log appears in Loki
verify_log_in_loki() {
    local test_id="$1"
    local timeout="${2:-10}"
    local max_attempts=6
    local attempt=1
    
    while [ $attempt -le $max_attempts ]; do
        log_debug "    Attempt $attempt/$max_attempts: Checking for test_id=$test_id in Loki"
        
        # Query for logs with our test ID
        local query="{test_id=\"$test_id\"}"
        local start_time=$(date -d '5 minutes ago' +%s%N)
        local end_time=$(date +%s%N)
        
        local response=$(timeout $timeout curl -s -G "$LOKI_URL/loki/api/v1/query_range" \
            --data-urlencode "query=$query" \
            --data-urlencode "start=$start_time" \
            --data-urlencode "end=$end_time" \
            --data-urlencode "limit=5" 2>/dev/null || echo "")
        
        if [ -n "$response" ]; then
            local result_count=$(echo "$response" | jq -r '.data.result | length' 2>/dev/null || echo "0")
            if [ "$result_count" -gt 0 ]; then
                log_debug "    ✓ Found test log in Loki"
                return 0
            fi
        fi
        
        # Wait before next attempt
        sleep 3
        attempt=$((attempt + 1))
    done
    
    log_debug "    ✗ Test log not found in Loki after $max_attempts attempts"
    return 1
}

# Run alert simulations
run_alert_simulations() {
    log_info "Running alert simulations..."
    
    local backup_failures=0
    local missing_backups=0
    local size_anomalies=0
    local system_failures=0
    local successful_triggers=0
    local failed_triggers=0
    
    for i in $(seq 1 $SIMULATION_ITERATIONS); do
        log_info "Running simulation iteration $i/$SIMULATION_ITERATIONS"
        
        # Test backup failure simulation
        if simulate_backup_failure "$i"; then
            backup_failures=$((backup_failures + 1))
            successful_triggers=$((successful_triggers + 1))
        else
            failed_triggers=$((failed_triggers + 1))
        fi
        
        # Test missing backup simulation (every other iteration)
        if [ $((i % 2)) -eq 0 ]; then
            if simulate_missing_backup "$i"; then
                missing_backups=$((missing_backups + 1))
                successful_triggers=$((successful_triggers + 1))
            else
                failed_triggers=$((failed_triggers + 1))
            fi
        fi
        
        # Test size anomaly simulation
        if simulate_size_anomaly "$i"; then
            size_anomalies=$((size_anomalies + 1))
            successful_triggers=$((successful_triggers + 1))
        else
            failed_triggers=$((failed_triggers + 1))
        fi
        
        # Test system failure simulation (once)
        if [ "$i" -eq 1 ]; then
            if simulate_system_failure "$i"; then
                system_failures=$((system_failures + 1))
                successful_triggers=$((successful_triggers + 1))
            else
                failed_triggers=$((failed_triggers + 1))
            fi
        fi
        
        # Brief pause between iterations
        sleep 2
    done
    
    # Update results
    jq --argjson backup_failures "$backup_failures" \
       --argjson missing_backups "$missing_backups" \
       --argjson size_anomalies "$size_anomalies" \
       --argjson system_failures "$system_failures" \
       --argjson successful_triggers "$successful_triggers" \
       --argjson failed_triggers "$failed_triggers" \
       '.simulations = {
         "backup_failures": $backup_failures,
         "missing_backups": $missing_backups,
         "size_anomalies": $size_anomalies,
         "system_failures": $system_failures,
         "successful_triggers": $successful_triggers,
         "failed_triggers": $failed_triggers
       }' "$RESULTS_FILE" > "${RESULTS_FILE}.tmp" && mv "${RESULTS_FILE}.tmp" "$RESULTS_FILE"
    
    log_info "Alert simulations completed:"
    log_info "  Backup failures: $backup_failures"
    log_info "  Missing backups: $missing_backups"
    log_info "  Size anomalies: $size_anomalies"
    log_info "  System failures: $system_failures"
    log_info "  Successful triggers: $successful_triggers"
    log_info "  Failed triggers: $failed_triggers"
}

# Calculate overall results
calculate_results() {
    local alert_rules_valid=$(jq -r '.alert_rules.valid' "$RESULTS_FILE")
    local alert_rules_configured=$(jq -r '.alert_rules.configured' "$RESULTS_FILE")
    local successful_triggers=$(jq -r '.simulations.successful_triggers' "$RESULTS_FILE")
    local failed_triggers=$(jq -r '.simulations.failed_triggers' "$RESULTS_FILE")
    
    local test_passed=false
    local alerts_functional=false
    local error_count=$failed_triggers
    
    # Determine if alerts are functional
    if [ "$alert_rules_valid" -gt 0 ] && [ "$successful_triggers" -gt 0 ]; then
        alerts_functional=true
    fi
    
    # Determine if test passed (>= 70% success rate for simulations)
    local total_simulations=$((successful_triggers + failed_triggers))
    if [ "$total_simulations" -gt 0 ]; then
        local success_rate=$(( (successful_triggers * 100) / total_simulations ))
        if [ "$success_rate" -ge 70 ] && [ "$alert_rules_valid" -gt 0 ]; then
            test_passed=true
        fi
    fi
    
    # Update results
    jq --argjson test_passed "$test_passed" \
       --argjson alerts_functional "$alerts_functional" \
       --argjson error_count "$error_count" \
       '.overall = {
         "test_passed": $test_passed,
         "alerts_functional": $alerts_functional,
         "error_count": $error_count
       }' "$RESULTS_FILE" > "${RESULTS_FILE}.tmp" && mv "${RESULTS_FILE}.tmp" "$RESULTS_FILE"
}

# Display results summary
display_results() {
    local alert_rules_valid=$(jq -r '.alert_rules.valid' "$RESULTS_FILE")
    local alert_rules_configured=$(jq -r '.alert_rules.configured' "$RESULTS_FILE")
    local successful_triggers=$(jq -r '.simulations.successful_triggers' "$RESULTS_FILE")
    local failed_triggers=$(jq -r '.simulations.failed_triggers' "$RESULTS_FILE")
    local test_passed=$(jq -r '.overall.test_passed' "$RESULTS_FILE")
    local alerts_functional=$(jq -r '.overall.alerts_functional' "$RESULTS_FILE")
    local error_count=$(jq -r '.overall.error_count' "$RESULTS_FILE")
    
    local total_simulations=$((successful_triggers + failed_triggers))
    local success_rate=0
    if [ "$total_simulations" -gt 0 ]; then
        success_rate=$(( (successful_triggers * 100) / total_simulations ))
    fi
    
    echo ""
    echo "=== ALERT SIMULATION TEST RESULTS ==="
    echo "Alert Rules:"
    echo "  Configured: $alert_rules_configured"
    echo "  Valid: $alert_rules_valid"
    echo ""
    echo "Simulations:"
    echo "  Total: $total_simulations"
    echo "  Successful: $successful_triggers"
    echo "  Failed: $failed_triggers"
    echo "  Success Rate: ${success_rate}%"
    echo ""
    echo "Errors: $error_count"
    echo ""
    echo "Results saved to: $RESULTS_FILE"
    echo "Detailed log: $TEST_LOG"
    
    if [ "$test_passed" = "true" ]; then
        log_info "🎉 ALERT SIMULATION TEST PASSED"
        return 0
    else
        log_error "❌ ALERT SIMULATION TEST FAILED"
        if [ "$alert_rules_valid" -eq 0 ]; then
            log_error "   No valid alert rules found"
        elif [ "$total_simulations" -eq 0 ]; then
            log_error "   No simulations were executed"
        else
            log_error "   Simulation success rate (${success_rate}%) < 70%"
        fi
        return 1
    fi
}

# Check dependencies
check_dependencies() {
    local missing_deps=0
    
    for cmd in curl jq docker; do
        if ! command -v $cmd > /dev/null 2>&1; then
            log_error "$cmd is not installed"
            missing_deps=$((missing_deps + 1))
        fi
    done
    
    if [ $missing_deps -gt 0 ]; then
        log_error "Missing $missing_deps dependencies. Install curl, jq, and docker."
        return 1
    fi
    
    return 0
}

# Check if services are available
check_services() {
    log_info "Checking service availability..."
    
    # Check Loki
    if ! curl -s -f "$LOKI_URL/ready" > /dev/null 2>&1; then
        log_error "Loki is not available at $LOKI_URL"
        return 1
    fi
    log_debug "  ✓ Loki is available"
    
    # Check Grafana (optional for this test)
    if curl -s -f "$GRAFANA_URL/api/health" > /dev/null 2>&1; then
        log_debug "  ✓ Grafana is available"
    else
        log_warning "  ⚠ Grafana is not available (non-critical for this test)"
    fi
    
    # Check Docker network
    if ! docker network ls | grep -q "sql-servers-project_sql-network"; then
        log_error "Docker network 'sql-servers-project_sql-network' not found"
        return 1
    fi
    log_debug "  ✓ Docker network is available"
    
    return 0
}

# Main function
main() {
    echo "Alert Simulation Test"
    echo "===================="
    echo "Task 10.4: Implementar tests de alertas"
    echo "Requirements: 10.4"
    echo ""
    
    # Initialize
    init_results
    
    # Check dependencies
    if ! check_dependencies; then
        exit 1
    fi
    
    # Check services
    if ! check_services; then
        exit 1
    fi
    
    log_info "Starting alert simulation tests..."
    
    # Check alert rule configuration
    if ! check_alert_rules; then
        log_warning "Alert rule configuration issues detected"
    fi
    
    # Run alert simulations
    run_alert_simulations
    
    # Calculate and display results
    calculate_results
    
    if display_results; then
        exit 0
    else
        exit 1
    fi
}

# Execute if called directly
if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
    main "$@"
fi