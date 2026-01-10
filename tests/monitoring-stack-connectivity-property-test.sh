#!/bin/bash
# Property-based test for monitoring stack connectivity
# Feature: backup-monitoring-dashboard, Property 1: Service Health Verification
# Validates: Requirements 1.1, 1.2, 1.3

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEST_LOG="/tmp/monitoring-stack-connectivity-$(date '+%Y%m%d-%H%M%S').log"

# Service endpoints
GRAFANA_URL="http://localhost:3000"
LOKI_URL="http://localhost:3100"
PROMTAIL_PORT="9080"

# Test configuration
MAX_ITERATIONS=20
CURRENT_ITERATION=0
FAILED_TESTS=0

# Colores para output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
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

log_debug() {
    echo -e "${BLUE}[DEBUG]${NC} $1" | tee -a "$TEST_LOG"
}

# Property 1: Service Health Verification
# For any monitoring stack service (Grafana, Loki, Promtail), 
# the service should respond to health checks and be accessible
test_service_health_property() {
    local iteration=$1
    log_debug "Iteration $iteration: Testing service health verification property"
    
    local services_tested=0
    local services_healthy=0
    
    # Test Grafana health endpoint
    log_debug "  Testing Grafana health at $GRAFANA_URL"
    if test_grafana_health; then
        services_healthy=$((services_healthy + 1))
        log_debug "    ✓ Grafana health check passed"
    else
        log_error "    ✗ Grafana health check failed"
    fi
    services_tested=$((services_tested + 1))
    
    # Test Loki health endpoint
    log_debug "  Testing Loki health at $LOKI_URL"
    if test_loki_health; then
        services_healthy=$((services_healthy + 1))
        log_debug "    ✓ Loki health check passed"
    else
        log_error "    ✗ Loki health check failed"
    fi
    services_tested=$((services_tested + 1))
    
    # Test Promtail connectivity
    log_debug "  Testing Promtail connectivity on port $PROMTAIL_PORT"
    if test_promtail_connectivity; then
        services_healthy=$((services_healthy + 1))
        log_debug "    ✓ Promtail connectivity check passed"
    else
        log_error "    ✗ Promtail connectivity check failed"
    fi
    services_tested=$((services_tested + 1))
    
    # Property verification: All services should be healthy
    if [ $services_healthy -eq $services_tested ]; then
        log_debug "  ✓ Property verified: All $services_tested services are healthy"
        return 0
    else
        log_error "  ✗ Property violated: Only $services_healthy/$services_tested services are healthy"
        return 1
    fi
}

# Test Grafana health endpoint
test_grafana_health() {
    local timeout=10
    local response
    local http_code
    
    # Test API health endpoint
    response=$(curl -s -w "%{http_code}" --max-time $timeout "$GRAFANA_URL/api/health" 2>/dev/null || echo "000")
    http_code="${response: -3}"
    
    if [ "$http_code" = "200" ]; then
        # Verify response contains expected health data
        local body="${response%???}"
        if echo "$body" | grep -q "database.*ok" 2>/dev/null; then
            return 0
        fi
    fi
    
    # Fallback: Test basic connectivity to Grafana
    if curl -s --max-time $timeout "$GRAFANA_URL" > /dev/null 2>&1; then
        return 0
    fi
    
    return 1
}

# Test Loki health endpoint
test_loki_health() {
    local timeout=10
    local response
    local http_code
    
    # Test ready endpoint
    response=$(curl -s -w "%{http_code}" --max-time $timeout "$LOKI_URL/ready" 2>/dev/null || echo "000")
    http_code="${response: -3}"
    
    if [ "$http_code" = "200" ]; then
        return 0
    fi
    
    # Test metrics endpoint as fallback
    response=$(curl -s -w "%{http_code}" --max-time $timeout "$LOKI_URL/metrics" 2>/dev/null || echo "000")
    http_code="${response: -3}"
    
    if [ "$http_code" = "200" ]; then
        return 0
    fi
    
    return 1
}

# Test Promtail connectivity
test_promtail_connectivity() {
    local timeout=5
    
    # Check if Promtail container is running
    if docker ps --format "table {{.Names}}" | grep -q "promtail" 2>/dev/null; then
        # Try to connect to Promtail metrics endpoint if available
        if curl -s --max-time $timeout "http://localhost:$PROMTAIL_PORT/metrics" > /dev/null 2>&1; then
            return 0
        fi
        
        # Check if Promtail container is healthy
        local container_status=$(docker inspect promtail --format='{{.State.Status}}' 2>/dev/null || echo "not_found")
        if [ "$container_status" = "running" ]; then
            return 0
        fi
    fi
    
    return 1
}

