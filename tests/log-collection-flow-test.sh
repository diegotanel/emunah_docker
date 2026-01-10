#!/bin/bash

# Log Collection Flow Test
# Task 10.2: Implementar tests de recolección de logs
# Requirements: 10.2 - Generación de logs de prueba y verificación en Loki
# Validación del flujo completo de logging

set -euo pipefail

# Test configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEST_LOG="/tmp/log-collection-flow-$(date '+%Y%m%d-%H%M%S').log"
RESULTS_FILE="/tmp/log-collection-results.json"

# Service endpoints
LOKI_URL="http://localhost:3100"
GRAFANA_URL="http://localhost:3000"

# Test parameters
TEST_ITERATIONS=10
LOG_VERIFICATION_TIMEOUT=30
QUERY_TIMEOUT=10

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
    "test_type": "log_collection_flow",
    "requirements": "10.2",
    "iterations": $TEST_ITERATIONS
  },
  "test_logs": [],
  "flow_verification": {
    "logs_generated": 0,
    "logs_found_in_loki": 0,
    "logs_queryable_via_grafana": 0,
    "success_rate": 0
  },
  "performance": {
    "avg_ingestion_time_ms": 0,
    "max_ingestion_time_ms": 0,
    "min_ingestion_time_ms": 999999
  },
  "overall": {
    "test_passed": false,
    "flow_working": false,
    "error_count": 0
  }
}
EOF
}

# Generate test log entry
generate_test_log() {
    local test_id="$1"
    local log_type="$2"
    local timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    
    case "$log_type" in
        "backup_start")
            echo "$timestamp GMT [notice] TEST-$test_id: Starting backup test for database TestDB_$test_id"
            ;;
        "backup_success")
            echo "$timestamp GMT [info] TEST-$test_id: DB Backup of 'test_backup_${test_id}.bak.zst' completed successfully"
            ;;
        "backup_metrics")
            local size=$((RANDOM % 5000000 + 1000000))
            echo "$timestamp GMT [notice] TEST-$test_id: Backup created with size of $size bytes"
            ;;
        "backup_duration")
            local minutes=$((RANDOM % 10))
            local seconds=$((RANDOM % 60))
            echo "$timestamp GMT [notice] TEST-$test_id: Backup time taken: Hours: 0 Minutes: $(printf "%02d" $minutes) Seconds: $(printf "%02d" $seconds)"
            ;;
        "backup_error")
            echo "$timestamp GMT [ERROR] TEST-$test_id: Backup failed - Connection timeout to test database"
            ;;
        *)
            echo "$timestamp GMT [info] TEST-$test_id: Generic test log message for flow verification"
            ;;
    esac
}

# Send test log to backup system via Docker logging
send_test_log_via_docker() {
    local log_message="$1"
    local test_id="$2"
    
    # Use Docker with Loki logging driver to send test log
    local container_result=$(docker run --rm \
        --network sql-servers-project_sql-network \
        --log-driver=loki \
        --log-opt loki-url="http://loki:3100/loki/api/v1/push" \
        --log-opt loki-external-labels="service=test-backup,component=log-flow-test,test_id=$test_id" \
        alpine:latest echo "$log_message" 2>&1)
    
    if [ $? -eq 0 ]; then
        log_debug "  ✓ Test log sent via Docker logging driver"
        return 0
    else
        log_error "  ✗ Failed to send test log via Docker: $container_result"
        return 1
    fi
}

# Send test log to file system (Promtail file scraping)
send_test_log_via_file() {
    local log_message="$1"
    local test_id="$2"
    
    # Write to a log file that Promtail should be monitoring
    local log_file="logs/test-backup-flow-$(date +%Y%m%d).log"
    
    if echo "$log_message" >> "$log_file" 2>/dev/null; then
        log_debug "  ✓ Test log written to file: $log_file"
        return 0
    else
        log_error "  ✗ Failed to write test log to file: $log_file"
        return 1
    fi
}

