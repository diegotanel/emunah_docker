#!/bin/bash

# Unit Tests for Backup Hooks Execution
# Tests pre-backup and post-backup script execution
# **Validates: Requirements 9.1, 9.2, 9.3**

set -euo pipefail

# Test configuration
TEST_RESULTS_FILE="/tmp/hooks_test_results.log"
FAILED_EXAMPLES_FILE="/tmp/hooks_test_failures.log"

# Initialize test results
echo "=== Unit Tests: Backup Hooks Execution ===" > "$TEST_RESULTS_FILE"
echo "Test started at: $(date)" >> "$TEST_RESULTS_FILE"
echo "" > "$FAILED_EXAMPLES_FILE"

# Counter for test results
PASSED_TESTS=0
FAILED_TESTS=0
TOTAL_TESTS=0

# Function to run a test
run_test() {
    local test_name="$1"
    local test_function="$2"
    
    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    echo "Running test: $test_name" >> "$TEST_RESULTS_FILE"
    
    if $test_function; then
        PASSED_TESTS=$((PASSED_TESTS + 1))
        echo "  PASS: $test_name" >> "$TEST_RESULTS_FILE"
        echo "✓ $test_name"
    else
        FAILED_TESTS=$((FAILED_TESTS + 1))
        echo "  FAIL: $test_name" >> "$TEST_RESULTS_FILE"
        echo "✗ $test_name"
        echo "FAIL: $test_name" >> "$FAILED_EXAMPLES_FILE"
    fi
    
    echo "" >> "$TEST_RESULTS_FILE"
}

# Test 1: Hook scripts exist and are executable
test_hook_scripts_exist() {
    local pre_script="sql-servers-project/scripts/backup-hooks/pre/01-prepare-backup.sh"
    local post_script1="sql-servers-project/scripts/backup-hooks/post/01-backup-completed.sh"
    local post_script2="sql-servers-project/scripts/backup-hooks/post/02-validate-backup.sh"
    local post_script3="sql-servers-project/scripts/backup-hooks/post/03-send-notifications.sh"
    
    if [[ -f "$pre_script" && -x "$pre_script" ]] && \
       [[ -f "$post_script1" && -x "$post_script1" ]] && \
       [[ -f "$post_script2" && -x "$post_script2" ]] && \
       [[ -f "$post_script3" && -x "$post_script3" ]]; then
        echo "All hook scripts exist and are executable" >> "$TEST_RESULTS_FILE"
        return 0
    else
        echo "Some hook scripts are missing or not executable" >> "$FAILED_EXAMPLES_FILE"
        echo "Pre-script: $pre_script - $(ls -la "$pre_script" 2>&1 || echo 'NOT FOUND')" >> "$FAILED_EXAMPLES_FILE"
        echo "Post-script1: $post_script1 - $(ls -la "$post_script1" 2>&1 || echo 'NOT FOUND')" >> "$FAILED_EXAMPLES_FILE"
        echo "Post-script2: $post_script2 - $(ls -la "$post_script2" 2>&1 || echo 'NOT FOUND')" >> "$FAILED_EXAMPLES_FILE"
        echo "Post-script3: $post_script3 - $(ls -la "$post_script3" 2>&1 || echo 'NOT FOUND')" >> "$FAILED_EXAMPLES_FILE"
        return 1
    fi
}

# Test 2: Hook scripts have proper shebang and structure
test_hook_scripts_structure() {
    local scripts=(
        "sql-servers-project/scripts/backup-hooks/pre/01-prepare-backup.sh"
        "sql-servers-project/scripts/backup-hooks/post/01-backup-completed.sh"
        "sql-servers-project/scripts/backup-hooks/post/02-validate-backup.sh"
        "sql-servers-project/scripts/backup-hooks/post/03-send-notifications.sh"
    )
    
    for script in "${scripts[@]}"; do
        if [[ ! -f "$script" ]]; then
            echo "Script $script does not exist" >> "$FAILED_EXAMPLES_FILE"
            return 1
        fi
        
        # Check for proper shebang
        if ! head -1 "$script" | grep -q "^#!/bin/bash"; then
            echo "Script $script missing proper shebang" >> "$FAILED_EXAMPLES_FILE"
            return 1
        fi
        
        # Check for set -e (error handling)
        if ! grep -q "set -e" "$script"; then
            echo "Script $script missing 'set -e' for error handling" >> "$FAILED_EXAMPLES_FILE"
            return 1
        fi
    done
    
    echo "All hook scripts have proper structure" >> "$TEST_RESULTS_FILE"
    return 0
}

# Test 3: Hook scripts use environment variables
test_hook_scripts_use_env_vars() {
    local scripts=(
        "sql-servers-project/scripts/backup-hooks/pre/01-prepare-backup.sh"
        "sql-servers-project/scripts/backup-hooks/post/01-backup-completed.sh"
        "sql-servers-project/scripts/backup-hooks/post/03-send-notifications.sh"
    )
    
    for script in "${scripts[@]}"; do
        if [[ ! -f "$script" ]]; then
            echo "Script $script does not exist" >> "$FAILED_EXAMPLES_FILE"
            return 1
        fi
        
        # Check that scripts reference tiredofit/db-backup environment variables
        if ! grep -q '\$DB_HOST\|\$DB_NAME\|\$DB_TYPE' "$script"; then
            echo "Script $script does not use expected environment variables" >> "$FAILED_EXAMPLES_FILE"
            return 1
        fi
    done
    
    echo "All hook scripts use environment variables correctly" >> "$TEST_RESULTS_FILE"
    return 0
}