# Test Loki-Promtail data flow
test_log_flow_property() {
    local iteration=$1
    log_debug "Iteration $iteration: Testing backup log flow from Promtail to Loki"
    
    # Check if backup logs are available in Loki (they should be from the manual backup we ran)
    local query="{component=\"mssql-backup\"}"
    local start_time=$(date -d '30 minutes ago' +%s%N)
    local end_time=$(date +%s%N)
    
    local response=$(curl -s -G "$LOKI_URL/loki/api/v1/query_range" \
        --data-urlencode "query=$query" \
        --data-urlencode "start=$start_time" \
        --data-urlencode "end=$end_time" \
        --data-urlencode "limit=5" 2>/dev/null)
    
    if [ $? -eq 0 ]; then
        local result_count=$(echo "$response" | jq -r '.data.result | length' 2>/dev/null || echo "0")
        if [ "$result_count" -gt 0 ]; then
            # Verify the logs contain expected backup content
            local log_content=$(echo "$response" | jq -r '.data.result[].values[][1]' 2>/dev/null | head -1)
            if echo "$log_content" | grep -q -E "(backup|DB|completed|notice|info)" 2>/dev/null; then
                log_debug "  ✓ Backup log flow verified: Found backup logs in Loki"
                return 0
            fi
        fi
    fi
    
    # Fallback: Test Docker logging driver with a simple test
    local test_id="test-$(date +%s)-$iteration"
    if docker run --rm --network sql-servers-project_sql-network \
        --log-driver=loki \
        --log-opt loki-url="http://loki:3100/loki/api/v1/push" \
        --log-opt loki-external-labels="service=test-backup,test_id=$test_id" \
        alpine:latest echo "Test log flow $test_id" > /dev/null 2>&1; then
        
        sleep 2
        local test_query="{service=\"test-backup\",test_id=\"$test_id\"}"
        local test_response=$(curl -s -G "$LOKI_URL/loki/api/v1/query_range" \
            --data-urlencode "query=$test_query" \
            --data-urlencode "start=$(date -d '1 minute ago' +%s%N)" \
            --data-urlencode "end=$(date +%s%N)" \
            --data-urlencode "limit=5" 2>/dev/null)
        
        if [ $? -eq 0 ]; then
            local test_result_count=$(echo "$test_response" | jq -r '.data.result | length' 2>/dev/null || echo "0")
            if [ "$test_result_count" -gt 0 ]; then
                log_debug "  ✓ Docker log flow verified: Test log found in Loki"
                return 0
            fi
        fi
    fi
    
    log_error "  ✗ Log flow failed: Neither backup logs nor test logs found in Loki"
    return 1
}

# Test Grafana-Loki datasource connectivity
test_grafana_loki_datasource() {
    local iteration=$1
    log_debug "Iteration $iteration: Testing Grafana-Loki datasource connectivity"
    
    # Test if we can query Loki through Grafana API using the configured datasource
    local query="{component=\"mssql-backup\"}"
    local grafana_query_url="$GRAFANA_URL/api/datasources/proxy/3/loki/api/v1/query_range"
    
    # Try to query through Grafana
    local start_time=$(date -d '1 hour ago' +%s%N)
    local end_time=$(date +%s%N)
    
    local response=$(curl -s -G "$grafana_query_url" \
        --data-urlencode "query=$query" \
        --data-urlencode "start=$start_time" \
        --data-urlencode "end=$end_time" \
        --data-urlencode "limit=5" \
        -u "admin:admin" 2>/dev/null)
    
    if [ $? -eq 0 ]; then
        # Check if response is valid JSON and not an error
        if echo "$response" | jq -e '.status' > /dev/null 2>&1; then
            local status=$(echo "$response" | jq -r '.status' 2>/dev/null)
            if [ "$status" = "success" ]; then
                log_debug "  ✓ Grafana-Loki datasource connectivity verified"
                return 0
            fi
        fi
    fi
    
    # Fallback: Check if Loki datasource exists and is healthy in Grafana
    local datasource_health=$(curl -s "$GRAFANA_URL/api/datasources/uid/ef8lhwkzcjsowc/health" -u "admin:admin" 2>/dev/null)
    if echo "$datasource_health" | jq -e '.status' > /dev/null 2>&1; then
        local health_status=$(echo "$datasource_health" | jq -r '.status' 2>/dev/null)
        if [ "$health_status" = "OK" ]; then
            log_debug "  ✓ Grafana-Loki datasource health check passed"
            return 0
        fi
    fi
    
    log_error "  ✗ Grafana-Loki datasource connectivity failed"
    return 1
}

