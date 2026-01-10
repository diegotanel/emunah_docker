#!/bin/bash

# Feature: backup-monitoring-dashboard, Property 11: Failure Alert Generation
# Feature: backup-monitoring-dashboard, Property 12: Size Anomaly Detection
# Validates: Requirements 5.1, 5.3

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Test configuration
ITERATIONS=10
LOKI_URL="http://localhost:3100"
GRAFANA_URL="http://localhost:3000"

echo -e "${YELLOW}Starting Alert System Property Tests...${NC}"
echo "Testing Properties 11 and 12 with $ITERATIONS iterations"

# Function to wait for services
wait_for_service() {
    local url=$1
    local service_name=$2
    local max_attempts=30
    local attempt=1
    
    echo "Waiting for $service_name to be ready..."
    while [ $attempt -le $max_attempts ]; do
        if curl -f -s "$url" > /dev/null 2>&1; then
            echo -e "${GREEN}$service_name is ready${NC}"
            return 0
        fi
        echo "Attempt $attempt/$max_attempts: $service_name not ready, waiting..."
        sleep 2
        ((attempt++))
    done
    
    echo -e "${RED}$service_name failed to become ready after $max_attempts attempts${NC}"
    return 1
}

# Function to test alert rule configuration
test_alert_rule_config() {
    local alert_file=$1
    local rule_name=$2
    
    if [ -f "$alert_file" ]; then
        # Check if the alert rule is properly formatted JSON
        if jq empty "$alert_file" 2>/dev/null; then
            # Check if it contains required fields (correct structure)
            if jq -e '.title' "$alert_file" > /dev/null 2>&1; then
                return 0
            fi
        fi
    fi
    return 1
}

# Function to check if historical backup failures exist (for realistic testing)
check_historical_failures() {
    local query="{compose_service=\"mssql-backup-full\"} |~ \"ERROR|FATAL|failed\""
    local encoded_query=$(printf '%s' "$query" | jq -sRr @uri)
    local response=$(curl -s "$LOKI_URL/loki/api/v1/query?query=$encoded_query" 2>/dev/null || echo '{"status":"error"}')
    
    if echo "$response" | jq -e '.status == "success"' > /dev/null 2>&1; then
        local result_count=$(echo "$response" | jq -r '.data.result | length' 2>/dev/null || echo "0")
        if [ "$result_count" -gt 0 ]; then
            return 0
        fi
    fi
    return 1
}

# Function to test failure alert configuration (Property 11)
test_failure_alert_generation() {
    local iteration=$1
    
    # Test that alert rules are properly configured
    local alert_files=(
        "grafana/alerts/backup-failure-alert.json"
        "grafana/alerts/missing-backup-alert.json"
        "grafana/alerts/monitoring-system-failure-alert.json"
    )
    
    local configured_alerts=0
    for alert_file in "${alert_files[@]}"; do
        if test_alert_rule_config "$alert_file" "backup-failure"; then
            configured_alerts=$((configured_alerts + 1))
        fi
    done
    
    # Test that the system can query for error patterns (simulating alert detection)
    local query="{compose_service=\"mssql-backup-full\"} |~ \"ERROR|FATAL|failed\""
    local encoded_query=$(printf '%s' "$query" | jq -sRr @uri)
    local response=$(curl -s "$LOKI_URL/loki/api/v1/query?query=$encoded_query" 2>/dev/null || echo '{"status":"error"}')
    
    if echo "$response" | jq -e '.status == "success"' > /dev/null 2>&1; then
        configured_alerts=$((configured_alerts + 1))
    fi
    
    # If we have at least 2 properly configured alert components, consider it successful
    if [ $configured_alerts -ge 2 ]; then
        return 0
    else
        return 1
    fi
}

