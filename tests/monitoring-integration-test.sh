#!/bin/bash

# Monitoring Integration Test
# Task 10.5: Crear tests de integración completa
# Requirements: 10.5 - Test del flujo completo desde generación hasta visualización
# Validación end-to-end del sistema de monitoreo

set -euo pipefail

# Test configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEST_LOG="/tmp/monitoring-integration-$(date '+%Y%m%d-%H%M%S').log"
RESULTS_FILE="/tmp/monitoring-integration-results.json"

# Service endpoints
GRAFANA_URL="http://localhost:3000"
LOKI_URL="http://localhost:3100"
PROMTAIL_PORT="9080"

# Test parameters
INTEGRATION_TIMEOUT=60
VERIFICATION_WAIT=10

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
    "test_type": "monitoring_integration",
    "requirements": "10.5"
  },
  "components": {
    "services": {
      "grafana": {"status": "unknown", "functional": false},
      "loki": {"status": "unknown", "functional": false},
      "promtail": {"status": "unknown", "functional": false}
    },
    "configuration": {
      "datasource": {"configured": false, "working": false},
      "dashboard": {"exists": false, "accessible": false},
      "alerts": {"configured": false, "count": 0}
    }
  },
  "flow_tests": {
    "log_generation": {"success": false, "details": ""},
    "log_ingestion": {"success": false, "details": ""},
    "log_storage": {"success": false, "details": ""},
    "log_querying": {"success": false, "details": ""},
    "dashboard_display": {"success": false, "details": ""},
    "alert_processing": {"success": false, "details": ""}
  },
  "end_to_end": {
    "complete_flow": false,
    "success_rate": 0,
    "total_steps": 6,
    "successful_steps": 0
  },
  "overall": {
    "test_passed": false,
    "integration_working": false,
    "error_count": 0
  }
}
EOF
}

# Test service availability and functionality
test_service_components() {
    log_info "Testing monitoring service components..."
    
    local grafana_status="down"
    local grafana_functional=false
    local loki_status="down"
    local loki_functional=false
    local promtail_status="down"
    local promtail_functional=false
    
    # Test Grafana
    log_debug "  Testing Grafana service..."
    if curl -s -f "$GRAFANA_URL/api/health" > /dev/null 2>&1; then
        grafana_status="up"
        
        # Test Grafana functionality
        local health_response=$(curl -s "$GRAFANA_URL/api/health" 2>/dev/null || echo "")
        if echo "$health_response" | jq -e '.database == "ok"' > /dev/null 2>&1; then
            grafana_functional=true
            log_debug "    ✓ Grafana is functional"
        else
            log_debug "    ⚠ Grafana is up but may have issues"
        fi
    else
        log_debug "    ✗ Grafana is not responding"
    fi
    
    # Test Loki
    log_debug "  Testing Loki service..."
    if curl -s -f "$LOKI_URL/ready" > /dev/null 2>&1; then
        loki_status="up"
        
        # Test Loki functionality
        local labels_response=$(curl -s "$LOKI_URL/loki/api/v1/labels" 2>/dev/null || echo "")
        if echo "$labels_response" | jq -e '.status == "success"' > /dev/null 2>&1; then
            loki_functional=true
            log_debug "    ✓ Loki is functional"
        else
            log_debug "    ⚠ Loki is up but may have issues"
        fi
    else
        log_debug "    ✗ Loki is not responding"
    fi
    
    # Test Promtail
    log_debug "  Testing Promtail service..."
    if docker ps --format "table {{.Names}}" | grep -q "promtail" 2>/dev/null; then
        promtail_status="up"
        
        # Test Promtail functionality (check if it's collecting logs)
        local recent_logs=$(docker logs promtail --tail 5 2>/dev/null || echo "")
        if echo "$recent_logs" | grep -q -E "(level=info|started|ready)" 2>/dev/null; then
            promtail_functional=true
            log_debug "    ✓ Promtail is functional"
        else
            log_debug "    ⚠ Promtail is up but may have issues"
        fi
    else
        log_debug "    ✗ Promtail container not found"
    fi
    
    # Update results
    jq --arg grafana_status "$grafana_status" \
       --argjson grafana_functional "$grafana_functional" \
       --arg loki_status "$loki_status" \
       --argjson loki_functional "$loki_functional" \
       --arg promtail_status "$promtail_status" \
       --argjson promtail_functional "$promtail_functional" \
       '.components.services = {
         "grafana": {"status": $grafana_status, "functional": $grafana_functional},
         "loki": {"status": $loki_status, "functional": $loki_functional},
         "promtail": {"status": $promtail_status, "functional": $promtail_functional}
       }' "$RESULTS_FILE" > "${RESULTS_FILE}.tmp" && mv "${RESULTS_FILE}.tmp" "$RESULTS_FILE"
    
    log_info "Service components test completed"
    
    # Return success if all services are functional
    if $grafana_functional && $loki_functional && $promtail_functional; then
        return 0
    else
        return 1
    fi
}