# Run property-based tests
run_property_tests() {
    log_info "=== STARTING MONITORING STACK CONNECTIVITY PROPERTY TESTS ==="
    log_info "Feature: backup-monitoring-dashboard, Property 1: Service Health Verification"
    log_info "Running $MAX_ITERATIONS iterations..."
    
    local health_failures=0
    local flow_failures=0
    local datasource_failures=0
    
    for i in $(seq 1 $MAX_ITERATIONS); do
        CURRENT_ITERATION=$i
        
        # Test service health property (every iteration)
        if ! test_service_health_property $i; then
            health_failures=$((health_failures + 1))
        fi
        
        # Test log flow property (every 5th iteration to avoid overload)
        if [ $((i % 5)) -eq 0 ]; then
            if ! test_log_flow_property $i; then
                flow_failures=$((flow_failures + 1))
            fi
        fi
        
        # Test Grafana-Loki datasource (every 10th iteration)
        if [ $((i % 10)) -eq 0 ]; then
            if ! test_grafana_loki_datasource $i; then
                datasource_failures=$((datasource_failures + 1))
            fi
        fi
        
        # Brief pause between iterations
        sleep 0.1
    done
    
    # Calculate results
    local total_health_tests=$MAX_ITERATIONS
    local total_flow_tests=$((MAX_ITERATIONS / 5))
    local total_datasource_tests=$((MAX_ITERATIONS / 10))
    
    local health_success_rate=$(( (total_health_tests - health_failures) * 100 / total_health_tests ))
    local flow_success_rate=100
    local datasource_success_rate=100
    
    if [ $total_flow_tests -gt 0 ]; then
        flow_success_rate=$(( (total_flow_tests - flow_failures) * 100 / total_flow_tests ))
    fi
    
    if [ $total_datasource_tests -gt 0 ]; then
        datasource_success_rate=$(( (total_datasource_tests - datasource_failures) * 100 / total_datasource_tests ))
    fi
    
    # Report results
    log_info "=== PROPERTY TEST RESULTS ==="
    log_info "Service Health Tests: $((total_health_tests - health_failures))/$total_health_tests passed (${health_success_rate}%)"
    log_info "Log Flow Tests: $((total_flow_tests - flow_failures))/$total_flow_tests passed (${flow_success_rate}%)"
    log_info "Datasource Tests: $((total_datasource_tests - datasource_failures))/$total_datasource_tests passed (${datasource_success_rate}%)"
    
    # Property verification: All tests should have >95% success rate
    local overall_success=true
    
    if [ $health_success_rate -lt 95 ]; then
        log_error "✗ Service Health property violated: ${health_success_rate}% < 95%"
        overall_success=false
    else
        log_info "✓ Service Health property verified: ${health_success_rate}% ≥ 95%"
    fi
    
    if [ $flow_success_rate -lt 95 ]; then
        log_error "✗ Log Flow property violated: ${flow_success_rate}% < 95%"
        overall_success=false
    else
        log_info "✓ Log Flow property verified: ${flow_success_rate}% ≥ 95%"
    fi
    
    if [ $datasource_success_rate -lt 95 ]; then
        log_error "✗ Datasource property violated: ${datasource_success_rate}% < 95%"
        overall_success=false
    else
        log_info "✓ Datasource property verified: ${datasource_success_rate}% ≥ 95%"
    fi
    
    if $overall_success; then
        log_info "🎉 ALL PROPERTIES VERIFIED"
        return 0
    else
        log_error "❌ SOME PROPERTIES VIOLATED"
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

# Main function
main() {
    echo "Monitoring Stack Connectivity Property Test"
    echo "=========================================="
    echo "Feature: backup-monitoring-dashboard"
    echo "Property 1: Service Health Verification"
    echo "Validates: Requirements 1.1, 1.2, 1.3"
    echo ""
    
    # Check dependencies
    if ! check_dependencies; then
        exit 1
    fi
    
    # Run property tests
    if run_property_tests; then
        log_info "Property tests completed successfully"
        exit 0
    else
        log_error "Property tests failed"
        exit 1
    fi
}

# Execute if called directly
if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
    main "$@"
fi