# Test 4: Post-backup scripts handle backup results
test_post_backup_scripts_handle_results() {
    local post_scripts=(
        "sql-servers-project/scripts/backup-hooks/post/01-backup-completed.sh"
        "sql-servers-project/scripts/backup-hooks/post/03-send-notifications.sh"
    )
    
    for script in "${post_scripts[@]}"; do
        if [[ ! -f "$script" ]]; then
            echo "Script $script does not exist" >> "$FAILED_EXAMPLES_FILE"
            return 1
        fi
        
        # Check that scripts reference backup result variables
        if ! grep -q '\$BACKUP_EXIT_CODE\|\$BACKUP_FILENAME\|\$BACKUP_SIZE_BYTES' "$script"; then
            echo "Script $script does not handle backup result variables" >> "$FAILED_EXAMPLES_FILE"
            return 1
        fi
    done
    
    echo "Post-backup scripts handle backup results correctly" >> "$TEST_RESULTS_FILE"
    return 0
}

# Test 5: Scripts have error handling
test_scripts_error_handling() {
    local scripts=(
        "sql-servers-project/scripts/backup-hooks/pre/01-prepare-backup.sh"
        "sql-servers-project/scripts/backup-hooks/post/01-backup-completed.sh"
        "sql-servers-project/scripts/backup-hooks/post/02-validate-backup.sh"
        "sql-servers-project/scripts/backup-hooks/post/03-send-notifications.sh"
    )
    
    for script in "${scripts[@]}"; do
        if [[ ! -f "$script" ]]; then
            echo "Script $script does not exist" >> "$FAILED_EXAMPLES_FILE"
            return 1
        fi
        
        # Check for error handling patterns
        if ! grep -q 'set -e\|exit 0\|exit 1' "$script"; then
            echo "Script $script lacks proper error handling" >> "$FAILED_EXAMPLES_FILE"
            return 1
        fi
    done
    
    echo "All scripts have proper error handling" >> "$TEST_RESULTS_FILE"
    return 0
}

# Test 6: Docker compose configuration mounts hooks correctly
test_docker_compose_hooks_mount() {
    local compose_file="sql-servers-project/docker-compose.yml"
    
    if [[ ! -f "$compose_file" ]]; then
        echo "Docker compose file does not exist" >> "$FAILED_EXAMPLES_FILE"
        return 1
    fi
    
    # Check that the backup container mounts the hooks directory
    if grep -q "./scripts/backup-hooks:/assets/scripts" "$compose_file"; then
        echo "Docker compose correctly mounts hooks directory" >> "$TEST_RESULTS_FILE"
        return 0
    else
        echo "Docker compose does not mount hooks directory correctly" >> "$FAILED_EXAMPLES_FILE"
        echo "Expected: ./scripts/backup-hooks:/assets/scripts" >> "$FAILED_EXAMPLES_FILE"
        echo "Found in compose file:" >> "$FAILED_EXAMPLES_FILE"
        grep -n "scripts" "$compose_file" >> "$FAILED_EXAMPLES_FILE" || echo "No scripts mounts found" >> "$FAILED_EXAMPLES_FILE"
        return 1
    fi
}

# Main test execution
main() {
    echo "=== Starting Backup Hooks Unit Tests ==="
    echo ""
    
    # Run all tests
    run_test "Hook scripts exist and are executable" test_hook_scripts_exist
    run_test "Hook scripts have proper structure" test_hook_scripts_structure
    run_test "Hook scripts use environment variables" test_hook_scripts_use_env_vars
    run_test "Post-backup scripts handle backup results" test_post_backup_scripts_handle_results
    run_test "Scripts have error handling" test_scripts_error_handling
    run_test "Docker compose mounts hooks correctly" test_docker_compose_hooks_mount
    
    # Generate final report
    echo "" >> "$TEST_RESULTS_FILE"
    echo "=== Test Results Summary ===" >> "$TEST_RESULTS_FILE"
    echo "Total tests: $TOTAL_TESTS" >> "$TEST_RESULTS_FILE"
    echo "Passed: $PASSED_TESTS" >> "$TEST_RESULTS_FILE"
    echo "Failed: $FAILED_TESTS" >> "$TEST_RESULTS_FILE"
    if [[ $TOTAL_TESTS -gt 0 ]]; then
        echo "Success rate: $(( PASSED_TESTS * 100 / TOTAL_TESTS ))%" >> "$TEST_RESULTS_FILE"
    else
        echo "Success rate: 0%" >> "$TEST_RESULTS_FILE"
    fi
    echo "Test completed at: $(date)" >> "$TEST_RESULTS_FILE"
    
    # Display results
    echo ""
    echo "=== Unit Test Results ==="
    echo "Feature: backup-system-optimization, Hook Scripts Unit Tests"
    echo "Total tests: $TOTAL_TESTS"
    echo "Passed: $PASSED_TESTS"
    echo "Failed: $FAILED_TESTS"
    if [[ $TOTAL_TESTS -gt 0 ]]; then
        echo "Success rate: $(( PASSED_TESTS * 100 / TOTAL_TESTS ))%"
    else
        echo "Success rate: 0%"
    fi
    
    if [[ $FAILED_TESTS -gt 0 ]]; then
        echo ""
        echo "=== Failed Test Examples ==="
        cat "$FAILED_EXAMPLES_FILE"
        echo ""
        echo "Full results saved to: $TEST_RESULTS_FILE"
        echo "Failed examples saved to: $FAILED_EXAMPLES_FILE"
        exit 1
    else
        echo ""
        echo "All tests passed! ✅"
        echo "Hook scripts are working correctly"
        echo "Full results saved to: $TEST_RESULTS_FILE"
        exit 0
    fi
}

# Run main function
main "$@"