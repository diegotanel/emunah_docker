#!/bin/bash

# Simple Property-Based Test for Individual Folder Structure
# **Property 3: Cada instancia tiene su carpeta individual**
# **Validates: Requirements 11.1, 11.8**

set -e

# Test configuration
TEST_ITERATIONS=10
BACKUP_BASE_DIR="./backups"

# Expected SQL Server instances and their corresponding folders
declare -a EXPECTED_FOLDERS=(
    "provincia-dev"
    "provincia-qa"
    "supervielle-dev"
    "supervielle-qa"
    "patagonia-dev"
    "patagonia-qa"
)

echo "=== Property-Based Test: Individual Folder Structure ==="
echo "Test started at: $(date)"
echo "Running $TEST_ITERATIONS property-based test iterations..."

PASSED_TESTS=0
FAILED_TESTS=0

# Test that all expected folders exist
test_folders_exist() {
    local test_number="$1"
    
    for folder in "${EXPECTED_FOLDERS[@]}"; do
        if ! sudo test -d "$BACKUP_BASE_DIR/$folder"; then
            echo "FAIL Test $test_number: Missing folder $folder"
            return 1
        fi
    done
    
    return 0
}

# Test that folders have correct permissions
test_folder_permissions() {
    local test_number="$1"
    
    for folder in "${EXPECTED_FOLDERS[@]}"; do
        local permissions=$(sudo stat -c "%a" "$BACKUP_BASE_DIR/$folder" 2>/dev/null)
        if [[ "$permissions" != "700" ]]; then
            echo "FAIL Test $test_number: Folder $folder has permissions $permissions, expected 700"
            return 1
        fi
    done
    
    return 0
}

# Test that docker-compose configuration matches folders
test_docker_compose_config() {
    local test_number="$1"
    local docker_compose_file="./docker-compose.yml"
    
    if [[ ! -f "$docker_compose_file" ]]; then
        echo "FAIL Test $test_number: docker-compose.yml not found"
        return 1
    fi
    
    # Check that each expected folder has corresponding configuration
    local db_counter=1
    for folder in "${EXPECTED_FOLDERS[@]}"; do
        local db_instance=$(printf "DB%02d" $db_counter)
        local expected_path="/backup/$folder"
        
        if ! grep -q "${db_instance}_FILESYSTEM_PATH: $expected_path" "$docker_compose_file"; then
            echo "FAIL Test $test_number: Missing configuration ${db_instance}_FILESYSTEM_PATH: $expected_path"
            return 1
        fi
        
        ((db_counter++))
    done
    
    return 0
}

# Run property-based tests
for i in $(seq 1 $TEST_ITERATIONS); do
    test_type=$((i % 3))
    test_passed=true
    
    case $test_type in
        0)
            if ! test_folders_exist "$i"; then
                test_passed=false
            fi
            ;;
        1)
            if ! test_folder_permissions "$i"; then
                test_passed=false
            fi
            ;;
        2)
            if ! test_docker_compose_config "$i"; then
                test_passed=false
            fi
            ;;
    esac
    
    if [[ "$test_passed" == true ]]; then
        ((PASSED_TESTS++))
        echo "Test $i: PASS"
    else
        ((FAILED_TESTS++))
        echo "Test $i: FAIL"
    fi
done

# Display results
echo ""
echo "=== Property-Based Test Results ==="
echo "Total tests: $TEST_ITERATIONS"
echo "Passed: $PASSED_TESTS"
echo "Failed: $FAILED_TESTS"
echo "Success rate: $(( PASSED_TESTS * 100 / TEST_ITERATIONS ))%"
echo "Test completed at: $(date)"

if [[ $FAILED_TESTS -gt 0 ]]; then
    echo ""
    echo "❌ Some tests failed!"
    exit 1
else
    echo ""
    echo "✅ All tests passed!"
    echo "Property validated: Each SQL Server instance has its individual folder"
    exit 0
fi