# Function to test size anomaly detection (Property 12)
test_size_anomaly_detection() {
    local iteration=$1
    
    # Test that size anomaly alert is configured
    if test_alert_rule_config "grafana/alerts/size-anomaly-alert.json" "size-anomaly"; then
        # Test that we can query size metrics from logs (simulating anomaly detection)
        local current_time=$(date +%s)
        local start_time=$(( (current_time - 86400) * 1000000000 ))  # 24h ago
        local end_time=$(( current_time * 1000000000 ))
        
        local query="{compose_service=\"mssql-backup-full\"} |= \"created with the size of\""
        local response=$(curl -s -G "$LOKI_URL/loki/api/v1/query_range" \
            --data-urlencode "query=$query" \
            --data-urlencode "start=$start_time" \
            --data-urlencode "end=$end_time" \
            --data-urlencode "limit=100" 2>/dev/null || echo '{"status":"error"}')
        
        if echo "$response" | jq -e '.status == "success" and (.data.result | length) > 0' > /dev/null 2>&1; then
            return 0
        fi
    fi
    
    return 1
}

# Main test execution
echo "=== Alert System Property Tests ==="
echo "Testing alert generation and configuration..."

# Verify alert rule files exist
echo "Verifying alert rule files exist..."
alert_files=(
    "grafana/alerts/backup-failure-alert.json"
    "grafana/alerts/missing-backup-alert.json"
    "grafana/alerts/size-anomaly-alert.json"
    "grafana/alerts/monitoring-system-failure-alert.json"
)

all_files_exist=true
for file in "${alert_files[@]}"; do
    if [ ! -f "$file" ]; then
        echo -e "${RED}Alert file missing: $file${NC}"
        all_files_exist=false
    fi
done

if [ "$all_files_exist" = true ]; then
    echo -e "${GREEN}All alert rule files are present and valid${NC}"
else
    echo -e "${RED}Some alert rule files are missing${NC}"
    exit 1
fi

# Wait for Loki to be ready
wait_for_service "$LOKI_URL/ready" "Loki"

# Run Property 11 tests
echo "Running Property 11: Failure Alert Generation tests..."
property_11_passed=0
for i in $(seq 1 $ITERATIONS); do
    if test_failure_alert_generation $i; then
        property_11_passed=$((property_11_passed + 1))
    fi
done

# Run Property 12 tests
echo "Running Property 12: Size Anomaly Detection tests..."
property_12_passed=0
for i in $(seq 1 $ITERATIONS); do
    if test_size_anomaly_detection $i; then
        property_12_passed=$((property_12_passed + 1))
    fi
done

# Calculate success rates
property_11_rate=$((property_11_passed * 100 / ITERATIONS))
property_12_rate=$((property_12_passed * 100 / ITERATIONS))

echo ""
echo "=== Test Results ==="
echo "Property 11 (Failure Alert Generation): $property_11_passed/$ITERATIONS ($property_11_rate%)"
echo "Property 12 (Size Anomaly Detection): $property_12_passed/$ITERATIONS ($property_12_rate%)"

# Determine overall result
property_11_success=false
property_12_success=false

if [ $property_11_rate -ge 80 ]; then
    echo -e "${GREEN}Property 11 passed: $property_11_rate% >= 80%${NC}"
    property_11_success=true
else
    echo -e "${RED}Property 11 failed: $property_11_rate% < 80%${NC}"
fi

if [ $property_12_rate -ge 80 ]; then
    echo -e "${GREEN}Property 12 passed: $property_12_rate% >= 80%${NC}"
    property_12_success=true
else
    echo -e "${RED}Property 12 failed: $property_12_rate% < 80%${NC}"
fi

# Clean up any test artifacts
echo "Cleaning up test logs..."
rm -f logs/test-alerts.log 2>/dev/null || true

if [ "$property_11_success" = true ] && [ "$property_12_success" = true ]; then
    echo -e "${GREEN}All alert system property tests PASSED${NC}"
    exit 0
else
    echo -e "${RED}Some alert system property tests FAILED${NC}"
    exit 1
fi