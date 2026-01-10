#!/bin/bash

# Property-Based Test for Dashboard Query Functionality
# Task 10.6: Escribir property tests para tests de monitoreo
# Feature: backup-monitoring-dashboard, Property 26: Dashboard Query Functionality
# Validates: Requirements 10.3

set -euo pipefail

# Test configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEST_LOG="/tmp/dashboard-query-pbt-$(date '+%Y%m%d-%H%M%S').log"
RESULTS_FILE="/tmp/dashboard-query-pbt-results.json"

# Service endpoints
GRAFANA_URL="http://localhost:3000"
LOKI_URL="http://localhost:3100"

# Property test configuration
PROPERTY_TEST_ITERATIONS=100
QUERY_TIMEOUT=15
MAX_RETRIES=3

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
    "test_type": "dashboard_query_functionality_pbt",
    "property": "Property 26: Dashboard Query Functionality",
    "requirements": "10.3",
    "iterations": $PROPERTY_TEST_ITERATIONS
  },
  "property_test": {
    "successful_queries": 0,
    "failed_queries": 0,
    "total_queries": 0,
    "success_rate": 0,
    "query_results": []
  },
  "query_types": {
    "basic_queries": {"tested": 0, "successful": 0},
    "filtered_queries": {"tested": 0, "successful": 0},
    "aggregation_queries": {"tested": 0, "successful": 0},
    "time_range_queries": {"tested": 0, "successful": 0}
  },
  "overall": {
    "property_verified": false,
    "error_count": 0,
    "counterexample": null
  }
}
EOF
}

