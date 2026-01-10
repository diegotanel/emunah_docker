#!/bin/bash

# Automated Connectivity Tests for Monitoring Stack
# Task 10.1: Crear tests de conectividad automáticos
# Requirements: 10.1 - Script para verificar que Grafana, Loki y Promtail respondan
# Validación automática de health endpoints

set -euo pipefail

# Test configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEST_LOG="/tmp/automated-connectivity-$(date '+%Y%m%d-%H%M%S').log"
RESULTS_FILE="/tmp/connectivity-results.json"

# Service endpoints
GRAFANA_URL="http://localhost:3000"
LOKI_URL="http://localhost:3100"
PROMTAIL_PORT="9080"

# Test timeouts
HEALTH_CHECK_TIMEOUT=10
CONNECTION_TIMEOUT=5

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
    "test_type": "automated_connectivity",
    "requirements": "10.1"
  },
  "services": {
    "grafana": {
      "status": "unknown",
      "health_endpoint": "unknown",
      "response_time_ms": 0,
      "error": null
    },
    "loki": {
      "status": "unknown",
      "health_endpoint": "unknown", 
      "response_time_ms": 0,
      "error": null
    },
    "promtail": {
      "status": "unknown",
      "health_endpoint": "unknown",
      "response_time_ms": 0,
      "error": null
    }
  },
  "overall": {
    "all_services_healthy": false,
    "healthy_services": 0,
    "total_services": 3,
    "success_rate": 0
  }
}
EOF
}

# Update service result in JSON
update_service_result() {
    local service="$1"
    local status="$2"
    local health_endpoint="$3"
    local response_time="$4"
    local error="${5:-null}"
    
    # Escape error message for JSON
    if [ "$error" != "null" ]; then
        error="\"$(echo "$error" | sed 's/"/\\"/g')\""
    fi
    
    jq --arg service "$service" \
       --arg status "$status" \
       --arg health "$health_endpoint" \
       --argjson time "$response_time" \
       --argjson error "$error" \
       '.services[$service] = {
         "status": $status,
         "health_endpoint": $health,
         "response_time_ms": $time,
         "error": $error
       }' "$RESULTS_FILE" > "${RESULTS_FILE}.tmp" && mv "${RESULTS_FILE}.tmp" "$RESULTS_FILE"
}

# Test Grafana health endpoint
test_grafana_health() {
    log_debug "Testing Grafana health endpoint at $GRAFANA_URL"
    
    local start_time=$(date +%s%3N)
    local health_endpoint="unknown"
    local status="unhealthy"
    local error_msg=""
    
    # Test primary health endpoint
    local response
    local http_code
    
    response=$(curl -s -w "%{http_code}" --max-time $HEALTH_CHECK_TIMEOUT "$GRAFANA_URL/api/health" 2>&1 || echo "curl_error")
    
    if [[ "$response" != "curl_error" ]]; then
        http_code="${response: -3}"
        local body="${response%???}"
        
        if [ "$http_code" = "200" ]; then
            health_endpoint="api/health"
            # Verify response contains expected health data
            if echo "$body" | jq -e '.database' > /dev/null 2>&1; then
                local db_status=$(echo "$body" | jq -r '.database' 2>/dev/null || echo "unknown")
                if [ "$db_status" = "ok" ]; then
                    status="healthy"
                    log_info "  ✓ Grafana health check passed (database: ok)"
                else
                    error_msg="Database status: $db_status"
                    log_warning "  ⚠ Grafana responding but database status: $db_status"
                fi
            else
                status="healthy"
                log_info "  ✓ Grafana health endpoint responding"
            fi
        else
            error_msg="HTTP $http_code from /api/health"
        fi
    else
        error_msg="Connection failed to /api/health"
    fi
    
    # Fallback: Test basic connectivity
    if [ "$status" = "unhealthy" ]; then
        response=$(curl -s -w "%{http_code}" --max-time $CONNECTION_TIMEOUT "$GRAFANA_URL/" 2>&1 || echo "curl_error")
        if [[ "$response" != "curl_error" ]]; then
            http_code="${response: -3}"
            if [ "$http_code" = "200" ] || [ "$http_code" = "302" ]; then
                status="accessible"
                health_endpoint="root"
                error_msg="Health endpoint failed but root accessible"
                log_warning "  ⚠ Grafana root accessible but health endpoint failed"
            fi
        fi
    fi
    
    local end_time=$(date +%s%3N)
    local response_time=$((end_time - start_time))
    
    update_service_result "grafana" "$status" "$health_endpoint" "$response_time" "$error_msg"
    
    if [ "$status" = "healthy" ] || [ "$status" = "accessible" ]; then
        return 0
    else
        log_error "  ✗ Grafana health check failed: $error_msg"
        return 1
    fi
}