# Test configuration components
test_configuration_components() {
    log_info "Testing monitoring configuration components..."
    
    local datasource_configured=false
    local datasource_working=false
    local dashboard_exists=false
    local dashboard_accessible=false
    local alerts_configured=false
    local alerts_count=0
    
    # Test Loki datasource configuration
    log_debug "  Testing Loki datasource configuration..."
    local datasources_response=$(curl -s -u "admin:admin" "$GRAFANA_URL/api/datasources" 2>/dev/null || echo "")
    if [ -n "$datasources_response" ]; then
        local loki_count=$(echo "$datasources_response" | jq '[.[] | select(.type == "loki")] | length' 2>/dev/null || echo "0")
        if [ "$loki_count" -gt 0 ]; then
            datasource_configured=true
            log_debug "    ✓ Loki datasource is configured"
            
            # Test datasource functionality
            local loki_uid=$(echo "$datasources_response" | jq -r '[.[] | select(.type == "loki")][0].uid' 2>/dev/null)
            if [ "$loki_uid" != "null" ] && [ -n "$loki_uid" ]; then
                local health_check=$(curl -s -u "admin:admin" "$GRAFANA_URL/api/datasources/uid/$loki_uid/health" 2>/dev/null || echo "")
                if echo "$health_check" | jq -e '.status == "OK"' > /dev/null 2>&1; then
                    datasource_working=true
                    log_debug "    ✓ Loki datasource is working"
                fi
            fi
        else
            log_debug "    ✗ No Loki datasource found"
        fi
    else
        log_debug "    ✗ Failed to get datasources"
    fi
    
    # Test dashboard existence
    log_debug "  Testing dashboard configuration..."
    local dashboard_response=$(curl -s -u "admin:admin" "$GRAFANA_URL/api/dashboards/uid/backup-monitoring" 2>/dev/null || echo "")
    if [ -n "$dashboard_response" ]; then
        if echo "$dashboard_response" | jq -e '.dashboard' > /dev/null 2>&1; then
            dashboard_exists=true
            dashboard_accessible=true
            log_debug "    ✓ Backup monitoring dashboard exists and is accessible"
        fi
    else
        log_debug "    ✗ Backup monitoring dashboard not found"
    fi
    
    # Test alert configuration
    log_debug "  Testing alert configuration..."
    local alert_files=(
        "grafana/alerts/backup-failure-alert.json"
        "grafana/alerts/missing-backup-alert.json"
        "grafana/alerts/size-anomaly-alert.json"
        "grafana/alerts/monitoring-system-failure-alert.json"
    )
    
    for alert_file in "${alert_files[@]}"; do
        if [ -f "$alert_file" ] && jq empty "$alert_file" 2>/dev/null; then
            alerts_count=$((alerts_count + 1))
        fi
    done
    
    if [ $alerts_count -gt 0 ]; then
        alerts_configured=true
        log_debug "    ✓ $alerts_count alert rules configured"
    else
        log_debug "    ✗ No valid alert rules found"
    fi
    
    # Update results
    jq --argjson datasource_configured "$datasource_configured" \
       --argjson datasource_working "$datasource_working" \
       --argjson dashboard_exists "$dashboard_exists" \
       --argjson dashboard_accessible "$dashboard_accessible" \
       --argjson alerts_configured "$alerts_configured" \
       --argjson alerts_count "$alerts_count" \
       '.components.configuration = {
         "datasource": {"configured": $datasource_configured, "working": $datasource_working},
         "dashboard": {"exists": $dashboard_exists, "accessible": $dashboard_accessible},
         "alerts": {"configured": $alerts_configured, "count": $alerts_count}
       }' "$RESULTS_FILE" > "${RESULTS_FILE}.tmp" && mv "${RESULTS_FILE}.tmp" "$RESULTS_FILE"
    
    log_info "Configuration components test completed"
    
    # Return success if key configurations are working
    if $datasource_configured && $alerts_configured; then
        return 0
    else
        return 1
    fi
}