# Generate random LogQL query for property testing
generate_random_query() {
    local query_type="$1"
    
    case "$query_type" in
        "basic")
            # Basic label selector queries
            local labels=("job=\"backup-system\"" "compose_service=\"mssql-backup-full\"" "service_name=\"mssql-backup\"")
            local label=${labels[$((RANDOM % ${#labels[@]}))]}
            echo "{$label}"
            ;;
        "filtered")
            # Queries with log filters
            local base_labels=("job=\"backup-system\"" "compose_service=\"mssql-backup-full\"")
            local base_label=${base_labels[$((RANDOM % ${#base_labels[@]}))]}
            local filters=("completed successfully" "ERROR" "time taken" "created with the size" "notice" "info")
            local filter=${filters[$((RANDOM % ${#filters[@]}))]}
            echo "{$base_label} |= \"$filter\""
            ;;
        "aggregation")
            # Aggregation queries
            local base_labels=("job=\"backup-system\"" "compose_service=\"mssql-backup-full\"")
            local base_label=${base_labels[$((RANDOM % ${#base_labels[@]}))]}
            local filters=("completed successfully" "ERROR" "time taken")
            local filter=${filters[$((RANDOM % ${#filters[@]}))]}
            local time_ranges=("[1h]" "[24h]" "[7d]")
            local time_range=${time_ranges[$((RANDOM % ${#time_ranges[@]}))]}
            echo "sum by (instance) (count_over_time({$base_label} |= \"$filter\" $time_range))"
            ;;
        "time_range")
            # Time range queries
            local base_labels=("job=\"backup-system\"" "compose_service=\"mssql-backup-full\"")
            local base_label=${base_labels[$((RANDOM % ${#base_labels[@]}))]}
            local time_ranges=("[5m]" "[1h]" "[6h]" "[24h]" "[7d]")
            local time_range=${time_ranges[$((RANDOM % ${#time_ranges[@]}))]}
            echo "{$base_label} $time_range"
            ;;
        *)
            # Default to basic query
            echo "{job=\"backup-system\"}"
            ;;
    esac
}

# Execute query against Loki directly
execute_loki_query() {
    local query="$1"
    local timeout="${2:-10}"
    
    local start_time=$(date -d '24 hours ago' +%s%N)
    local end_time=$(date +%s%N)
    
    local response=$(timeout $timeout curl -s -G "$LOKI_URL/loki/api/v1/query_range" \
        --data-urlencode "query=$query" \
        --data-urlencode "start=$start_time" \
        --data-urlencode "end=$end_time" \
        --data-urlencode "limit=100" 2>/dev/null || echo "timeout")
    
    if [[ "$response" != "timeout" ]]; then
        echo "$response"
        return 0
    else
        return 1
    fi
}

# Execute query through Grafana datasource
execute_grafana_query() {
    local query="$1"
    local timeout="${2:-10}"
    
    local start_time=$(date -d '24 hours ago' +%s%N)
    local end_time=$(date +%s%N)
    
    # Try different datasource UIDs that might exist
    local datasource_uids=("3" "loki" "ef8lhwkzcjsowc")
    
    for uid in "${datasource_uids[@]}"; do
        local grafana_query_url="$GRAFANA_URL/api/datasources/proxy/$uid/loki/api/v1/query_range"
        
        local response=$(timeout $timeout curl -s -G "$grafana_query_url" \
            --data-urlencode "query=$query" \
            --data-urlencode "start=$start_time" \
            --data-urlencode "end=$end_time" \
            --data-urlencode "limit=100" \
            -u "admin:admin" 2>/dev/null || echo "timeout")
        
        if [[ "$response" != "timeout" ]] && [ -n "$response" ]; then
            # Check if response is valid
            if echo "$response" | jq -e '.status' > /dev/null 2>&1; then
                echo "$response"
                return 0
            fi
        fi
    done
    
    return 1
}

# Test single query iteration for Property 26
test_dashboard_query_property_iteration() {
    local iteration="$1"
    local query_type="$2"
    
    log_debug "Iteration $iteration: Testing $query_type query"
    
    # Generate random query
    local query=$(generate_random_query "$query_type")
    local start_time=$(date +%s%3N)
    
    # Test results
    local loki_success=false
    local grafana_success=false
    local loki_result_count=0
    local grafana_result_count=0
    local error_message=""
    
    # Test query against Loki directly
    local loki_response
    if loki_response=$(execute_loki_query "$query" $QUERY_TIMEOUT); then
        local loki_status=$(echo "$loki_response" | jq -r '.status' 2>/dev/null || echo "error")
        if [ "$loki_status" = "success" ]; then
            loki_success=true
            loki_result_count=$(echo "$loki_response" | jq -r '.data.result | length' 2>/dev/null || echo "0")
            log_debug "  ✓ Loki query successful ($loki_result_count results)"
        else
            error_message="Loki query failed: $loki_status"
            log_debug "  ✗ Loki query failed: $loki_status"
        fi
    else
        error_message="Loki query timeout or connection error"
        log_debug "  ✗ Loki query timeout or connection error"
    fi
    
    # Test query through Grafana datasource
    local grafana_response
    if grafana_response=$(execute_grafana_query "$query" $QUERY_TIMEOUT); then
        local grafana_status=$(echo "$grafana_response" | jq -r '.status' 2>/dev/null || echo "error")
        if [ "$grafana_status" = "success" ]; then
            grafana_success=true
            grafana_result_count=$(echo "$grafana_response" | jq -r '.data.result | length' 2>/dev/null || echo "0")
            log_debug "  ✓ Grafana query successful ($grafana_result_count results)"
        else
            if [ -z "$error_message" ]; then
                error_message="Grafana query failed: $grafana_status"
            else
                error_message="$error_message; Grafana query failed: $grafana_status"
            fi
            log_debug "  ✗ Grafana query failed: $grafana_status"
        fi
    else
        if [ -z "$error_message" ]; then
            error_message="Grafana query timeout or connection error"
        else
            error_message="$error_message; Grafana query timeout or connection error"
        fi
        log_debug "  ✗ Grafana query timeout or connection error"
    fi
    
    local end_time=$(date +%s%3N)
    local query_time=$((end_time - start_time))
    
    # Property 26 verification: For any Grafana dashboard query, the system should return expected data without errors
    # The property is satisfied if:
    # 1. The query executes without errors (either through Loki or Grafana)
    # 2. If Loki works, Grafana should also work (consistency)
    # 3. Results should be consistent between Loki and Grafana
    
    local property_satisfied=false
    local property_details=""
    
    if $loki_success && $grafana_success; then
        # Both work - check consistency
        if [ "$loki_result_count" -eq "$grafana_result_count" ]; then
            property_satisfied=true
            property_details="Both Loki and Grafana successful with consistent results ($loki_result_count)"
        else
            property_details="Both successful but inconsistent results (Loki: $loki_result_count, Grafana: $grafana_result_count)"
        fi
    elif $loki_success; then
        # Loki works but Grafana doesn't - this violates the property
        property_details="Loki successful but Grafana failed - dashboard functionality compromised"
    elif $grafana_success; then
        # Grafana works but Loki doesn't - unusual but acceptable
        property_satisfied=true
        property_details="Grafana successful despite Loki issues ($grafana_result_count results)"
    else
        # Neither works - this violates the property
        property_details="Both Loki and Grafana failed - dashboard non-functional"
    fi
    
    # Record query result
    local query_result=$(cat << EOF
{
  "iteration": $iteration,
  "query_type": "$query_type",
  "query": "$query",
  "loki_success": $loki_success,
  "grafana_success": $grafana_success,
  "loki_results": $loki_result_count,
  "grafana_results": $grafana_result_count,
  "property_satisfied": $property_satisfied,
  "query_time_ms": $query_time,
  "error_message": "$error_message",
  "property_details": "$property_details"
}
EOF
)
    
    # Add to results
    jq --argjson query_result "$query_result" '.property_test.query_results += [$query_result]' "$RESULTS_FILE" > "${RESULTS_FILE}.tmp" && mv "${RESULTS_FILE}.tmp" "$RESULTS_FILE"
    
    # Update counters
    if $property_satisfied; then
        log_debug "  ✓ Property 26 satisfied for iteration $iteration"
        return 0
    else
        log_debug "  ✗ Property 26 violated for iteration $iteration: $property_details"
        return 1
    fi
}

# Run Property 26: Dashboard Query Functionality
run_property_26_test() {
    log_info "=== Property 26: Dashboard Query Functionality ==="
    log_info "Testing that for any Grafana dashboard query, the system returns expected data without errors"
    log_info "Running $PROPERTY_TEST_ITERATIONS iterations..."
    
    local successful_queries=0
    local failed_queries=0
    local total_queries=0
    
    # Query type distribution for property testing
    local query_types=("basic" "filtered" "aggregation" "time_range")
    local basic_queries=0
    local basic_successful=0
    local filtered_queries=0
    local filtered_successful=0
    local aggregation_queries=0
    local aggregation_successful=0
    local time_range_queries=0
    local time_range_successful=0
    
    for i in $(seq 1 $PROPERTY_TEST_ITERATIONS); do
        # Select random query type
        local query_type=${query_types[$((RANDOM % ${#query_types[@]}))]}
        
        # Update type counters
        case "$query_type" in
            "basic")
                basic_queries=$((basic_queries + 1))
                ;;
            "filtered")
                filtered_queries=$((filtered_queries + 1))
                ;;
            "aggregation")
                aggregation_queries=$((aggregation_queries + 1))
                ;;
            "time_range")
                time_range_queries=$((time_range_queries + 1))
                ;;
        esac
        
        # Test the property for this iteration
        if test_dashboard_query_property_iteration "$i" "$query_type"; then
            successful_queries=$((successful_queries + 1))
            
            # Update success counters by type
            case "$query_type" in
                "basic")
                    basic_successful=$((basic_successful + 1))
                    ;;
                "filtered")
                    filtered_successful=$((filtered_successful + 1))
                    ;;
                "aggregation")
                    aggregation_successful=$((aggregation_successful + 1))
                    ;;
                "time_range")
                    time_range_successful=$((time_range_successful + 1))
                    ;;
            esac
        else
            failed_queries=$((failed_queries + 1))
        fi
        
        total_queries=$((total_queries + 1))
        
        # Progress reporting
        if [ $((i % 20)) -eq 0 ]; then
            local current_rate=$(( (successful_queries * 100) / i ))
            log_info "Progress: $i/$PROPERTY_TEST_ITERATIONS iterations completed (${current_rate}% success rate)"
        fi
        
        # Brief pause to avoid overwhelming services
        sleep 0.1
    done
    
    # Calculate final results
    local success_rate=0
    if [ $total_queries -gt 0 ]; then
        success_rate=$(( (successful_queries * 100) / total_queries ))
    fi
    
    # Update results
    jq --argjson successful_queries "$successful_queries" \
       --argjson failed_queries "$failed_queries" \
       --argjson total_queries "$total_queries" \
       --argjson success_rate "$success_rate" \
       --argjson basic_tested "$basic_queries" \
       --argjson basic_successful "$basic_successful" \
       --argjson filtered_tested "$filtered_queries" \
       --argjson filtered_successful "$filtered_successful" \
       --argjson aggregation_tested "$aggregation_queries" \
       --argjson aggregation_successful "$aggregation_successful" \
       --argjson time_range_tested "$time_range_queries" \
       --argjson time_range_successful "$time_range_successful" \
       '.property_test = {
         "successful_queries": $successful_queries,
         "failed_queries": $failed_queries,
         "total_queries": $total_queries,
         "success_rate": $success_rate,
         "query_results": .property_test.query_results
       } |
       .query_types = {
         "basic_queries": {"tested": $basic_tested, "successful": $basic_successful},
         "filtered_queries": {"tested": $filtered_tested, "successful": $filtered_successful},
         "aggregation_queries": {"tested": $aggregation_tested, "successful": $aggregation_successful},
         "time_range_queries": {"tested": $time_range_tested, "successful": $time_range_successful}
       }' "$RESULTS_FILE" > "${RESULTS_FILE}.tmp" && mv "${RESULTS_FILE}.tmp" "$RESULTS_FILE"
    
    # Property verification: Property 26 is satisfied if >= 95% of queries work correctly
    local property_verified=false
    local counterexample=""
    
    if [ $success_rate -ge 95 ]; then
        property_verified=true
        log_info "✓ Property 26 VERIFIED: Dashboard query functionality works correctly (${success_rate}% success rate)"
    else
        # Find a counterexample (first failed query)
        counterexample=$(jq -r '.property_test.query_results[] | select(.property_satisfied == false) | "Query: \(.query), Error: \(.property_details)"' "$RESULTS_FILE" | head -1)
        log_error "✗ Property 26 VIOLATED: Dashboard query functionality has issues (${success_rate}% success rate < 95%)"
        if [ -n "$counterexample" ]; then
            log_error "Counterexample: $counterexample"
        fi
    fi
    
    # Update overall results
    jq --argjson property_verified "$property_verified" \
       --argjson error_count "$failed_queries" \
       --arg counterexample "$counterexample" \
       '.overall = {
         "property_verified": $property_verified,
         "error_count": $error_count,
         "counterexample": $counterexample
       }' "$RESULTS_FILE" > "${RESULTS_FILE}.tmp" && mv "${RESULTS_FILE}.tmp" "$RESULTS_FILE"
    
    # Display detailed results
    log_info "=== Property 26 Test Results ==="
    log_info "Total queries tested: $total_queries"
    log_info "Successful queries: $successful_queries"
    log_info "Failed queries: $failed_queries"
    log_info "Success rate: ${success_rate}%"
    log_info ""
    log_info "Query type breakdown:"
    log_info "  Basic queries: $basic_successful/$basic_queries ($([ $basic_queries -gt 0 ] && echo "$(( (basic_successful * 100) / basic_queries ))%" || echo "N/A"))"
    log_info "  Filtered queries: $filtered_successful/$filtered_queries ($([ $filtered_queries -gt 0 ] && echo "$(( (filtered_successful * 100) / filtered_queries ))%" || echo "N/A"))"
    log_info "  Aggregation queries: $aggregation_successful/$aggregation_queries ($([ $aggregation_queries -gt 0 ] && echo "$(( (aggregation_successful * 100) / aggregation_queries ))%" || echo "N/A"))"
    log_info "  Time range queries: $time_range_successful/$time_range_queries ($([ $time_range_queries -gt 0 ] && echo "$(( (time_range_successful * 100) / time_range_queries ))%" || echo "N/A"))"
    
    return $([ "$property_verified" = "true" ] && echo 0 || echo 1)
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

# Check if services are available
check_services() {
    log_info "Checking service availability for property testing..."
    
    # Check Loki
    if ! curl -s -f "$LOKI_URL/ready" > /dev/null 2>&1; then
        log_error "Loki is not available at $LOKI_URL"
        return 1
    fi
    log_debug "  ✓ Loki is available"
    
    # Check Grafana
    if ! curl -s -f "$GRAFANA_URL/api/health" > /dev/null 2>&1; then
        log_error "Grafana is not available at $GRAFANA_URL"
        return 1
    fi
    log_debug "  ✓ Grafana is available"
    
    return 0
}

# Display final results
display_results() {
    local property_verified=$(jq -r '.overall.property_verified' "$RESULTS_FILE")
    local success_rate=$(jq -r '.property_test.success_rate' "$RESULTS_FILE")
    local error_count=$(jq -r '.overall.error_count' "$RESULTS_FILE")
    local counterexample=$(jq -r '.overall.counterexample' "$RESULTS_FILE")
    
    echo ""
    echo "=== DASHBOARD QUERY FUNCTIONALITY PROPERTY TEST RESULTS ==="
    echo "Property 26: Dashboard Query Functionality"
    echo "Success Rate: ${success_rate}%"
    echo "Errors: $error_count"
    echo ""
    echo "Results saved to: $RESULTS_FILE"
    echo "Detailed log: $TEST_LOG"
    
    if [ "$property_verified" = "true" ]; then
        log_info "🎉 PROPERTY 26 VERIFIED - Dashboard query functionality is working correctly"
        return 0
    else
        log_error "❌ PROPERTY 26 VIOLATED - Dashboard query functionality has issues"
        if [ "$counterexample" != "null" ] && [ -n "$counterexample" ]; then
            log_error "Counterexample: $counterexample"
        fi
        return 1
    fi
}

# Main function
main() {
    echo "Dashboard Query Functionality Property-Based Test"
    echo "==============================================="
    echo "Task 10.6: Escribir property tests para tests de monitoreo"
    echo "Property 26: Dashboard Query Functionality"
    echo "Validates: Requirements 10.3"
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
    
    log_info "Starting Property 26 testing..."
    
    # Run property-based test
    if run_property_26_test; then
        if display_results; then
            exit 0
        else
            exit 1
        fi
    else
        display_results
        exit 1
    fi
}

# Execute if called directly
if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
    main "$@"
fi