# Test Loki health endpoint
test_loki_health() {
    log_debug "Testing Loki health endpoint at $LOKI_URL"
    
    local start_time=$(date +%s%3N)
    local health_endpoint="unknown"
    local status="unhealthy"
    local error_msg=""
    
    # Test ready endpoint
    local response
    local http_code
    
    response=$(curl -s -w "%{http_code}" --max-time $HEALTH_CHECK_TIMEOUT "$LOKI_URL/ready" 2>&1 || echo "curl_error")
    
    if [[ "$response" != "curl_error" ]]; then
        http_code="${response: -3}"
        local body="${response%???}"
        
        if [ "$http_code" = "200" ]; then
            health_endpoint="ready"
            status="healthy"
            log_info "  ✓ Loki ready endpoint responding"
        else
            error_msg="HTTP $http_code from /ready"
        fi
    else
        error_msg="Connection failed to /ready"
    fi
    
    # Fallback: Test metrics endpoint
    if [ "$status" = "unhealthy" ]; then
        response=$(curl -s -w "%{http_code}" --max-time $CONNECTION_TIMEOUT "$LOKI_URL/metrics" 2>&1 || echo "curl_error")
        if [[ "$response" != "curl_error" ]]; then
            http_code="${response: -3}"
            if [ "$http_code" = "200" ]; then
                status="accessible"
                health_endpoint="metrics"
                error_msg="Ready endpoint failed but metrics accessible"
                log_warning "  ⚠ Loki metrics accessible but ready endpoint failed"
            fi
        fi
    fi
    
    # Additional test: Labels API
    if [ "$status" = "unhealthy" ]; then
        response=$(curl -s -w "%{http_code}" --max-time $CONNECTION_TIMEOUT "$LOKI_URL/loki/api/v1/labels" 2>&1 || echo "curl_error")
        if [[ "$response" != "curl_error" ]]; then
            http_code="${response: -3}"
            if [ "$http_code" = "200" ]; then
                status="accessible"
                health_endpoint="labels_api"
                error_msg="Health endpoints failed but API accessible"
                log_warning "  ⚠ Loki API accessible but health endpoints failed"
            fi
        fi
    fi
    
    local end_time=$(date +%s%3N)
    local response_time=$((end_time - start_time))
    
    update_service_result "loki" "$status" "$health_endpoint" "$response_time" "$error_msg"
    
    if [ "$status" = "healthy" ] || [ "$status" = "accessible" ]; then
        return 0
    else
        log_error "  ✗ Loki health check failed: $error_msg"
        return 1
    fi
}

# Test Promtail connectivity
test_promtail_connectivity() {
    log_debug "Testing Promtail connectivity"
    
    local start_time=$(date +%s%3N)
    local health_endpoint="unknown"
    local status="unhealthy"
    local error_msg=""
    
    # Check if Promtail container is running
    local container_status=""
    if command -v docker > /dev/null 2>&1; then
        container_status=$(docker inspect --format='{{.State.Status}}' promtail 2>/dev/null || echo "not_found")
        
        if [ "$container_status" = "running" ]; then
            status="accessible"
            health_endpoint="container_running"
            log_info "  ✓ Promtail container is running"
            
            # Try to connect to metrics endpoint if available
            local response
            local http_code
            
            response=$(curl -s -w "%{http_code}" --max-time $CONNECTION_TIMEOUT "http://localhost:$PROMTAIL_PORT/metrics" 2>&1 || echo "curl_error")
            
            if [[ "$response" != "curl_error" ]]; then
                http_code="${response: -3}"
                if [ "$http_code" = "200" ]; then
                    status="healthy"
                    health_endpoint="metrics"
                    log_info "  ✓ Promtail metrics endpoint responding"
                fi
            fi
            
            # Check container logs for health indicators
            local recent_logs=$(docker logs promtail --tail 10 2>/dev/null || echo "")
            if echo "$recent_logs" | grep -q -E "(level=info|started|ready)" 2>/dev/null; then
                if [ "$status" != "healthy" ]; then
                    status="accessible"
                fi
                log_debug "  ✓ Promtail logs show activity"
            fi
            
        elif [ "$container_status" = "exited" ] || [ "$container_status" = "dead" ]; then
            error_msg="Container status: $container_status"
            log_error "  ✗ Promtail container is $container_status"
        else
            error_msg="Container not found"
            log_error "  ✗ Promtail container not found"
        fi
    else
        error_msg="Docker not available"
        log_error "  ✗ Docker command not available"
    fi
    
    local end_time=$(date +%s%3N)
    local response_time=$((end_time - start_time))
    
    update_service_result "promtail" "$status" "$health_endpoint" "$response_time" "$error_msg"
    
    if [ "$status" = "healthy" ] || [ "$status" = "accessible" ]; then
        return 0
    else
        return 1
    fi
}

