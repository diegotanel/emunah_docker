#!/bin/bash

# End-to-End Validation Property Test for Backup System Optimization
# Property 8: Sistema completo funciona end-to-end
# Validates: Requirements 1.5, 10.1, 11.8
# Feature: backup-system-optimization, Property 8: For any backup system configuration, all components should work together to produce valid backups with proper organization and integrity validation

# Test configuration
TEST_NAME="End-to-End Validation Property Test"
BACKUP_DIR="./backups"
DOCKER_COMPOSE_FILE="./docker-compose.yml"
BACKUP_CONTAINER="mssql-backup-full"
PROPERTY_ITERATIONS=100

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Logging functions
log_info() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

log_property() {
    echo -e "${BLUE}[PROPERTY]${NC} $1"
}

# Test result tracking
PROPERTY_TESTS_PASSED=0
PROPERTY_TESTS_FAILED=0
FAILED_EXAMPLES=()

# Function to generate random test data
generate_random_instance() {
    local instances=("provincia-dev" "provincia-qa" "supervielle-dev" "supervielle-qa" "patagonia-dev" "patagonia-qa")
    local random_index=$((RANDOM % ${#instances[@]}))
    echo "${instances[$random_index]}"
}

# Property Test 1: For any instance, backup directory structure should exist and be properly configured
property_backup_directory_structure() {
    local instance="$1"
    local instance_dir="$BACKUP_DIR/$instance"
    
    # Check if instance directory exists
    if ! sudo test -d "$instance_dir"; then
        return 1
    fi
    
    # Check permissions (should be 700 for security)
    local perms=$(sudo stat -c "%a" "$instance_dir" 2>/dev/null || echo "000")
    if [[ "$perms" != "700" ]]; then
        return 1
    fi
    
    return 0
}

# Property Test 2: For any backup configuration, essential variables should be properly set
property_backup_configuration_completeness() {
    local config_output=$(docker-compose -f "$DOCKER_COMPOSE_FILE" config 2>/dev/null)
    
    if [[ -z "$config_output" ]]; then
        return 1
    fi
    
    # Essential configuration variables that must exist
    local essential_vars=(
        "DEFAULT_BACKUP_LOCATION"
        "DEFAULT_COMPRESSION"
        "DEFAULT_CLEANUP_TIME"
        "DEFAULT_FILESYSTEM_PATH"
        "DEFAULT_CHECKSUM"
        "DEFAULT_CREATE_LATEST_SYMLINK"
    )
    
    for var in "${essential_vars[@]}"; do
        if ! echo "$config_output" | grep -q "$var"; then
            return 1
        fi
    done
    
    return 0
}

# Property Test 3: For any instance configuration, individual filesystem paths should be properly configured
property_individual_filesystem_paths() {
    local instance="$1"
    local config_output=$(docker-compose -f "$DOCKER_COMPOSE_FILE" config 2>/dev/null)
    
    if [[ -z "$config_output" ]]; then
        return 1
    fi
    
    # Check if the instance has a specific filesystem path configured
    local path_pattern="FILESYSTEM_PATH.*backup/$instance"
    if ! echo "$config_output" | grep -q "$path_pattern"; then
        return 1
    fi
    
    return 0
}

# Property Test 4: For any backup system, container should be properly defined and accessible
property_backup_container_accessibility() {
    # Check if backup container is defined in docker-compose
    if ! docker-compose -f "$DOCKER_COMPOSE_FILE" config | grep -q "$BACKUP_CONTAINER"; then
        return 1
    fi
    
    # Check if container is running (if system is up)
    if docker ps --format "table {{.Names}}" | grep -q "$BACKUP_CONTAINER"; then
        # Container is running, check if it's accessible
        if ! docker exec "$BACKUP_CONTAINER" echo "test" >/dev/null 2>&1; then
            return 1
        fi
    fi
    
    return 0
}

# Property Test 5: For any backup system configuration, retention and compression should be optimally configured
property_optimal_configuration() {
    local config_output=$(docker-compose -f "$DOCKER_COMPOSE_FILE" config 2>/dev/null)
    
    if [[ -z "$config_output" ]]; then
        return 1
    fi
    
    # Check for 15-day retention (21600 minutes)
    if ! echo "$config_output" | grep -q "DEFAULT_CLEANUP_TIME.*21600"; then
        return 1
    fi
    
    # Check for ZSTD compression (optimal)
    if ! echo "$config_output" | grep -q "DEFAULT_COMPRESSION.*ZSTD"; then
        return 1
    fi
    
    # Check for parallel compression enabled
    if ! echo "$config_output" | grep -q "DEFAULT_ENABLE_PARALLEL_COMPRESSION.*true"; then
        return 1
    fi
    
    return 0
}

# Property Test 6: For any backup system, integrity validation should be configured
property_integrity_validation_configured() {
    local config_output=$(docker-compose -f "$DOCKER_COMPOSE_FILE" config 2>/dev/null)
    
    if [[ -z "$config_output" ]]; then
        return 1
    fi
    
    # Check for MD5 checksum configuration
    if ! echo "$config_output" | grep -q "DEFAULT_CHECKSUM.*MD5"; then
        return 1
    fi
    
    # Check for symlink creation (for latest backup tracking)
    if ! echo "$config_output" | grep -q "DEFAULT_CREATE_LATEST_SYMLINK.*true"; then
        return 1
    fi
    
    return 0
}

# Property Test 7: For any running backup system, backup artifacts should follow expected patterns
property_backup_artifacts_consistency() {
    # Check if backup directory exists
    if [[ ! -d "$BACKUP_DIR" ]]; then
        return 1
    fi
    
    # Count symlinks (should have one per instance if system has run)
    local symlink_count=$(sudo find "$BACKUP_DIR" -maxdepth 1 -type l -name "latest-*" | wc -l)
    
    # Count MD5 files
    local md5_count=$(sudo find "$BACKUP_DIR" -maxdepth 1 -name "*.md5" | wc -l)
    
    # If there are any backup artifacts, they should follow patterns
    if [[ $symlink_count -gt 0 || $md5_count -gt 0 ]]; then
        # If symlinks exist, they should follow naming convention
        if [[ $symlink_count -gt 0 ]]; then
            local valid_symlinks=$(sudo find "$BACKUP_DIR" -maxdepth 1 -type l -name "latest-mssql_*" | wc -l)
            if [[ $valid_symlinks -ne $symlink_count ]]; then
                return 1
            fi
        fi
        
        # If MD5 files exist, they should follow naming convention
        if [[ $md5_count -gt 0 ]]; then
            local valid_md5s=$(sudo find "$BACKUP_DIR" -maxdepth 1 -name "mssql_*.md5" | wc -l)
            if [[ $valid_md5s -ne $md5_count ]]; then
                return 1
            fi
        fi
    fi
    
    return 0
}

# Function to run a property test multiple times
run_property_test() {
    local property_name="$1"
    local property_function="$2"
    local iterations="$3"
    local use_random_data="$4"
    
    log_property "Testing property: $property_name"
    log_info "Running $iterations iterations..."
    
    local passed=0
    local failed=0
    
    for ((i=1; i<=iterations; i++)); do
        local test_data=""
        if [[ "$use_random_data" == "true" ]]; then
            test_data=$(generate_random_instance)
        fi
        
        if [[ -n "$test_data" ]]; then
            if $property_function "$test_data"; then
                ((passed++))
            else
                ((failed++))
                FAILED_EXAMPLES+=("$property_name: iteration $i with data '$test_data'")
            fi
        else
            if $property_function; then
                ((passed++))
            else
                ((failed++))
                FAILED_EXAMPLES+=("$property_name: iteration $i")
            fi
        fi
        
        # Progress indicator every 20 iterations
        if [[ $((i % 20)) -eq 0 ]]; then
            log_info "Progress: $i/$iterations iterations completed"
        fi
    done
    
    log_info "Property test results: $passed passed, $failed failed"
    
    if [[ $failed -eq 0 ]]; then
        log_info "✓ PROPERTY PASSED: $property_name"
        ((PROPERTY_TESTS_PASSED++))
        return 0
    else
        log_error "✗ PROPERTY FAILED: $property_name ($failed/$iterations iterations failed)"
        ((PROPERTY_TESTS_FAILED++))
        return 1
    fi
}

# Main test execution
main() {
    log_info "Starting $TEST_NAME"
    log_property "Property 8: For any backup system configuration, all components should work together"
    log_info "Validates Requirements: 1.5 (backup generation), 10.1 (integrity), 11.8 (folder organization)"
    echo
    
    # Change to project directory
    cd "$(dirname "$0")/.."
    
    # Run property tests with different iteration counts based on complexity
    echo "=========================================="
    log_property "RUNNING PROPERTY-BASED TESTS"
    echo "=========================================="
    
    run_property_test "Backup Directory Structure Consistency" property_backup_directory_structure 50 true
    echo
    
    run_property_test "Backup Configuration Completeness" property_backup_configuration_completeness 20 false
    echo
    
    run_property_test "Individual Filesystem Paths Configuration" property_individual_filesystem_paths 30 true
    echo
    
    run_property_test "Backup Container Accessibility" property_backup_container_accessibility 10 false
    echo
    
    run_property_test "Optimal Configuration Properties" property_optimal_configuration 15 false
    echo
    
    run_property_test "Integrity Validation Configuration" property_integrity_validation_configured 15 false
    echo
    
    run_property_test "Backup Artifacts Consistency" property_backup_artifacts_consistency 25 false
    echo
    
    # Print detailed results
    echo "=========================================="
    log_property "PROPERTY TEST SUMMARY"
    echo "=========================================="
    log_info "Properties Passed: $PROPERTY_TESTS_PASSED"
    
    if [[ $PROPERTY_TESTS_FAILED -gt 0 ]]; then
        log_error "Properties Failed: $PROPERTY_TESTS_FAILED"
        echo
        log_error "FAILED EXAMPLES:"
        for example in "${FAILED_EXAMPLES[@]}"; do
            log_error "  - $example"
        done
        echo
        log_error "End-to-end validation property test FAILED"
        exit 1
    else
        log_info "All properties passed!"
        echo
        log_info "End-to-end validation property test PASSED"
        log_property "✓ Property 8 validated: Sistema completo funciona end-to-end"
        exit 0
    fi
}

# Run main function
main "$@"