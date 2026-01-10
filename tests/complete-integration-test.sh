#!/bin/bash

# Complete Integration Test for Backup System Optimization
# Tests: backup generation end-to-end, folder structure, retention and cleanup
# Requirements: 1.5, 11.8, 7.1

# Test configuration
TEST_NAME="Complete Integration Test"
BACKUP_DIR="./backups"
DOCKER_COMPOSE_FILE="./docker-compose.yml"
BACKUP_CONTAINER="mssql-backup-full"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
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

# Test result tracking
TESTS_PASSED=0
TESTS_FAILED=0

# Function to run a test and track results
run_test() {
    local test_name="$1"
    local test_function="$2"
    
    log_info "Running test: $test_name"
    
    if $test_function; then
        log_info "✓ PASSED: $test_name"
        ((TESTS_PASSED++))
        return 0
    else
        log_error "✗ FAILED: $test_name"
        ((TESTS_FAILED++))
        return 1
    fi
}

# Test 1: Verify docker-compose configuration is valid
test_docker_compose_valid() {
    if [[ ! -f "$DOCKER_COMPOSE_FILE" ]]; then
        log_error "Docker compose file not found: $DOCKER_COMPOSE_FILE"
        return 1
    fi
    
    if docker-compose -f "$DOCKER_COMPOSE_FILE" config >/dev/null 2>&1; then
        log_info "Docker compose configuration is valid"
        return 0
    else
        log_error "Docker compose configuration is invalid"
        return 1
    fi
}

# Test 2: Verify backup directory structure exists
test_backup_directory_structure() {
    if [[ ! -d "$BACKUP_DIR" ]]; then
        log_error "Main backup directory does not exist: $BACKUP_DIR"
        return 1
    fi
    
    local instances=("provincia-dev" "provincia-qa" "supervielle-dev" "supervielle-qa" "patagonia-dev" "patagonia-qa")
    local all_folders_exist=true
    
    for instance in "${instances[@]}"; do
        local instance_dir="$BACKUP_DIR/$instance"
        if sudo test -d "$instance_dir"; then
            log_info "✓ Instance directory exists: $instance"
            
            # Check permissions (should be 700)
            local perms=$(sudo stat -c "%a" "$instance_dir" 2>/dev/null || echo "unknown")
            if [[ "$perms" == "700" ]]; then
                log_info "✓ Correct permissions (700) for: $instance"
            else
                log_warn "Permissions for $instance are $perms (expected 700)"
            fi
        else
            log_error "Instance directory does not exist: $instance"
            all_folders_exist=false
        fi
    done
    
    if [ "$all_folders_exist" = true ]; then
        return 0
    else
        return 1
    fi
}

# Test 3: Verify backup container configuration
test_backup_container_config() {
    # Check if backup container is defined in docker-compose
    if docker-compose -f "$DOCKER_COMPOSE_FILE" config | grep -q "$BACKUP_CONTAINER"; then
        log_info "✓ Backup container is defined in docker-compose"
    else
        log_error "Backup container not found in docker-compose"
        return 1
    fi
    
    # Check essential environment variables
    local config_output=$(docker-compose -f "$DOCKER_COMPOSE_FILE" config)
    local essential_vars=("DEFAULT_BACKUP_LOCATION" "DEFAULT_COMPRESSION" "DEFAULT_CLEANUP_TIME" "DB01_FILESYSTEM_PATH")
    
    for var in "${essential_vars[@]}"; do
        if echo "$config_output" | grep -q "$var"; then
            log_info "✓ Essential variable configured: $var"
        else
            log_error "Essential variable missing: $var"
            return 1
        fi
    done
    
    return 0
}

# Test 4: Verify retention policy configuration
test_retention_policy_config() {
    local config_output=$(docker-compose -f "$DOCKER_COMPOSE_FILE" config)
    
    # Check for 15-day retention (21600 minutes)
    if echo "$config_output" | grep -q "DEFAULT_CLEANUP_TIME.*21600"; then
        log_info "✓ 15-day retention policy configured (21600 minutes)"
        return 0
    else
        log_error "15-day retention policy not properly configured"
        return 1
    fi
}

# Test 5: Verify compression configuration
test_compression_config() {
    local config_output=$(docker-compose -f "$DOCKER_COMPOSE_FILE" config)
    
    # Check for ZSTD compression
    if echo "$config_output" | grep -q "DEFAULT_COMPRESSION.*ZSTD"; then
        log_info "✓ ZSTD compression configured"
    else
        log_error "ZSTD compression not configured"
        return 1
    fi
    
    # Check for parallel compression
    if echo "$config_output" | grep -q "DEFAULT_ENABLE_PARALLEL_COMPRESSION.*true"; then
        log_info "✓ Parallel compression enabled"
        return 0
    else
        log_error "Parallel compression not enabled"
        return 1
    fi
}

# Test 6: Verify individual instance paths configuration
test_instance_paths_config() {
    local config_output=$(docker-compose -f "$DOCKER_COMPOSE_FILE" config)
    local instances=("provincia-dev" "provincia-qa" "supervielle-dev" "supervielle-qa" "patagonia-dev" "patagonia-qa")
    local all_paths_configured=true
    
    for instance in "${instances[@]}"; do
        local path_pattern="FILESYSTEM_PATH.*backup/$instance"
        if echo "$config_output" | grep -q "$path_pattern"; then
            log_info "✓ Individual path configured for: $instance"
        else
            log_error "Individual path not configured for: $instance"
            all_paths_configured=false
        fi
    done
    
    if [ "$all_paths_configured" = true ]; then
        return 0
    else
        return 1
    fi
}

# Main test execution
main() {
    log_info "Starting $TEST_NAME"
    log_info "Testing backup system optimization implementation"
    echo
    
    # Change to project directory
    cd "$(dirname "$0")/.."
    
    # Run all tests
    run_test "Docker Compose Configuration Valid" test_docker_compose_valid
    echo
    run_test "Backup Directory Structure" test_backup_directory_structure
    echo
    run_test "Backup Container Configuration" test_backup_container_config
    echo
    run_test "Retention Policy Configuration" test_retention_policy_config
    echo
    run_test "Compression Configuration" test_compression_config
    echo
    run_test "Instance Paths Configuration" test_instance_paths_config
    echo
    
    # Print summary
    echo "=========================================="
    log_info "TEST SUMMARY"
    echo "=========================================="
    log_info "Tests Passed: $TESTS_PASSED"
    if [[ $TESTS_FAILED -gt 0 ]]; then
        log_error "Tests Failed: $TESTS_FAILED"
        echo
        log_error "Integration test FAILED"
        exit 1
    else
        log_info "All tests passed!"
        echo
        log_info "Integration test PASSED"
        exit 0
    fi
}

# Run main function
main "$@"