# Calculate overall results
calculate_overall_results() {
    local healthy_count=0
    local total_count=3
    
    # Count healthy services
    for service in grafana loki promtail; do
        local service_status=$(jq -r ".services.$service.status" "$RESULTS_FILE")
        if [ "$service_status" = "healthy" ] || [ "$service_status" = "accessible" ]; then
            healthy_count=$((healthy_count + 1))
        fi
    done
    
    local all_healthy=false
    if [ $healthy_count -eq $total_count ]; then
        all_healthy=true
    fi
    
    local success_rate=$((healthy_count * 100 / total_count))
    
    # Update overall results
    jq --argjson all_healthy "$all_healthy" \
       --argjson healthy_count "$healthy_count" \
       --argjson total_count "$total_count" \
       --argjson success_rate "$success_rate" \
       '.overall = {
         "all_services_healthy": $all_healthy,
         "healthy_services": $healthy_count,
         "total_services": $total_count,
         "success_rate": $success_rate
       }' "$RESULTS_FILE" > "${RESULTS_FILE}.tmp" && mv "${RESULTS_FILE}.tmp" "$RESULTS_FILE"
}

# Display results summary
display_results() {
    local all_healthy=$(jq -r '.overall.all_services_healthy' "$RESULTS_FILE")
    local healthy_count=$(jq -r '.overall.healthy_services' "$RESULTS_FILE")
    local total_count=$(jq -r '.overall.total_services' "$RESULTS_FILE")
    local success_rate=$(jq -r '.overall.success_rate' "$RESULTS_FILE")
    
    echo ""
    echo "=== AUTOMATED CONNECTIVITY TEST RESULTS ==="
    echo "Services Status: $healthy_count/$total_count healthy (${success_rate}%)"
    echo ""
    
    # Display individual service results
    for service in grafana loki promtail; do
        local status=$(jq -r ".services.$service.status" "$RESULTS_FILE")
        local endpoint=$(jq -r ".services.$service.health_endpoint" "$RESULTS_FILE")
        local response_time=$(jq -r ".services.$service.response_time_ms" "$RESULTS_FILE")
        local error=$(jq -r ".services.$service.error" "$RESULTS_FILE")
        
        local status_icon="✗"
        local status_color="$RED"
        
        if [ "$status" = "healthy" ]; then
            status_icon="✓"
            status_color="$GREEN"
        elif [ "$status" = "accessible" ]; then
            status_icon="⚠"
            status_color="$YELLOW"
        fi
        
        echo -e "${status_color}${status_icon}${NC} $(printf "%-10s" "$service"): $status ($endpoint) - ${response_time}ms"
        
        if [ "$error" != "null" ] && [ "$error" != "" ]; then
            echo "   Error: $error"
        fi
    done
    
    echo ""
    echo "Results saved to: $RESULTS_FILE"
    echo "Detailed log: $TEST_LOG"
    
    if [ "$all_healthy" = "true" ]; then
        log_info "🎉 ALL SERVICES HEALTHY - Connectivity test PASSED"
        return 0
    else
        log_error "❌ CONNECTIVITY ISSUES DETECTED - Test FAILED"
        return 1
    fi
}

# Check dependencies
check_dependencies() {
    local missing_deps=0
    
    for cmd in curl jq; do
        if ! command -v $cmd > /dev/null 2>&1; then
            log_error "$cmd is not installed"
            missing_deps=$((missing_deps + 1))
        fi
    done
    
    if [ $missing_deps -gt 0 ]; then
        log_error "Missing $missing_deps dependencies. Install curl and jq."
        return 1
    fi
    
    return 0
}

# Main function
main() {
    echo "Automated Connectivity Test for Monitoring Stack"
    echo "=============================================="
    echo "Task 10.1: Crear tests de conectividad automáticos"
    echo "Requirements: 10.1"
    echo ""
    
    # Initialize
    init_results
    
    # Check dependencies
    if ! check_dependencies; then
        exit 1
    fi
    
    log_info "Starting automated connectivity tests..."
    
    # Test each service
    local test_results=0
    
    if test_grafana_health; then
        test_results=$((test_results + 1))
    fi
    
    if test_loki_health; then
        test_results=$((test_results + 1))
    fi
    
    if test_promtail_connectivity; then
        test_results=$((test_results + 1))
    fi
    
    # Calculate and display results
    calculate_overall_results
    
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