# Query Loki for specific test log
query_loki_for_test_log() {
    local test_id="$1"
    local timeout="${2:-10}"
    local max_attempts=6
    local attempt=1
    
    while [ $attempt -le $max_attempts ]; do
        log_debug "    Attempt $attempt/$max_attempts: Querying Loki for test_id=$test_id"
        
        # Query for logs with our test ID
        local query="{test_id=\"$test_id\"}"
        local start_time=$(date -d '5 minutes ago' +%s%N)
        local end_time=$(date +%s%N)
        
        local response=$(timeout $timeout curl -s -G "$LOKI_URL/loki/api/v1/query_range" \
            --data-urlencode "query=$query" \
            --data-urlencode "start=$start_time" \
            --data-urlencode "end=$end_time" \
            --data-urlencode "limit=10" 2>/dev/null || echo "")
        
        if [ -n "$response" ]; then
            local result_count=$(echo "$response" | jq -r '.data.result | length' 2>/dev/null || echo "0")
            if [ "$result_count" -gt 0 ]; then
                log_debug "    ✓ Found $result_count log entries in Loki for test_id=$test_id"
                return 0
            fi
        fi
        
        # Wait before next attempt
        sleep 5
        attempt=$((attempt + 1))
    done
    
    log_warning "    ✗ Test log with test_id=$test_id not found in Loki after $max_attempts attempts"
    return 1
}

# Query Grafana datasource for test log
query_grafana_for_test_log() {
    local test_id="$1"
    local timeout="${2:-10}"
    
    # Query through Grafana's Loki datasource proxy
    local query="{test_id=\"$test_id\"}"
    local start_time=$(date -d '5 minutes ago' +%s%N)
    local end_time=$(date +%s%N)
    
    # Try to query through Grafana (assuming datasource UID exists)
    local grafana_query_url="$GRAFANA_URL/api/datasources/proxy/3/loki/api/v1/query_range"
    
    local response=$(timeout $timeout curl -s -G "$grafana_query_url" \
        --data-urlencode "query=$query" \
        --data-urlencode "start=$start_time" \
        --data-urlencode "end=$end_time" \
        --data-urlencode "limit=5" \
        -u "admin:admin" 2>/dev/null || echo "")
    
    if [ -n "$response" ]; then
        # Check if response is valid and contains data
        if echo "$response" | jq -e '.status' > /dev/null 2>&1; then
            local status=$(echo "$response" | jq -r '.status' 2>/dev/null)
            if [ "$status" = "success" ]; then
                local result_count=$(echo "$response" | jq -r '.data.result | length' 2>/dev/null || echo "0")
                if [ "$result_count" -gt 0 ]; then
                    log_debug "    ✓ Test log queryable via Grafana datasource"
                    return 0
                fi
            fi
        fi
    fi
    
    log_debug "    ✗ Test log not queryable via Grafana datasource"
    return 1
}