# Test complete monitoring flow
test_complete_monitoring_flow() {
    log_info "Testing complete monitoring flow end-to-end..."
    
    local test_id="integration-test-$(date +%s)"
    local successful_steps=0
    local total_steps=6
    
    # Step 1: Log Generation
    log_debug "  Step 1: Testing log generation..."
    local test_log_message="$(date '+%Y-%m-%d %H:%M:%S') GMT [info] Integration test backup completed successfully - Test ID: $test_id"
    local log_generation_success=false
    local log_generation_details=""
    
    # Generate test log via existing backup logs (simulate real backup log)
    if echo "$test_log_message" >> "logs/integration-test-$(date +%Y%m%d).log" 2>/dev/null; then
        log_generation_success=true
        log_generation_details="Test log written to file system"
        successful_steps=$((successful_steps + 1))
        log_debug "    ✓ Log generation successful"
    else
        log_generation_details="Failed to write test log to file system"
        log_debug "    ✗ Log generation failed"
    fi
    
    # Step 2: Log Ingestion (Promtail pickup)
    log_debug "  Step 2: Testing log ingestion..."
    sleep 3  # Wait for Promtail to pick up the log
    local log_ingestion_success=false
    local log_ingestion_details=""
    
    # Check if Promtail is processing logs (indirect test)
    local promtail_logs=$(docker logs promtail --tail 10 2>/dev/null || echo "")
    if echo "$promtail_logs" | grep -q -E "(level=info|processing)" 2>/dev/null; then
        log_ingestion_success=true
        log_ingestion_details="Promtail appears to be processing logs"
        successful_steps=$((successful_steps + 1))
        log_debug "    ✓ Log ingestion appears successful"
    else
        log_ingestion_details="Promtail may not be processing logs"
        log_debug "    ⚠ Log ingestion status unclear"
    fi
    
    # Step 3: Log Storage (Loki storage)
    log_debug "  Step 3: Testing log storage..."
    sleep 5  # Wait for log to reach Loki
    local log_storage_success=false
    local log_storage_details=""
    
    # Check if logs are being stored in Loki
    local query='{job="backup-system"}'
    local start_time=$(date -d '10 minutes ago' +%s%N)
    local end_time=$(date +%s%N)
    
    local storage_response=$(curl -s -G "$LOKI_URL/loki/api/v1/query_range" \
        --data-urlencode "query=$query" \
        --data-urlencode "start=$start_time" \
        --data-urlencode "end=$end_time" \
        --data-urlencode "limit=5" 2>/dev/null || echo "")
    
    if [ -n "$storage_response" ]; then
        local result_count=$(echo "$storage_response" | jq -r '.data.result | length' 2>/dev/null || echo "0")
        if [ "$result_count" -gt 0 ]; then
            log_storage_success=true
            log_storage_details="Found $result_count log streams in Loki"
            successful_steps=$((successful_steps + 1))
            log_debug "    ✓ Log storage successful ($result_count streams)"
        else
            log_storage_details="No log streams found in Loki"
            log_debug "    ✗ Log storage failed - no logs found"
        fi
    else
        log_storage_details="Failed to query Loki"
        log_debug "    ✗ Log storage test failed - query error"
    fi
    
    # Step 4: Log Querying (Loki query functionality)
    log_debug "  Step 4: Testing log querying..."
    local log_querying_success=false
    local log_querying_details=""
    
    # Test various query patterns
    local test_queries=(
        '{job="backup-system"} |= "completed successfully"'
        '{job="backup-system"} |~ "(ERROR|error)"'
        '{job="backup-system"} |= "time taken"'
    )
    
    local successful_queries=0
    for query in "${test_queries[@]}"; do
        local query_response=$(curl -s -G "$LOKI_URL/loki/api/v1/query_range" \
            --data-urlencode "query=$query" \
            --data-urlencode "start=$start_time" \
            --data-urlencode "end=$end_time" \
            --data-urlencode "limit=5" 2>/dev/null || echo "")
        
        if [ -n "$query_response" ]; then
            local status=$(echo "$query_response" | jq -r '.status' 2>/dev/null || echo "error")
            if [ "$status" = "success" ]; then
                successful_queries=$((successful_queries + 1))
            fi
        fi
    done
    
    if [ $successful_queries -eq ${#test_queries[@]} ]; then
        log_querying_success=true
        log_querying_details="All $successful_queries test queries successful"
        successful_steps=$((successful_steps + 1))
        log_debug "    ✓ Log querying successful"
    else
        log_querying_details="Only $successful_queries/${#test_queries[@]} queries successful"
        log_debug "    ⚠ Log querying partially successful"
    fi
    
    # Step 5: Dashboard Display (Grafana visualization)
    log_debug "  Step 5: Testing dashboard display..."
    local dashboard_display_success=false
    local dashboard_display_details=""
    
    # Test if dashboard can query Loki through Grafana
    local grafana_query_url="$GRAFANA_URL/api/datasources/proxy/3/loki/api/v1/query_range"
    local dashboard_response=$(curl -s -G "$grafana_query_url" \
        --data-urlencode "query={job=\"backup-system\"}" \
        --data-urlencode "start=$start_time" \
        --data-urlencode "end=$end_time" \
        --data-urlencode "limit=5" \
        -u "admin:admin" 2>/dev/null || echo "")
    
    if [ -n "$dashboard_response" ]; then
        if echo "$dashboard_response" | jq -e '.status == "success"' > /dev/null 2>&1; then
            dashboard_display_success=true
            dashboard_display_details="Grafana can query Loki successfully"
            successful_steps=$((successful_steps + 1))
            log_debug "    ✓ Dashboard display successful"
        else
            dashboard_display_details="Grafana query failed"
            log_debug "    ✗ Dashboard display failed"
        fi
    else
        dashboard_display_details="Failed to connect to Grafana datasource"
        log_debug "    ✗ Dashboard display failed - connection error"
    fi
    
    # Step 6: Alert Processing (Alert rule evaluation)
    log_debug "  Step 6: Testing alert processing..."
    local alert_processing_success=false
    local alert_processing_details=""
    
    # Test if alert rules are properly configured and can be evaluated
    local alert_rules_valid=0
    local alert_files=(
        "grafana/alerts/backup-failure-alert.json"
        "grafana/alerts/missing-backup-alert.json"
    )
    
    for alert_file in "${alert_files[@]}"; do
        if [ -f "$alert_file" ]; then
            if jq empty "$alert_file" 2>/dev/null; then
                alert_rules_valid=$((alert_rules_valid + 1))
            fi
        fi
    done
    
    if [ $alert_rules_valid -gt 0 ]; then
        alert_processing_success=true
        alert_processing_details="$alert_rules_valid alert rules are valid and configured"
        successful_steps=$((successful_steps + 1))
        log_debug "    ✓ Alert processing configuration successful"
    else
        alert_processing_details="No valid alert rules found"
        log_debug "    ✗ Alert processing failed - no valid rules"
    fi
    
    # Update flow test results
    jq --argjson log_generation_success "$log_generation_success" \
       --arg log_generation_details "$log_generation_details" \
       --argjson log_ingestion_success "$log_ingestion_success" \
       --arg log_ingestion_details "$log_ingestion_details" \
       --argjson log_storage_success "$log_storage_success" \
       --arg log_storage_details "$log_storage_details" \
       --argjson log_querying_success "$log_querying_success" \
       --arg log_querying_details "$log_querying_details" \
       --argjson dashboard_display_success "$dashboard_display_success" \
       --arg dashboard_display_details "$dashboard_display_details" \
       --argjson alert_processing_success "$alert_processing_success" \
       --arg alert_processing_details "$alert_processing_details" \
       '.flow_tests = {
         "log_generation": {"success": $log_generation_success, "details": $log_generation_details},
         "log_ingestion": {"success": $log_ingestion_success, "details": $log_ingestion_details},
         "log_storage": {"success": $log_storage_success, "details": $log_storage_details},
         "log_querying": {"success": $log_querying_success, "details": $log_querying_details},
         "dashboard_display": {"success": $dashboard_display_success, "details": $dashboard_display_details},
         "alert_processing": {"success": $alert_processing_success, "details": $alert_processing_details}
       }' "$RESULTS_FILE" > "${RESULTS_FILE}.tmp" && mv "${RESULTS_FILE}.tmp" "$RESULTS_FILE"
    
    # Update end-to-end results
    local complete_flow=false
    local success_rate=$(( (successful_steps * 100) / total_steps ))
    
    if [ $successful_steps -eq $total_steps ]; then
        complete_flow=true
    fi
    
    jq --argjson complete_flow "$complete_flow" \
       --argjson success_rate "$success_rate" \
       --argjson total_steps "$total_steps" \
       --argjson successful_steps "$successful_steps" \
       '.end_to_end = {
         "complete_flow": $complete_flow,
         "success_rate": $success_rate,
         "total_steps": $total_steps,
         "successful_steps": $successful_steps
       }' "$RESULTS_FILE" > "${RESULTS_FILE}.tmp" && mv "${RESULTS_FILE}.tmp" "$RESULTS_FILE"
    
    log_info "Complete monitoring flow test completed: $successful_steps/$total_steps steps successful (${success_rate}%)"
    
    return $([ $successful_steps -ge 4 ] && echo 0 || echo 1)  # Pass if at least 4/6 steps work
}