# Test complete log flow for a single test log
test_single_log_flow() {
    local iteration="$1"
    local test_id="flow-test-$(date +%s)-$iteration"
    
    log_info "Testing log flow iteration $iteration (test_id: $test_id)"
    
    local start_time=$(date +%s%3N)
    local flow_success=true
    local error_details=""
    
    # Step 1: Generate test log
    local log_types=("backup_start" "backup_success" "backup_metrics" "backup_duration" "backup_error")
    local log_type=${log_types[$((RANDOM % ${#log_types[@]}))]}
    local test_log_message=$(generate_test_log "$test_id" "$log_type")
    
    log_debug "  Generated test log: $log_type"
    
    # Step 2: Send log via Docker logging driver
    if ! send_test_log_via_docker "$test_log_message" "$test_id"; then
        flow_success=false
        error_details="Docker logging failed"
    fi
    
    # Step 3: Also send via file system for Promtail file scraping
    if ! send_test_log_via_file "$test_log_message" "$test_id"; then
        log_warning "  File logging failed (non-critical)"
    fi
    
    # Step 4: Wait for log ingestion
    sleep 3
    
    # Step 5: Verify log appears in Loki
    local loki_found=false
    if query_loki_for_test_log "$test_id" 8; then
        loki_found=true
    else
        flow_success=false
        error_details="${error_details}; Loki query failed"
    fi
    
    # Step 6: Verify log is queryable via Grafana
    local grafana_found=false
    if query_grafana_for_test_log "$test_id" 5; then
        grafana_found=true
    else
        log_debug "  Grafana query failed (may be expected)"
    fi
    
    local end_time=$(date +%s%3N)
    local ingestion_time=$((end_time - start_time))
    
    # Record test result
    local test_result=$(cat << EOF
{
  "iteration": $iteration,
  "test_id": "$test_id",
  "log_type": "$log_type",
  "flow_success": $flow_success,
  "loki_found": $loki_found,
  "grafana_found": $grafana_found,
  "ingestion_time_ms": $ingestion_time,
  "error_details": "$error_details"
}
EOF
)
    
    # Add to results
    jq --argjson test_result "$test_result" '.test_logs += [$test_result]' "$RESULTS_FILE" > "${RESULTS_FILE}.tmp" && mv "${RESULTS_FILE}.tmp" "$RESULTS_FILE"
    
    if $flow_success; then
        log_info "  ✓ Log flow test $iteration PASSED (${ingestion_time}ms)"
        return 0
    else
        log_error "  ✗ Log flow test $iteration FAILED: $error_details"
        return 1
    fi
}

# Calculate final results
calculate_results() {
    local logs_generated=$(jq '.test_logs | length' "$RESULTS_FILE")
    local logs_found_in_loki=$(jq '[.test_logs[] | select(.loki_found == true)] | length' "$RESULTS_FILE")
    local logs_queryable_via_grafana=$(jq '[.test_logs[] | select(.grafana_found == true)] | length' "$RESULTS_FILE")
    local successful_flows=$(jq '[.test_logs[] | select(.flow_success == true)] | length' "$RESULTS_FILE")
    local error_count=$(jq '[.test_logs[] | select(.flow_success == false)] | length' "$RESULTS_FILE")
    
    local success_rate=0
    if [ "$logs_generated" -gt 0 ]; then
        success_rate=$(( (successful_flows * 100) / logs_generated ))
    fi
    
    # Calculate performance metrics
    local avg_ingestion_time=0
    local max_ingestion_time=0
    local min_ingestion_time=999999
    
    if [ "$logs_generated" -gt 0 ]; then
        avg_ingestion_time=$(jq '[.test_logs[].ingestion_time_ms] | add / length | floor' "$RESULTS_FILE")
        max_ingestion_time=$(jq '[.test_logs[].ingestion_time_ms] | max' "$RESULTS_FILE")
        min_ingestion_time=$(jq '[.test_logs[].ingestion_time_ms] | min' "$RESULTS_FILE")
    fi
    
    # Determine if test passed (>= 80% success rate)
    local test_passed=false
    local flow_working=false
    
    if [ "$success_rate" -ge 80 ]; then
        test_passed=true
    fi
    
    if [ "$logs_found_in_loki" -gt 0 ]; then
        flow_working=true
    fi
    
    # Update results
    jq --argjson logs_generated "$logs_generated" \
       --argjson logs_found_in_loki "$logs_found_in_loki" \
       --argjson logs_queryable_via_grafana "$logs_queryable_via_grafana" \
       --argjson success_rate "$success_rate" \
       --argjson avg_ingestion_time "$avg_ingestion_time" \
       --argjson max_ingestion_time "$max_ingestion_time" \
       --argjson min_ingestion_time "$min_ingestion_time" \
       --argjson test_passed "$test_passed" \
       --argjson flow_working "$flow_working" \
       --argjson error_count "$error_count" \
       '.flow_verification = {
         "logs_generated": $logs_generated,
         "logs_found_in_loki": $logs_found_in_loki,
         "logs_queryable_via_grafana": $logs_queryable_via_grafana,
         "success_rate": $success_rate
       } |
       .performance = {
         "avg_ingestion_time_ms": $avg_ingestion_time,
         "max_ingestion_time_ms": $max_ingestion_time,
         "min_ingestion_time_ms": $min_ingestion_time
       } |
       .overall = {
         "test_passed": $test_passed,
         "flow_working": $flow_working,
         "error_count": $error_count
       }' "$RESULTS_FILE" > "${RESULTS_FILE}.tmp" && mv "${RESULTS_FILE}.tmp" "$RESULTS_FILE"
}

# Display results summary
display_results() {
    local logs_generated=$(jq -r '.flow_verification.logs_generated' "$RESULTS_FILE")
    local logs_found_in_loki=$(jq -r '.flow_verification.logs_found_in_loki' "$RESULTS_FILE")
    local logs_queryable_via_grafana=$(jq -r '.flow_verification.logs_queryable_via_grafana' "$RESULTS_FILE")
    local success_rate=$(jq -r '.flow_verification.success_rate' "$RESULTS_FILE")
    local test_passed=$(jq -r '.overall.test_passed' "$RESULTS_FILE")
    local flow_working=$(jq -r '.overall.flow_working' "$RESULTS_FILE")
    local error_count=$(jq -r '.overall.error_count' "$RESULTS_FILE")
    
    local avg_time=$(jq -r '.performance.avg_ingestion_time_ms' "$RESULTS_FILE")
    local max_time=$(jq -r '.performance.max_ingestion_time_ms' "$RESULTS_FILE")
    local min_time=$(jq -r '.performance.min_ingestion_time_ms' "$RESULTS_FILE")
    
    echo ""
    echo "=== LOG COLLECTION FLOW TEST RESULTS ==="
    echo "Test Logs Generated: $logs_generated"
    echo "Found in Loki: $logs_found_in_loki/$logs_generated ($(( (logs_found_in_loki * 100) / logs_generated ))%)"
    echo "Queryable via Grafana: $logs_queryable_via_grafana/$logs_generated ($(( (logs_queryable_via_grafana * 100) / logs_generated ))%)"
    echo "Overall Success Rate: ${success_rate}%"
    echo ""
    echo "Performance Metrics:"
    echo "  Average ingestion time: ${avg_time}ms"
    echo "  Fastest ingestion: ${min_time}ms"
    echo "  Slowest ingestion: ${max_time}ms"
    echo ""
    echo "Errors encountered: $error_count"
    echo ""
    echo "Results saved to: $RESULTS_FILE"
    echo "Detailed log: $TEST_LOG"
    
    if [ "$test_passed" = "true" ]; then
        log_info "🎉 LOG COLLECTION FLOW TEST PASSED"
        return 0
    else
        log_error "❌ LOG COLLECTION FLOW TEST FAILED"
        if [ "$flow_working" = "false" ]; then
            log_error "   Log flow is not working - no logs found in Loki"
        else
            log_error "   Log flow is working but success rate (${success_rate}%) < 80%"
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
    
    # Check Grafana (optional)
    if curl -s -f "$GRAFANA_URL/api/health" > /dev/null 2>&1; then
        log_debug "  ✓ Grafana is available"
    else
        log_warning "  ⚠ Grafana is not available (non-critical)"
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
    echo "Log Collection Flow Test"
    echo "======================="
    echo "Task 10.2: Implementar tests de recolección de logs"
    echo "Requirements: 10.2"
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
    
    log_info "Starting log collection flow tests..."
    log_info "Running $TEST_ITERATIONS test iterations..."
    
    # Run test iterations
    local successful_tests=0
    
    for i in $(seq 1 $TEST_ITERATIONS); do
        if test_single_log_flow "$i"; then
            successful_tests=$((successful_tests + 1))
        fi
        
        # Brief pause between tests
        sleep 1
    done
    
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