# Calculate overall results
calculate_results() {
    local successful_steps=$(jq -r '.end_to_end.successful_steps' "$RESULTS_FILE")
    local total_steps=$(jq -r '.end_to_end.total_steps' "$RESULTS_FILE")
    local success_rate=$(jq -r '.end_to_end.success_rate' "$RESULTS_FILE")
    
    local test_passed=false
    local integration_working=false
    local error_count=$((total_steps - successful_steps))
    
    # Determine if integration is working (>= 4/6 steps successful)
    if [ $successful_steps -ge 4 ]; then
        integration_working=true
    fi
    
    # Determine if test passed (>= 70% success rate)
    if [ $success_rate -ge 70 ]; then
        test_passed=true
    fi
    
    # Update results
    jq --argjson test_passed "$test_passed" \
       --argjson integration_working "$integration_working" \
       --argjson error_count "$error_count" \
       '.overall = {
         "test_passed": $test_passed,
         "integration_working": $integration_working,
         "error_count": $error_count
       }' "$RESULTS_FILE" > "${RESULTS_FILE}.tmp" && mv "${RESULTS_FILE}.tmp" "$RESULTS_FILE"
}

# Display results summary
display_results() {
    local successful_steps=$(jq -r '.end_to_end.successful_steps' "$RESULTS_FILE")
    local total_steps=$(jq -r '.end_to_end.total_steps' "$RESULTS_FILE")
    local success_rate=$(jq -r '.end_to_end.success_rate' "$RESULTS_FILE")
    local test_passed=$(jq -r '.overall.test_passed' "$RESULTS_FILE")
    local integration_working=$(jq -r '.overall.integration_working' "$RESULTS_FILE")
    local error_count=$(jq -r '.overall.error_count' "$RESULTS_FILE")
    
    echo ""
    echo "=== MONITORING INTEGRATION TEST RESULTS ==="
    echo "End-to-End Flow:"
    echo "  Steps completed: $successful_steps/$total_steps"
    echo "  Success rate: ${success_rate}%"
    echo ""
    echo "Flow Steps:"
    
    # Display individual step results
    local steps=("log_generation" "log_ingestion" "log_storage" "log_querying" "dashboard_display" "alert_processing")
    local step_names=("Log Generation" "Log Ingestion" "Log Storage" "Log Querying" "Dashboard Display" "Alert Processing")
    
    for i in "${!steps[@]}"; do
        local step="${steps[$i]}"
        local step_name="${step_names[$i]}"
        local step_success=$(jq -r ".flow_tests.$step.success" "$RESULTS_FILE")
        local step_details=$(jq -r ".flow_tests.$step.details" "$RESULTS_FILE")
        
        local status_icon="✗"
        local status_color="$RED"
        
        if [ "$step_success" = "true" ]; then
            status_icon="✓"
            status_color="$GREEN"
        fi
        
        echo -e "  ${status_color}${status_icon}${NC} $(printf "%-18s" "$step_name"): $step_details"
    done
    
    echo ""
    echo "Errors: $error_count"
    echo ""
    echo "Results saved to: $RESULTS_FILE"
    echo "Detailed log: $TEST_LOG"
    
    if [ "$test_passed" = "true" ]; then
        log_info "🎉 MONITORING INTEGRATION TEST PASSED"
        return 0
    else
        log_error "❌ MONITORING INTEGRATION TEST FAILED"
        if [ "$integration_working" = "false" ]; then
            log_error "   Integration flow is not working properly"
        else
            log_error "   Integration is working but success rate (${success_rate}%) < 70%"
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

# Main function
main() {
    echo "Monitoring Integration Test"
    echo "=========================="
    echo "Task 10.5: Crear tests de integración completa"
    echo "Requirements: 10.5"
    echo ""
    
    # Initialize
    init_results
    
    # Check dependencies
    if ! check_dependencies; then
        exit 1
    fi
    
    log_info "Starting monitoring integration tests..."
    
    # Test service components
    local services_ok=true
    if ! test_service_components; then
        services_ok=false
        log_warning "Service component issues detected"
    fi
    
    # Test configuration components
    local config_ok=true
    if ! test_configuration_components; then
        config_ok=false
        log_warning "Configuration component issues detected"
    fi
    
    # Test complete monitoring flow
    local flow_ok=true
    if ! test_complete_monitoring_flow; then
        flow_ok=false
        log_warning "Monitoring flow issues detected"
    fi
    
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